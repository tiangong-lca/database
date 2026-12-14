begin;
create extension if not exists pgtap with schema extensions;
set local search_path = extensions, public, pg_temp;
select no_plan();

-- Pairs 1/2 and 3/4 represent different snapshot and job identities.
create function pg_temp.rid(n int) returns uuid language sql as
$$ select ('10460000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid $$;
create function pg_temp.jid(n int) returns uuid language sql as
$$ select pg_temp.rid(100+n) $$;
create function pg_temp.actor() returns uuid language sql as
$$ select pg_temp.rid(999) $$;

insert into private.lca_calculation_contracts(fingerprint, descriptor)
values (encode(sha256(convert_to('{"test":1046}', 'UTF8')), 'hex'), '{"test":1046}');
update private.lca_active_calculation_contract
set fingerprint = encode(sha256(convert_to('{"test":1046}', 'UTF8')), 'hex');

insert into private.lca_network_snapshots(id, process_filter, source_hash, status)
select pg_temp.rid(200+i), jsonb_build_object('calculation_fingerprint',
  case when i%2=1 then repeat('a',64) else a.fingerprint end), 'synthetic-'||i, 'ready'
from generate_series(1,6) i cross join private.lca_active_calculation_contract a;

insert into private.lca_snapshot_artifacts(snapshot_id, artifact_url, artifact_sha256,
  artifact_byte_size, artifact_format, snapshot_index_sha256,
  process_count, flow_count, impact_count, a_nnz, b_nnz, c_nnz)
select pg_temp.rid(200+i), 'storage://fixture/snapshot/'||i, repeat(i::text,64), 500,
  'snapshot-hdf5:v1', repeat('f',64),2,1,1,0,1,1
from generate_series(1,6) i;

insert into private.worker_jobs(id, job_kind, worker_queue, subject_type, subject_id,
  subject_version, requested_by, status, payload_schema_version, payload_json, result_ref)
select pg_temp.rid(300+i),'lca.'||kind,'solver','lca_job',pg_temp.jid(i),
  pg_temp.rid(200+i)::text,pg_temp.actor(),'completed','lca.'||kind||'.request.v1',
  jsonb_build_object('type',kind,'job_id',pg_temp.jid(i),'snapshot_id',pg_temp.rid(200+i),
    'solve',jsonb_build_object('return_h',true))
    ||case when kind='solve_one' then '{"rhs":[1,0]}'::jsonb else '{}'::jsonb end,
  jsonb_build_object('domainSource','lca_results','resultId',pg_temp.rid(i))
from generate_series(1,6) i
cross join lateral (select case when i in (3,4) then 'solve_all_unit' else 'solve_one' end kind) j;

insert into private.lca_results(id, job_id, worker_job_id, snapshot_id, artifact_url,
  artifact_sha256, artifact_byte_size, artifact_format, is_pinned, created_at, expires_at)
select pg_temp.rid(i), pg_temp.jid(i), pg_temp.rid(300+i), pg_temp.rid(200+i),
  'storage://fixture/result/'||i,repeat(i::text,64),600,'hdf5:v1',true,
  now() - (10-i)*interval '1 day',now() - interval '1 day'
from generate_series(1,6) i;

insert into private.lca_result_cache(snapshot_id,request_key,request_payload,status,job_id,worker_job_id,result_id)
select snapshot_id,'fixture-'||id,jsonb_build_object('snapshot_id',snapshot_id,'scope','prod',
  'demand_mode',case when id in (pg_temp.rid(3),pg_temp.rid(4)) then 'all_unit' else 'single' end)
  ||case when id in (pg_temp.rid(3),pg_temp.rid(4)) then '{}'::jsonb
          else '{"demand":{"process_index":0,"amount":1}}'::jsonb end,
  'ready',job_id,worker_job_id,id
from private.lca_results where id between pg_temp.rid(1) and pg_temp.rid(6);

insert into private.lca_latest_all_unit_results(snapshot_id,job_id,result_id,worker_job_id,
    query_artifact_url,query_artifact_sha256,query_artifact_byte_size,query_artifact_format)
select snapshot_id,job_id,id,worker_job_id,'storage://fixture/query/'||id,
    repeat('b',64),800,'all-unit-query:v2'
from private.lca_results where id in (pg_temp.rid(3),pg_temp.rid(4));

-- Cache and result evidence mirror the original job. Job 1 is a retained v1
-- request. Its replacement and both all-unit jobs use versioned bindings.
update private.lca_network_snapshots set process_filter = process_filter ||
  jsonb_build_object('include_user_id',pg_temp.actor(),'scope_manifest_sha256',repeat('c',64))
  where id between pg_temp.rid(201) and pg_temp.rid(206);
update private.worker_jobs set payload_schema_version=job_kind||'.request.v2',
  payload_json = payload_json || jsonb_build_object('calculation_evidence_binding',
    jsonb_build_object('schema_version','lca.calculation_evidence.v2',
      'scope_manifest_sha256',repeat('c',64))) where id between pg_temp.rid(302) and pg_temp.rid(306);
update private.worker_jobs w set request_hash=c.request_key
  from private.lca_result_cache c where w.id=c.worker_job_id
  and w.id between pg_temp.rid(301) and pg_temp.rid(306);
update private.lca_result_cache c set request_payload = request_payload ||
  jsonb_build_object('version','lca_solve_v2','solve',w.payload_json->'solve') ||
  jsonb_strip_nulls(jsonb_build_object('calculation_evidence_binding',w.payload_json->'calculation_evidence_binding'))
  from private.worker_jobs w where w.id=c.worker_job_id and w.id between pg_temp.rid(301) and pg_temp.rid(306);
update private.lca_results r set diagnostics = jsonb_build_object(
    'artifact_url', r.artifact_url, 'artifact_sha256', r.artifact_sha256,
    'calculation_evidence', w.payload_json->'calculation_evidence_binding')
  from private.worker_jobs w where w.id=r.worker_job_id and w.id between pg_temp.rid(301) and pg_temp.rid(306);

-- Registration
create function pg_temp.basis(a int,b int) returns text language sql as $$
  select private.lca_correction_pair_sha256(pg_temp.rid(a),pg_temp.rid(b))
$$;
create function pg_temp.bind(a int,b int,expected text) returns void language sql as $$
  insert into private.lca_result_corrections
    (original_id,replacement_id,original_worker_job_id,original_job_id,pair_sha256)
  values (pg_temp.rid(a),pg_temp.rid(b),pg_temp.rid(300+a),pg_temp.jid(a),expected)
$$;
select ok((select bool_and(provolatile = 's') from pg_proc where oid in (
  'private.lca_read_job_projection(uuid,uuid,uuid,boolean)'::regprocedure,
  'private.lca_read_result_projection(uuid,uuid,text,boolean)'::regprocedure)),
  'Both private readers share the statement snapshot with the authenticated lookup');
select ok(not exists (
  select from unnest(array['anon','authenticated','service_role','api_internal_executor']) role_name
  where has_table_privilege(role_name,'private.lca_result_corrections','SELECT,INSERT,UPDATE,DELETE,TRUNCATE')
     or has_function_privilege(role_name,'private.lca_correction_pair_sha256(uuid,uuid)','EXECUTE')
     or has_function_privilege(role_name,'private.guard_lca_result_correction()','EXECUTE')
     or has_function_privilege(role_name,'private.lca_apply_result_correction(uuid,jsonb,boolean,text,boolean)','EXECUTE')
), 'No application role can inspect or write the correction relation or call its helpers');
select is(api.svc_lca_read_result_projection(pg_temp.actor(),pg_temp.rid(1)),
  private.lca_read_result_projection(pg_temp.actor(),pg_temp.rid(1)), 'No binding leaves direct result reads unchanged');
select is(api.svc_lca_read_job_projection(pg_temp.actor(),null,pg_temp.jid(1)),
  private.lca_read_job_projection(pg_temp.actor(),null,pg_temp.jid(1)), 'No binding leaves job reads unchanged');
select is(pg_temp.basis(1,4),null::text,'Cannot change solve kind');
select is(pg_temp.basis(2,1),null::text,'Cannot restore an earlier result as a new calculation');
select is(pg_temp.basis(3,4),null::text,'A compatibility file cannot replace the all-unit bundle');
update private.lca_results set diagnostics=diagnostics || jsonb_build_object('calculation_bundle',
  jsonb_build_object('schemaVersion','tiangong.calculation-bundle.v2','manifestSha256',repeat('d',64),
    'manifestUrl','storage://fixture/manifest','manifestByteSize',2000,'bundleContentHash',repeat('e',64),
    'calculationId',pg_temp.rid(404),'artifactCount',10)) where id in (pg_temp.rid(3),pg_temp.rid(4));
update private.lca_latest_all_unit_results set status='stale' where result_id=pg_temp.rid(4);
select is(pg_temp.basis(3,4),null::text,'All-unit result requires the ready index for its own snapshot');
update private.lca_latest_all_unit_results set status='ready' where result_id=pg_temp.rid(4);
update private.worker_jobs set requested_by=pg_temp.rid(998) where id=pg_temp.rid(302);
select is(pg_temp.basis(1,2),null::text,'Cannot cross requesters');
update private.worker_jobs set requested_by=pg_temp.actor(), payload_json=jsonb_set(payload_json,'{rhs}','[0,1]') where id=pg_temp.rid(302);
select is(pg_temp.basis(1,2),null::text,'Cannot substitute a different demand');
update private.worker_jobs set payload_json=jsonb_set(payload_json,'{rhs}','[1,0]') where id=pg_temp.rid(302);
update private.lca_results set is_pinned=false where id=pg_temp.rid(1);
select is(pg_temp.basis(1,2),null::text,'An unprotected original cannot be registered');
update private.lca_results set is_pinned=true where id=pg_temp.rid(1);
update private.lca_snapshot_artifacts set snapshot_build_contract_hash=repeat('a',64) where snapshot_id=pg_temp.rid(202);
select is(pg_temp.basis(1,2),null::text,'Certified snapshot is outside ordinary correction');
update private.lca_snapshot_artifacts set snapshot_build_contract_hash=null where snapshot_id=pg_temp.rid(202);
insert into private.lcia_result_packages(build_id,build_worker_job_id,package_version,coverage_mode,
  eligibility_resolved_at,eligible_input_count,included_input_count,input_manifest_hash,
  input_manifest,snapshot_id,result_id,created_by)
values(pg_temp.rid(996),pg_temp.rid(306),'synthetic','subset',now(),1,1,repeat('d',64),
  '{}',pg_temp.rid(205),pg_temp.rid(5),pg_temp.actor());
select is(pg_temp.basis(5,6),null::text,'Package-bound result is ineligible');

update private.lca_result_cache set request_payload=jsonb_set(request_payload,'{demand,amount}','2')
  where result_id in (pg_temp.rid(1),pg_temp.rid(2));
select is(pg_temp.basis(1,2),null::text,'Equal cache requests must also agree with the solve vectors');
update private.lca_result_cache set request_payload=jsonb_set(request_payload,'{demand,amount}','1')
  where result_id in (pg_temp.rid(1),pg_temp.rid(2));
update private.lca_results set diagnostics=diagnostics-'calculation_evidence' where id=pg_temp.rid(2);
select is(pg_temp.basis(1,2),null::text,'A versioned job must bind the same result evidence');
update private.lca_results r set diagnostics=diagnostics ||
  jsonb_build_object('calculation_evidence',(select payload_json->'calculation_evidence_binding'
      from private.worker_jobs where id=r.worker_job_id)) where r.id=pg_temp.rid(2);
create temp table approved as select pg_temp.basis(1,2) expected;
select ok((select expected is not null from approved),'Exact original and successor qualify for independent verification');
update private.lca_results set artifact_sha256=repeat('e',64) where id=pg_temp.rid(2);
select throws_ok('select pg_temp.bind(1,2,(select expected from approved))',
  'P0001','lca_correction_pair_not_verified','Registration rejects a stale approved digest');
update private.lca_results set artifact_sha256=repeat('2',64) where id=pg_temp.rid(2);
update private.lca_network_snapshots set process_filter=process_filter-'calculation_fingerprint' where id=pg_temp.rid(202);
select throws_ok('select pg_temp.bind(1,2,pg_temp.basis(1,2))',
  'P0001','lca_correction_pair_not_verified','Registration requires the active replacement identity');
update private.lca_network_snapshots set process_filter=(select process_filter from private.lca_network_snapshots
  where id=pg_temp.rid(204)) where id=pg_temp.rid(202);
select pg_temp.bind(1,2,(select expected from approved));
select pg_temp.bind(3,4,pg_temp.basis(3,4));
select throws_ok('select pg_temp.bind(2,6,pg_temp.basis(2,6))',
  'P0001','lca_correction_conflict','No chains through either endpoint');
select throws_ok('select pg_temp.bind(1,2,pg_temp.basis(1,2))',
  'P0001','lca_correction_conflict','No duplicate admission');
select throws_ok('update private.lca_result_corrections set replacement_id=pg_temp.rid(6)',
  'P0001','lca_correction_replace_requires_removal','Cannot retarget a reviewed binding');

grant execute on function pg_temp.actor(), pg_temp.rid(int), pg_temp.jid(int) to service_role;
set local role service_role;
select is(api.svc_lca_read_result_projection(pg_temp.actor(),pg_temp.rid(1),'hdf5:v1',false),
  api.svc_lca_read_result_projection(pg_temp.actor(),pg_temp.rid(2),'hdf5:v1',false),
  'Original direct lookup returns the complete new artifact and exact job identity');
select is(api.svc_lca_read_job_projection(pg_temp.actor(),null,pg_temp.jid(1),true),
  api.svc_lca_read_job_projection(pg_temp.actor(),null,pg_temp.jid(2),true),
  'Original job lookup returns the same corrected calculation with its own payload');
select is(api.svc_lca_read_job_projection(pg_temp.actor(),pg_temp.rid(301)) #>> '{data,result,resultId}',
  pg_temp.rid(2)::text,'Canonical worker lookup agrees with the legacy job lookup');
select is(api.svc_lca_read_result_projection(pg_temp.actor(),pg_temp.rid(3)) #>> '{data,result,resultId}',
  pg_temp.rid(4)::text,'All-unit result returns the real replacement');
select is(api.svc_lca_read_job_projection(pg_temp.actor(),null,pg_temp.jid(3)) #>> '{data,result,snapshotId}',
  pg_temp.rid(204)::text,'All-unit job returns the replacement snapshot');
select is(api.svc_lca_read_result_projection(pg_temp.rid(998),pg_temp.rid(1))->>'data',
  null::text,'Other actor sees no result');
select is(api.svc_lca_read_job_projection(pg_temp.rid(998),null,pg_temp.jid(1))->>'data',
  null::text,'Other actor sees no job');
select is(api.svc_lca_read_result_projection(null,pg_temp.rid(1)) #>> '{data,result,resultId}',
  pg_temp.rid(1)::text,'Unscoped internal evidence reads retain the original');
select is(api.svc_lca_read_result_projection(pg_temp.actor(),pg_temp.rid(1),'unsupported')->>'code',
  'UNSUPPORTED_LCA_RESULT_ARTIFACT_FORMAT','Keep the requested format check');
reset role;

update private.worker_jobs set requested_by=pg_temp.rid(998) where id=pg_temp.rid(302);
select is(api.svc_lca_read_result_projection(pg_temp.actor(),pg_temp.rid(1))->>'code',
  'LCA_CORRECTION_STALE','Ownership drift blocks a previously admitted replacement');
update private.worker_jobs set requested_by=pg_temp.actor() where id=pg_temp.rid(302);
update private.lca_result_cache set hit_count=hit_count+1
  where result_id between pg_temp.rid(1) and pg_temp.rid(6);
select is(api.svc_lca_read_result_projection(pg_temp.actor(),pg_temp.rid(1)) #>> '{data,result,resultId}',
  pg_temp.rid(2)::text,'Incidental cache activity preserves the binding');
update private.lca_results set artifact_byte_size=601 where id=pg_temp.rid(2);
select is(api.svc_lca_read_job_projection(pg_temp.actor(),null,pg_temp.jid(1))->>'code',
  'LCA_CORRECTION_STALE','Stale target stops job projection');
select is(api.svc_lca_read_result_projection(pg_temp.actor(),pg_temp.rid(1))->>'code',
  'LCA_CORRECTION_STALE','Stale target stops result projection');
update private.lca_results set artifact_byte_size=600 where id=pg_temp.rid(2);
update private.lca_latest_all_unit_results set query_artifact_sha256=repeat('f',64) where result_id=pg_temp.rid(4);
select is(api.svc_lca_read_result_projection(pg_temp.actor(),pg_temp.rid(3))->>'code',
  'LCA_CORRECTION_STALE','Stale index cannot fall back to an old score');
delete from private.lca_result_corrections where original_id=pg_temp.rid(1) and replacement_id=pg_temp.rid(2)
  and pair_sha256=(select expected from approved);
select is(api.svc_lca_read_job_projection(pg_temp.actor(),null,pg_temp.jid(1)),
  private.lca_read_job_projection(pg_temp.actor(),null,pg_temp.jid(1)), 'Exact withdrawal restores job lookup');
select is(api.svc_lca_read_result_projection(pg_temp.actor(),pg_temp.rid(1)),
  private.lca_read_result_projection(pg_temp.actor(),pg_temp.rid(1)), 'Exact withdrawal restores result lookup');
select is((select count(*) from private.lca_result_corrections),1::bigint,
  'Withdrawal leaves the independent all-unit binding in place');
select * from finish();
rollback;
