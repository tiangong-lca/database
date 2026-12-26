begin;

-- An alias is an alternative OAuth capability on one authenticated RPC.
-- Only the canonical manifest controls the callable signatures and role ACLs.
create table private.api_route_capability_aliases (
  route_name text not null check (route_name = btrim(route_name) and length(route_name) between 1 and 128),
  capability_id text not null check (capability_id = btrim(capability_id) and length(capability_id) between 1 and 128),
  primary key (route_name, capability_id)
);
alter table private.api_route_capability_aliases owner to postgres;
alter table private.api_route_capability_aliases enable row level security;
alter table private.api_route_capability_aliases force row level security;
revoke all on table private.api_route_capability_aliases from public, anon, authenticated, service_role;

insert into private.api_route_capability_aliases (route_name, capability_id) values
  ('cmd_review_submit', 'NX-CMD-01'),
  ('qry_review_get_items', 'NX-REV-01'),
  ('qry_review_get_items', 'CLI-REVIEW-READ-01'),
  ('qry_review_get_comment_items', 'CLI-REVIEW-AUTHOR-01'),
  ('qry_review_get_comment_items', 'CLI-REVIEW-READ-01'),
  ('qry_review_get_admin_queue_items_v6', 'CLI-REVIEW-READ-01'),
  ('qry_review_get_member_queue_items_v6', 'CLI-REVIEW-READ-01'),
  ('qry_root_review_reference_progress_v2', 'CLI-REVIEW-READ-01'),
  ('qry_review_get_capabilities_v1', 'CLI-REVIEW-AUTHOR-01'),
  ('qry_review_get_capabilities_v1', 'NX-REV-01'),
  ('qry_review_get_admin_queue_items_strict_v1', 'NX-REV-01'),
  ('qry_review_get_member_queue_items_strict_v1', 'NX-REV-01'),
  ('qry_review_get_member_workload_summary_v1', 'NX-REV-01');

create or replace function api.oauth_client_pre_request()
returns void
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_claims jsonb := coalesce(
    nullif(pg_catalog.current_setting('request.jwt.claims', true), '')::jsonb,
    '{}'::jsonb
  );
  v_client_id text := nullif(pg_catalog.btrim(coalesce(v_claims ->> 'client_id', '')), '');
  v_headers jsonb := coalesce(
    nullif(pg_catalog.current_setting('request.headers', true), '')::jsonb,
    '{}'::jsonb
  );
  v_method text := upper(coalesce(
    nullif(pg_catalog.current_setting('request.method', true), ''),
    'GET'
  ));
  v_path text := coalesce(
    nullif(pg_catalog.current_setting('request.path', true), ''),
    '/'
  );
  v_profile text;
  v_route_name text;
  v_command text;
  v_capability_id text;
  v_capability_count integer;
begin
  if v_client_id is null then
    return;
  end if;

  if v_path like '/rpc/%' then
    v_route_name := split_part(v_path, '/', 3);

    select
      min(manifest.capability_id),
      count(distinct manifest.capability_id)::integer
    into v_capability_id, v_capability_count
    from private.api_capability_grants as manifest
    join pg_catalog.pg_proc as routine
      on routine.oid = pg_catalog.to_regprocedure(manifest.routine_identity)
    join pg_catalog.pg_namespace as namespace
      on namespace.oid = routine.pronamespace
    where namespace.nspname = 'api'
      and routine.proname = v_route_name
      and manifest.allow_authenticated;

    if coalesce(v_capability_count, 0) = 1 and (
      private.oauth_client_has_capability(v_capability_id)
      or exists (
        select 1
        from private.api_route_capability_aliases as alias
        where alias.route_name = v_route_name
          and private.oauth_client_has_capability(alias.capability_id)
      )
    ) then
      return;
    end if;
  else
    v_profile := coalesce(
      case
        when v_method in ('GET', 'HEAD') then v_headers ->> 'accept-profile'
        else v_headers ->> 'content-profile'
      end,
      v_headers ->> 'accept-profile',
      'public'
    );
    v_route_name := ltrim(v_path, '/');
    v_command := case v_method
      when 'GET' then 'select'
      when 'HEAD' then 'select'
      when 'POST' then 'insert'
      when 'PUT' then 'update'
      when 'PATCH' then 'update'
      when 'DELETE' then 'delete'
      else null
    end;

    select relation_grant.capability_id, 1
    into v_capability_id, v_capability_count
    from private.oauth_relation_capability_grants as relation_grant
    where relation_grant.relation_schema = v_profile
      and relation_grant.relation_name = v_route_name
      and relation_grant.command = v_command;

    if coalesce(v_capability_count, 0) = 1 and private.oauth_client_has_capability(v_capability_id) then
      return;
    end if;
  end if;

  raise insufficient_privilege using
    message = 'OAuth client is not authorized for this API route';
end;
$function$;

alter function api.oauth_client_pre_request() owner to postgres;
revoke all on function api.oauth_client_pre_request() from public;
grant execute on function api.oauth_client_pre_request() to anon, authenticated, service_role, api_internal_executor;

-- The service-only registry writer also needs to recognize alias-only
-- capabilities (notably DRAFT). An orphan alias cannot authorize provisioning.
create or replace function api.svc_oauth_client_configure(
  p_client_id text,
  p_client_kind text,
  p_enabled boolean,
  p_capability_ids text[] default array[]::text[]
)
returns jsonb
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_client_id text := pg_catalog.btrim(coalesce(p_client_id, ''));
  v_client_kind text := pg_catalog.btrim(coalesce(p_client_kind, ''));
  v_capability_ids text[];
  v_unknown_capabilities text[];
  v_before jsonb;
  v_after jsonb;
  v_action text;
begin
  if length(v_client_id) not between 1 and 256 then
    raise invalid_parameter_value using message = 'OAuth client_id is invalid';
  end if;
  if v_client_kind !~ '^[a-z][a-z0-9_-]{1,63}$' then
    raise invalid_parameter_value using message = 'OAuth client kind is invalid';
  end if;
  if p_enabled is null then
    raise invalid_parameter_value using message = 'OAuth client enabled state is required';
  end if;

  select coalesce(array_agg(capability_id order by capability_id), array[]::text[])
  into v_capability_ids
  from (
    select distinct pg_catalog.btrim(capability_id) as capability_id
    from unnest(coalesce(p_capability_ids, array[]::text[])) as requested(capability_id)
    where nullif(pg_catalog.btrim(capability_id), '') is not null
  ) as normalized;

  select array_agg(requested.capability_id order by requested.capability_id)
  into v_unknown_capabilities
  from unnest(v_capability_ids) as requested(capability_id)
  where not exists (
    select 1
    from private.api_capability_grants as rpc_grant
    where rpc_grant.capability_id = requested.capability_id
    union all
    select 1
    from private.oauth_relation_capability_grants as relation_grant
    where relation_grant.capability_id = requested.capability_id
    union all
    select 1
    from private.api_route_capability_aliases as alias
    join pg_catalog.pg_proc as routine
      on routine.pronamespace = 'api'::regnamespace and routine.proname = alias.route_name
    join private.api_capability_grants as manifest
      on pg_catalog.to_regprocedure(manifest.routine_identity) = routine.oid
      and manifest.allow_authenticated
    where alias.capability_id = requested.capability_id
    group by alias.route_name
    having count(distinct manifest.capability_id) = 1
  );

  if v_unknown_capabilities is not null then
    raise invalid_parameter_value using
      message = 'OAuth client capability list contains unknown values',
      detail = array_to_string(v_unknown_capabilities, ',');
  end if;

  select jsonb_build_object(
    'clientId', client.client_id,
    'clientKind', client.client_kind,
    'enabled', client.enabled,
    'capabilities', coalesce((
      select jsonb_agg(grant_row.capability_id order by grant_row.capability_id)
      from private.oauth_client_capability_grants as grant_row
      where grant_row.client_id = client.client_id
        and grant_row.allowed
    ), '[]'::jsonb)
  )
  into v_before
  from private.oauth_client_registry as client
  where client.client_id = v_client_id;

  insert into private.oauth_client_registry (
    client_id,
    client_kind,
    enabled,
    disabled_at
  ) values (
    v_client_id,
    v_client_kind,
    p_enabled,
    case when p_enabled then null else statement_timestamp() end
  )
  on conflict (client_id) do update set
    client_kind = excluded.client_kind,
    enabled = excluded.enabled,
    updated_at = statement_timestamp(),
    disabled_at = excluded.disabled_at;

  delete from private.oauth_client_capability_grants
  where client_id = v_client_id;

  insert into private.oauth_client_capability_grants (
    client_id,
    capability_id
  )
  select v_client_id, capability_id
  from unnest(v_capability_ids) as admitted(capability_id);

  select jsonb_build_object(
    'clientId', client.client_id,
    'clientKind', client.client_kind,
    'enabled', client.enabled,
    'capabilities', coalesce((
      select jsonb_agg(grant_row.capability_id order by grant_row.capability_id)
      from private.oauth_client_capability_grants as grant_row
      where grant_row.client_id = client.client_id
        and grant_row.allowed
    ), '[]'::jsonb)
  )
  into v_after
  from private.oauth_client_registry as client
  where client.client_id = v_client_id;

  v_action := case
    when v_before is null then 'create'
    when not p_enabled then 'disable'
    when coalesce((v_before ->> 'enabled')::boolean, false) then 'replace'
    else 'enable'
  end;

  insert into private.oauth_client_registry_audit (
    client_id,
    action,
    actor_role,
    actor_sub,
    before_state,
    after_state
  ) values (
    v_client_id,
    v_action,
    auth.jwt() ->> 'role',
    auth.uid(),
    v_before,
    v_after
  );

  return jsonb_build_object('ok', true, 'data', v_after);
end;
$function$;

alter function api.svc_oauth_client_configure(text, text, boolean, text[]) owner to postgres;
revoke all on function api.svc_oauth_client_configure(text, text, boolean, text[]) from public, anon, authenticated;
grant execute on function api.svc_oauth_client_configure(text, text, boolean, text[]) to service_role;

create function api.qry_review_get_capabilities_v1()
returns jsonb
language plpgsql
stable
security definer
set search_path to ''
as $function$
declare
  v_actor uuid := auth.uid();
  v_is_admin boolean;
  v_is_member boolean;
  v_has_read boolean;
  v_has_author boolean;
  v_has_draft boolean;
  v_has_cmd boolean;
begin
  if v_actor is null then
    raise exception using errcode = '42501', message = 'AUTH_REQUIRED';
  end if;

  v_is_admin := api.cmd_review_is_review_admin(v_actor);
  v_is_member := api.cmd_review_is_review_member(v_actor);
  v_has_read := private.oauth_client_has_capability('CLI-REVIEW-READ-01')
             or private.oauth_client_has_capability('NX-REV-01');
  v_has_author := private.oauth_client_has_capability('CLI-REVIEW-AUTHOR-01') or v_has_read;
  v_has_cmd := private.oauth_client_has_capability('NX-CMD-01');
  v_has_draft := private.oauth_client_has_capability('CLI-REVIEW-DRAFT-01') or v_has_cmd;

  return pg_catalog.jsonb_build_object(
    'roles', pg_catalog.array_remove(array[
      case when v_is_admin then 'review-admin' end,
      case when v_is_member then 'review-member' end
    ], null),
    'capabilities', pg_catalog.jsonb_build_object(
      'listSubmitterReviews', v_has_author,
      'listAdminQueue', v_is_admin and v_has_read,
      'listReviewerQueue', v_is_member and v_has_read,
      'readPackageClosure', (v_is_admin or v_is_member) and v_has_read,
      'readOpinions', v_has_author or ((v_is_admin or v_is_member) and v_has_read),
      'viewReviewerWorkload', v_is_admin and v_has_read,
      'saveCommentDraft', v_is_member and v_has_draft,
      'submitDecision', v_is_member and v_has_cmd,
      'assignReviewers', v_is_admin and v_has_cmd,
      'finalizeReview', v_is_admin and v_has_cmd
    )
  );
end;
$function$;

alter function api.qry_review_get_capabilities_v1() owner to postgres;
revoke all on function api.qry_review_get_capabilities_v1() from public, anon, service_role;
grant execute on function api.qry_review_get_capabilities_v1() to authenticated, api_internal_executor;

create function api.qry_review_get_admin_queue_items_strict_v1(
  p_status text default null,
  p_page integer default 1,
  p_page_size integer default 50,
  p_sort_by text default 'modified_at',
  p_sort_order text default 'desc',
  p_display_mode text default 'all',
  p_target_table text default null,
  p_query text default null
)
returns table (
  id uuid, data_id uuid, data_version text, state_code integer, review_kind text,
  target_table text, reviewer_id jsonb, "json" jsonb, deadline timestamptz,
  created_at timestamptz, modified_at timestamptz, comment_state_codes jsonb,
  reviewer_count integer, completed_reviewer_count integer,
  approve_opinion_count integer, reject_opinion_count integer,
  root_matches_status boolean, root_can_read boolean,
  has_rejection_info boolean, total_count bigint
)
language plpgsql
stable
security definer
set search_path to ''
as $function$
declare
  v_actor uuid := auth.uid();
  v_status text := pg_catalog.lower(pg_catalog.btrim(coalesce(p_status, '')));
begin
  if v_actor is null then
    raise exception using errcode = '42501', message = 'AUTH_REQUIRED';
  end if;
  if not api.cmd_review_is_review_admin(v_actor) then
    raise exception using errcode = '42501', message = 'REVIEW_ROLE_REQUIRED';
  end if;
  if v_status not in ('', 'all', 'unassigned', 'in-progress', 'completed') then
    raise exception using errcode = '22023', message = 'INVALID_REVIEW_QUEUE_STATUS';
  end if;

  return query select * from api.qry_review_get_admin_queue_items_v6(
    nullif(v_status, ''), p_page, p_page_size, p_sort_by, p_sort_order, p_display_mode, p_target_table, p_query
  );
end;
$function$;

alter function api.qry_review_get_admin_queue_items_strict_v1(text, integer, integer, text, text, text, text, text) owner to postgres;
revoke all on function api.qry_review_get_admin_queue_items_strict_v1(text, integer, integer, text, text, text, text, text) from public, anon, service_role;
grant execute on function api.qry_review_get_admin_queue_items_strict_v1(text, integer, integer, text, text, text, text, text) to authenticated, api_internal_executor;

create function api.qry_review_get_member_queue_items_strict_v1(
  p_status text default 'pending',
  p_page integer default 1,
  p_page_size integer default 50,
  p_sort_by text default 'modified_at',
  p_sort_order text default 'desc',
  p_display_mode text default 'all',
  p_target_table text default null,
  p_query text default null
)
returns table (
  id uuid, data_id uuid, data_version text, review_state_code integer,
  review_kind text, target_table text, reviewer_id jsonb, "json" jsonb,
  deadline timestamptz, created_at timestamptz, modified_at timestamptz,
  comment_state_code integer, comment_json jsonb,
  comment_created_at timestamptz, comment_modified_at timestamptz,
  reviewer_count integer, completed_reviewer_count integer,
  approve_opinion_count integer, reject_opinion_count integer,
  root_matches_status boolean, root_can_read boolean,
  actor_has_rejection_info boolean, total_count bigint
)
language plpgsql
stable
security definer
set search_path to ''
as $function$
declare
  v_actor uuid := auth.uid();
  v_status text := pg_catalog.lower(pg_catalog.btrim(coalesce(p_status, 'pending')));
begin
  if v_actor is null then
    raise exception using errcode = '42501', message = 'AUTH_REQUIRED';
  end if;
  if not api.cmd_review_is_review_member(v_actor) then
    raise exception using errcode = '42501', message = 'REVIEW_ROLE_REQUIRED';
  end if;
  if v_status not in ('pending', 'submitted', 'completed') then
    raise exception using errcode = '22023', message = 'INVALID_REVIEW_QUEUE_STATUS';
  end if;

  return query select * from api.qry_review_get_member_queue_items_v6(
    v_status, p_page, p_page_size, p_sort_by, p_sort_order, p_display_mode, p_target_table, p_query
  );
end;
$function$;

alter function api.qry_review_get_member_queue_items_strict_v1(text, integer, integer, text, text, text, text, text) owner to postgres;
revoke all on function api.qry_review_get_member_queue_items_strict_v1(text, integer, integer, text, text, text, text, text) from public, anon, service_role;
grant execute on function api.qry_review_get_member_queue_items_strict_v1(text, integer, integer, text, text, text, text, text) to authenticated, api_internal_executor;

create function api.qry_review_get_member_workload_summary_v1(
  p_page integer default 1,
  p_page_size integer default 50,
  p_sort_by text default 'created_at',
  p_sort_order text default 'desc',
  p_role text default null
)
returns table (
  user_id uuid, team_id uuid, role text, display_name text,
  pending_count bigint, reviewed_count bigint, created_at timestamptz,
  modified_at timestamptz, total_count bigint
)
language plpgsql
stable
security definer
set search_path to ''
as $function$
declare
  v_actor uuid := auth.uid();
  v_limit integer := greatest(1, least(coalesce(p_page_size, 50), 100));
  v_offset bigint := (greatest(coalesce(p_page, 1), 1)::bigint - 1) * v_limit;
  v_order_by text := api.cmd_membership_resolve_member_order_by(p_sort_by, true);
  v_order_dir text := api.cmd_membership_resolve_sort_direction(p_sort_order);
begin
  if v_actor is null then
    raise exception using errcode = '42501', message = 'AUTH_REQUIRED';
  end if;
  if not api.cmd_review_is_review_admin(v_actor) then
    raise exception using errcode = '42501', message = 'REVIEW_ROLE_REQUIRED';
  end if;
  if p_role is not null and p_role not in ('review-admin', 'review-member') then
    raise exception using errcode = '22023', message = 'INVALID_REVIEW_ROLE_FILTER';
  end if;

  -- Use only the resolvers' fixed SQL fragments. Email is not a summary
  -- column or a sort key, even when the caller requests the legacy sort.
  if v_order_by = 'm.email' then
    v_order_by := 'm.created_at';
  end if;
  return query execute pg_catalog.format(
    $sql$
      with members as (
        select
          role_row.user_id,
          role_row.team_id,
          role_row.role::text as role,
          coalesce(nullif(pg_catalog.btrim(user_row.raw_user_meta_data->>'display_name'), ''), '-') as display_name,
          workload.pending_count,
          workload.reviewed_count,
          role_row.created_at,
          role_row.modified_at
        from private.roles as role_row
        left join private.users as user_row on user_row.id = role_row.user_id
        cross join lateral (
          select
            count(*) filter (where item.workload_status = 'pending') as pending_count,
            count(*) filter (where item.workload_status = 'reviewed') as reviewed_count
          from private.review_member_workload_classification_v1(role_row.user_id) as item
        ) as workload
        where role_row.team_id = '00000000-0000-0000-0000-000000000000'::uuid
          and role_row.role in ('review-admin', 'review-member')
          and ($1::text is null or role_row.role = $1)
      )
      select m.*, count(*) over () as total_count
      from members as m
      order by %s %s nulls last, m.user_id asc
      limit $2 offset $3
    $sql$,
    v_order_by, v_order_dir
  ) using p_role, v_limit, v_offset;
end;
$function$;

alter function api.qry_review_get_member_workload_summary_v1(integer, integer, text, text, text) owner to postgres;
revoke all on function api.qry_review_get_member_workload_summary_v1(integer, integer, text, text, text) from public, anon, service_role;
grant execute on function api.qry_review_get_member_workload_summary_v1(integer, integer, text, text, text) to authenticated, api_internal_executor;

-- Preserve the existing author projection and row policy. Only the
-- participant capability predicate changes in these two readers.
create or replace function api.qry_review_get_items(
  p_review_ids uuid[] default null,
  p_data_id uuid default null,
  p_data_version text default null,
  p_state_codes integer[] default null
)
returns table (
  id uuid, data_id uuid, data_version text, state_code integer, reviewer_id jsonb,
  "json" jsonb, deadline timestamptz, created_at timestamptz, modified_at timestamptz,
  target_table text, submitted_revision_checksum text, opinion_scope text
)
language sql
stable
security definer
set search_path to ''
as $function$
  with actor as materialized (
    select
      auth.uid() as id,
      (private.oauth_client_has_capability('NX-REV-01')
       or private.oauth_client_has_capability('CLI-REVIEW-READ-01')) as participant_access,
      private.oauth_client_has_capability('CLI-REVIEW-AUTHOR-01') as author_access
  )
  select
    r.id,
    r.data_id,
    r.data_version::text,
    r.state_code,
    case when a.participant_access then coalesce(r.reviewer_id, '[]'::jsonb) else '[]'::jsonb end,
    case when a.participant_access then coalesce(r.json, '{}'::jsonb) else
      jsonb_strip_nulls(jsonb_build_object(
        'review_kind', r.review_kind,
        'data', jsonb_build_object(
          'id', r.data_id,
          'version', r.data_version::text,
          'table', coalesce(r.target_table, r.json->'data'->>'table'),
          'name', r.json->'data'->'name'
        ),
        'user', jsonb_build_object('id', a.id),
        'comment', case when r.state_code = -1 then
          jsonb_build_object('message', private.review_rejection_reason_v1(r.json))
        end
      ))
    end,
    case when a.participant_access then r.deadline end,
    r.created_at,
    r.modified_at,
    coalesce(r.target_table, r.json->'data'->>'table'),
    r.submitted_revision_checksum,
    case
      when a.participant_access and api.cmd_review_is_review_admin(a.id) then 'admin'
      when a.participant_access and api.cmd_review_is_review_member(a.id)
        and (r.reviewer_id ? a.id::text or exists (
          select 1 from private.comments as c where c.review_id = r.id and c.reviewer_id = a.id
        )) then 'reviewer'
      else 'returned'
    end
  from private.reviews as r
  cross join actor as a
  where a.id is not null
    and (p_review_ids is null or r.id = any (p_review_ids))
    and (
      p_data_id is null
      or r.data_id = p_data_id
      or (r.data_id is null and r.json->'data'->>'id' = p_data_id::text)
    )
    and (
      p_data_version is null
      or r.data_version = p_data_version
      or (r.data_version is null and r.json->'data'->>'version' = p_data_version)
    )
    and (p_state_codes is null or r.state_code = any (p_state_codes))
    and (
      a.participant_access
      or (
        a.author_access
        and r.json->'user'->>'id' = a.id::text
        and (r.target_owner_id is null or r.target_owner_id = a.id)
        and (
          r.review_kind = 'root'
          or r.review_kind is null -- Historical author records predate the root/reference split.
          or (
            r.review_kind = 'reference'
            and exists (
              -- A reference can be created by another root submitter. Count it
              -- as the owner's submission only when that owner submitted it.
              select 1
              from private.command_audit_log as submission
              where submission.command = 'cmd_review_submit'
                and submission.actor_user_id = a.id
                and submission.target_table = r.target_table
                and submission.target_id = r.data_id
                and submission.target_version = r.data_version::text
                and submission.payload->>'review_id' = r.id::text
            )
          )
        )
      )
    )
    and api.policy_review_can_read(r.id, a.id)
  order by r.modified_at desc, r.id desc;
$function$;

alter function api.qry_review_get_items(uuid[], uuid, text, integer[]) owner to postgres;
revoke all on function api.qry_review_get_items(uuid[], uuid, text, integer[]) from public, anon, service_role;
grant execute on function api.qry_review_get_items(uuid[], uuid, text, integer[]) to authenticated, api_internal_executor;

-- Retain this legacy reader's pinned search path and scope semantics.
create or replace function api.qry_review_get_comment_items(
  p_review_id uuid,
  p_scope text default 'auto'
)
returns table (
  review_id uuid, reviewer_id uuid, state_code integer, "json" jsonb,
  created_at timestamptz, modified_at timestamptz
)
language sql
stable
security definer
set search_path to 'api', 'private', 'public', 'util', 'extensions', 'pg_temp'
as $function$
  with visible as materialized (
    select r.*, lower(coalesce(p_scope, 'auto')) as requested_scope,
      (private.oauth_client_has_capability('NX-REV-01')
       or private.oauth_client_has_capability('CLI-REVIEW-READ-01')) as participant_access
    from api.qry_review_get_items(array[p_review_id]) as r
  ), scoped as (
    select r.*, case
      when requested_scope = 'returned' then 'returned'
      when requested_scope = 'opinions' then opinion_scope
      -- Existing participant scopes retain their established projection.
      when participant_access and requested_scope in ('all', 'auto', 'mine', 'self') then 'legacy'
    end as view_scope
    from visible as r
  )
  select c.review_id,
    case when r.view_scope <> 'returned' then c.reviewer_id end,
    c.state_code,
    case when r.view_scope = 'returned' then
      jsonb_build_object('modellingAndValidation', coalesce((
        select jsonb_object_agg(field.key, field.value)
        from jsonb_each(case when jsonb_typeof(c.json::jsonb->'modellingAndValidation') = 'object'
          then c.json::jsonb->'modellingAndValidation' else '{}'::jsonb end) as field
        where field.key in ('validation', 'complianceDeclarations')
      ), '{}'::jsonb))
    else coalesce(c.json::jsonb, '{}'::jsonb) end,
    c.created_at, c.modified_at
  from scoped as r
  join private.comments as c on c.review_id = r.id
  where case r.view_scope
    when 'returned' then r.target_table = 'processes' and r.state_code = -1 and c.state_code = -1
      and (r.json->'user'->>'id' = auth.uid()::text or r.opinion_scope = 'admin'
           or (r.opinion_scope = 'reviewer' and c.reviewer_id = auth.uid()))
    when 'admin' then true
    when 'reviewer' then c.reviewer_id = auth.uid()
    when 'legacy' then (r.opinion_scope = 'admin' or r.json->'user'->>'id' = auth.uid()::text
                        or c.reviewer_id = auth.uid())
      and (r.requested_scope not in ('mine', 'self') or c.reviewer_id = auth.uid())
    else false
  end
  order by c.created_at, c.reviewer_id
$function$;

alter function api.qry_review_get_comment_items(uuid, text) owner to postgres;
revoke all on function api.qry_review_get_comment_items(uuid, text) from public, anon, service_role;
grant execute on function api.qry_review_get_comment_items(uuid, text) to authenticated, api_internal_executor;

lock table private.api_capability_grants in share row exclusive mode;

insert into private.api_capability_grants (
  routine_identity, capability_id, allow_anon, allow_authenticated, allow_service_role
) values
  ('api.qry_review_get_capabilities_v1()', 'CLI-REVIEW-READ-01', false, true, false),
  ('api.qry_review_get_admin_queue_items_strict_v1(text, integer, integer, text, text, text, text, text)',
    'CLI-REVIEW-READ-01', false, true, false),
  ('api.qry_review_get_member_queue_items_strict_v1(text, integer, integer, text, text, text, text, text)',
    'CLI-REVIEW-READ-01', false, true, false),
  ('api.qry_review_get_member_workload_summary_v1(integer, integer, text, text, text)',
    'CLI-REVIEW-READ-01', false, true, false);

-- Match one enabled client across both exact predecessor classes. Never
-- identify a deployment by client ID, or infer authority from a subset.
do $authorize_read$
declare
  v_capability constant text := 'CLI-REVIEW-READ-01';
  v_production_before constant text[] := array[
    'CLI-ALIAS-02', 'CLI-REVIEW-AUTHOR-01', 'CLI-RPC-01',
    'DB-CORE-READ-01', 'DB-CORE-WRITE-01', 'EDGE-BUNDLE-01', 'NX-CORE-02'
  ];
  v_dev_before constant text[] := array[
    'CLI-REVIEW-AUTHOR-01', 'CLI-RPC-01', 'DB-CORE-READ-01', 'DB-CORE-WRITE-01'
  ];
  v_before text[];
  v_after text[];
  v_match_count bigint;
  v_client_id text;
  v_audit_before bigint;
  v_result jsonb;
begin
  -- Require an unambiguous, authenticated-only canonical RPC behind every
  -- alias before granting access, including on projects with no CLI yet.
  if (select count(*) from private.api_capability_grants where capability_id = v_capability) <> 4
     or exists (
       select 1
       from (select distinct route_name from private.api_route_capability_aliases) as routes
       where (
         select count(*)
         from pg_catalog.pg_proc as routine
         where routine.pronamespace = 'api'::regnamespace and routine.proname = routes.route_name
       ) <> 1 or not exists (
         select 1
         from pg_catalog.pg_proc as routine
         join private.api_capability_grants as manifest
           on manifest.routine_identity = format(
             'api.%I(%s)', routine.proname, pg_catalog.oidvectortypes(routine.proargtypes)
           )
         where routine.pronamespace = 'api'::regnamespace and routine.proname = routes.route_name
           and manifest.allow_authenticated and not manifest.allow_anon and not manifest.allow_service_role
           and has_function_privilege('authenticated', routine.oid, 'EXECUTE')
           and not has_function_privilege('anon', routine.oid, 'EXECUTE')
           and not has_function_privilege('service_role', routine.oid, 'EXECUTE')
       )
     ) then
    raise exception 'Review read route identities or ACLs diverge from the expected manifest';
  end if;

  lock table private.oauth_client_registry in share row exclusive mode;
  lock table private.oauth_client_capability_grants in share row exclusive mode;

  select client.client_id, grants.capabilities, count(*) over ()
  into v_client_id, v_before, v_match_count
  from private.oauth_client_registry as client
  cross join lateral (
    select array_agg(g.capability_id order by g.capability_id) as capabilities
    from private.oauth_client_capability_grants as g
    where g.client_id = client.client_id and g.allowed
  ) as grants
  where client.client_kind = 'cli' and client.enabled
    and grants.capabilities in (v_production_before, v_dev_before)
  limit 1;

  if not found then
    return;
  end if;
  if v_match_count <> 1 then
    raise exception 'Ambiguous official CLI predecessor for %', v_capability;
  end if;

  select array_agg(capability order by capability) into v_after
  from unnest(array_append(v_before, v_capability)) as result(capability);
  select coalesce(max(id), 0) into v_audit_before
  from private.oauth_client_registry_audit where client_id = v_client_id;

  v_result := api.svc_oauth_client_configure(v_client_id, 'cli', true, v_after);

  if (v_result #> '{data,capabilities}') is distinct from to_jsonb(v_after)
     or not exists (
       select 1 from private.oauth_client_registry as client
       where client.client_id = v_client_id and client.client_kind = 'cli' and client.enabled
     ) or (
       select array_agg(g.capability_id order by g.capability_id)
       from private.oauth_client_capability_grants as g
       where g.client_id = v_client_id and g.allowed
     ) is distinct from v_after or (
       select count(*) = 1 and bool_and(
         audit.action = 'replace'
         and audit.before_state -> 'capabilities' = to_jsonb(v_before)
         and audit.after_state -> 'capabilities' = to_jsonb(v_after)
       )
       from private.oauth_client_registry_audit as audit
       where audit.client_id = v_client_id and audit.id > v_audit_before
     ) is not true then
    raise exception 'Official CLI grant or audit readback failed for %', v_capability;
  end if;
end;
$authorize_read$;

notify pgrst, 'reload schema';

commit;
