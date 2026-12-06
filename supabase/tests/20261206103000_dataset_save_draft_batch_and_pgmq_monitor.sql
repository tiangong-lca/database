begin;

-- Database #1036:
--   P1: atomic guarded batch draft save RPC (api.cmd_dataset_save_draft_batch)
--   P2: read-only service pgmq backlog & dead-letter summary RPC (api.svc_pgmq_queue_backlog_summary)

create extension if not exists pgtap with schema extensions;
set local search_path = extensions, public, api, private, auth;

select plan(45);

-- ---------------------------------------------------------------------------
-- Fixtures
-- ---------------------------------------------------------------------------

insert into auth.users (
  instance_id, id, aud, role, email, encrypted_password,
  email_confirmed_at, raw_app_meta_data, raw_user_meta_data,
  created_at, updated_at, is_sso_user, is_anonymous
)
values
  (
    '00000000-0000-0000-0000-000000000000',
    '10360000-0000-4000-8000-000000000001',
    'authenticated', 'authenticated', 'batch-owner@example.com', 'test-password-hash',
    now(), '{"provider":"email","providers":["email"]}'::jsonb,
    '{"sub":"10360000-0000-4000-8000-000000000001","email":"batch-owner@example.com"}'::jsonb,
    now(), now(), false, false
  ),
  (
    '00000000-0000-0000-0000-000000000000',
    '10360000-0000-4000-8000-000000000002',
    'authenticated', 'authenticated', 'batch-outsider@example.com', 'test-password-hash',
    now(), '{"provider":"email","providers":["email"]}'::jsonb,
    '{"sub":"10360000-0000-4000-8000-000000000002","email":"batch-outsider@example.com"}'::jsonb,
    now(), now(), false, false
  );

-- Owner drafts across contacts, flows, and processes for happy-path & rollback tests.
insert into public.contacts (id, version, json_ordered, user_id, state_code, team_id, rule_verification)
values
  (
    '10360000-0000-4000-8000-0000000000a1', '01.00.000',
    '{"contactDataSet":{"administrativeInformation":{"publicationAndOwnership":{"common:dataSetVersion":"01.00.000"}}},"payload":{"name":"contact-before-1"}}'::json,
    '10360000-0000-4000-8000-000000000001', 0, null, false
  ),
  (
    '10360000-0000-4000-8000-0000000000a2', '01.00.000',
    '{"contactDataSet":{"administrativeInformation":{"publicationAndOwnership":{"common:dataSetVersion":"01.00.000"}}},"payload":{"name":"contact-rollback-sentinel"}}'::json,
    '10360000-0000-4000-8000-000000000001', 0, null, false
  );

insert into public.flows (id, version, json_ordered, user_id, state_code, team_id, rule_verification)
values
  (
    '10360000-0000-4000-8000-0000000000b1', '01.00.000',
    '{"flowDataSet":{"administrativeInformation":{"publicationAndOwnership":{"common:dataSetVersion":"01.00.000"}}},"payload":{"name":"flow-before-1"}}'::json,
    '10360000-0000-4000-8000-000000000001', 0, null, false
  ),
  (
    '10360000-0000-4000-8000-0000000000b2', '01.00.000',
    '{"flowDataSet":{"administrativeInformation":{"publicationAndOwnership":{"common:dataSetVersion":"01.00.000"}}},"payload":{"name":"flow-cas-target"}}'::json,
    '10360000-0000-4000-8000-000000000001', 0, null, false
  ),
  (
    '10360000-0000-4000-8000-0000000000b3', '01.00.000',
    '{"flowDataSet":{"administrativeInformation":{"publicationAndOwnership":{"common:dataSetVersion":"01.00.000"}}},"payload":{"name":"flow-foreign-owner"}}'::json,
    '10360000-0000-4000-8000-000000000002', 0, null, false
  ),
  (
    '10360000-0000-4000-8000-0000000000b4', '01.00.000',
    '{"flowDataSet":{"administrativeInformation":{"publicationAndOwnership":{"common:dataSetVersion":"01.00.000"}}},"payload":{"name":"flow-under-review"}}'::json,
    '10360000-0000-4000-8000-000000000001', 20, null, false
  ),
  (
    '10360000-0000-4000-8000-0000000000b5', '01.00.000',
    '{"flowDataSet":{"administrativeInformation":{"publicationAndOwnership":{"common:dataSetVersion":"01.00.000"}}},"payload":{"name":"flow-published"}}'::json,
    '10360000-0000-4000-8000-000000000001', 100, null, false
  );

insert into public.processes (id, version, json_ordered, user_id, state_code, team_id, rule_verification)
values
  (
    '10360000-0000-4000-8000-0000000000c1', '01.00.000',
    '{"processDataSet":{"administrativeInformation":{"publicationAndOwnership":{"common:dataSetVersion":"01.00.000"}}},"payload":{"name":"process-before-1"}}'::json,
    '10360000-0000-4000-8000-000000000001', 0, null, false
  );

create temporary table batch_test_capture (
  label text primary key,
  payload jsonb not null
) on commit drop;
grant all on batch_test_capture to authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 1. Signature, owner, security definer, search_path, ACL, capability closure
-- ---------------------------------------------------------------------------

-- #1
select has_function(
  'api',
  'cmd_dataset_save_draft_batch',
  array['jsonb', 'jsonb'],
  'api.cmd_dataset_save_draft_batch(jsonb, jsonb) exists'
);

-- #2
select has_function(
  'api',
  'svc_pgmq_queue_backlog_summary',
  array[]::text[],
  'api.svc_pgmq_queue_backlog_summary() exists'
);

-- #3
select ok(
  (
    select routine.prosecdef
      and pg_get_userbyid(routine.proowner) = 'postgres'
      and routine.proconfig = array[
        'search_path=""',
        'lock_timeout=5s',
        'statement_timeout=30s'
      ]::text[]
    from pg_proc as routine
    where routine.oid = 'api.cmd_dataset_save_draft_batch(jsonb,jsonb)'::regprocedure
  ),
  'cmd_dataset_save_draft_batch is postgres-owned SECURITY DEFINER with fixed search_path and bounded timeouts'
);

-- #4
select ok(
  (
    select routine.prosecdef
      and routine.provolatile = 's'
      and pg_get_userbyid(routine.proowner) = 'postgres'
      and routine.proconfig = array[
        'search_path=""',
        'statement_timeout=10s'
      ]::text[]
    from pg_proc as routine
    where routine.oid = 'api.svc_pgmq_queue_backlog_summary()'::regprocedure
  ),
  'svc_pgmq_queue_backlog_summary is postgres-owned STABLE SECURITY DEFINER with fixed search_path and 10s timeout'
);

-- #5
select ok(
  has_function_privilege('authenticated', 'api.cmd_dataset_save_draft_batch(jsonb,jsonb)', 'EXECUTE')
    and not has_function_privilege('anon', 'api.cmd_dataset_save_draft_batch(jsonb,jsonb)', 'EXECUTE')
    and not has_function_privilege('service_role', 'api.cmd_dataset_save_draft_batch(jsonb,jsonb)', 'EXECUTE'),
  'only authenticated receives EXECUTE on cmd_dataset_save_draft_batch'
);

-- #6
select ok(
  has_function_privilege('service_role', 'api.svc_pgmq_queue_backlog_summary()', 'EXECUTE')
    and not has_function_privilege('anon', 'api.svc_pgmq_queue_backlog_summary()', 'EXECUTE')
    and not has_function_privilege('authenticated', 'api.svc_pgmq_queue_backlog_summary()', 'EXECUTE'),
  'only service_role receives EXECUTE on svc_pgmq_queue_backlog_summary'
);

-- #7
select is(
  (
    select concat_ws(
      ':',
      manifest.capability_id,
      manifest.allow_anon::text,
      manifest.allow_authenticated::text,
      manifest.allow_service_role::text
    )
    from private.api_capability_grants as manifest
    where manifest.routine_identity = 'api.cmd_dataset_save_draft_batch(jsonb, jsonb)'
  ),
  'DB-CORE-WRITE-01:false:true:false'::text,
  'cmd_dataset_save_draft_batch is registered under DB-CORE-WRITE-01 for authenticated'
);

-- #8
select is(
  (
    select concat_ws(
      ':',
      manifest.capability_id,
      manifest.allow_anon::text,
      manifest.allow_authenticated::text,
      manifest.allow_service_role::text
    )
    from private.api_capability_grants as manifest
    where manifest.routine_identity = 'api.svc_pgmq_queue_backlog_summary()'
  ),
  'DB-VERIFY-01:false:false:true'::text,
  'svc_pgmq_queue_backlog_summary is registered under DB-VERIFY-01 for service_role'
);

-- ---------------------------------------------------------------------------
-- 2. cmd_dataset_save_draft_batch validation & rejection paths
-- ---------------------------------------------------------------------------

set local role authenticated;
select set_config('request.jwt.claim.role', 'authenticated', true);
select set_config('request.jwt.claims', '{"role":"authenticated"}', true);
select set_config('request.jwt.claim.sub', '', true);

-- #9
select is(
  api.cmd_dataset_save_draft_batch('[]'::jsonb) ->> 'code',
  'AUTH_REQUIRED'::text,
  'batch save rejects missing authenticated subject'
);

select set_config(
  'request.jwt.claims',
  '{"role":"authenticated","sub":"10360000-0000-4000-8000-000000000001"}',
  true
);
select set_config('request.jwt.claim.sub', '10360000-0000-4000-8000-000000000001', true);

-- #10
select is(
  api.cmd_dataset_save_draft_batch('[]'::jsonb) ->> 'code',
  'INVALID_PAYLOAD'::text,
  'batch save rejects empty array'
);

-- #11
select is(
  api.cmd_dataset_save_draft_batch(
    (
      select jsonb_agg(
        jsonb_build_object(
          'table', 'contacts',
          'id', format('10360000-0000-4000-8000-%s', lpad(gs::text, 12, '0')),
          'version', '01.00.000',
          'jsonOrdered', '{}'::jsonb,
          'expectedJsonOrdered', '{}'::jsonb
        )
      )
      from generate_series(1, 26) as gs
    )
  ) ->> 'code',
  'INVALID_PAYLOAD'::text,
  'batch save rejects batches larger than 25 items'
);

-- #12
select is(
  api.cmd_dataset_save_draft_batch(
    jsonb_build_array(
      jsonb_build_object(
        'table', 'contacts',
        'id', '10360000-0000-4000-8000-0000000000a2',
        'version', '01.00.000',
        'jsonOrdered', '{"contactDataSet":{"administrativeInformation":{"publicationAndOwnership":{"common:dataSetVersion":"01.00.000"}}}}'::jsonb
      )
    )
  ) ->> 'code',
  'INVALID_PAYLOAD'::text,
  'batch save rejects items missing expectedJsonOrdered'
);

-- #13
select is(
  api.cmd_dataset_save_draft_batch(
    jsonb_build_array(
      jsonb_build_object(
        'table', 'contacts',
        'id', '10360000-0000-4000-8000-0000000000a2',
        'version', '01.00.000',
        'jsonOrdered', '{}'::jsonb,
        'expectedJsonOrdered', '{}'::jsonb,
        'unexpectedKey', true
      )
    )
  ) ->> 'code',
  'INVALID_PAYLOAD'::text,
  'batch save rejects items with unknown keys'
);

-- #14
select is(
  api.cmd_dataset_save_draft_batch(
    jsonb_build_array(
      jsonb_build_object(
        'table', 'lifecyclemodels',
        'id', '10360000-0000-4000-8000-0000000000a2',
        'version', '01.00.000',
        'jsonOrdered', '{}'::jsonb,
        'expectedJsonOrdered', '{}'::jsonb
      )
    )
  ) ->> 'code',
  'INVALID_PAYLOAD'::text,
  'batch save rejects unsupported table lifecyclemodels'
);

-- #15
select is(
  api.cmd_dataset_save_draft_batch('[123]'::jsonb) ->> 'code',
  'INVALID_PAYLOAD'::text,
  'batch save safely rejects scalar elements in p_items without raising'
);

-- #16
select is(
  api.cmd_dataset_save_draft_batch(
    jsonb_build_array(
      jsonb_build_object(
        'table', 'contacts',
        'id', '10360000-0000-4000-8000-0000000000a2',
        'version', '01.00.000',
        'jsonOrdered', '{}'::jsonb,
        'expectedJsonOrdered', '{}'::jsonb
      ),
      jsonb_build_object(
        'table', 'contacts',
        'id', '10360000-0000-4000-8000-0000000000A2',
        'version', '01.00.000',
        'jsonOrdered', '{}'::jsonb,
        'expectedJsonOrdered', '{}'::jsonb
      )
    )
  ) ->> 'code',
  'INVALID_PAYLOAD'::text,
  'batch save rejects duplicate (table, id, version) entries including case-insensitive UUIDs'
);

-- ---------------------------------------------------------------------------
-- 3. Multi-row happy path across contacts, flows, and processes
-- ---------------------------------------------------------------------------

insert into batch_test_capture (label, payload)
values (
  'happy_batch',
  api.cmd_dataset_save_draft_batch(
    jsonb_build_array(
      -- Intentionally supplied in reverse table order (processes, flows, contacts)
      jsonb_build_object(
        'table', 'processes',
        'id', '10360000-0000-4000-8000-0000000000c1',
        'version', '01.00.000',
        'jsonOrdered', '{"processDataSet":{"administrativeInformation":{"publicationAndOwnership":{"common:dataSetVersion":"01.00.000"}}},"payload":{"name":"process-after-1"}}'::jsonb,
        'expectedJsonOrdered', '{"processDataSet":{"administrativeInformation":{"publicationAndOwnership":{"common:dataSetVersion":"01.00.000"}}},"payload":{"name":"process-before-1"}}'::jsonb,
        'ruleVerification', true
      ),
      jsonb_build_object(
        'table', 'flows',
        'id', '10360000-0000-4000-8000-0000000000b1',
        'version', '01.00.000',
        'jsonOrdered', '{"flowDataSet":{"administrativeInformation":{"publicationAndOwnership":{"common:dataSetVersion":"01.00.000"}}},"payload":{"name":"flow-after-1"}}'::jsonb,
        'expectedJsonOrdered', '{"flowDataSet":{"administrativeInformation":{"publicationAndOwnership":{"common:dataSetVersion":"01.00.000"}}},"payload":{"name":"flow-before-1"}}'::jsonb,
        'ruleVerification', true
      ),
      jsonb_build_object(
        'table', 'contacts',
        'id', '10360000-0000-4000-8000-0000000000a1',
        'version', '01.00.000',
        'jsonOrdered', '{"contactDataSet":{"administrativeInformation":{"publicationAndOwnership":{"common:dataSetVersion":"01.00.000"}}},"payload":{"name":"contact-after-1"}}'::jsonb,
        'expectedJsonOrdered', '{"contactDataSet":{"administrativeInformation":{"publicationAndOwnership":{"common:dataSetVersion":"01.00.000"}}},"payload":{"name":"contact-before-1"}}'::jsonb,
        'ruleVerification', true
      )
    ),
    '{"source":"issue-1036-test"}'::jsonb
  )
);

-- #17
select is(
  (select payload ->> 'ok' from batch_test_capture where label = 'happy_batch'),
  'true'::text,
  'multi-row owner draft batch succeeds'
);

-- #18
select is(
  (select (payload #>> '{data,count}')::integer from batch_test_capture where label = 'happy_batch'),
  3,
  'multi-row batch reports exact saved count'
);

-- #19
select is(
  (select jsonb_array_length(payload #> '{data,items}') from batch_test_capture where label = 'happy_batch'),
  3,
  'multi-row batch returns per-item results array'
);

-- #20
select is(
  (
    select array_agg(elem ->> 'table' order by ord)
    from batch_test_capture,
      lateral jsonb_array_elements(payload #> '{data,items}') with ordinality as t(elem, ord)
    where label = 'happy_batch'
  ),
  array['contacts', 'flows', 'processes']::text[],
  'multi-row batch executes in deterministic (table, id, version) order'
);

reset role;

-- #21
select is(
  (
    select json -> 'payload' ->> 'name'
    from public.contacts
    where id = '10360000-0000-4000-8000-0000000000a1'
      and version = '01.00.000'
  ),
  'contact-after-1'::text,
  'batch save updates contact and trigger-syncs json'
);

-- #22
select is(
  (
    select json -> 'payload' ->> 'name'
    from public.flows
    where id = '10360000-0000-4000-8000-0000000000b1'
      and version = '01.00.000'
  ),
  'flow-after-1'::text,
  'batch save updates flow and trigger-syncs json'
);

-- #23
select is(
  (
    select concat_ws('|', json -> 'payload' ->> 'name', rule_verification::text)
    from public.processes
    where id = '10360000-0000-4000-8000-0000000000c1'
      and version = '01.00.000'
  ),
  'process-after-1|true'::text,
  'batch save updates process, trigger-syncs json, and persists rule_verification'
);

-- #24
select is(
  (
    select count(*)
    from private.command_audit_log
    where command = 'cmd_dataset_save_draft'
      and actor_user_id = '10360000-0000-4000-8000-000000000001'
      and payload ->> 'source' = 'issue-1036-test'
      and (payload ->> 'batch')::boolean = true
      and target_id in (
        '10360000-0000-4000-8000-0000000000a1',
        '10360000-0000-4000-8000-0000000000b1',
        '10360000-0000-4000-8000-0000000000c1'
      )
  ),
  3::bigint,
  'batch save records one private.command_audit_log entry per saved row with batch metadata'
);

-- ---------------------------------------------------------------------------
-- 4. Atomic rollback on mid-batch CAS mismatch, foreign owner, and non-draft state
-- ---------------------------------------------------------------------------

set local role authenticated;
select set_config('request.jwt.claim.role', 'authenticated', true);
select set_config(
  'request.jwt.claims',
  '{"role":"authenticated","sub":"10360000-0000-4000-8000-000000000001"}',
  true
);
select set_config('request.jwt.claim.sub', '10360000-0000-4000-8000-000000000001', true);

-- 4a. Mid-batch CAS mismatch: contacts sentinel (sorts 1st, valid) + flows stale CAS (sorts 2nd, fails 409)
insert into batch_test_capture (label, payload)
values (
  'cas_rollback',
  api.cmd_dataset_save_draft_batch(
    jsonb_build_array(
      jsonb_build_object(
        'table', 'contacts',
        'id', '10360000-0000-4000-8000-0000000000a2',
        'version', '01.00.000',
        'jsonOrdered', '{"contactDataSet":{"administrativeInformation":{"publicationAndOwnership":{"common:dataSetVersion":"01.00.000"}}},"payload":{"name":"SHOULD-ROLLBACK-CAS"}}'::jsonb,
        'expectedJsonOrdered', '{"contactDataSet":{"administrativeInformation":{"publicationAndOwnership":{"common:dataSetVersion":"01.00.000"}}},"payload":{"name":"contact-rollback-sentinel"}}'::jsonb
      ),
      jsonb_build_object(
        'table', 'flows',
        'id', '10360000-0000-4000-8000-0000000000b2',
        'version', '01.00.000',
        'jsonOrdered', '{"flowDataSet":{"administrativeInformation":{"publicationAndOwnership":{"common:dataSetVersion":"01.00.000"}}},"payload":{"name":"flow-updated"}}'::jsonb,
        'expectedJsonOrdered', '{"flowDataSet":{"administrativeInformation":{"publicationAndOwnership":{"common:dataSetVersion":"01.00.000"}}},"payload":{"name":"STALE-BEFORE-IMAGE"}}'::jsonb
      )
    ),
    '{"source":"issue-1036-cas-rollback"}'::jsonb
  )
);

-- #25
select is(
  (select payload ->> 'ok' from batch_test_capture where label = 'cas_rollback'),
  'false'::text,
  'mid-batch CAS mismatch returns ok=false'
);

-- #26
select is(
  (select concat_ws(':', payload ->> 'code', payload ->> 'status') from batch_test_capture where label = 'cas_rollback'),
  'DATASET_BEFORE_CONTENT_CHANGED:409'::text,
  'mid-batch CAS mismatch returns DATASET_BEFORE_CONTENT_CHANGED with status 409'
);

-- 4b. Mid-batch foreign owner: contacts sentinel (sorts 1st, valid) + outsider flow (sorts 2nd, fails 403)
insert into batch_test_capture (label, payload)
values (
  'foreign_rollback',
  api.cmd_dataset_save_draft_batch(
    jsonb_build_array(
      jsonb_build_object(
        'table', 'contacts',
        'id', '10360000-0000-4000-8000-0000000000a2',
        'version', '01.00.000',
        'jsonOrdered', '{"contactDataSet":{"administrativeInformation":{"publicationAndOwnership":{"common:dataSetVersion":"01.00.000"}}},"payload":{"name":"SHOULD-ROLLBACK-FOREIGN"}}'::jsonb,
        'expectedJsonOrdered', '{"contactDataSet":{"administrativeInformation":{"publicationAndOwnership":{"common:dataSetVersion":"01.00.000"}}},"payload":{"name":"contact-rollback-sentinel"}}'::jsonb
      ),
      jsonb_build_object(
        'table', 'flows',
        'id', '10360000-0000-4000-8000-0000000000b3',
        'version', '01.00.000',
        'jsonOrdered', '{"flowDataSet":{"administrativeInformation":{"publicationAndOwnership":{"common:dataSetVersion":"01.00.000"}}},"payload":{"name":"flow-hijack"}}'::jsonb,
        'expectedJsonOrdered', '{"flowDataSet":{"administrativeInformation":{"publicationAndOwnership":{"common:dataSetVersion":"01.00.000"}}},"payload":{"name":"flow-foreign-owner"}}'::jsonb
      )
    ),
    '{"source":"issue-1036-foreign-rollback"}'::jsonb
  )
);

-- #27
select is(
  (select concat_ws(':', payload ->> 'code', payload ->> 'status') from batch_test_capture where label = 'foreign_rollback'),
  'DATASET_OWNER_REQUIRED:403'::text,
  'mid-batch foreign-owner row returns DATASET_OWNER_REQUIRED with status 403'
);

-- 4c. Mid-batch state_code = 20 (under review)
insert into batch_test_capture (label, payload)
values (
  'review_rollback',
  api.cmd_dataset_save_draft_batch(
    jsonb_build_array(
      jsonb_build_object(
        'table', 'contacts',
        'id', '10360000-0000-4000-8000-0000000000a2',
        'version', '01.00.000',
        'jsonOrdered', '{"contactDataSet":{"administrativeInformation":{"publicationAndOwnership":{"common:dataSetVersion":"01.00.000"}}},"payload":{"name":"SHOULD-ROLLBACK-REVIEW"}}'::jsonb,
        'expectedJsonOrdered', '{"contactDataSet":{"administrativeInformation":{"publicationAndOwnership":{"common:dataSetVersion":"01.00.000"}}},"payload":{"name":"contact-rollback-sentinel"}}'::jsonb
      ),
      jsonb_build_object(
        'table', 'flows',
        'id', '10360000-0000-4000-8000-0000000000b4',
        'version', '01.00.000',
        'jsonOrdered', '{"flowDataSet":{"administrativeInformation":{"publicationAndOwnership":{"common:dataSetVersion":"01.00.000"}}},"payload":{"name":"flow-review-edit"}}'::jsonb,
        'expectedJsonOrdered', '{"flowDataSet":{"administrativeInformation":{"publicationAndOwnership":{"common:dataSetVersion":"01.00.000"}}},"payload":{"name":"flow-under-review"}}'::jsonb
      )
    ),
    '{"source":"issue-1036-review-rollback"}'::jsonb
  )
);

-- #28
select is(
  (select concat_ws(':', payload ->> 'code', payload ->> 'status') from batch_test_capture where label = 'review_rollback'),
  'DATA_UNDER_REVIEW:403'::text,
  'mid-batch under-review row (state_code=20) returns DATA_UNDER_REVIEW with status 403'
);

-- 4d. Mid-batch state_code = 100 (published)
insert into batch_test_capture (label, payload)
values (
  'published_rollback',
  api.cmd_dataset_save_draft_batch(
    jsonb_build_array(
      jsonb_build_object(
        'table', 'contacts',
        'id', '10360000-0000-4000-8000-0000000000a2',
        'version', '01.00.000',
        'jsonOrdered', '{"contactDataSet":{"administrativeInformation":{"publicationAndOwnership":{"common:dataSetVersion":"01.00.000"}}},"payload":{"name":"SHOULD-ROLLBACK-PUBLISHED"}}'::jsonb,
        'expectedJsonOrdered', '{"contactDataSet":{"administrativeInformation":{"publicationAndOwnership":{"common:dataSetVersion":"01.00.000"}}},"payload":{"name":"contact-rollback-sentinel"}}'::jsonb
      ),
      jsonb_build_object(
        'table', 'flows',
        'id', '10360000-0000-4000-8000-0000000000b5',
        'version', '01.00.000',
        'jsonOrdered', '{"flowDataSet":{"administrativeInformation":{"publicationAndOwnership":{"common:dataSetVersion":"01.00.000"}}},"payload":{"name":"flow-pub-edit"}}'::jsonb,
        'expectedJsonOrdered', '{"flowDataSet":{"administrativeInformation":{"publicationAndOwnership":{"common:dataSetVersion":"01.00.000"}}},"payload":{"name":"flow-published"}}'::jsonb
      )
    ),
    '{"source":"issue-1036-published-rollback"}'::jsonb
  )
);

-- #29
select is(
  (select concat_ws(':', payload ->> 'code', payload ->> 'status') from batch_test_capture where label = 'published_rollback'),
  'DATA_ALREADY_PUBLISHED:403'::text,
  'mid-batch published row (state_code=100) returns DATA_ALREADY_PUBLISHED with status 403'
);

reset role;

-- Verify ZERO partial writes on the sentinel row and ZERO rollback audit entries!
-- #30
select is(
  (
    select json_ordered -> 'payload' ->> 'name'
    from public.contacts
    where id = '10360000-0000-4000-8000-0000000000a2'
      and version = '01.00.000'
  ),
  'contact-rollback-sentinel'::text,
  'atomic rollback leaves earlier contact sentinel json_ordered completely unchanged'
);

-- #31
select is(
  (
    select json -> 'payload' ->> 'name'
    from public.contacts
    where id = '10360000-0000-4000-8000-0000000000a2'
      and version = '01.00.000'
  ),
  'contact-rollback-sentinel'::text,
  'atomic rollback leaves earlier contact sentinel trigger-synced json completely unchanged'
);

-- #32
select is(
  (
    select count(*)
    from private.command_audit_log
    where target_id = '10360000-0000-4000-8000-0000000000a2'
  ),
  0::bigint,
  'atomic rollback leaves zero audit entries for rolled-back earlier items'
);

-- ---------------------------------------------------------------------------
-- 5. OAuth pre-request capability check for cmd_dataset_save_draft_batch
-- ---------------------------------------------------------------------------

set local role service_role;
select set_config('request.jwt.claims', '{"role":"service_role"}', true);
do $$
begin
  perform api.svc_oauth_client_configure(
    'test-1036-writer',
    'cli',
    true,
    array['DB-CORE-WRITE-01']
  );
  perform api.svc_oauth_client_configure(
    'test-1036-reader',
    'cli',
    true,
    array['DB-CORE-READ-01']
  );
end;
$$;
reset role;

set local role authenticated;
select set_config('request.method', 'POST', true);
select set_config('request.path', '/rpc/cmd_dataset_save_draft_batch', true);
select set_config(
  'request.jwt.claims',
  '{"role":"authenticated","sub":"10360000-0000-4000-8000-000000000001","client_id":"test-1036-writer"}',
  true
);

-- #33
select lives_ok(
  'select api.oauth_client_pre_request()',
  'OAuth client with DB-CORE-WRITE-01 passes pre-request admission for cmd_dataset_save_draft_batch'
);

select set_config(
  'request.jwt.claims',
  '{"role":"authenticated","sub":"10360000-0000-4000-8000-000000000001","client_id":"test-1036-reader"}',
  true
);

-- #34
select throws_ok(
  'select api.oauth_client_pre_request()',
  '42501',
  'OAuth client is not authorized for this API route',
  'OAuth client without DB-CORE-WRITE-01 is rejected for cmd_dataset_save_draft_batch'
);

-- ---------------------------------------------------------------------------
-- 6. api.svc_pgmq_queue_backlog_summary ACL and operational readback
-- ---------------------------------------------------------------------------

-- #35
select throws_ok(
  'select api.svc_pgmq_queue_backlog_summary()',
  '42501',
  'permission denied for function svc_pgmq_queue_backlog_summary',
  'authenticated role cannot execute svc_pgmq_queue_backlog_summary'
);

reset role;
set local role anon;
select set_config('request.jwt.claim.role', 'anon', true);
select set_config('request.jwt.claims', '{"role":"anon"}', true);

-- #36
select throws_ok(
  'select api.svc_pgmq_queue_backlog_summary()',
  '42501',
  'permission denied for function svc_pgmq_queue_backlog_summary',
  'anon role cannot execute svc_pgmq_queue_backlog_summary'
);

reset role;
set local role service_role;
select set_config('request.jwt.claim.role', 'service_role', true);
select set_config('request.jwt.claims', '{"role":"service_role"}', true);

insert into batch_test_capture (label, payload)
values ('pgmq_before', api.svc_pgmq_queue_backlog_summary());

-- #37
select matches(
  (select payload ->> 'observed_at_utc' from batch_test_capture where label = 'pgmq_before'),
  '^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{3}Z$',
  'svc_pgmq_queue_backlog_summary returns canonical UTC observed_at_utc'
);

-- #38
select is(
  (select payload #>> '{queues,dataset_extraction_jobs,exists}' from batch_test_capture where label = 'pgmq_before'),
  'true'::text,
  'dataset_extraction_jobs queue is reported as existing'
);

-- #39
select is(
  (select payload #>> '{queues,embedding_jobs,exists}' from batch_test_capture where label = 'pgmq_before'),
  'true'::text,
  'embedding_jobs queue is reported as existing'
);

-- #40
select is(
  (select payload #>> '{queues,webhook_jobs,exists}' from batch_test_capture where label = 'pgmq_before'),
  'false'::text,
  'retired webhook_jobs queue is reported safely as non-existent without error'
);

reset role;

-- Enqueue one test message and insert one failure row into each failure table.
do $$
begin
  perform pgmq.send(
    'dataset_extraction_jobs',
    '{"table":"contacts","id":"10360000-0000-4000-8000-0000000000a1","version":"01.00.000","probe":"issue-1036"}'::jsonb
  );
end;
$$;

insert into util.dataset_extraction_job_failures (
  queue_name, msg_id, read_count, reason, message, last_error
)
values (
  'dataset_extraction_jobs',
  9999991036,
  5,
  'issue-1036-probe',
  '{"probe":"issue-1036"}'::jsonb,
  'synthetic probe'
);

insert into util.embedding_job_failures (
  queue_name, msg_id, read_count, reason, message
)
values (
  'embedding_jobs',
  9999991036,
  5,
  'issue-1036-probe',
  '{"probe":"issue-1036"}'::jsonb
);

set local role service_role;
select set_config('request.jwt.claim.role', 'service_role', true);
select set_config('request.jwt.claims', '{"role":"service_role"}', true);

insert into batch_test_capture (label, payload)
values ('pgmq_after', api.svc_pgmq_queue_backlog_summary());

-- #41
select is(
  (
    (select (payload #>> '{queues,dataset_extraction_jobs,total_messages}')::bigint from batch_test_capture where label = 'pgmq_after')
    - (select (payload #>> '{queues,dataset_extraction_jobs,total_messages}')::bigint from batch_test_capture where label = 'pgmq_before')
  ),
  1::bigint,
  'pgmq backlog summary reflects enqueued total_messages increment'
);

-- #42
select is(
  (
    (select (payload #>> '{queues,dataset_extraction_jobs,unread_messages}')::bigint from batch_test_capture where label = 'pgmq_after')
    - (select (payload #>> '{queues,dataset_extraction_jobs,unread_messages}')::bigint from batch_test_capture where label = 'pgmq_before')
  ),
  1::bigint,
  'pgmq backlog summary reflects enqueued unread_messages increment'
);

-- #43
select ok(
  (select payload #>> '{queues,dataset_extraction_jobs,oldest_enqueued_at}' from batch_test_capture where label = 'pgmq_after') is not null
    and (select (payload #>> '{queues,dataset_extraction_jobs,oldest_age_seconds}')::double precision from batch_test_capture where label = 'pgmq_after') >= 0,
  'pgmq backlog summary populates oldest_enqueued_at and non-negative oldest_age_seconds when messages exist'
);

-- #44
select is(
  (
    (select (payload #>> '{failures,dataset_extraction_job_failures}')::bigint from batch_test_capture where label = 'pgmq_after')
    - (select (payload #>> '{failures,dataset_extraction_job_failures}')::bigint from batch_test_capture where label = 'pgmq_before')
  ),
  1::bigint,
  'pgmq backlog summary counts util.dataset_extraction_job_failures rows'
);

-- #45
select is(
  (
    (select (payload #>> '{failures,embedding_job_failures}')::bigint from batch_test_capture where label = 'pgmq_after')
    - (select (payload #>> '{failures,embedding_job_failures}')::bigint from batch_test_capture where label = 'pgmq_before')
  ),
  1::bigint,
  'pgmq backlog summary counts util.embedding_job_failures rows'
);

reset role;

select * from finish();

rollback;
