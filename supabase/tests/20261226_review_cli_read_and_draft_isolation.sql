begin;

create extension if not exists pgtap with schema extensions;
set local search_path = extensions, public;
select no_plan();

select ok((
  select c.relrowsecurity and c.relforcerowsecurity
    and not exists (
      select 1 from aclexplode(coalesce(c.relacl, acldefault('r', c.relowner))) as acl
      where acl.grantee in (0::oid, 'anon'::regrole::oid, 'authenticated'::regrole::oid, 'service_role'::regrole::oid)
    )
  from pg_class as c where c.oid = 'private.api_route_capability_aliases'::regclass
), 'only the trusted route resolver and registry writer need access to the forced-RLS alias table');

select is((
  select count(*)
  from pg_proc as p
  join pg_namespace as n on n.oid = p.pronamespace
  join private.api_capability_grants as g
    on g.routine_identity = format('%I.%I(%s)', n.nspname, p.proname, oidvectortypes(p.proargtypes))
  where n.nspname = 'api' and p.oid in (
    'api.qry_review_get_capabilities_v1()'::regprocedure,
    'api.qry_review_get_admin_queue_items_strict_v1(text,integer,integer,text,text,text,text,text)'::regprocedure,
    'api.qry_review_get_member_queue_items_strict_v1(text,integer,integer,text,text,text,text,text)'::regprocedure,
    'api.qry_review_get_member_workload_summary_v1(integer,integer,text,text,text)'::regprocedure,
    'api.cmd_review_save_comment_draft(uuid,jsonb,jsonb,text)'::regprocedure
  )
    and g.capability_id = case when p.proname = 'cmd_review_save_comment_draft'
      then 'NX-CMD-01' else 'CLI-REVIEW-READ-01' end
    and g.allow_authenticated and not g.allow_anon and not g.allow_service_role
    and p.prosecdef and p.proowner = 'postgres'::regrole and p.proconfig = array['search_path=""']
    and p.provolatile = case when p.proname = 'cmd_review_save_comment_draft' then 'v' else 's' end::"char"
    and has_function_privilege('authenticated', p.oid, 'EXECUTE')
    and has_function_privilege('api_internal_executor', p.oid, 'EXECUTE')
    and not has_function_privilege('anon', p.oid, 'EXECUTE')
    and not has_function_privilege('service_role', p.oid, 'EXECUTE')
), 5::bigint, 'four stable reads and one draft command have exact identities, owners, paths and ACLs');

select ok(to_regprocedure('api.cmd_review_save_comment_draft(uuid,jsonb,jsonb)') is null
  and not exists (select 1 from private.api_capability_grants
    where routine_identity = 'api.cmd_review_save_comment_draft(uuid, jsonb, jsonb)'),
  'the former draft overload and manifest identity are both retired');
select is((select array_agg(route_name) from private.api_route_capability_aliases
  where capability_id = 'CLI-REVIEW-DRAFT-01'), array['cmd_review_save_comment_draft'],
  'DRAFT aliases exactly one command');
select ok(not has_function_privilege('authenticated',
  'api.svc_oauth_client_configure(text,text,boolean,text[])', 'EXECUTE'),
  'recognizing aliases does not expose the service-only OAuth writer');

do $clients$
begin
  perform api.svc_oauth_client_configure('cli-author-only', 'cli', true, array['CLI-REVIEW-AUTHOR-01']);
  perform api.svc_oauth_client_configure('cli-read-only', 'cli', true,
    array['CLI-REVIEW-AUTHOR-01', 'CLI-REVIEW-READ-01']);
  perform api.svc_oauth_client_configure('cli-read-draft', 'cli', true,
    array['CLI-REVIEW-AUTHOR-01', 'CLI-REVIEW-READ-01', 'CLI-REVIEW-DRAFT-01']);
  -- The normal read client also holds AUTHOR, which could mask a missing alias.
  perform api.svc_oauth_client_configure('isolated-read', 'cli', true, array['CLI-REVIEW-READ-01']);
  perform api.svc_oauth_client_configure('legacy-nx-rev', 'cli', true, array['NX-REV-01']);
  perform api.svc_oauth_client_configure('legacy-nx-cmd', 'cli', true, array['NX-CMD-01']);
end;
$clients$;

-- These deliberately unbacked aliases must never open a route or a relation.
insert into private.api_route_capability_aliases (route_name, capability_id) values
  ('processes', 'CLI-REVIEW-READ-01'),
  ('missing_review_rpc', 'CLI-REVIEW-READ-01'),
  ('missing_review_rpc', 'UNKNOWN-REVIEW-01');
select throws_ok(
  $$select api.svc_oauth_client_configure('cli-read-draft', 'cli', true, array['UNKNOWN-REVIEW-01'])$$,
  '22023', 'OAuth client capability list contains unknown values', 'an orphan alias cannot be provisioned');

-- Actor 1 submits, 2 administers a team, 3 and 4 are reviewers A and B,
-- and 5 is the review admin. Leave all comment and review triggers enabled.
create function pg_temp.actor(n integer) returns uuid language sql immutable strict as $$
  select ('12260000-0000-4000-8000-00000000000' || n)::uuid
$$;
create function pg_temp.review(n integer) returns uuid language sql immutable strict as $$
  select ('12260001-0000-4000-8000-00000000000' || n)::uuid
$$;

insert into auth.users (
  instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at, is_sso_user, is_anonymous
)
select '00000000-0000-0000-0000-000000000000', pg_temp.actor(n), 'authenticated', 'authenticated',
  email, 'fixture', now(), '{"provider":"email","providers":["email"]}',
  jsonb_strip_nulls(jsonb_build_object('email', email, 'display_name', display_name)),
  now(), now(), false, false
from (values
  (1, 'review-cli-author@example.invalid', 'Submitter'),
  (2, 'review-cli-team@example.invalid', 'Team admin'),
  (3, 'review-cli-a@example.invalid', null),
  (4, 'review-cli-b@example.invalid', 'Reviewer B'),
  (5, 'review-cli-admin@example.invalid', '')
) as users(n, email, display_name);

insert into private.users (id, raw_user_meta_data)
select id, raw_user_meta_data from auth.users
where id between pg_temp.actor(1) and pg_temp.actor(5)
on conflict (id) do update set raw_user_meta_data = excluded.raw_user_meta_data;

insert into private.roles (user_id, team_id, role) values
  (pg_temp.actor(2), '12260002-0000-4000-8000-000000000001', 'admin'),
  (pg_temp.actor(3), '00000000-0000-0000-0000-000000000000', 'review-member'),
  (pg_temp.actor(4), '00000000-0000-0000-0000-000000000000', 'review-member'),
  (pg_temp.actor(5), '00000000-0000-0000-0000-000000000000', 'review-admin');

insert into private.reviews (
  id, data_id, data_version, state_code, reviewer_id, json,
  review_kind, target_table, submitted_revision_checksum, target_owner_id
)
select pg_temp.review(n), ('12260003-0000-4000-8000-00000000000' || n)::uuid,
  '01.00.000', state, reviewers,
  jsonb_build_object('user', jsonb_build_object('id', pg_temp.actor(1)), 'logs', '[]'::jsonb),
  'root', 'processes', repeat(digit, 64), pg_temp.actor(1)
from (values
  (1, 0, '[]'::jsonb, 'a'),
  (2, 1, jsonb_build_array(pg_temp.actor(3), pg_temp.actor(4)), 'b'),
  (3, 1, jsonb_build_array(pg_temp.actor(4)), 'c'),
  (4, 2, jsonb_build_array(pg_temp.actor(3), pg_temp.actor(4)), 'd')
) as reviews(n, state, reviewers, digit);

insert into private.comments (review_id, reviewer_id, state_code, json, submitted_decision) values
  (pg_temp.review(2), pg_temp.actor(3), 1, '{"note":"A approved"}', 'approve'),
  (pg_temp.review(2), pg_temp.actor(4), 0, '{"note":"B pending"}', null),
  (pg_temp.review(3), pg_temp.actor(4), 0, '{"note":"B pending only"}', null),
  (pg_temp.review(4), pg_temp.actor(3), 2, '{"note":"A final"}', 'approve'),
  (pg_temp.review(4), pg_temp.actor(4), 2, '{"note":"B final"}', 'approve');

create temporary view fixture_rows as
  select to_jsonb(r) as content from private.reviews as r where r.id between pg_temp.review(1) and pg_temp.review(4)
  union all
  select to_jsonb(c) from private.comments as c where c.review_id between pg_temp.review(1) and pg_temp.review(4);
create temporary table before_reads as select * from fixture_rows;
create temporary table expected_workload as
  select count(*) as member_count from private.roles
  where team_id = '00000000-0000-0000-0000-000000000000' and role = 'review-member';
grant select on expected_workload to authenticated;

-- Invoker helpers keep each assertion under the authenticated role.
create function pg_temp.review_as(n integer, client text default null)
returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claim.sub', coalesce(pg_temp.actor(n)::text, ''), true);
  perform set_config('request.jwt.claims', jsonb_strip_nulls(jsonb_build_object(
    'role', 'authenticated', 'sub', pg_temp.actor(n), 'client_id', client
  ))::text, true);
end;
$$;

create function pg_temp.check_route(route text, admitted boolean)
returns text language plpgsql as $$
declare
  label text := coalesce(auth.jwt()->>'client_id', 'first party') || ' /rpc/' || route;
begin
  perform set_config('request.path', '/rpc/' || route, true);
  if admitted then
    return lives_ok('select api.oauth_client_pre_request()', label || ' admitted');
  end if;
  return throws_ok('select api.oauth_client_pre_request()', '42501',
    'OAuth client is not authorized for this API route', label || ' denied');
end;
$$;

create function pg_temp.check_caps(roles text[], enabled text[], label text)
returns text language sql as $$
  select is(api.qry_review_get_capabilities_v1(), jsonb_build_object(
    'roles', roles, 'capabilities', jsonb_object_agg(k, k = any(enabled))
  ), label)
  from unnest(array[
    'listSubmitterReviews', 'listAdminQueue', 'listReviewerQueue', 'readPackageClosure',
    'readOpinions', 'viewReviewerWorkload', 'saveCommentDraft', 'submitDecision',
    'assignReviewers', 'finalizeReview'
  ]) as keys(k)
$$;

create function pg_temp.forbidden_routes() returns setof text language sql immutable as $$
  select unnest(array[
    'cmd_review_save_assignment_draft', 'cmd_review_finalize_approve', 'cmd_review_finalize_reject',
    'cmd_review_assign_reviewers', 'cmd_review_revoke_reviewer', 'cmd_reviewer_submit_decision',
    'cmd_review_submit_comment', 'cmd_simple_review_submit_decision', 'cmd_review_quality_diagnostic_start',
    'cmd_review_contact_activate', 'cmd_system_change_member_role'
  ])
$$;

grant execute on function pg_temp.actor(integer), pg_temp.review(integer), pg_temp.review_as(integer, text),
  pg_temp.check_route(text, boolean), pg_temp.check_caps(text[], text[], text), pg_temp.forbidden_routes()
  to authenticated;

set local role authenticated;
set local request.method = 'POST';
set local request.headers = '{"content-profile":"api"}';
select pg_temp.review_as(null);
select throws_ok(format('select * from api.%I()', route), '42501', 'AUTH_REQUIRED', route || ' requires an actor')
from unnest(array[
  'qry_review_get_capabilities_v1', 'qry_review_get_admin_queue_items_strict_v1',
  'qry_review_get_member_queue_items_strict_v1', 'qry_review_get_member_workload_summary_v1'
]) as routes(route);

-- The role array describes the actor even when this client has no
-- participant authority. Only the author projection is then available.
select pg_temp.review_as(5, 'cli-author-only');
select pg_temp.check_route('qry_review_get_capabilities_v1', true);
select pg_temp.check_caps(array['review-admin'], array['listSubmitterReviews', 'readOpinions'],
  'author-only admin has no queue, workload, package or command authority');
select pg_temp.check_route(route, false) from unnest(array[
  'qry_review_get_admin_queue_items_strict_v1', 'qry_review_get_member_queue_items_strict_v1',
  'qry_review_get_admin_queue_items_v6', 'qry_review_get_member_queue_items_v6',
  'qry_review_get_member_workload', 'qry_review_get_member_workload_summary_v1',
  'qry_root_review_reference_progress_v2', 'cmd_review_save_comment_draft'
]) as routes(route);
select pg_temp.check_route(route, false) from pg_temp.forbidden_routes() as routes(route);
select pg_temp.check_route('qry_review_get_items', true);
select pg_temp.check_route('qry_review_get_comment_items', true);
select is_empty($$select * from api.qry_review_get_items(array[pg_temp.review(2)])$$,
  'author-only review admin cannot see a foreign submission');
select is_empty($$select * from api.qry_review_get_comment_items(pg_temp.review(2), 'opinions')$$,
  'author-only review admin cannot see foreign reviewer opinions');
select pg_temp.review_as(3, 'cli-author-only');
select pg_temp.check_caps(array['review-member'], array['listSubmitterReviews', 'readOpinions'],
  'author-only member has no participant access even on an assignment');
select is_empty($$select * from api.qry_review_get_comment_items(pg_temp.review(2), 'mine')$$,
  'an assignment cannot elevate the author-only client');
select pg_temp.review_as(1, 'cli-author-only');
select pg_temp.check_route('cmd_review_submit', true);
select is((select reviewer_id from api.qry_review_get_items(array[pg_temp.review(2)])), '[]'::jsonb,
  'author sees the submission without reviewer identities');
select is_empty($$select * from api.qry_review_get_comment_items(pg_temp.review(2), 'all')$$,
  'legacy broad comment scope is unavailable to the author-only submitter');

select pg_temp.review_as(3, 'isolated-read');
select pg_temp.check_route('qry_review_get_items', true);
select pg_temp.check_route('qry_review_get_comment_items', true);
select pg_temp.check_route('cmd_review_submit', false);
select pg_temp.check_route('cmd_review_save_comment_draft', false);
select is(array(select reviewer_id from api.qry_review_get_comment_items(pg_temp.review(2), 'opinions')),
  array[pg_temp.actor(3)], 'READ alone admits the assigned reviewer without author or command grants');

select pg_temp.review_as(1, 'cli-read-only');
select pg_temp.check_route(route, true) from unnest(array[
  'qry_review_get_capabilities_v1', 'qry_review_get_admin_queue_items_strict_v1',
  'qry_review_get_member_queue_items_strict_v1', 'qry_review_get_member_workload_summary_v1',
  'qry_review_get_admin_queue_items_v6', 'qry_review_get_member_queue_items_v6',
  'qry_review_get_items', 'qry_review_get_comment_items', 'qry_root_review_reference_progress_v2'
]) as routes(route);
select pg_temp.check_route('qry_review_get_member_workload', false);
select pg_temp.check_route('missing_review_rpc', false);
select pg_temp.check_route('cmd_review_save_comment_draft', false);
select pg_temp.check_route(route, false) from pg_temp.forbidden_routes() as routes(route);
set local request.path = '/processes';
set local request.method = 'GET';
set local request.headers = '{"accept-profile":"public"}';
select throws_ok('select api.oauth_client_pre_request()', '42501',
  'OAuth client is not authorized for this API route', 'a same-name RPC alias never grants relation reads');
set local request.method = 'POST';
set local request.headers = '{"content-profile":"api"}';

select pg_temp.check_caps('{}', array['listSubmitterReviews', 'readOpinions'],
  'ordinary submitter has no review role or participant actions');
select throws_ok('select * from api.qry_review_get_admin_queue_items_strict_v1()', '42501',
  'REVIEW_ROLE_REQUIRED', 'ordinary actor gets an explicit admin queue denial');
select throws_ok('select * from api.qry_review_get_member_queue_items_strict_v1()', '42501',
  'REVIEW_ROLE_REQUIRED', 'ordinary actor gets an explicit member queue denial');
select throws_ok('select * from api.qry_review_get_member_workload_summary_v1()', '42501',
  'REVIEW_ROLE_REQUIRED', 'ordinary actor gets an explicit workload denial');
select throws_ok('select * from api.qry_root_review_reference_progress_v2(pg_temp.review(2))', '42501',
  'REVIEW_ROLE_REQUIRED', 'a submitter alone cannot request a review package');
select pg_temp.review_as(2, 'cli-read-only');
select pg_temp.check_caps('{}', array['listSubmitterReviews', 'readOpinions'],
  'administration of an unrelated team conveys no review role');
select throws_ok('select * from api.qry_review_get_admin_queue_items_strict_v1()', '42501',
  'REVIEW_ROLE_REQUIRED', 'team admin gets an explicit review admin queue denial');
select throws_ok('select * from api.qry_review_get_member_workload_summary_v1()', '42501',
  'REVIEW_ROLE_REQUIRED', 'team admin gets an explicit workload denial');
select is_empty($$select * from api.qry_review_get_items(array[pg_temp.review(2)])$$,
  'the READ grant still enforces review visibility');

select pg_temp.review_as(5, 'cli-read-only');
select pg_temp.check_caps(array['review-admin'],
  array['listSubmitterReviews', 'listAdminQueue', 'readPackageClosure', 'readOpinions', 'viewReviewerWorkload'],
  'review admin can read the queue, package, opinions and workload without write authority');
select is((select opinion_scope from api.qry_review_get_items(array[pg_temp.review(2)])),
  'admin', 'READ admits the actual review admin projection');
select is(array(select state_code from api.qry_review_get_comment_items(pg_temp.review(2), 'opinions')
  order by reviewer_id), array[1, 0], 'review admin sees the submitted and pending opinions on R2');
select is_empty($$select * from api.qry_root_review_reference_progress_v2(pg_temp.review(2))$$,
  'review admin can resolve the empty reference set for R2');
select is(array(select id from api.qry_review_get_admin_queue_items_strict_v1('unassigned')
  where id between pg_temp.review(1) and pg_temp.review(4)),
  array[pg_temp.review(1)], 'admin unassigned contains only R1');
select is(array(select id from api.qry_review_get_admin_queue_items_strict_v1(' IN-PROGRESS ')
  where id between pg_temp.review(1) and pg_temp.review(4) order by id),
  array[pg_temp.review(2), pg_temp.review(3)], 'admin in-progress normalizes input and contains R2 and R3');
select is(array(select id from api.qry_review_get_admin_queue_items_strict_v1('completed')
  where id between pg_temp.review(1) and pg_temp.review(4)),
  array[pg_temp.review(4)], 'admin completed contains only R4');
select results_eq(
  $$select * from api.qry_review_get_admin_queue_items_strict_v1(' ', 1, 2, 'state_code', 'asc', 'model_process', 'processes')$$,
  $$select * from api.qry_review_get_admin_queue_items_v6(null, 1, 2, 'state_code', 'asc', 'model_process', 'processes')$$,
  'admin blank status, full projection, sort, filter, pagination and totals match V6');
select throws_ok($$select * from api.qry_review_get_admin_queue_items_strict_v1('pending')$$,
  '22023', 'INVALID_REVIEW_QUEUE_STATUS', 'admin queue rejects member statuses');
select throws_ok('select * from api.qry_review_get_member_queue_items_strict_v1()', '42501',
  'REVIEW_ROLE_REQUIRED', 'review admin does not implicitly hold the reviewer role');

select throws_ok($$select * from api.qry_review_get_member_workload_summary_v1(p_role => 'admin')$$,
  '22023', 'INVALID_REVIEW_ROLE_FILTER', 'workload rejects non-review roles');
select results_eq(
  $$select user_id, display_name, pending_count, reviewed_count
    from api.qry_review_get_member_workload_summary_v1(1, 100, 'pendingCount', 'desc', 'review-member')
    where user_id in (pg_temp.actor(3), pg_temp.actor(4))$$,
  $$values (pg_temp.actor(4), 'Reviewer B', 2::bigint, 1::bigint),
           (pg_temp.actor(3), '-', 0::bigint, 2::bigint)$$,
  'workload counts pending and submitted decisions, sorts by count, and omits the email fallback');
select is((select display_name from api.qry_review_get_member_workload_summary_v1(p_role => 'review-admin')
  where user_id = pg_temp.actor(5)), '-', 'empty display name also stays redacted');
select ok((select bool_and(not (to_jsonb(w) ? 'email') and to_jsonb(w)::text not like '%@example.invalid%')
  from api.qry_review_get_member_workload_summary_v1(p_sort_by => 'email') as w
  where w.user_id between pg_temp.actor(3) and pg_temp.actor(5)),
  'no summary row or legacy email sort exposes an email field or fixture address');
select is((select total_count from api.qry_review_get_member_workload_summary_v1(1, 1, 'created_at', 'desc', 'review-member')),
  (select member_count from expected_workload),
  'workload total counts the complete filtered reviewer set before paging');
select lives_ok(
  $$select * from api.qry_review_get_member_workload_summary_v1(1, 1, 'x; invalid', 'desc; invalid')$$,
  'unknown sort fragments fall back to the existing resolvers');

select pg_temp.review_as(3, 'cli-read-only');
select pg_temp.check_caps(array['review-member'],
  array['listSubmitterReviews', 'listReviewerQueue', 'readPackageClosure', 'readOpinions'],
  'reviewer can read assignments and opinions without draft or decision authority');
select throws_ok('select * from api.qry_review_get_member_workload_summary_v1()', '42501',
  'REVIEW_ROLE_REQUIRED', 'reviewer cannot see the administrator workload');
select is_empty('select * from api.qry_review_get_member_queue_items_strict_v1()',
  'A has no pending assignments');
select is(array(select id from api.qry_review_get_member_queue_items_strict_v1(' SUBMITTED ')),
  array[pg_temp.review(2)], 'A submitted on R2');
select is(array(select id from api.qry_review_get_member_queue_items_strict_v1('completed')),
  array[pg_temp.review(4)], 'A completed R4');
select throws_ok($$select * from api.qry_review_get_member_queue_items_strict_v1('all')$$,
  '22023', 'INVALID_REVIEW_QUEUE_STATUS', 'member queue rejects all');
select throws_ok($$select * from api.qry_review_get_member_queue_items_strict_v1(' ')$$,
  '22023', 'INVALID_REVIEW_QUEUE_STATUS', 'member queue rejects blank status');
select is(array(select reviewer_id from api.qry_review_get_comment_items(pg_temp.review(2), 'opinions')),
  array[pg_temp.actor(3)], 'A cannot read B’s pending opinion');
select is_empty($$select * from api.qry_review_get_items(array[pg_temp.review(3)])$$,
  'A cannot see B’s separate assignment');
select is_empty($$select * from api.qry_root_review_reference_progress_v2(pg_temp.review(2))$$,
  'A can resolve the empty reference set for R2');

select pg_temp.review_as(4, 'cli-read-only');
select is(array(select id from api.qry_review_get_member_queue_items_strict_v1(null) order by id),
  array[pg_temp.review(2), pg_temp.review(3)], 'B defaults to pending R2 and R3');
select is_empty($$select * from api.qry_review_get_member_queue_items_strict_v1('submitted')$$,
  'B submitted no active opinions');
select is(array(select id from api.qry_review_get_member_queue_items_strict_v1('completed')),
  array[pg_temp.review(4)], 'B completed R4');
select results_eq(
  $$select * from api.qry_review_get_member_queue_items_strict_v1('pending', 2, 1, 'created_at', 'asc')$$,
  $$select * from api.qry_review_get_member_queue_items_v6('pending', 2, 1, 'created_at', 'asc')$$,
  'member page two has the same projection, count and ordering as V6');
select throws_ok($$select api.cmd_review_save_comment_draft(pg_temp.review(2), '{}')$$, '42501',
  'OAuth client is not authorized for this API route', 'read-only client cannot bypass the hook by direct draft invocation');

-- NX-REV keeps both its canonical routes and the compatibility aliases.
select pg_temp.review_as(5, 'legacy-nx-rev');
select pg_temp.check_route(route, true) from unnest(array[
  'qry_review_get_capabilities_v1', 'qry_review_get_items', 'qry_review_get_comment_items',
  'qry_review_get_admin_queue_items_v6', 'qry_review_get_member_queue_items_v6',
  'qry_review_get_admin_queue_items_strict_v1', 'qry_review_get_member_queue_items_strict_v1',
  'qry_review_get_member_workload', 'qry_review_get_member_workload_summary_v1',
  'qry_root_review_reference_progress_v2'
]) as routes(route);
select pg_temp.check_route('cmd_review_save_comment_draft', false);
select pg_temp.check_caps(array['review-admin'],
  array['listSubmitterReviews', 'listAdminQueue', 'readPackageClosure', 'readOpinions', 'viewReviewerWorkload'],
  'legacy review client retains review admin reads');
select is((select count(*) from api.qry_review_get_comment_items(pg_temp.review(2), 'opinions')),
  2::bigint, 'legacy review admin still sees both R2 opinions');
select pg_temp.review_as(3, 'legacy-nx-rev');
select is((select opinion_scope from api.qry_review_get_items(array[pg_temp.review(2)])), 'reviewer',
  'legacy review member retains the participant projection');
select is(array(select reviewer_id from api.qry_review_get_comment_items(pg_temp.review(2), 'opinions')),
  array[pg_temp.actor(3)], 'legacy reviewer visibility is still limited to the actor');
reset role;

select bag_eq('select content from fixture_rows', 'select content from before_reads',
  'all reads and denied read-only writes preserved the full review and comment records');

-- Move R3 back to an assigned review without a comment to exercise INSERT
-- and then UPDATE through the same DRAFT route.
delete from private.comments where review_id = pg_temp.review(3) and reviewer_id = pg_temp.actor(4);
set local role authenticated;
select pg_temp.review_as(5, 'cli-read-draft');
select pg_temp.check_caps(array['review-admin'],
  array['listSubmitterReviews', 'listAdminQueue', 'readPackageClosure', 'readOpinions', 'viewReviewerWorkload'],
  'a draft capability cannot make the review admin a reviewer or grant finalization');
select pg_temp.review_as(4, 'cli-read-draft');
select pg_temp.check_route('qry_review_get_capabilities_v1', true);
select pg_temp.check_caps(array['review-member'],
  array['listSubmitterReviews', 'listReviewerQueue', 'readPackageClosure', 'readOpinions', 'saveCommentDraft'],
  'reviewer with DRAFT can save but cannot submit decisions');
select pg_temp.check_route(route, false) from pg_temp.forbidden_routes() as routes(route);
select pg_temp.check_route('cmd_review_save_comment_draft', true);
select ok(api.cmd_review_save_comment_draft(pg_temp.review(3), '{"note":"first"}', '{"attempt":1}',
  ' ' || repeat('C', 64) || ' ') @> jsonb_build_object('ok', true, 'data', jsonb_build_object(
    'comment', jsonb_build_object('state_code', 0, 'reviewer_id', pg_temp.actor(4), 'json', '{"note":"first"}'::jsonb)
  )), 'matching uppercase checksum with padding inserts a pending draft for B');
select ok(api.cmd_review_save_comment_draft(pg_temp.review(3), '{"note":"second"}', '{"attempt":2}',
  repeat('c', 64)) @> '{"ok":true,"data":{"comment":{"state_code":0,"json":{"note":"second"}}}}',
  'matching checksum updates B’s pending draft');
reset role;
select is((select json::jsonb from private.comments where review_id = pg_temp.review(3)
  and reviewer_id = pg_temp.actor(4) and state_code = 0 and submitted_decision is null),
  '{"note":"second"}'::jsonb, 'stored pending draft reflects the second save without a decision');
select is((select jsonb_array_length(json->'logs') from private.reviews where id = pg_temp.review(3)),
  2, 'successful insert and update each append one review log entry');
select is(array(select payload->>'previous_comment_state_code' from private.command_audit_log
  where command = 'cmd_review_save_comment_draft' and actor_user_id = pg_temp.actor(4)
    and target_id = pg_temp.review(3) order by id), array[null, '0']::text[],
  'the two successful audit entries distinguish insert from update');

create temporary table before_denials as select * from fixture_rows;
set local role authenticated;
select pg_temp.review_as(4, 'cli-read-draft');
select ok(api.cmd_review_save_comment_draft(pg_temp.review(3), '{"note":"invalid"}', '{}', repeat('g', 64))
  @> '{"ok":false,"status":400,"code":"INVALID_REVISION_CHECKSUM"}',
  'a non-hexadecimal checksum fails validation');
select ok(api.cmd_review_save_comment_draft(pg_temp.review(3), '{}', '{}', repeat('a', 63))
  @> '{"ok":false,"status":400,"code":"INVALID_REVISION_CHECKSUM"}',
  'a short checksum fails validation');
select ok(api.cmd_review_save_comment_draft(pg_temp.review(3), '{"note":"stale"}', '{}', repeat('f', 64))
  @> jsonb_build_object('ok', false, 'status', 409, 'code', 'REVIEW_REVISION_MISMATCH',
    'details', jsonb_build_object('expected_revision_checksum', repeat('f', 64),
                                  'current_revision_checksum', repeat('c', 64))),
  'stale revision reports both exact checksums');
select ok(api.cmd_review_save_comment_draft(pg_temp.review(4), '{}', '{}', repeat('d', 64))
  @> '{"ok":false,"status":409,"code":"INVALID_REVIEW_STATE"}',
  'completed reviews remain immutable');
select pg_temp.review_as(3, 'cli-read-draft');
select ok(api.cmd_review_save_comment_draft(pg_temp.review(3), '{}', '{}', repeat('e', 64))
  @> '{"ok":false,"status":403,"code":"REVIEWER_REQUIRED"}',
  'a stale checksum cannot bypass assignment checks on B’s review');
select ok(api.cmd_review_save_comment_draft(pg_temp.review(2), '{"note":"replace approval"}', '{}', repeat('b', 64))
  @> '{"ok":false,"status":409,"code":"REVIEW_COMMENT_ALREADY_SUBMITTED",
       "message":"Submitted reviewer opinion cannot be overwritten via draft capability","details":{"state_code":1}}',
  'DRAFT cannot reopen an approving opinion');
reset role;
select bag_eq('select content from fixture_rows', 'select content from before_denials',
  'the stale, invalid, unauthorized and submitted saves preserved all rows, including state 1 and review logs');

-- Use the same assigned reviewer and active review for the rejecting path.
update private.comments set state_code = -3, json = '{"note":"A rejected"}'
where review_id = pg_temp.review(2) and reviewer_id = pg_temp.actor(3);
set local role authenticated;
select pg_temp.review_as(3, 'cli-read-draft');
select ok(api.cmd_review_save_comment_draft(pg_temp.review(2), '{"note":"replace rejection"}')
  @> '{"ok":false,"status":409,"code":"REVIEW_COMMENT_ALREADY_SUBMITTED",
       "message":"Submitted reviewer opinion cannot be overwritten via draft capability","details":{"state_code":-3}}',
  'omitting the optional checksum cannot reopen a rejecting opinion');
reset role;
select ok((select state_code = -3 and submitted_decision = 'reject' and json::jsonb = '{"note":"A rejected"}'
  from private.comments where review_id = pg_temp.review(2) and reviewer_id = pg_temp.actor(3)),
  'DRAFT leaves the rejection, decision evidence and payload untouched');
select is((select json->'logs' from private.reviews where id = pg_temp.review(2)),
  '[]'::jsonb, 'denied transitions never append a review log');
select is((select count(*) from private.command_audit_log where command = 'cmd_review_save_comment_draft'
  and target_id between pg_temp.review(1) and pg_temp.review(4)), 2::bigint,
  'no rejected draft call wrote a command audit entry');

set local role authenticated;
select pg_temp.review_as(3, 'legacy-nx-cmd');
select pg_temp.check_route('cmd_review_submit', true);
select pg_temp.check_route('cmd_review_assign_reviewers', true);
select pg_temp.check_route('cmd_review_finalize_approve', true);
select pg_temp.check_route('qry_review_get_capabilities_v1', false);
select pg_temp.check_route('cmd_review_save_comment_draft', true);
select ok(api.cmd_review_save_comment_draft(pg_temp.review(2), '{"note":"legacy edit"}', '{}')
  @> '{"ok":true,"data":{"comment":{"state_code":0,"json":{"note":"legacy edit"}}}}',
  'legacy NX-CMD still reopens an active rejection with the original three arguments');
reset role;
select ok((select state_code = 0 and submitted_decision is null and submitted_decision_at is null
  from private.comments where review_id = pg_temp.review(2) and reviewer_id = pg_temp.actor(3)),
  'the legacy edit reset the rejection to pending');

update private.comments set state_code = 1 where review_id = pg_temp.review(2) and reviewer_id = pg_temp.actor(3);
set local role authenticated;
select pg_temp.review_as(5);
select pg_temp.check_caps(array['review-admin'],
  array['listSubmitterReviews', 'listAdminQueue', 'readPackageClosure', 'readOpinions', 'viewReviewerWorkload',
        'assignReviewers', 'finalizeReview'], 'first-party admin retains the full admin capability matrix');
select pg_temp.review_as(3);
select pg_temp.check_caps(array['review-member'],
  array['listSubmitterReviews', 'listReviewerQueue', 'readPackageClosure', 'readOpinions', 'saveCommentDraft',
        'submitDecision'], 'first-party member retains the full reviewer capability matrix');
select pg_temp.check_route('cmd_review_save_comment_draft', true);
select ok(api.cmd_review_save_comment_draft(pg_temp.review(2), '{"note":"web edit"}')
  @> '{"ok":true,"data":{"comment":{"state_code":0,"json":{"note":"web edit"}}}}',
  'first-party two-argument call can reopen an active approval');
select ok(api.cmd_review_save_comment_draft(pg_temp.review(2), '{"note":"web again"}', '{}', '   ')
  @> '{"ok":true,"data":{"comment":{"state_code":0}}}', 'blank checksum behaves as omitted');
reset role;
update private.comments set state_code = -2 where review_id = pg_temp.review(2) and reviewer_id = pg_temp.actor(3);
set local role authenticated;
select pg_temp.review_as(3);
select ok(api.cmd_review_save_comment_draft(pg_temp.review(2), '{}')
  @> '{"ok":false,"status":409,"code":"INVALID_COMMENT_STATE"}',
  'first-party editing still rejects a revoked opinion');
reset role;

-- Both state columns are nullable. Missing state must not count as pending.
update private.comments set state_code = null where review_id = pg_temp.review(3) and reviewer_id = pg_temp.actor(4);
update private.reviews set state_code = null where id = pg_temp.review(2);
set local role authenticated;
select pg_temp.review_as(4, 'cli-read-draft');
select ok(api.cmd_review_save_comment_draft(pg_temp.review(3), '{}')
  @> '{"ok":false,"status":409,"code":"REVIEW_COMMENT_ALREADY_SUBMITTED"}',
  'a missing comment state is not an editable draft');
select ok(api.cmd_review_save_comment_draft(pg_temp.review(2), '{}')
  @> '{"ok":false,"status":409,"code":"INVALID_REVIEW_STATE"}',
  'a missing review state is not an active assignment');
reset role;

do $disable$
begin
  perform api.svc_oauth_client_configure('cli-read-draft', 'cli', false,
    array['CLI-REVIEW-AUTHOR-01', 'CLI-REVIEW-READ-01', 'CLI-REVIEW-DRAFT-01']);
end;
$disable$;
set local role authenticated;
select pg_temp.review_as(4, 'cli-read-draft');
select pg_temp.check_route('qry_review_get_capabilities_v1', false);
select pg_temp.check_route('qry_review_get_comment_items', false);
select pg_temp.check_route('cmd_review_save_comment_draft', false);
reset role;

select * from finish();
rollback;
