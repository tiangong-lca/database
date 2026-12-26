begin;

lock table private.api_capability_grants in share row exclusive mode;
lock table private.api_route_capability_aliases in share row exclusive mode;

-- Replace the signature atomically. Existing two- and three-argument calls
-- resolve through defaults without an ambiguous PostgREST overload.
drop function api.cmd_review_save_comment_draft(uuid, jsonb, jsonb);

create function api.cmd_review_save_comment_draft(
  p_review_id uuid,
  p_json jsonb,
  p_audit jsonb default '{}'::jsonb,
  p_expected_revision_checksum text default null
)
returns jsonb
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_actor uuid := auth.uid();
  v_review private.reviews%rowtype;
  v_comment private.comments%rowtype;
  v_comment_json jsonb := coalesce(p_json, '{}'::jsonb);
  v_review_json jsonb;
  v_previous_comment_state integer;
  v_expected_checksum text := nullif(pg_catalog.btrim(p_expected_revision_checksum), '');
  v_has_cmd boolean := private.oauth_client_has_capability('NX-CMD-01');
begin
  if v_actor is null then
    return pg_catalog.jsonb_build_object('ok', false, 'code', 'AUTH_REQUIRED', 'status', 401, 'message', 'Authentication required');
  end if;
  if not v_has_cmd and not private.oauth_client_has_capability('CLI-REVIEW-DRAFT-01') then
    raise insufficient_privilege using message = 'OAuth client is not authorized for this API route';
  end if;
  if v_expected_checksum is not null and v_expected_checksum !~ '^[0-9a-fA-F]{64}$' then
    return pg_catalog.jsonb_build_object(
      'ok', false, 'code', 'INVALID_REVISION_CHECKSUM', 'status', 400,
      'message', 'Expected revision checksum must contain 64 hexadecimal characters'
    );
  end if;
  if coalesce(pg_catalog.jsonb_typeof(v_comment_json), 'null') <> 'object' then
    return pg_catalog.jsonb_build_object('ok', false, 'code', 'INVALID_COMMENT_JSON', 'status', 400, 'message', 'comment json must be an object');
  end if;

  select review_row.* into v_review
  from private.reviews as review_row
  where review_row.id = p_review_id
  for update;

  if not found then
    return pg_catalog.jsonb_build_object('ok', false, 'code', 'REVIEW_NOT_FOUND', 'status', 404, 'message', 'Review not found');
  end if;
  if v_review.state_code is distinct from 1 then
    return pg_catalog.jsonb_build_object(
      'ok', false,
      'code', 'INVALID_REVIEW_STATE',
      'status', 409,
      'message', 'Review comments can only be edited before finalization',
      'details', pg_catalog.jsonb_build_object('state_code', v_review.state_code)
    );
  end if;
  if not api.cmd_review_json_array(v_review.reviewer_id)
    @> pg_catalog.jsonb_build_array(pg_catalog.to_jsonb(v_actor::text)) then
    return pg_catalog.jsonb_build_object('ok', false, 'code', 'REVIEWER_REQUIRED', 'status', 403, 'message', 'Only assigned reviewers can edit review comments');
  end if;

  -- Compare the locked revision only after establishing assignment. A
  -- mismatch must not disclose the current checksum to an unrelated actor.
  if v_expected_checksum is not null
     and pg_catalog.lower(coalesce(v_review.submitted_revision_checksum, '')) <> pg_catalog.lower(v_expected_checksum) then
    return pg_catalog.jsonb_build_object(
      'ok', false, 'code', 'REVIEW_REVISION_MISMATCH', 'status', 409,
      'message', 'The submitted review revision has changed',
      'details', pg_catalog.jsonb_build_object(
        'expected_revision_checksum', v_expected_checksum,
        'current_revision_checksum', v_review.submitted_revision_checksum
      )
    );
  end if;

  select comment_row.* into v_comment
  from private.comments as comment_row
  where comment_row.review_id = p_review_id and comment_row.reviewer_id = v_actor
  for update;

  if found then
    if not v_has_cmd then
      -- The legacy column is nullable. Only an explicit pending state is editable.
      if v_comment.state_code is distinct from 0 then
        return pg_catalog.jsonb_build_object(
          'ok', false, 'code', 'REVIEW_COMMENT_ALREADY_SUBMITTED', 'status', 409,
          'message', 'Submitted reviewer opinion cannot be overwritten via draft capability',
          'details', pg_catalog.jsonb_build_object('state_code', v_comment.state_code)
        );
      end if;
    elsif v_comment.state_code not in (0, 1, -3) then
      return pg_catalog.jsonb_build_object(
        'ok', false, 'code', 'INVALID_COMMENT_STATE', 'status', 409,
        'message', 'This reviewer comment can no longer be edited',
        'details', pg_catalog.jsonb_build_object('state_code', v_comment.state_code)
      );
    end if;
  end if;

  v_previous_comment_state := v_comment.state_code;
  if v_comment.review_id is null then
    insert into private.comments (review_id, reviewer_id, json, state_code)
    values (p_review_id, v_actor, v_comment_json::json, 0)
    returning * into v_comment;
  else
    update private.comments
    set json = v_comment_json::json,
        state_code = 0,
        modified_at = pg_catalog.now()
    where review_id = p_review_id and reviewer_id = v_actor
    returning * into v_comment;
  end if;

  v_review_json := api.cmd_review_append_log(
    coalesce(v_review.json, '{}'::jsonb),
    'submit_comments_temporary',
    v_actor,
    pg_catalog.jsonb_build_object(
      'reviewer_id', v_actor,
      'previous_comment_state_code', v_previous_comment_state,
      'comment_state_code', 0
    )
  );
  update private.reviews
  set json = v_review_json, modified_at = pg_catalog.now()
  where id = p_review_id
  returning * into v_review;

  insert into private.command_audit_log (
    command, actor_user_id, target_table, target_id, payload
  ) values (
    'cmd_review_save_comment_draft', v_actor, 'reviews', p_review_id,
    coalesce(p_audit, '{}'::jsonb) || pg_catalog.jsonb_build_object(
      'reviewer_id', v_actor,
      'previous_comment_state_code', v_previous_comment_state,
      'comment_state_code', 0
    )
  );

  return pg_catalog.jsonb_build_object(
    'ok', true,
    'data', pg_catalog.jsonb_build_object(
      'review', pg_catalog.to_jsonb(v_review),
      'comment', pg_catalog.to_jsonb(v_comment)
    )
  );
end;
$function$;

alter function api.cmd_review_save_comment_draft(uuid, jsonb, jsonb, text) owner to postgres;
revoke all on function api.cmd_review_save_comment_draft(uuid, jsonb, jsonb, text) from public, anon, service_role;
grant execute on function api.cmd_review_save_comment_draft(uuid, jsonb, jsonb, text) to authenticated, api_internal_executor;

comment on function api.cmd_review_save_comment_draft(uuid, jsonb, jsonb, text) is
  'Save an assigned active review draft with optional revision matching. Only first-party or NX-CMD-01 sessions may reopen submitted opinions.';

-- Restore the canonical NX-CMD-01 capability if persistent Dev still carried
-- the legacy CLI-RPC-01 backfill from 20260831120000, matching 20260831130000.
update private.api_capability_grants
set
  routine_identity = 'api.cmd_review_save_comment_draft(uuid, jsonb, jsonb, text)',
  capability_id = 'NX-CMD-01'
where pg_catalog.replace(routine_identity, ' ', '') = 'api.cmd_review_save_comment_draft(uuid,jsonb,jsonb)'
  and capability_id in ('NX-CMD-01', 'CLI-RPC-01')
  and allow_authenticated and not allow_anon and not allow_service_role;

insert into private.api_route_capability_aliases (route_name, capability_id)
values ('cmd_review_save_comment_draft', 'CLI-REVIEW-DRAFT-01');

-- Match one enabled client across both exact predecessor classes. Never
-- identify a deployment by client ID, or infer authority from a subset.
do $authorize_draft$
declare
  v_capability constant text := 'CLI-REVIEW-DRAFT-01';
  v_production_before constant text[] := array[
    'CLI-ALIAS-02', 'CLI-REVIEW-AUTHOR-01', 'CLI-REVIEW-READ-01', 'CLI-RPC-01',
    'DB-CORE-READ-01', 'DB-CORE-WRITE-01', 'EDGE-BUNDLE-01', 'NX-CORE-02'
  ];
  v_dev_before constant text[] := array[
    'CLI-REVIEW-AUTHOR-01', 'CLI-REVIEW-READ-01', 'CLI-RPC-01', 'DB-CORE-READ-01', 'DB-CORE-WRITE-01'
  ];
  v_before text[];
  v_after text[];
  v_match_count bigint;
  v_client_id text;
  v_audit_before bigint;
  v_result jsonb;
begin
  if not exists (
    select 1
    from private.api_capability_grants as manifest
    join pg_catalog.pg_proc as routine
      on routine.oid = 'api.cmd_review_save_comment_draft(uuid,jsonb,jsonb,text)'::regprocedure
    where manifest.routine_identity = format(
      'api.%I(%s)', routine.proname, pg_catalog.oidvectortypes(routine.proargtypes)
    )
      and manifest.capability_id = 'NX-CMD-01'
      and manifest.allow_authenticated and not manifest.allow_anon and not manifest.allow_service_role
      and has_function_privilege('authenticated', routine.oid, 'EXECUTE')
      and not has_function_privilege('anon', routine.oid, 'EXECUTE')
      and not has_function_privilege('service_role', routine.oid, 'EXECUTE')
  ) or (
    select count(*) from pg_catalog.pg_proc
    where pronamespace = 'api'::regnamespace and proname = 'cmd_review_save_comment_draft'
  ) <> 1 or exists (
    select 1 from private.api_capability_grants
    where capability_id = v_capability or routine_identity = 'api.cmd_review_save_comment_draft(uuid, jsonb, jsonb)'
  ) or exists (
    select 1 from private.api_route_capability_aliases
    where capability_id = v_capability and route_name <> 'cmd_review_save_comment_draft'
  ) then
    raise exception 'Review draft capability must alias only the exact NX-CMD-01 draft route';
  end if;

  -- Run this even on fresh databases, before the zero-client return.
  if exists (
    select 1
    from (
      select split_part(split_part(routine_identity, '(', 1), '.', 2) as route_name, capability_id
      from private.api_capability_grants
      union all
      select route_name, capability_id from private.api_route_capability_aliases
    ) as routes
    where routes.capability_id in ('CLI-REVIEW-READ-01', 'CLI-REVIEW-DRAFT-01', 'CLI-REVIEW-AUTHOR-01')
      and routes.route_name in (
        'cmd_review_save_assignment_draft', 'cmd_review_finalize_approve', 'cmd_review_finalize_reject',
        'cmd_review_assign_reviewers', 'cmd_review_revoke_reviewer', 'cmd_reviewer_submit_decision',
        'cmd_review_submit_comment', 'cmd_simple_review_submit_decision', 'cmd_review_quality_diagnostic_start',
        'cmd_review_contact_activate', 'cmd_system_change_member_role'
      )
  ) then
    raise exception 'A restricted review command is mapped to a Review CLI capability';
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
$authorize_draft$;

notify pgrst, 'reload schema';

commit;
