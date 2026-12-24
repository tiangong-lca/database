-- Regression and contract checks for non-Open-Data search, list, UUID-mention, and display-list optimizations.
begin;

create extension if not exists pgtap with schema extensions;
set local search_path = extensions, public, api, private, auth;
select no_plan();

-- 1. Missing user_id latest-version covering indexes exist on flows, processes, lifecyclemodels.
select ok(
  to_regclass('public.flows_user_id_id_version_modified_at_latest_idx') is not null,
  'flows user_id latest-version covering index exists'
);
select ok(
  to_regclass('public.processes_user_id_id_version_modified_at_latest_idx') is not null,
  'processes user_id latest-version covering index exists'
);
select ok(
  to_regclass('public.lifecyclemodels_user_id_id_version_modified_at_latest_idx') is not null,
  'lifecyclemodels user_id latest-version covering index exists'
);

-- 2. Security/ownership metadata preserved on all modified routines.
select ok(
  (
    select proowner = 'api_internal_executor'::regrole
      and prosecdef
      and proconfig @> array['row_security=on']
    from pg_proc
    where oid = 'api.query_dataset_catalog(text,text,jsonb,integer,uuid,integer,integer,text,text,boolean,text)'::regprocedure
  ),
  'query_dataset_catalog retains api_internal_executor owner, security definer, and row_security=on'
);
select ok(
  (
    select proowner = 'api_internal_executor'::regrole
      and prosecdef
      and proconfig @> array['row_security=on']
    from pg_proc
    where oid = 'api.search_dataset_uuid_mentions_page(text,uuid,text,jsonb,integer,uuid,integer,integer,text,text,boolean,text)'::regprocedure
  ),
  'search_dataset_uuid_mentions_page retains api_internal_executor owner, security definer, and row_security=on'
);
select ok(
  (
    select not prosecdef
      and proowner = 'api_internal_executor'::regrole
      and proconfig @> array['row_security=on']
    from pg_proc
    where oid = 'private.hybrid_search_lifecyclemodels_catalog(regclass,text,text,text,double precision,integer,double precision,double precision,integer,text,integer,integer,text[],integer,uuid)'::regprocedure
  ),
  'hybrid_search_lifecyclemodels_catalog retains invoker RLS'
);
select ok(
  (
    select proowner = 'api_internal_executor'::regrole
      and prosecdef
      and proconfig @> array['row_security=on']
    from pg_proc
    where oid = 'api.hybrid_search_flow_versions_v2(text,text,jsonb,double precision,integer,double precision,double precision,integer,text,integer,integer,text[],integer,uuid)'::regprocedure
  ),
  'hybrid_search_flow_versions_v2 retains api_internal_executor definer with row_security=on'
);
select ok(
  (
    select proowner = 'api_internal_executor'::regrole
      and prosecdef
      and proconfig @> array['row_security=on']
    from pg_proc
    where oid = 'api.hybrid_search_process_versions_v2(text,text,jsonb,double precision,integer,double precision,double precision,integer,text,integer,integer,text[],integer,uuid,text)'::regprocedure
  ),
  'hybrid_search_process_versions_v2 retains api_internal_executor definer with row_security=on'
);
select ok(
  (
    select not prosecdef
      and proconfig @> array['statement_timeout=60s']
    from pg_proc
    where oid = 'api.get_latest_flow_versions(bigint,bigint,text,text,uuid,integer,jsonb,text,text)'::regprocedure
  ),
  'get_latest_flow_versions remains invoker with 60s timeout'
);
select ok(
  not has_function_privilege('anon', 'api.query_dataset_catalog(text,text,jsonb,integer,uuid,integer,integer,text,text,boolean,text)', 'execute'),
  'query_dataset_catalog remains revoked from anon'
);

-- 3. Late-materialization checks via function definitions (no json carried before pagination).
select ok(
  strpos(pg_get_functiondef('api.query_dataset_catalog(text,text,jsonb,integer,uuid,integer,integer,text,text,boolean,text)'::regprocedure), 'paged as materialized') > 0,
  'query_dataset_catalog late-materializes paged rows'
);
select ok(
  strpos(pg_get_functiondef('private.search_processes_latest_v2_impl(text,jsonb,bigint,bigint,text,text,uuid,integer,text,text[],boolean)'::regprocedure), 'paged_rows as materialized') > 0,
  'search_processes_latest_v2_impl late-materializes paged rows'
);
select ok(
  strpos(pg_get_functiondef('private.search_lifecyclemodels_latest_impl(text,jsonb,bigint,bigint,text,text,uuid,integer,text[])'::regprocedure), 'paged_rows as materialized') > 0,
  'search_lifecyclemodels_latest_impl late-materializes paged rows'
);
select ok(
  strpos(pg_get_functiondef('api._search_simple_dataset_latest(regclass,text,jsonb,bigint,bigint,text,text,uuid,integer)'::regprocedure), 'paged_rows as materialized') > 0,
  '_search_simple_dataset_latest late-materializes paged rows'
);
select ok(
  strpos(pg_get_functiondef('private.hybrid_search_flows_v2_impl(text,text,text,double precision,integer,double precision,double precision,integer,text,integer,integer,text[])'::regprocedure), 'paged_rows as materialized') > 0,
  'hybrid_search_flows_v2_impl late-materializes paged rows'
);
select ok(
  strpos(pg_get_functiondef('private.hybrid_search_processes_v2_impl(text,text,text,double precision,integer,double precision,double precision,integer,text,integer,integer,text[])'::regprocedure), 'paged_rows as materialized') > 0,
  'hybrid_search_processes_v2_impl late-materializes paged rows'
);
select ok(
  strpos(pg_get_functiondef('private.hybrid_search_lifecyclemodels_v2_impl(text,text,text,double precision,integer,double precision,double precision,integer,text,integer,integer,text[])'::regprocedure), 'paged_rows as materialized') > 0,
  'hybrid_search_lifecyclemodels_v2_impl late-materializes paged rows'
);
select ok(
  strpos(pg_get_functiondef('api.get_latest_flow_versions(bigint,bigint,text,text,uuid,integer,jsonb,text,text)'::regprocedure), 'NOT coalesce(as_input, false)') > 0,
  'get_latest_flow_versions allows asInput=false fast path'
);
select ok(
  strpos(pg_get_functiondef('private.search_dataset_json_uuid_mentions_impl(uuid,text[],text,text,uuid,integer,integer)'::regprocedure), 'ilike $6') > 0,
  'search_dataset_json_uuid_mentions_impl matches UUID case-insensitively'
);

-- 4. Synthetic fixture for functional parity, no-op filters, all_data dedup, and case-insensitive UUID mention.
set local session_replication_role = replica;

insert into auth.users(id, aud, role, email, raw_app_meta_data, raw_user_meta_data) values
  ('91240000-0000-4000-8000-000000000001', 'authenticated', 'authenticated', 'opt1224-owner@example.invalid', '{}', '{}'),
  ('91240000-0000-4000-8000-000000000002', 'authenticated', 'authenticated', 'opt1224-other@example.invalid', '{}', '{}');
insert into private.users(id, raw_user_meta_data, contact) values
  ('91240000-0000-4000-8000-000000000001', '{}', null),
  ('91240000-0000-4000-8000-000000000002', '{}', null);
insert into private.teams(id, json, rank, is_public) values
  ('91240000-0000-4000-8000-000000000003', '{"name":"Opt1224Team"}', 1, false),
  ('00000000-0000-0000-0000-000000000000', '{"name":"System"}', 0, false)
on conflict (id) do nothing;
insert into private.roles(user_id, team_id, role) values
  ('91240000-0000-4000-8000-000000000001', '91240000-0000-4000-8000-000000000003', 'owner'),
  ('91240000-0000-4000-8000-000000000001', '00000000-0000-0000-0000-000000000000', 'data_product_manager');

-- Owner owns a state_code=100 row AND a state_code=0 draft (tests all_data disjoint UNION ALL dedup).
-- Also embeds uppercase UUID mention in json.
insert into public.flows(id, version, state_code, user_id, team_id, json, json_ordered, search_text, embedding_ft, created_at, modified_at) values
  (
    '91240000-0000-4000-8100-000000000001', '01.00.000', 100,
    '91240000-0000-4000-8000-000000000001', '91240000-0000-4000-8000-000000000003',
    '{"flowDataSet":{"flowInformation":{"dataSetInformation":{"name":{"baseName":[{"@xml:lang":"en","#text":"Opt1224 Public Flow"}]},"classificationInformation":{"common:elementaryFlowCategorization":{"common:category":[{"#text":"Emissions","@level":"0","@catId":"e1"}]}}}},"modellingAndValidation":{"LCIMethod":{"typeOfDataSet":"Elementary flow"}}},"ref":"91240000-0000-4000-8999-ABCDEF012345"}'::jsonb,
    '{}'::json, array['Opt1224UniqueFlow'], ('[1,' || repeat('0,', 1022) || '0]')::extensions.vector, now() - interval '1 hour', now() - interval '1 hour'
  ),
  (
    '91240000-0000-4000-8100-000000000001', '01.00.001', 0,
    '91240000-0000-4000-8000-000000000001', '91240000-0000-4000-8000-000000000003',
    '{"flowDataSet":{"flowInformation":{"dataSetInformation":{"name":{"baseName":[{"@xml:lang":"en","#text":"Opt1224 Draft Flow"}]}}},"modellingAndValidation":{"LCIMethod":{"typeOfDataSet":"Product flow"}}}}'::jsonb,
    '{}'::json, array['Opt1224UniqueFlow'], ('[1,' || repeat('0,', 1022) || '0]')::extensions.vector, now(), now()
  ),
  (
    '91240000-0000-4000-8100-000000000002', '01.00.000', 200,
    '91240000-0000-4000-8000-000000000002', '91240000-0000-4000-8000-000000000003',
    '{"flowDataSet":{"flowInformation":{"dataSetInformation":{"name":{"baseName":[{"@xml:lang":"en","#text":"Opt1224 CO Flow"}]}}},"modellingAndValidation":{"LCIMethod":{"typeOfDataSet":"Product flow"}}}}'::jsonb,
    '{}'::json, array['Opt1224UniqueFlow'], ('[1,' || repeat('0,', 1022) || '0]')::extensions.vector, now(), now()
  ),
  (
    '91240000-0000-4000-8100-000000000003', '01.00.000', -1,
    '91240000-0000-4000-8000-000000000002', '91240000-0000-4000-8000-000000000003',
    '{"flowDataSet":{"flowInformation":{"dataSetInformation":{"name":{"baseName":[{"@xml:lang":"en","#text":"Opt1224 EX Flow"}]}}},"modellingAndValidation":{"LCIMethod":{"typeOfDataSet":"Product flow"}}}}'::jsonb,
    '{}'::json, array['Opt1224UniqueFlow'], ('[1,' || repeat('0,', 1022) || '0]')::extensions.vector, now(), now()
  );

insert into public.processes(id, version, state_code, user_id, team_id, json, json_ordered, search_text, embedding_ft, created_at, modified_at) values
  (
    '91240000-0000-4000-8200-000000000001', '01.00.000', 100,
    '91240000-0000-4000-8000-000000000001', '91240000-0000-4000-8000-000000000003',
    '{"processDataSet":{"processInformation":{"dataSetInformation":{"name":{"baseName":[{"@xml:lang":"en","#text":"Opt1224 Public Process"}]}}},"modellingAndValidation":{"LCIMethodAndAllocation":{"typeOfDataSet":"LCI result"}},"exchanges":{"exchange":[{"exchangeDirection":"Input","referenceToFlowDataSet":{"@refObjectId":"91240000-0000-4000-8999-ABCDEF012345","@version":"01.00.000"}}]}}}'::jsonb,
    '{}'::json, array['Opt1224UniqueProc'], ('[1,' || repeat('0,', 1022) || '0]')::extensions.vector, now(), now()
  ),
  (
    '91240000-0000-4000-8200-000000000001', '01.00.001', 0,
    '91240000-0000-4000-8000-000000000001', '91240000-0000-4000-8000-000000000003',
    '{"processDataSet":{"processInformation":{"dataSetInformation":{"name":{"baseName":[{"@xml:lang":"en","#text":"Opt1224 Draft Process"}]}}},"modellingAndValidation":{"LCIMethodAndAllocation":{"typeOfDataSet":"Unit process, single operation"}}}}'::jsonb,
    '{}'::json, array['Opt1224UniqueProc'], ('[1,' || repeat('0,', 1022) || '0]')::extensions.vector, now(), now()
  );

insert into public.lifecyclemodels(id, version, state_code, user_id, team_id, json, json_ordered, search_text, embedding_ft, created_at, modified_at) values
  (
    '91240000-0000-4000-8300-000000000001', '01.00.000', 100,
    '91240000-0000-4000-8000-000000000001', '91240000-0000-4000-8000-000000000003',
    '{"lifeCycleModelDataSet":{"lifeCycleModelInformation":{"dataSetInformation":{"name":{"baseName":[{"@xml:lang":"en","#text":"Opt1224 Model"}]}}}}}'::jsonb,
    '{}'::json, array['Opt1224UniqueModel'], ('[1,' || repeat('0,', 1022) || '0]')::extensions.vector, now(), now()
  );

insert into public.contacts(id, version, state_code, user_id, team_id, json, json_ordered, search_text, embedding_ft, created_at, modified_at) values
  (
    '91240000-0000-4000-8400-000000000001', '01.00.000', 100,
    '91240000-0000-4000-8000-000000000001', '91240000-0000-4000-8000-000000000003',
    '{"contactDataSet":{"contactInformation":{"dataSetInformation":{"common:name":[{"@xml:lang":"en","#text":"Opt1224 Contact"}]}}}}'::jsonb,
    '{}'::json, array['Opt1224UniqueContact'], ('[1,' || repeat('0,', 1022) || '0]')::extensions.vector, now(), now()
  );

insert into private.dataset_display_settings(dataset_kind, dataset_id, dataset_version, is_visible) values
  ('flow', '91240000-0000-4000-8100-000000000001', '01.00.000', true),
  ('process', '91240000-0000-4000-8200-000000000001', '01.00.000', true);

set local session_replication_role = origin;

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"91240000-0000-4000-8000-000000000001","role":"authenticated"}', true);
select set_config('request.jwt.claim.sub', '91240000-0000-4000-8000-000000000001', true);

-- query_dataset_catalog: all_data dedup when owner owns a state_code=100 row.
select is(
  (select count(*) from api.query_dataset_catalog('flow', 'all_data', '{}'::jsonb, null, null, 50, 1, 'modified_at', 'desc', false, 'all')
   where id = '91240000-0000-4000-8100-000000000001'),
  2::bigint,
  'query_dataset_catalog all_data does not duplicate owner state_code=100 rows in version_scope=all'
);
select is(
  (select count(*) from api.query_dataset_catalog('flow', 'all_data', '{"asInput":false,"flowType":""}'::jsonb, 100, null, 50, 1, 'modified_at', 'desc', false, 'all')
   where id = '91240000-0000-4000-8100-000000000001'),
  1::bigint,
  'query_dataset_catalog all_data with state_code=100 and no-op filters returns exact row'
);
select is(
  (select count(*) from api.query_dataset_catalog('process', 'tg', '{"typeOfDataSet":"all"}'::jsonb)
   where id = '91240000-0000-4000-8200-000000000001'),
  1::bigint,
  'query_dataset_catalog process typeOfDataSet=all skips json filter cleanly'
);
select is(
  (select count(*) from api.query_dataset_catalog('process', 'all_data', '{"flowReference":{"id":"91240000-0000-4000-8999-abcdef012345","version":"01.00.000","direction":"Input"}}'::jsonb)
   where id = '91240000-0000-4000-8200-000000000001'),
  1::bigint,
  'query_dataset_catalog flowReference filter matches connectable process'
);
select is(
  (select count(*) from api.query_dataset_catalog('flow', 'tg', '{"flowType":"Elementary flow","classification":[]}'::jsonb)
   where id = '91240000-0000-4000-8100-000000000001'),
  1::bigint,
  'query_dataset_catalog flowType filter works with pushed expression'
);

-- get_latest_flow_versions: asInput=false and asInput="false" parity.
select is(
  (select count(*) from api.get_latest_flow_versions(50, 1, 'tg', '', null, null, '{"asInput":false}'::jsonb)
   where id = '91240000-0000-4000-8100-000000000001'),
  1::bigint,
  'get_latest_flow_versions asInput=false admits Emissions via fast path'
);
select is(
  (select count(*) from api.get_latest_flow_versions(50, 1, 'tg', '', null, null, '{"asInput":"false"}'::jsonb)
   where id = '91240000-0000-4000-8100-000000000001'),
  1::bigint,
  'get_latest_flow_versions asInput="false" admits Emissions via fast path'
);

-- UUID mention searches: case-insensitive match + sourceEntityKinds pruning.
select is(
  (select count(*) from api.search_dataset_uuid_mentions_page('all', '91240000-0000-4000-8999-abcdef012345', 'tg', '{"sourceEntityKinds":["process","flow"]}'::jsonb)),
  2::bigint,
  'search_dataset_uuid_mentions_page finds uppercase UUIDs in pruned process+flow tables'
);
select is(
  (select count(*) from api.search_dataset_json_uuid_mentions('91240000-0000-4000-8999-abcdef012345', array['process','flow'], 'tg', '', null, null, 20)),
  2::bigint,
  'search_dataset_json_uuid_mentions matches uppercase UUIDs case-insensitively'
);
select is(
  (select count(*) from api.search_dataset_uuid_mentions_page('all', '91240000-0000-4000-8999-abcdef012345', 'all_data', '{}'::jsonb, null, null, 50, 1, 'modified_at', 'desc', false, 'all')),
  2::bigint,
  'search_dataset_uuid_mentions_page all_data does not duplicate owner state_code=100 row'
);

-- Display list no-op filter handling + direct join.
select is(
  (select count(*) from jsonb_array_elements(api.list_displayed_datasets_filtered('flow', '', 50, 1, '{"asInput":false,"flowType":""}'::jsonb) -> 'data') elem
   where elem ->> 'dataset_id' = '91240000-0000-4000-8100-000000000001'),
  1::bigint,
  'list_displayed_datasets_filtered skips no-op flow filters'
);
select is(
  (select count(*) from jsonb_array_elements(api.list_displayed_datasets_filtered('process', '', 50, 1, '{"typeOfDataSet":"all"}'::jsonb) -> 'data') elem
   where elem ->> 'dataset_id' = '91240000-0000-4000-8200-000000000001'),
  1::bigint,
  'list_displayed_datasets_filtered skips no-op process filter'
);
select is(
  (select count(*) from jsonb_array_elements(api.list_displayed_datasets_filtered('process', '', 50, 1, '{"typeOfDataSet":"LCI result"}'::jsonb) -> 'data') elem
   where elem ->> 'dataset_id' = '91240000-0000-4000-8200-000000000001'),
  1::bigint,
  'list_displayed_datasets_filtered direct-joins single kind table for active filter'
);
select is(
  (select count(*) from jsonb_array_elements(api.list_dataset_display_candidates_filtered('flow', 'all', '', 50, 1, '{"flowType":"Elementary flow"}'::jsonb) -> 'data') elem
   where elem ->> 'dataset_id' = '91240000-0000-4000-8100-000000000001'),
  1::bigint,
  'list_dataset_display_candidates_filtered direct-joins single kind table for active filter'
);

-- Lexical search RPCs across scopes with visibility pushed into PGroonga scan.
select is(
  (select count(*) from api.search_flows('Opt1224UniqueFlow', '{}'::jsonb, 10, 1, 'my', '91240000-0000-4000-8000-000000000001')),
  1::bigint,
  'search_flows my scope finds owner flow'
);
select is(
  (select count(*) from api.search_flows('Opt1224UniqueFlow', '{}'::jsonb, 10, 1, 'te', '', '91240000-0000-4000-8000-000000000003')),
  3::bigint,
  'search_flows te scope finds all three team flow identities'
);
select is(
  (select count(*) from api.search_flows('Opt1224UniqueFlow', '{}'::jsonb, 10, 1, 'co')),
  1::bigint,
  'search_flows co scope finds commercial flow'
);
select is(
  (select count(*) from api.search_flows('Opt1224UniqueFlow', '{}'::jsonb, 10, 1, 'ex')),
  1::bigint,
  'search_flows ex scope finds example flow'
);
select is(
  (select version::text from api.search_processes('Opt1224UniqueProc', '{}'::jsonb, 10, 1, 'my', '91240000-0000-4000-8000-000000000001', null, null, 'LCI result')),
  '01.00.001',
  'search_processes my scope preserves late-materialized historical match / latest payload'
);
select is(
  (select id::text from api.search_lifecyclemodels('Opt1224UniqueModel', '{}'::jsonb, 10, 1, 'tg')),
  '91240000-0000-4000-8300-000000000001',
  'search_lifecyclemodels tg scope returns late-materialized row'
);
select is(
  (select id::text from api.search_contacts('Opt1224UniqueContact', '{}'::jsonb, 10, 1, 'tg')),
  '91240000-0000-4000-8400-000000000001',
  'search_contacts tg scope returns late-materialized row'
);

-- Hybrid search RPCs late-materialization smoke checks.
select is(
  (select id::text from api.hybrid_search_flows('Opt1224UniqueFlow', '[1,' || repeat('0,', 1022) || '0]', '{}'::jsonb, 0.5, 20, 1.0, 0.0, 10, 'tg', 10, 1)),
  '91240000-0000-4000-8100-000000000001',
  'hybrid_search_flows returns late-materialized row'
);
select is(
  (select id::text from api.hybrid_search_processes('Opt1224UniqueProc', '[1,' || repeat('0,', 1022) || '0]', '{}'::jsonb, 0.5, 20, 1.0, 0.0, 10, 'tg', 10, 1)),
  '91240000-0000-4000-8200-000000000001',
  'hybrid_search_processes returns late-materialized row'
);
select is(
  (select id::text from api.hybrid_search_lifecyclemodels('Opt1224UniqueModel', '[1,' || repeat('0,', 1022) || '0]', '{}'::jsonb, 0.5, 20, 1.0, 0.0, 10, 'tg', 10, 1)),
  '91240000-0000-4000-8300-000000000001',
  'hybrid_search_lifecyclemodels returns late-materialized row'
);
select is(
  (select id::text from api.hybrid_search_lifecyclemodels_filtered('Opt1224UniqueModel', '[1,' || repeat('0,', 1022) || '0]', '{}'::jsonb, 0.5, 20, 1.0, 0.0, 10, 'te', 10, 1, null, null, '91240000-0000-4000-8000-000000000003')),
  '91240000-0000-4000-8300-000000000001',
  'hybrid_search_lifecyclemodels_filtered te scope returns late-materialized row'
);
select is(
  (select id::text from api.hybrid_search_contacts('Opt1224UniqueContact', '[1,' || repeat('0,', 1022) || '0]', '{}'::jsonb, 0.5, 20, 1.0, 0.0, 10, 'tg', 10, 1)),
  '91240000-0000-4000-8400-000000000001',
  'hybrid_search_contacts returns late-materialized row'
);

-- H2: Cross-kind filters stay active as JSON containment predicates.
select is(
  (select count(*) from api.search_dataset_uuid_mentions_page('process', '91240000-0000-4000-8999-abcdef012345', 'tg', '{"flowType":"Product flow"}'::jsonb)),
  0::bigint,
  'search_dataset_uuid_mentions_page retains flowType as JSON filter for process'
);
select is(
  (select count(*) from api.search_dataset_uuid_mentions_page('all', '91240000-0000-4000-8999-abcdef012345', 'tg', '{"asInput":false}'::jsonb)),
  1::bigint,
  'search_dataset_uuid_mentions_page all-kind treats asInput=false as no-op only for flow'
);
select is(
  (select count(*) from jsonb_array_elements(api.list_displayed_datasets_filtered('all', '', 50, 1, '{"asInput":false}'::jsonb) -> 'data') elem
   where elem ->> 'dataset_kind' = 'process' and elem ->> 'dataset_id' = '91240000-0000-4000-8200-000000000001'),
  0::bigint,
  'list_displayed_datasets_filtered all-kind keeps asInput=false active for non-flow datasets'
);

-- M2: Explicit NULL p_owner_draft_only returns no rows (matches predecessor).
select is(
  (select count(*) from api.query_dataset_catalog('flow', 'tg', '{}'::jsonb, null, null, 50, 1, 'modified_at', 'desc', null, 'latest')),
  0::bigint,
  'query_dataset_catalog returns empty when p_owner_draft_only is NULL'
);
select is(
  (select count(*) from api.search_dataset_uuid_mentions_page('flow', '91240000-0000-4000-8999-abcdef012345', 'tg', '{}'::jsonb, null, null, 50, 1, 'modified_at', 'desc', null, 'latest')),
  0::bigint,
  'search_dataset_uuid_mentions_page returns empty when p_owner_draft_only is NULL'
);

-- M3: api.search_contacts preserves literal data_source comparison.
select is(
  (select count(*) from api.search_contacts('Opt1224UniqueContact', '{}'::jsonb, 10, 1, null)),
  0::bigint,
  'search_contacts NULL data_source returns empty'
);
select is(
  (select count(*) from api.search_contacts('Opt1224UniqueContact', '{}'::jsonb, 10, 1, '')),
  0::bigint,
  'search_contacts empty data_source returns empty'
);
select is(
  (select count(*) from api.search_contacts('Opt1224UniqueContact', '{}'::jsonb, 10, 1, 'TG')),
  0::bigint,
  'search_contacts uppercase TG data_source returns empty'
);

-- Low 3: owner_draft_only=true with non-'my' source returns empty before validating filter_condition.
select is(
  (select count(*) from api.search_processes('Opt1224UniqueProc', '{"asInput":"invalid"}'::jsonb, 10, 1, 'tg', '', null, null, 'all', null, true)),
  0::bigint,
  'search_processes returns empty for owner_draft_only=true with source=tg before filter validation'
);

-- M1: Ensure pgroonga_score keeps text_matches as PGroonga-only scan (not replaced by B-tree visibility scan).
select ok(
  strpos(pg_get_functiondef('private.search_processes_latest_v2_impl(text,jsonb,bigint,bigint,text,text,uuid,integer,text,text[],boolean)'::regprocedure), 'p.state_code') > 0
  and strpos(pg_get_functiondef('private.search_lifecyclemodels_latest_impl(text,jsonb,bigint,bigint,text,text,uuid,integer,text[])'::regprocedure), 'l.state_code') > 0
  and strpos(pg_get_functiondef('api._search_simple_dataset_latest(regclass,text,jsonb,bigint,bigint,text,text,uuid,integer)'::regprocedure), 'd.state_code') > 0,
  'lexical helpers preserve state_code projection in text_matches for PGroonga scoring boundary'
);

-- H1: Verify api_internal_executor has no lingering CREATE privilege on api or private.
select ok(
  not has_schema_privilege('api_internal_executor', 'api', 'create')
  and not has_schema_privilege('api_internal_executor', 'private', 'create'),
  'api_internal_executor has no lingering CREATE privilege on api or private'
);

reset role;
select * from finish();
rollback;
