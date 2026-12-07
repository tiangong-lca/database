-- Database #1040: Tier-1 P0 security & pagination hardening regressions (rollback-only).
-- Covers:
--   1. public.processes SELECT RLS policy gates review-admin and private.reviews on state_code = 20.
--   2. All 9 public core tables revoke INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER from anon/authenticated.
--   3. api.cmd_notification_send_validation_issue enforces caller dataset visibility (uniform 404) & safe p_link.
--   4. api.policy_review_can_read binds evaluation strictly to auth.uid() (blocks arbitrary p_actor probing).
--   5. All 7 api.get_latest_*_versions RPCs enforce page_size <= 1000 & offset <= 2147483647 (SQLSTATE 22023),
--      and processes/lifecyclemodels paginate keys before hydrating full JSON payloads.

begin;

create extension if not exists pgtap with schema extensions;
set local search_path = extensions, public, api, private, auth;

select no_plan();

-- ---------------------------------------------------------------------------
-- Fixtures (seeded under session_replication_role = replica, restored immediately)
-- ---------------------------------------------------------------------------

set local session_replication_role = replica;

insert into auth.users (
  instance_id, id, aud, role, email, encrypted_password,
  email_confirmed_at, raw_app_meta_data, raw_user_meta_data,
  created_at, updated_at, is_sso_user, is_anonymous
)
values
  (
    '00000000-0000-0000-0000-000000000000',
    '10400000-0000-4000-8000-000000000001',
    'authenticated', 'authenticated', 'owner1040@example.invalid', 'test-hash',
    now(), '{"provider":"email","providers":["email"]}'::jsonb,
    '{"sub":"10400000-0000-4000-8000-000000000001","email":"owner1040@example.invalid","display_name":"Owner 1040"}'::jsonb,
    now(), now(), false, false
  ),
  (
    '00000000-0000-0000-0000-000000000000',
    '10400000-0000-4000-8000-000000000002',
    'authenticated', 'authenticated', 'teammate1040@example.invalid', 'test-hash',
    now(), '{"provider":"email","providers":["email"]}'::jsonb,
    '{"sub":"10400000-0000-4000-8000-000000000002","email":"teammate1040@example.invalid","display_name":"Teammate 1040"}'::jsonb,
    now(), now(), false, false
  ),
  (
    '00000000-0000-0000-0000-000000000000',
    '10400000-0000-4000-8000-000000000003',
    'authenticated', 'authenticated', 'reviewadmin1040@example.invalid', 'test-hash',
    now(), '{"provider":"email","providers":["email"]}'::jsonb,
    '{"sub":"10400000-0000-4000-8000-000000000003","email":"reviewadmin1040@example.invalid","display_name":"Review Admin 1040"}'::jsonb,
    now(), now(), false, false
  ),
  (
    '00000000-0000-0000-0000-000000000000',
    '10400000-0000-4000-8000-000000000004',
    'authenticated', 'authenticated', 'reviewer1040@example.invalid', 'test-hash',
    now(), '{"provider":"email","providers":["email"]}'::jsonb,
    '{"sub":"10400000-0000-4000-8000-000000000004","email":"reviewer1040@example.invalid","display_name":"Reviewer 1040"}'::jsonb,
    now(), now(), false, false
  ),
  (
    '00000000-0000-0000-0000-000000000000',
    '10400000-0000-4000-8000-000000000005',
    'authenticated', 'authenticated', 'outsider1040@example.invalid', 'test-hash',
    now(), '{"provider":"email","providers":["email"]}'::jsonb,
    '{"sub":"10400000-0000-4000-8000-000000000005","email":"outsider1040@example.invalid","display_name":"Outsider 1040"}'::jsonb,
    now(), now(), false, false
  );

insert into private.users (id, raw_user_meta_data)
values
  ('10400000-0000-4000-8000-000000000001', '{"email":"owner1040@example.invalid","display_name":"Owner 1040"}'::jsonb),
  ('10400000-0000-4000-8000-000000000002', '{"email":"teammate1040@example.invalid","display_name":"Teammate 1040"}'::jsonb),
  ('10400000-0000-4000-8000-000000000003', '{"email":"reviewadmin1040@example.invalid","display_name":"Review Admin 1040"}'::jsonb),
  ('10400000-0000-4000-8000-000000000004', '{"email":"reviewer1040@example.invalid","display_name":"Reviewer 1040"}'::jsonb),
  ('10400000-0000-4000-8000-000000000005', '{"email":"outsider1040@example.invalid","display_name":"Outsider 1040"}'::jsonb)
on conflict (id) do update
set raw_user_meta_data = excluded.raw_user_meta_data;

insert into private.teams (id, json, rank, is_public, modified_at)
values (
  '10401000-0000-4000-8000-000000000001',
  '{"title":[{"@xml:lang":"en","#text":"Team 1040"}]}'::jsonb,
  1,
  false,
  now()
);

insert into private.roles (user_id, team_id, role, modified_at)
values
  ('10400000-0000-4000-8000-000000000001', '10401000-0000-4000-8000-000000000001', 'owner', now()),
  ('10400000-0000-4000-8000-000000000002', '10401000-0000-4000-8000-000000000001', 'member', now()),
  ('10400000-0000-4000-8000-000000000003', '00000000-0000-0000-0000-000000000000', 'review-admin', now()),
  ('10400000-0000-4000-8000-000000000004', '00000000-0000-0000-0000-000000000000', 'review-member', now());

-- Review records:
--   ...0001: historical review linked to draft process (state_code = 0 after rejection)
--   ...0002: active review (state_code = 1) for under-review process (state_code = 20)
insert into private.reviews (
  id, data_id, data_version, state_code, reviewer_id, json, created_at, modified_at
)
values
  (
    '10402000-0000-4000-8000-000000000001',
    '10403000-0000-4000-8000-000000000001',
    '01.00.000',
    1,
    '["10400000-0000-4000-8000-000000000004"]'::jsonb,
    '{"data":{"id":"10403000-0000-4000-8000-000000000001","version":"01.00.000"},"user":{"id":"10400000-0000-4000-8000-000000000001"}}'::jsonb,
    now(), now()
  ),
  (
    '10402000-0000-4000-8000-000000000002',
    '10403000-0000-4000-8000-000000000002',
    '01.00.000',
    1,
    '["10400000-0000-4000-8000-000000000004"]'::jsonb,
    '{"data":{"id":"10403000-0000-4000-8000-000000000002","version":"01.00.000"},"user":{"id":"10400000-0000-4000-8000-000000000001"}}'::jsonb,
    now(), now()
  );

-- Processes fixtures:
--   ...0001 (state 0): private draft owned by owner1040, retains stale review id in reviews jsonb
--   ...0002 (state 20): under-review process owned by owner1040
--   ...0003 (state 120): private result process owned by owner1040
--   ...0011 (01.00.000 Unit process, 01.00.002 LCI result, both state 100): public multi-version process for pagination
--   ...0012 (01.00.001 LCI result, state 100): second public process for pagination
insert into public.processes (
  id, version, json, json_ordered, user_id, state_code, team_id, reviews, model_id, model_version, created_at, modified_at
)
values
  (
    '10403000-0000-4000-8000-000000000001', '01.00.000',
    '{"processDataSet":{"processInformation":{"dataSetInformation":{"name":{"baseName":[{"@xml:lang":"en","#text":"Private Draft Process"}]}}}}}'::jsonb,
    '{"processDataSet":{"processInformation":{"dataSetInformation":{"name":{"baseName":[{"@xml:lang":"en","#text":"Private Draft Process"}]}}}}}'::json,
    '10400000-0000-4000-8000-000000000001', 0, '10401000-0000-4000-8000-000000000001',
    '[{"id":"10402000-0000-4000-8000-000000000001"}]'::jsonb,
    null, null, '2026-12-01T00:00:00Z', '2026-12-01T00:00:00Z'
  ),
  (
    '10403000-0000-4000-8000-000000000002', '01.00.000',
    '{"processDataSet":{"processInformation":{"dataSetInformation":{"name":{"baseName":[{"@xml:lang":"en","#text":"Under Review Process"}]}}}}}'::jsonb,
    '{"processDataSet":{"processInformation":{"dataSetInformation":{"name":{"baseName":[{"@xml:lang":"en","#text":"Under Review Process"}]}}}}}'::json,
    '10400000-0000-4000-8000-000000000001', 20, '10401000-0000-4000-8000-000000000001',
    '[{"id":"10402000-0000-4000-8000-000000000002"}]'::jsonb,
    null, null, '2026-12-02T00:00:00Z', '2026-12-02T00:00:00Z'
  ),
  (
    '10403000-0000-4000-8000-000000000003', '01.00.000',
    '{"processDataSet":{"processInformation":{"dataSetInformation":{"name":{"baseName":[{"@xml:lang":"en","#text":"Result Process 120"}]}}}}}'::jsonb,
    '{"processDataSet":{"processInformation":{"dataSetInformation":{"name":{"baseName":[{"@xml:lang":"en","#text":"Result Process 120"}]}}}}}'::json,
    '10400000-0000-4000-8000-000000000001', 120, '10401000-0000-4000-8000-000000000001',
    null, null, null, '2026-12-02T00:00:00Z', '2026-12-02T00:00:00Z'
  ),
  (
    '10403000-0000-4000-8000-000000000011', '01.00.000',
    '{"processDataSet":{"modellingAndValidation":{"LCIMethodAndAllocation":{"typeOfDataSet":"Unit process"}}}}'::jsonb,
    '{"processDataSet":{"modellingAndValidation":{"LCIMethodAndAllocation":{"typeOfDataSet":"Unit process"}}}}'::json,
    '10400000-0000-4000-8000-000000000001', 100, '10401000-0000-4000-8000-000000000001',
    null, null, null, '2026-12-01T00:00:00Z', '2026-12-01T00:00:00Z'
  ),
  (
    '10403000-0000-4000-8000-000000000011', '01.00.002',
    '{"processDataSet":{"modellingAndValidation":{"LCIMethodAndAllocation":{"typeOfDataSet":"LCI result"}}}}'::jsonb,
    '{"processDataSet":{"modellingAndValidation":{"LCIMethodAndAllocation":{"typeOfDataSet":"LCI result"}}}}'::json,
    '10400000-0000-4000-8000-000000000001', 100, '10401000-0000-4000-8000-000000000001',
    null, '10404000-0000-4000-8000-000000000011', '01.00.002', '2026-12-04T00:00:00Z', '2026-12-04T00:00:00Z'
  ),
  (
    '10403000-0000-4000-8000-000000000012', '01.00.001',
    '{"processDataSet":{"modellingAndValidation":{"LCIMethodAndAllocation":{"typeOfDataSet":"LCI result"}}}}'::jsonb,
    '{"processDataSet":{"modellingAndValidation":{"LCIMethodAndAllocation":{"typeOfDataSet":"LCI result"}}}}'::json,
    '10400000-0000-4000-8000-000000000001', 100, '10401000-0000-4000-8000-000000000001',
    null, null, null, '2026-12-03T00:00:00Z', '2026-12-03T00:00:00Z'
  );

-- LifecycleModels fixtures for key-first pagination verification
insert into public.lifecyclemodels (
  id, version, json, json_ordered, user_id, state_code, team_id, created_at, modified_at
)
values
  (
    '10404000-0000-4000-8000-000000000011', '01.00.000',
    '{"lifeCycleModelDataSet":{"tag":"legacy"}}'::jsonb,
    '{"lifeCycleModelDataSet":{"tag":"legacy"}}'::json,
    '10400000-0000-4000-8000-000000000001', 100, '10401000-0000-4000-8000-000000000001',
    '2026-12-01T00:00:00Z', '2026-12-01T00:00:00Z'
  ),
  (
    '10404000-0000-4000-8000-000000000011', '01.00.002',
    '{"lifeCycleModelDataSet":{"tag":"latest"}}'::jsonb,
    '{"lifeCycleModelDataSet":{"tag":"latest"}}'::json,
    '10400000-0000-4000-8000-000000000001', 100, '10401000-0000-4000-8000-000000000001',
    '2026-12-04T00:00:00Z', '2026-12-04T00:00:00Z'
  ),
  (
    '10404000-0000-4000-8000-000000000012', '01.00.001',
    '{"lifeCycleModelDataSet":{"tag":"second"}}'::jsonb,
    '{"lifeCycleModelDataSet":{"tag":"second"}}'::json,
    '10400000-0000-4000-8000-000000000001', 100, '10401000-0000-4000-8000-000000000001',
    '2026-12-03T00:00:00Z', '2026-12-03T00:00:00Z'
  );

set local session_replication_role = origin;

-- ---------------------------------------------------------------------------
-- 1. public.processes SELECT RLS policy (state_code = 20 gate)
-- ---------------------------------------------------------------------------

-- Owner reads own draft
set local role authenticated;
select set_config('request.jwt.claim.role', 'authenticated', true);
select set_config('request.jwt.claim.sub', '10400000-0000-4000-8000-000000000001', true);
select set_config('request.jwt.claims', '{"role":"authenticated","sub":"10400000-0000-4000-8000-000000000001"}', true);

select is(
  (select count(*) from public.processes where id = '10403000-0000-4000-8000-000000000001' and version = '01.00.000'),
  1::bigint,
  'Item #1: owner can read own state_code=0 draft process'
);

-- Active teammate reads team draft
reset role;
set local role authenticated;
select set_config('request.jwt.claim.role', 'authenticated', true);
select set_config('request.jwt.claim.sub', '10400000-0000-4000-8000-000000000002', true);
select set_config('request.jwt.claims', '{"role":"authenticated","sub":"10400000-0000-4000-8000-000000000002"}', true);

select is(
  (select count(*) from public.processes where id = '10403000-0000-4000-8000-000000000001' and version = '01.00.000'),
  1::bigint,
  'Item #1: active team member can read state_code=0 team draft process'
);

-- review-admin CANNOT read foreign state_code=0 draft, CAN read state_code=20 under-review process
reset role;
set local role authenticated;
select set_config('request.jwt.claim.role', 'authenticated', true);
select set_config('request.jwt.claim.sub', '10400000-0000-4000-8000-000000000003', true);
select set_config('request.jwt.claims', '{"role":"authenticated","sub":"10400000-0000-4000-8000-000000000003"}', true);

select is(
  (select count(*) from public.processes where id = '10403000-0000-4000-8000-000000000001' and version = '01.00.000'),
  0::bigint,
  'Item #1: review-admin cannot read another user state_code=0 private process draft'
);

select is(
  (select count(*) from public.processes where id = '10403000-0000-4000-8000-000000000002' and version = '01.00.000'),
  1::bigint,
  'Item #1: review-admin can still read state_code=20 under-review process'
);

-- Former reviewer (still present in processes.reviews and private.reviews) CANNOT read state_code=0 draft, CAN read state_code=20
reset role;
set local role authenticated;
select set_config('request.jwt.claim.role', 'authenticated', true);
select set_config('request.jwt.claim.sub', '10400000-0000-4000-8000-000000000004', true);
select set_config('request.jwt.claims', '{"role":"authenticated","sub":"10400000-0000-4000-8000-000000000004"}', true);

select is(
  (select count(*) from public.processes where id = '10403000-0000-4000-8000-000000000001' and version = '01.00.000'),
  0::bigint,
  'Item #1: former reviewer cannot read rejected/returned state_code=0 process draft'
);

select is(
  (select count(*) from public.processes where id = '10403000-0000-4000-8000-000000000002' and version = '01.00.000'),
  1::bigint,
  'Item #1: assigned reviewer can still read state_code=20 under-review process'
);

reset role;

-- ---------------------------------------------------------------------------
-- 2. All 9 public core tables: revoke raw write/truncate/references/trigger
-- ---------------------------------------------------------------------------

with core_tables(table_name) as (
  values
    ('contacts'), ('flowproperties'), ('flows'), ('ilcd'), ('lciamethods'),
    ('lifecyclemodels'), ('processes'), ('sources'), ('unitgroups')
)
select ok(
  not has_table_privilege('anon', format('public.%I', table_name), 'INSERT')
    and not has_table_privilege('anon', format('public.%I', table_name), 'UPDATE')
    and not has_table_privilege('anon', format('public.%I', table_name), 'DELETE')
    and not has_table_privilege('anon', format('public.%I', table_name), 'TRUNCATE')
    and not has_table_privilege('anon', format('public.%I', table_name), 'REFERENCES')
    and not has_table_privilege('anon', format('public.%I', table_name), 'TRIGGER')
    and has_table_privilege('anon', format('public.%I', table_name), 'SELECT')
    and not has_table_privilege('authenticated', format('public.%I', table_name), 'INSERT')
    and not has_table_privilege('authenticated', format('public.%I', table_name), 'UPDATE')
    and not has_table_privilege('authenticated', format('public.%I', table_name), 'DELETE')
    and not has_table_privilege('authenticated', format('public.%I', table_name), 'TRUNCATE')
    and not has_table_privilege('authenticated', format('public.%I', table_name), 'REFERENCES')
    and not has_table_privilege('authenticated', format('public.%I', table_name), 'TRIGGER')
    and has_table_privilege('authenticated', format('public.%I', table_name), 'SELECT'),
  format('Item #2: public.%I grants only SELECT (no write/truncate/references/trigger) to anon and authenticated', table_name)
)
from core_tables;

select throws_ok(
  $$
    do $t$
    begin
      execute 'set local role anon';
      execute 'truncate table public.processes';
    end;
    $t$;
  $$,
  '42501',
  null,
  'Item #2: anon cannot TRUNCATE public.processes'
);

select throws_ok(
  $$
    do $t$
    begin
      execute 'set local role authenticated';
      execute 'truncate table public.ilcd';
    end;
    $t$;
  $$,
  '42501',
  null,
  'Item #2: authenticated cannot TRUNCATE public.ilcd'
);

select throws_ok(
  $$
    do $t$
    begin
      execute 'set local role authenticated';
      execute 'insert into public.lciamethods(id, version) values (''10409000-0000-4000-8000-000000000001'', ''01.00.000'')';
    end;
    $t$;
  $$,
  '42501',
  null,
  'Item #2: authenticated cannot directly INSERT into public.lciamethods'
);

-- ---------------------------------------------------------------------------
-- 3. api.cmd_notification_send_validation_issue: visibility (uniform 404) & p_link
-- ---------------------------------------------------------------------------

-- Outsider probing victim private draft (true owner vs wrong owner vs nonexistent) gets identical 404
set local role authenticated;
select set_config('request.jwt.claim.role', 'authenticated', true);
select set_config('request.jwt.claim.sub', '10400000-0000-4000-8000-000000000005', true);
select set_config('request.jwt.claims', '{"role":"authenticated","sub":"10400000-0000-4000-8000-000000000005"}', true);

select is(
  api.cmd_notification_send_validation_issue(
    '10400000-0000-4000-8000-000000000001',
    'process data set',
    '10403000-0000-4000-8000-000000000001',
    '01.00.000'
  ),
  jsonb_build_object(
    'ok', false,
    'code', 'DATASET_NOT_FOUND',
    'status', 404,
    'message', 'The target dataset does not exist'
  ),
  'Item #3: outsider probing private draft with true owner receives uniform 404'
);

select is(
  api.cmd_notification_send_validation_issue(
    '10400000-0000-4000-8000-000000000002',
    'process data set',
    '10403000-0000-4000-8000-000000000001',
    '01.00.000'
  ),
  jsonb_build_object(
    'ok', false,
    'code', 'DATASET_NOT_FOUND',
    'status', 404,
    'message', 'The target dataset does not exist'
  ),
  'Item #3: outsider probing private draft with wrong recipient also receives uniform 404 (no owner oracle)'
);

select is(
  api.cmd_notification_send_validation_issue(
    '10400000-0000-4000-8000-000000000001',
    'process data set',
    '10403000-0000-4000-8000-000000000003',
    '01.00.000'
  ) ->> 'code',
  'DATASET_NOT_FOUND',
  'Item #3: outsider probing private state_code=120 result process receives uniform 404'
);

select is(
  api.cmd_notification_send_validation_issue(
    '10400000-0000-4000-8000-000000000001',
    'process data set',
    '10403000-0000-4000-8000-000000000011',
    '01.00.002',
    '/mydata/processes?id=10403000-0000-4000-8000-000000000011&version=01.00.002'
  ) ->> 'ok',
  'true',
  'Item #3: authenticated caller can notify owner about public state_code=100 dataset with safe relative link'
);

-- Unsafe p_link rejection matrix
with bad_links(bad_link) as (
  values
    ('javascript:alert(1)'),
    ('JAVASCRIPT:alert(1)'),
    ('data:text/html,<script>alert(1)</script>'),
    ('//evil.example/phish'),
    ('/\evil.example/phish'),
    ('https://evil.example/phish'),
    ('https://tiangong.earth.evil.example/phish'),
    ('https://evil-tiangong.earth/phish'),
    ('https://tiangong.earth@evil.example/phish'),
    ('http://lca.tiangong.earth/mydata/processes')
)
select is(
  api.cmd_notification_send_validation_issue(
    '10400000-0000-4000-8000-000000000001',
    'process data set',
    '10403000-0000-4000-8000-000000000011',
    '01.00.002',
    bad_link
  ) ->> 'code',
  'INVALID_LINK',
  format('Item #3: rejects unsafe p_link %s', bad_link)
)
from bad_links;

-- review-admin cannot notify on foreign state_code=0 draft, CAN notify on state_code=20 with trusted https link
reset role;
set local role authenticated;
select set_config('request.jwt.claim.role', 'authenticated', true);
select set_config('request.jwt.claim.sub', '10400000-0000-4000-8000-000000000003', true);
select set_config('request.jwt.claims', '{"role":"authenticated","sub":"10400000-0000-4000-8000-000000000003"}', true);

select is(
  api.cmd_notification_send_validation_issue(
    '10400000-0000-4000-8000-000000000001',
    'process data set',
    '10403000-0000-4000-8000-000000000001',
    '01.00.000'
  ) ->> 'code',
  'DATASET_NOT_FOUND',
  'Item #3: review-admin receives 404 on foreign state_code=0 private draft'
);

select is(
  api.cmd_notification_send_validation_issue(
    '10400000-0000-4000-8000-000000000001',
    'process data set',
    '10403000-0000-4000-8000-000000000002',
    '01.00.000',
    'https://lca.tiangong.earth/mydata/processes?id=10403000-0000-4000-8000-000000000002&version=01.00.000'
  ) ->> 'ok',
  'true',
  'Item #3: review-admin can notify owner on state_code=20 under-review dataset with trusted https URL'
);

-- Assigned reviewer CAN notify on state_code=20 under-review dataset
reset role;
set local role authenticated;
select set_config('request.jwt.claim.role', 'authenticated', true);
select set_config('request.jwt.claim.sub', '10400000-0000-4000-8000-000000000004', true);
select set_config('request.jwt.claims', '{"role":"authenticated","sub":"10400000-0000-4000-8000-000000000004"}', true);

select is(
  api.cmd_notification_send_validation_issue(
    '10400000-0000-4000-8000-000000000001',
    'process data set',
    '10403000-0000-4000-8000-000000000002',
    '01.00.000',
    '/review/10402000-0000-4000-8000-000000000002'
  ) ->> 'ok',
  'true',
  'Item #3: assigned reviewer can notify owner on state_code=20 under-review dataset'
);

-- Active teammate CAN notify on team state_code=0 draft
reset role;
set local role authenticated;
select set_config('request.jwt.claim.role', 'authenticated', true);
select set_config('request.jwt.claim.sub', '10400000-0000-4000-8000-000000000002', true);
select set_config('request.jwt.claims', '{"role":"authenticated","sub":"10400000-0000-4000-8000-000000000002"}', true);

select is(
  api.cmd_notification_send_validation_issue(
    '10400000-0000-4000-8000-000000000001',
    'process data set',
    '10403000-0000-4000-8000-000000000001',
    '01.00.000',
    '/mydata/processes'
  ) ->> 'ok',
  'true',
  'Item #3: active team member can notify owner on state_code=0 team draft'
);

-- ---------------------------------------------------------------------------
-- 4. api.policy_review_can_read: block arbitrary p_actor enumeration
-- ---------------------------------------------------------------------------

reset role;
set local role authenticated;
select set_config('request.jwt.claim.role', 'authenticated', true);
select set_config('request.jwt.claim.sub', '10400000-0000-4000-8000-000000000005', true);
select set_config('request.jwt.claims', '{"role":"authenticated","sub":"10400000-0000-4000-8000-000000000005"}', true);

select is(
  api.policy_review_can_read(
    '10402000-0000-4000-8000-000000000002',
    '10400000-0000-4000-8000-000000000003'
  ),
  false,
  'Item #4: outsider cannot probe whether another user is review-admin via p_actor'
);

select is(
  api.policy_review_can_read(
    '10402000-0000-4000-8000-000000000002',
    '10400000-0000-4000-8000-000000000004'
  ),
  false,
  'Item #4: outsider cannot probe whether another user is an assigned reviewer via p_actor'
);

select is(
  api.policy_review_can_read(
    '10402000-0000-4000-8000-000000000002',
    '10400000-0000-4000-8000-000000000001'
  ),
  false,
  'Item #4: outsider cannot probe review submitter via p_actor'
);

select is(
  api.policy_review_can_read('10402000-0000-4000-8000-000000000002'),
  false,
  'Item #4: outsider still evaluates false for self'
);

-- review-admin works for self / null, but cannot probe another actor either
reset role;
set local role authenticated;
select set_config('request.jwt.claim.role', 'authenticated', true);
select set_config('request.jwt.claim.sub', '10400000-0000-4000-8000-000000000003', true);
select set_config('request.jwt.claims', '{"role":"authenticated","sub":"10400000-0000-4000-8000-000000000003"}', true);

select is(
  api.policy_review_can_read('10402000-0000-4000-8000-000000000002'),
  true,
  'Item #4: review-admin reads review when p_actor defaults to auth.uid()'
);

select is(
  api.policy_review_can_read('10402000-0000-4000-8000-000000000002', null),
  true,
  'Item #4: review-admin reads review when p_actor is null'
);

select is(
  api.policy_review_can_read(
    '10402000-0000-4000-8000-000000000002',
    '10400000-0000-4000-8000-000000000004'
  ),
  false,
  'Item #4: distinct p_actor returns false even for review-admin'
);

-- Assigned reviewer works for self
reset role;
set local role authenticated;
select set_config('request.jwt.claim.role', 'authenticated', true);
select set_config('request.jwt.claim.sub', '10400000-0000-4000-8000-000000000004', true);
select set_config('request.jwt.claims', '{"role":"authenticated","sub":"10400000-0000-4000-8000-000000000004"}', true);

select is(
  api.policy_review_can_read(
    '10402000-0000-4000-8000-000000000002',
    '10400000-0000-4000-8000-000000000004'
  ),
  true,
  'Item #4: assigned reviewer reads review when p_actor matches auth.uid()'
);

-- Submitter works for self
reset role;
set local role authenticated;
select set_config('request.jwt.claim.role', 'authenticated', true);
select set_config('request.jwt.claim.sub', '10400000-0000-4000-8000-000000000001', true);
select set_config('request.jwt.claims', '{"role":"authenticated","sub":"10400000-0000-4000-8000-000000000001"}', true);

select is(
  api.policy_review_can_read(
    '10402000-0000-4000-8000-000000000002',
    '10400000-0000-4000-8000-000000000001'
  ),
  true,
  'Item #4: submitter reads own review when p_actor matches auth.uid()'
);

-- ---------------------------------------------------------------------------
-- 6. All 7 api.get_latest_*_versions RPCs: bounds (SQLSTATE 22023) & key-first pagination
-- ---------------------------------------------------------------------------

reset role;
set local role anon;
select set_config('request.jwt.claim.role', 'anon', true);
select set_config('request.jwt.claim.sub', '', true);
select set_config('request.jwt.claims', '{"role":"anon"}', true);

with rpcs(fn) as (
  values
    ('get_latest_contact_versions'),
    ('get_latest_flow_versions'),
    ('get_latest_flowproperty_versions'),
    ('get_latest_lifecyclemodel_versions'),
    ('get_latest_process_versions'),
    ('get_latest_source_versions'),
    ('get_latest_unitgroup_versions')
)
select throws_ok(
  format('select * from api.%I(page_size => 1001, page_current => 1)', fn),
  '22023',
  'page_size exceeds 1000',
  format('Item #6: api.%I rejects page_size > 1000 with 22023', fn)
)
from rpcs;

with rpcs(fn) as (
  values
    ('get_latest_contact_versions'),
    ('get_latest_flow_versions'),
    ('get_latest_flowproperty_versions'),
    ('get_latest_lifecyclemodel_versions'),
    ('get_latest_process_versions'),
    ('get_latest_source_versions'),
    ('get_latest_unitgroup_versions')
)
select throws_ok(
  format('select * from api.%I(page_size => 9223372036854775807, page_current => 2)', fn),
  '22023',
  'page_size exceeds 1000',
  format('Item #6: api.%I prevents int64 overflow on max page_size', fn)
)
from rpcs;

with rpcs(fn) as (
  values
    ('get_latest_contact_versions'),
    ('get_latest_flow_versions'),
    ('get_latest_flowproperty_versions'),
    ('get_latest_lifecyclemodel_versions'),
    ('get_latest_process_versions'),
    ('get_latest_source_versions'),
    ('get_latest_unitgroup_versions')
)
select throws_ok(
  format('select * from api.%I(page_size => 10, page_current => 9223372036854775807)', fn),
  '22023',
  'normalized offset exceeds 2147483647',
  format('Item #6: api.%I prevents int64 overflow on max page_current', fn)
)
from rpcs;

with rpcs(fn) as (
  values
    ('get_latest_contact_versions'),
    ('get_latest_flow_versions'),
    ('get_latest_flowproperty_versions'),
    ('get_latest_lifecyclemodel_versions'),
    ('get_latest_process_versions'),
    ('get_latest_source_versions'),
    ('get_latest_unitgroup_versions')
)
select throws_ok(
  format('select * from api.%I(page_size => 1000, page_current => 2147485)', fn),
  '22023',
  'normalized offset exceeds 2147483647',
  format('Item #6: api.%I rejects normalized offset > 2147483647', fn)
)
from rpcs;

-- Boundary valid queries (page_size=1000 and non-positive normalization) execute under authenticated
-- (public.contacts SELECT policy evaluates private.roles and is not anon-readable); all 28 bounds-rejection
-- checks above run as anon before table access.
reset role;
set local role authenticated;
select set_config('request.jwt.claim.role', 'authenticated', true);
select set_config('request.jwt.claim.sub', '10400000-0000-4000-8000-000000000005', true);
select set_config('request.jwt.claims', '{"role":"authenticated","sub":"10400000-0000-4000-8000-000000000005"}', true);

with rpcs(fn) as (
  values
    ('get_latest_contact_versions'),
    ('get_latest_flow_versions'),
    ('get_latest_flowproperty_versions'),
    ('get_latest_lifecyclemodel_versions'),
    ('get_latest_process_versions'),
    ('get_latest_source_versions'),
    ('get_latest_unitgroup_versions')
)
select lives_ok(
  format('select count(*) from api.%I(page_size => 1000, page_current => 1)', fn),
  format('Item #6: api.%I allows boundary page_size = 1000', fn)
)
from rpcs;

with rpcs(fn) as (
  values
    ('get_latest_contact_versions'),
    ('get_latest_flow_versions'),
    ('get_latest_flowproperty_versions'),
    ('get_latest_lifecyclemodel_versions'),
    ('get_latest_process_versions'),
    ('get_latest_source_versions'),
    ('get_latest_unitgroup_versions')
)
select lives_ok(
  format('select count(*) from api.%I(page_size => 0, page_current => 0)', fn),
  format('Item #6: api.%I still normalizes non-positive page arguments', fn)
)
from rpcs;

-- Key-first pagination correctness for processes (unfiltered & filtered) and lifecyclemodels

select is(
  (
    select version::text || '|' || coalesce(model_version::text, '') || '|' || total_count::text
    from api.get_latest_process_versions(
      page_size => 1,
      page_current => 1,
      data_source => 'tg',
      team_id_filter => '10401000-0000-4000-8000-000000000001',
      sort_by => 'modified_at',
      sort_direction => 'desc'
    )
  ),
  '01.00.002|01.00.002|2',
  'Item #6: get_latest_process_versions returns latest version, model_version, and total_count on page 1'
);

select is(
  (
    select id::text || '|' || version::text || '|' || total_count::text
    from api.get_latest_process_versions(
      page_size => 1,
      page_current => 2,
      data_source => 'tg',
      team_id_filter => '10401000-0000-4000-8000-000000000001',
      sort_by => 'modified_at',
      sort_direction => 'desc'
    )
  ),
  '10403000-0000-4000-8000-000000000012|01.00.001|2',
  'Item #6: get_latest_process_versions paginates page 2 in exact sort order'
);

select is(
  (
    select id::text || '|' || version::text || '|' || total_count::text
    from api.get_latest_process_versions(
      page_size => 10,
      page_current => 1,
      data_source => 'tg',
      team_id_filter => '10401000-0000-4000-8000-000000000001',
      type_of_data_set_filter => 'Unit process'
    )
  ),
  '10403000-0000-4000-8000-000000000011|01.00.002|1',
  'Item #6: get_latest_process_versions preserves historical-match latest-version hydration with type filter'
);

select is(
  (
    select id::text || '|' || version::text || '|' || (json -> 'lifeCycleModelDataSet' ->> 'tag') || '|' || total_count::text
    from api.get_latest_lifecyclemodel_versions(
      page_size => 1,
      page_current => 1,
      data_source => 'tg',
      team_id_filter => '10401000-0000-4000-8000-000000000001',
      sort_by => 'modified_at',
      sort_direction => 'desc'
    )
  ),
  '10404000-0000-4000-8000-000000000011|01.00.002|latest|2',
  'Item #6: get_latest_lifecyclemodel_versions returns latest version payload and total_count on page 1'
);

select is(
  (
    select id::text || '|' || version::text || '|' || (json -> 'lifeCycleModelDataSet' ->> 'tag') || '|' || total_count::text
    from api.get_latest_lifecyclemodel_versions(
      page_size => 1,
      page_current => 2,
      data_source => 'tg',
      team_id_filter => '10401000-0000-4000-8000-000000000001',
      sort_by => 'modified_at',
      sort_direction => 'desc'
    )
  ),
  '10404000-0000-4000-8000-000000000012|01.00.001|second|2',
  'Item #6: get_latest_lifecyclemodel_versions paginates page 2 in exact sort order'
);

reset role;

select ok(
  strpos(
    pg_get_functiondef('api.get_latest_process_versions(bigint,bigint,text,text,uuid,integer,text,text,text)'::regprocedure),
    'SELECT p.*'
  ) = 0
  and strpos(
    pg_get_functiondef('api.get_latest_process_versions(bigint,bigint,text,text,uuid,integer,text,text,text)'::regprocedure),
    'JOIN public.processes payload'
  ) > 0,
  'Item #6: get_latest_process_versions defers full payload join until after key pagination'
);

select ok(
  strpos(
    pg_get_functiondef('api.get_latest_lifecyclemodel_versions(bigint,bigint,text,text,uuid,integer,text,text)'::regprocedure),
    'SELECT l.*'
  ) = 0
  and strpos(
    pg_get_functiondef('api.get_latest_lifecyclemodel_versions(bigint,bigint,text,text,uuid,integer,text,text)'::regprocedure),
    'JOIN public.lifecyclemodels payload'
  ) > 0,
  'Item #6: get_latest_lifecyclemodel_versions defers full payload join until after key pagination'
);

select * from finish();

rollback;
