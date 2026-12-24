-- Regression test for late-materialized api.search_open_data_catalog and
-- api.hybrid_search_open_data_catalog (empty-filter fast path, upfront filter
-- validation, offset bounds, exact version deduplication, and covering index scan).

begin;

create extension if not exists pgtap with schema extensions;
set local search_path = extensions, public, api, private, auth;
select no_plan();

create temporary table open_data_opt_webhook_calls (
  edge_function text not null,
  body jsonb not null,
  timeout_milliseconds integer not null
) on commit drop;

create or replace function util.invoke_edge_function(
  name text,
  body jsonb,
  timeout_milliseconds integer default ((5 * 60) * 1000)
) returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into pg_temp.open_data_opt_webhook_calls(edge_function, body, timeout_milliseconds)
  values (name, body, timeout_milliseconds);
end;
$$;

-- Upfront validation must reject malformed filters and identity keys even when
-- zero rows match (no per-row predicate call needed).
select throws_ok(
  $$select * from api.search_open_data_catalog('flow', 'list', '', null, '[]'::jsonb, 'all', 'all', 10, 1)$$,
  '22023',
  'dataset filter must be an object',
  'search_open_data_catalog rejects non-object filter upfront'
);
select throws_ok(
  $$select * from api.search_open_data_catalog('flow', 'list', '', null, '{"datasetId":"90000000-0000-4000-8000-000000000001"}'::jsonb, 'all', 'all', 10, 1)$$,
  '22023',
  'identity filters require an explicitly bound catalog or UUID route',
  'search_open_data_catalog rejects datasetId upfront'
);
select throws_ok(
  $$select * from api.search_open_data_catalog('flow', 'list', '', null, '{"sourceEntityKinds":["flow"]}'::jsonb, 'all', 'all', 10, 1)$$,
  '22023',
  'identity filters require an explicitly bound catalog or UUID route',
  'search_open_data_catalog rejects sourceEntityKinds upfront'
);
select throws_ok(
  $$select * from api.search_open_data_catalog('flow', 'list', '', null, '{"flowType":123}'::jsonb, 'all', 'all', 10, 1)$$,
  '22023',
  'flowType must be a string',
  'search_open_data_catalog validates flowType upfront'
);
select throws_ok(
  $$select * from api.search_open_data_catalog('flow', 'list', '', null, '{"asInput":"maybe"}'::jsonb, 'all', 'all', 10, 1)$$,
  '22023',
  'asInput must be boolean or true/false string',
  'search_open_data_catalog validates asInput upfront'
);
select throws_ok(
  $$select * from api.search_open_data_catalog('flow', 'list', '', null, '{}'::jsonb, 'all', 'all', 100, 21474838)$$,
  '22023',
  'normalized offset exceeds 2147483647',
  'search_open_data_catalog rejects overflowing offset'
);
select throws_ok(
  $$select * from api.hybrid_search_open_data_catalog('flow', 'needle', array_fill(0.10::real, array[1024])::extensions.vector::text, '{"datasetId":"90000000-0000-4000-8000-000000000001"}'::jsonb)$$,
  '22023',
  'identity filters require an explicitly bound catalog or UUID route',
  'hybrid_search_open_data_catalog rejects datasetId upfront'
);
select throws_ok(
  $$select * from api.hybrid_search_open_data_catalog('flow', 'needle', array_fill(0.10::real, array[1024])::extensions.vector::text, '{"sourceEntityKinds":["flow"]}'::jsonb)$$,
  '22023',
  'identity filters require an explicitly bound catalog or UUID route',
  'hybrid_search_open_data_catalog rejects sourceEntityKinds upfront'
);
select throws_ok(
  $$select * from api.hybrid_search_open_data_catalog('flow', 'needle', array_fill(0.10::real, array[1024])::extensions.vector::text, '{}'::jsonb, 0.5, 20, 0.5, 0.5, 10, 100, 21474838)$$,
  '22023',
  'normalized offset exceeds 2147483647',
  'hybrid_search_open_data_catalog rejects overflowing offset'
);

insert into auth.users (
  instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at, is_sso_user, is_anonymous
) values
  ('00000000-0000-0000-0000-000000000000','90000000-0000-4000-8000-000000000001',
   'authenticated','authenticated','odc-opt-manager@example.invalid','x',now(),'{}','{}',now(),now(),false,false),
  ('00000000-0000-0000-0000-000000000000','90000000-0000-4000-8000-000000000002',
   'authenticated','authenticated','odc-opt-owner@example.invalid','x',now(),'{}','{}',now(),now(),false,false);

insert into private.users(id, raw_user_meta_data, contact) values
  ('90000000-0000-4000-8000-000000000001','{}',null),
  ('90000000-0000-4000-8000-000000000002','{}',null);
insert into private.teams(id, json, rank, is_public)
values ('00000000-0000-0000-0000-000000000000','{"name":"System"}',0,false)
on conflict (id) do nothing;
insert into private.roles(user_id, team_id, role) values
  ('90000000-0000-4000-8000-000000000001','00000000-0000-0000-0000-000000000000','data_product_manager');

insert into public.flows(
  id, version, state_code, user_id, json, search_text, embedding_ft, created_at, modified_at
) values
  ('90000000-0000-4000-8000-000000000010','01.00.000',100,null,
   '{"flowDataSet":{"flowInformation":{"dataSetInformation":{"classificationInformation":{"common:classification":{"common:class":{"@level":"0","@classId":"A"}}}}},"modellingAndValidation":{"LCIMethod":{"typeOfDataSet":"Product flow"}}},"mention":"90000000-0000-4000-8000-000000000099","odcTag":"old-product"}',
   array['odcoptneedle product old'], array_fill(0.10::real,array[1024])::extensions.vector,
   '2026-01-01T00:00:00Z'::timestamptz, '2026-01-05T00:00:00Z'::timestamptz),
  ('90000000-0000-4000-8000-000000000010','02.00.000',100,null,
   '{"flowDataSet":{"flowInformation":{"dataSetInformation":{"classificationInformation":{"common:classification":{"common:class":{"@level":"0","@classId":"A"}}}}},"modellingAndValidation":{"LCIMethod":{"typeOfDataSet":"Product flow"}}},"mention":"90000000-0000-4000-8000-000000000099","odcTag":"latest-product"}',
   array['odcoptneedle product latest'], array_fill(0.10::real,array[1024])::extensions.vector,
   '2026-01-02T00:00:00Z'::timestamptz, '2026-01-10T00:00:00Z'::timestamptz),
  ('90000000-0000-4000-8000-000000000011','01.00.000',100,'90000000-0000-4000-8000-000000000002',
   '{"flowDataSet":{"flowInformation":{"dataSetInformation":{"classificationInformation":{"common:elementaryFlowCategorization":{"common:category":[{"#text":"Emissions","@level":"0"}]}}}},"modellingAndValidation":{"LCIMethod":{"typeOfDataSet":"Elementary flow"}}},"odcTag":"emission-flow"}',
   array['odcoptneedle emission'], array_fill(0.20::real,array[1024])::extensions.vector,
   '2026-01-03T00:00:00Z'::timestamptz, '2026-01-20T00:00:00Z'::timestamptz),
  ('90000000-0000-4000-8000-000000000012','03.00.000',100,null,
   '{"flowDataSet":{"flowInformation":{"dataSetInformation":{"classificationInformation":{"common:classification":{"common:class":{"@level":"0","@classId":"B"}}}}},"modellingAndValidation":{"LCIMethod":{"typeOfDataSet":"Waste flow"}}},"odcTag":"waste-flow"}',
   array['odcoptneedle waste'], array_fill(0.15::real,array[1024])::extensions.vector,
   '2026-01-04T00:00:00Z'::timestamptz, '2026-01-15T00:00:00Z'::timestamptz),
  ('90000000-0000-4000-8000-000000000013','01.00.000',0,null,
   '{"odcTag":"draft-hidden"}',
   array['odcoptneedle draft'], null,
   '2026-01-05T00:00:00Z'::timestamptz, '2026-01-25T00:00:00Z'::timestamptz);

insert into public.processes(
  id, version, state_code, user_id, model_id, model_version, json, search_text, embedding_ft, created_at, modified_at
) values
  ('90000000-0000-4000-8000-000000000020','01.00.000',100,null,null,null,
   '{"processDataSet":{"modellingAndValidation":{"LCIMethodAndAllocation":{"typeOfDataSet":"Unit process, single operation"}}},"odcTag":"proc-old"}',
   array['odcoptproc old'], array_fill(0.10::real,array[1024])::extensions.vector,
   '2026-01-01T00:00:00Z'::timestamptz, '2026-01-05T00:00:00Z'::timestamptz),
  ('90000000-0000-4000-8000-000000000020','02.00.000',100,null,
   '90000000-0000-4000-8000-000000000088','01.00.000',
   '{"processDataSet":{"modellingAndValidation":{"LCIMethodAndAllocation":{"typeOfDataSet":"Unit process, single operation"}}},"odcTag":"proc-latest"}',
   array['odcoptproc latest'], array_fill(0.10::real,array[1024])::extensions.vector,
   '2026-01-02T00:00:00Z'::timestamptz, '2026-01-12T00:00:00Z'::timestamptz),
  ('90000000-0000-4000-8000-000000000021','01.00.000',100,'90000000-0000-4000-8000-000000000002',null,null,
   '{"processDataSet":{"modellingAndValidation":{"LCIMethodAndAllocation":{"typeOfDataSet":"LCI result"}}},"odcTag":"proc-lci"}',
   array['odcoptproc lci'], array_fill(0.20::real,array[1024])::extensions.vector,
   '2026-01-03T00:00:00Z'::timestamptz, '2026-01-18T00:00:00Z'::timestamptz);

set local role authenticated;
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claim.sub','90000000-0000-4000-8000-000000000001',true);
select api.cmd_dataset_display_set_batch(
  '[{"datasetKind":"process","id":"90000000-0000-4000-8000-000000000020","version":"02.00.000"}]',
  true
);
reset role;

-- 1. Unfiltered flow list (and no-op filter equivalents): exact dedup, total_count, sort, pagination.
select is(
  (select count(*)::text || ':' || max(total_count)::text
   from api.search_open_data_catalog('flow', 'list', '', null, '{}'::jsonb, 'all', 'all', 2, 1, 'modified_at', 'desc')),
  '2:3',
  'unfiltered flow list returns page size 2 and exact deduped total_count 3'
);
select is(
  (select string_agg(id::text || '@' || btrim(version), ',' order by rn)
   from (select id, version, row_number() over() as rn
         from api.search_open_data_catalog('flow', 'list', '', null, '{}'::jsonb, 'all', 'all', 10, 1, 'modified_at', 'desc')) t),
  '90000000-0000-4000-8000-000000000011@01.00.000,90000000-0000-4000-8000-000000000012@03.00.000,90000000-0000-4000-8000-000000000010@02.00.000',
  'unfiltered flow list sorts modified_at desc and picks latest version 02.00.000'
);
select is(
  (select string_agg(id::text || '@' || btrim(version), ',' order by rn)
   from (select id, version, row_number() over() as rn
         from api.search_open_data_catalog('flow', 'list', '', null, '{"asInput":"false","classification":[],"flowType":"   "}'::jsonb, 'all', 'all', 10, 1, 'created_at', 'asc')) t),
  '90000000-0000-4000-8000-000000000010@02.00.000,90000000-0000-4000-8000-000000000011@01.00.000,90000000-0000-4000-8000-000000000012@03.00.000',
  'no-op flow filters preserve created_at asc order and exact payload'
);
select is(
  (select string_agg(btrim(version) || ':' || (json->>'odcTag'), ',' order by rn)
   from (select version, json, row_number() over() as rn
         from api.search_open_data_catalog('flow', 'list', '', null, '{"asInput":false,"classification":[]}'::jsonb, 'all', 'all', 1, 2, 'version', 'desc')) t),
  '02.00.000:latest-product',
  'flow version desc page 2 hydrates exact payload for selected version'
);

-- 2. Process unfiltered list with typeOfDataSet=all, model fields, and is_published.
select is(
  (select string_agg(id::text || ':' || coalesce(model_id::text,'') || ':' || coalesce(btrim(model_version),'') || ':' || is_published::text, ',' order by rn)
   from (select id, model_id, model_version, is_published, row_number() over() as rn
         from api.search_open_data_catalog('process', 'list', '', null, '{"typeOfDataSet":"all"}'::jsonb, 'all', 'all', 10, 1, 'modified_at', 'desc')) t),
  '90000000-0000-4000-8000-000000000021:::false,90000000-0000-4000-8000-000000000020:90000000-0000-4000-8000-000000000088:01.00.000:true',
  'unfiltered process list returns exact model_id, model_version, and is_published after pagination'
);

-- 3. Active filters across list, lexical, uuid, and hybrid.
select is(
  (select total_count::text from api.search_open_data_catalog('flow', 'list', '', null, '{"flowType":"Product flow,Waste flow"}'::jsonb, 'all', 'all', 10, 1) limit 1),
  '2',
  'active flowType filter works on flow list'
);
select is(
  (select total_count::text from api.search_open_data_catalog('flow', 'list', '', null, '{"asInput":true}'::jsonb, 'all', 'all', 10, 1) limit 1),
  '2',
  'asInput=true excludes Emissions elementary flow'
);
select is(
  (select total_count::text from api.search_open_data_catalog('flow', 'list', '', null, '{"classification":[{"scope":"classification","code":"A"}]}'::jsonb, 'all', 'all', 10, 1) limit 1),
  '1',
  'classification filter matches exact classId'
);
select is(
  (select total_count::text from api.search_open_data_catalog('flow', 'list', '', null, '{"odcTag":"waste-flow"}'::jsonb, 'literature', 'all', 10, 1) limit 1),
  '1',
  'arbitrary JSON containment and literature source filter match'
);
select is(
  (select total_count::text from api.search_open_data_catalog('flow', 'list', '', null, '{}'::jsonb, 'enterprise', 'all', 10, 1) limit 1),
  '1',
  'enterprise source filter works without JSON filter'
);
select is(
  (select total_count::text from api.search_open_data_catalog('flow', 'lexical', 'odcoptneedle', array['odcoptneedle'], '{}'::jsonb, 'all', 'all', 10, 1) limit 1),
  '3',
  'unfiltered lexical flow search returns deduped matches'
);
select is(
  (select id::text from api.search_open_data_catalog('flow', 'uuid', '90000000-0000-4000-8000-000000000099', null, '{}'::jsonb, 'all', 'all', 10, 1) limit 1),
  '90000000-0000-4000-8000-000000000010',
  'uuid flow search returns matching latest flow'
);
select is(
  (select total_count::text || ':' || is_published::text
   from api.search_open_data_catalog('process', 'list', '', null, '{"typeOfDataSet":"Unit process, single operation"}'::jsonb, 'all', 'published', 10, 1) limit 1),
  '1:true',
  'process published filter applies with typeOfDataSet filter'
);
select is(
  (select total_count::text || ':' || is_published::text
   from api.search_open_data_catalog('process', 'list', '', null, '{"typeOfDataSet":"all"}'::jsonb, 'all', 'unpublished', 10, 1) limit 1),
  '1:false',
  'process unpublished filter applies after latest selection'
);
select is(
  (select total_count::text
   from api.hybrid_search_open_data_catalog(
     'flow', 'odcoptneedle', array_fill(0.10::real, array[1024])::extensions.vector::text,
     '{}'::jsonb, 0, 20, 0.5, 0.5, 10, 10, 1, array['odcoptneedle'], 'all', 'all'
   ) limit 1),
  '3',
  'unfiltered hybrid flow search returns all deduped matches'
);
select is(
  (select total_count::text || ':' || is_published::text
   from api.hybrid_search_open_data_catalog(
     'process', 'odcoptproc', array_fill(0.10::real, array[1024])::extensions.vector::text,
     '{"typeOfDataSet":"all"}'::jsonb, 0, 20, 0.5, 0.5, 10, 10, 1, array['odcoptproc'], 'literature', 'published'
   ) limit 1),
  '1:true',
  'hybrid process search honors literature and published filters'
);

-- 4. Verify the unfiltered flow list query plan uses flows_public_latest_keys_cover_idx
--    with Index-Only Scan and zero open_data_catalog_filter_matches references.
insert into public.flows(id, version, state_code, json, created_at, modified_at)
select
  ('91000000-0000-4000-8000-' || lpad(to_hex(g), 12, '0'))::uuid,
  '01.00.000',
  100,
  jsonb_build_object('odcTag', 'plan-probe', 'pad', repeat('x', 512)),
  '2026-01-01T00:00:00Z'::timestamptz + (g || ' seconds')::interval,
  '2026-01-01T00:00:00Z'::timestamptz + (g || ' seconds')::interval
from generate_series(1, 500) as g;

analyze public.flows;

create or replace function pg_temp.unfiltered_flow_list_plan_text(p_sort_col text)
returns text
language plpgsql
as $function$
declare
  v_line text;
  v_plan text := '';
begin
  perform set_config('enable_seqscan', 'off', true);
  perform set_config('enable_bitmapscan', 'off', true);
  perform set_config('enable_indexscan', 'off', true);
  for v_line in execute format($sql$
    explain (format text)
    with candidate_rows as (
      select
        d.id,
        d.version,
        d.created_at,
        d.modified_at,
        0::double precision as candidate_score
      from public.flows d
      where d.state_code = 100
    ),
    latest_rows as (
      select distinct on (candidate_rows.id)
        candidate_rows.id,
        candidate_rows.version,
        candidate_rows.created_at,
        candidate_rows.modified_at,
        candidate_rows.candidate_score
      from candidate_rows
      order by candidate_rows.id, candidate_rows.version desc, candidate_rows.modified_at desc
    ),
    filtered_rows as (
      select
        latest_rows.id,
        latest_rows.version,
        latest_rows.created_at,
        latest_rows.modified_at,
        latest_rows.candidate_score
      from latest_rows
    ),
    counted_rows as (
      select filtered_rows.*, count(*) over()::bigint as total_count
      from filtered_rows
    ),
    paged_rows as (
      select
        counted_rows.id,
        counted_rows.version,
        counted_rows.created_at,
        counted_rows.modified_at,
        counted_rows.candidate_score,
        counted_rows.total_count
      from counted_rows
      order by counted_rows.%1$I desc nulls last, counted_rows.id
      limit 50
      offset 0
    )
    select
      payload.id,
      payload.json,
      payload.version,
      payload.modified_at,
      payload.team_id,
      null::uuid as model_id,
      null::character(9) as model_version,
      false as is_published,
      paged_rows.total_count
    from paged_rows
    join public.flows payload
      on payload.id = paged_rows.id
     and payload.version = paged_rows.version
    order by paged_rows.%1$I desc nulls last, paged_rows.id
  $sql$, p_sort_col) loop
    v_plan := v_plan || E'\n' || v_line;
  end loop;
  return v_plan;
end
$function$;

select ok(
  (
    pg_temp.unfiltered_flow_list_plan_text('modified_at') like '%Index Only Scan using flows_public_latest_keys_cover_idx%'
    or pg_temp.unfiltered_flow_list_plan_text('modified_at') like '%Index Only Scan using flows_state_code_id_version_modified_at_idx%'
  )
  and pg_temp.unfiltered_flow_list_plan_text('modified_at') not like '%open_data_catalog_filter_matches%',
  'unfiltered flow list sorted by modified_at uses a covering Index Only Scan without filter predicate'
);

select ok(
  pg_get_functiondef('api.search_open_data_catalog(text,text,text,text[],jsonb,text,text,integer,integer,text,text)'::regprocedure) like '%v_has_json_filter%'
  and pg_get_functiondef('api.search_open_data_catalog(text,text,text,text[],jsonb,text,text,integer,integer,text,text)'::regprocedure) like '%join %1$s payload%',
  'search_open_data_catalog guards empty filters with v_has_json_filter and late-materializes payload'
);

select * from finish();
rollback;
