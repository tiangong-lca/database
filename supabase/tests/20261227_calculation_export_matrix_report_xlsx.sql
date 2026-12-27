begin;

create extension if not exists pgtap with schema extensions;
set local search_path = extensions, public;
select plan(12);

insert into auth.users (id, aud, role, email, raw_app_meta_data, raw_user_meta_data)
values (
  '10890000-0000-4000-8000-000000000001', 'authenticated', 'authenticated',
  'matrix-export@example.invalid', '{"provider":"email","providers":["email"]}', '{}'
);
insert into private.lca_network_snapshots (id, scope, status, created_by)
values (
  '10890000-0000-4000-8000-000000000010', 'full_library', 'ready',
  '10890000-0000-4000-8000-000000000001'
);
insert into private.worker_jobs (
  id, job_kind, worker_queue, requester_type, requested_by,
  status, payload_schema_version, payload_json
) values (
  '10890000-0000-4000-8000-000000000020', 'lca.solve_all_unit', 'solver', 'user',
  '10890000-0000-4000-8000-000000000001', 'completed', 'lca.solve_all_unit.request.v1', '{}'
);
insert into private.lca_results (id, job_id, snapshot_id, diagnostics, worker_job_id)
values (
  '10890000-0000-4000-8000-000000000030', '10890000-0000-4000-8000-000000000020',
  '10890000-0000-4000-8000-000000000010', '{}', '10890000-0000-4000-8000-000000000020'
);
insert into private.lcia_result_packages (
  id, build_id, build_worker_job_id, package_version, coverage_mode,
  eligibility_resolved_at, eligible_input_count, included_input_count,
  input_manifest_hash, input_manifest, snapshot_id, result_id, artifact_manifest, created_by
) values (
  '10890000-0000-4000-8000-000000000040', '10890000-0000-4000-8000-000000000050',
  '10890000-0000-4000-8000-000000000020', '10.89.000', 'global_eligible',
  now(), 1, 1, repeat('c', 64), '{}',
  '10890000-0000-4000-8000-000000000010', '10890000-0000-4000-8000-000000000030',
  jsonb_build_object('calculationBundle', jsonb_build_object(
    'schemaVersion', 'tiangong.calculation-bundle.v2',
    'calculationId', '10890000-0000-4000-8000-000000000020',
    'bundleContentHash', repeat('a', 64), 'manifestSha256', repeat('b', 64),
    'manifestUrl', 's3://lca_results/calculation-bundle.json'
  )),
  '10890000-0000-4000-8000-000000000001'
);

create function pg_temp.export_request(format text, enqueue boolean)
returns jsonb language sql as $$
  select api.svc_lca_calculation_export(
    p_requested_by => '10890000-0000-4000-8000-000000000001',
    p_package_id => '10890000-0000-4000-8000-000000000040',
    p_format => format, p_enqueue => enqueue
  )
$$;
create temporary view package_exports as
  select id, status, payload_json from private.worker_jobs
  where job_kind = 'lca.calculation_export'
    and subject_id = '10890000-0000-4000-8000-000000000040';

select ok(not has_function_privilege('authenticated',
  'api.svc_lca_calculation_export(uuid,uuid,text,boolean)', 'EXECUTE'),
  'authenticated cannot request exports directly');
select ok(has_function_privilege('service_role',
  'api.svc_lca_calculation_export(uuid,uuid,text,boolean)', 'EXECUTE'),
  'service_role can call the export function');
select set_config('request.jwt.claim.role', 'authenticated', true);
select set_config('request.jwt.claims', '{"role":"authenticated"}', true);
select is(pg_temp.export_request('matrix_report_xlsx', true)->>'code',
  'SERVICE_ROLE_REQUIRED', 'export requires a service request');

select set_config('request.jwt.claim.role', 'service_role', true);
select set_config('request.jwt.claims', '{"role":"service_role"}', true);
select ok(pg_temp.export_request('matrix_report_xlsx', true)
  @> '{"status":403,"code":"not_data_product_manager"}'::jsonb,
  'the service cannot enqueue a matrix report for a non-manager');

insert into private.roles (user_id, team_id, role)
values (
  '10890000-0000-4000-8000-000000000001', '00000000-0000-0000-0000-000000000000',
  'data_product_manager'
);
select is(pg_temp.export_request('matrix_xlsx', true)->>'code',
  'invalid_export_format', 'a similar but unsupported format is rejected');
select is(pg_temp.export_request('matrix_report_xlsx', false)#>>'{data,status}',
  'not_requested', 'the first matrix report status read finds no request');
select is((select count(*) from package_exports), 0::bigint,
  'rejected requests and the status read create no jobs');

create temporary table export_requests as
  select format, pg_temp.export_request(format, true) as response
  from (values ('matrix_report_xlsx'), ('parquet'), ('lcia_xlsx')) as requests(format);

select is(response#>>'{data,status}', 'queued', 'explicit matrix report enqueue succeeds')
from export_requests where format = 'matrix_report_xlsx';
select is((
  select count(distinct j.id)
  from export_requests r
  join package_exports j on j.id = (r.response#>>'{data,workerJobId}')::uuid
  where j.status = 'queued' and j.payload_json->>'format' = r.format
    and r.response#>>'{data,format}' = r.format
), 3::bigint, 'matrix report, Parquet and LCIA XLSX each return their own queued job');
select is((
  select payload_json#>>'{bundle,manifestSha256}' from package_exports
  where payload_json->>'format' = 'matrix_report_xlsx'
), repeat('b', 64), 'the matrix report job preserves the source manifest hash');
select is(pg_temp.export_request('matrix_report_xlsx', true)#>>'{data,workerJobId}',
  response#>>'{data,workerJobId}', 'duplicate matrix report enqueue returns the original job ID')
from export_requests where format = 'matrix_report_xlsx';
select is((select count(*) from package_exports), 3::bigint,
  'duplicate matrix report enqueue creates no extra job');

select * from finish();
rollback;
