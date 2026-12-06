-- Database #1036:
--   P1: atomic guarded batch draft save RPC (api.cmd_dataset_save_draft_batch)
--   P2: read-only service pgmq backlog and dead-letter summary RPC (api.svc_pgmq_queue_backlog_summary)
begin;

CREATE OR REPLACE FUNCTION "api"."cmd_dataset_save_draft_batch"("p_items" "jsonb", "p_audit" "jsonb" DEFAULT '{}'::"jsonb") RETURNS "jsonb"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    SET "lock_timeout" TO '5s'
    SET "statement_timeout" TO '30s'
    AS $_$
declare
  v_actor uuid := auth.uid();
  v_batch_size integer;
  v_base_audit jsonb;
  v_item record;
  v_item_result jsonb;
  v_results jsonb := '[]'::jsonb;
  v_count integer := 0;
  v_failure jsonb;
  v_err_message text;
  v_err_detail text;
begin
  if v_actor is null then
    return pg_catalog.jsonb_build_object(
      'ok', false,
      'code', 'AUTH_REQUIRED',
      'status', 401,
      'message', 'Authentication required'
    );
  end if;

  if p_audit is not null and pg_catalog.jsonb_typeof(p_audit) <> 'object' then
    return pg_catalog.jsonb_build_object(
      'ok', false,
      'code', 'INVALID_PAYLOAD',
      'status', 400,
      'message', 'p_audit must be a JSON object when provided'
    );
  end if;

  if p_items is null or pg_catalog.jsonb_typeof(p_items) <> 'array' then
    return pg_catalog.jsonb_build_object(
      'ok', false,
      'code', 'INVALID_PAYLOAD',
      'status', 400,
      'message', 'p_items must be a JSON array'
    );
  end if;

  v_batch_size := pg_catalog.jsonb_array_length(p_items);
  if v_batch_size < 1 or v_batch_size > 25 then
    return pg_catalog.jsonb_build_object(
      'ok', false,
      'code', 'INVALID_PAYLOAD',
      'status', 400,
      'message', 'p_items must contain between 1 and 25 items'
    );
  end if;

  if exists (
    select 1
    from pg_catalog.jsonb_array_elements(p_items) as elem(v)
    where case
      when pg_catalog.jsonb_typeof(elem.v) is distinct from 'object' then true
      else (elem.v - array[
             'table',
             'id',
             'version',
             'jsonOrdered',
             'expectedJsonOrdered',
             'modelId',
             'modelVersion',
             'ruleVerification'
           ]::text[]) <> '{}'::jsonb
        or pg_catalog.jsonb_typeof(elem.v -> 'table') is distinct from 'string'
        or (elem.v ->> 'table') not in (
             'contacts',
             'sources',
             'unitgroups',
             'flowproperties',
             'flows',
             'processes'
           )
        or pg_catalog.jsonb_typeof(elem.v -> 'id') is distinct from 'string'
        or not ((elem.v ->> 'id') ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$')
        or pg_catalog.jsonb_typeof(elem.v -> 'version') is distinct from 'string'
        or not ((elem.v ->> 'version') ~ '^\d{2}\.\d{2}\.\d{3}$')
        or pg_catalog.jsonb_typeof(elem.v -> 'jsonOrdered') is distinct from 'object'
        or pg_catalog.jsonb_typeof(elem.v -> 'expectedJsonOrdered') is distinct from 'object'
        or (
             elem.v ? 'modelId'
             and pg_catalog.jsonb_typeof(elem.v -> 'modelId') <> 'null'
             and (
               pg_catalog.jsonb_typeof(elem.v -> 'modelId') is distinct from 'string'
               or not ((elem.v ->> 'modelId') ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$')
             )
           )
        or (
             elem.v ? 'modelVersion'
             and pg_catalog.jsonb_typeof(elem.v -> 'modelVersion') <> 'null'
             and (
               pg_catalog.jsonb_typeof(elem.v -> 'modelVersion') is distinct from 'string'
               or not ((elem.v ->> 'modelVersion') ~ '^\d{2}\.\d{2}\.\d{3}$')
             )
           )
        or (
             elem.v ? 'ruleVerification'
             and pg_catalog.jsonb_typeof(elem.v -> 'ruleVerification') <> 'null'
             and pg_catalog.jsonb_typeof(elem.v -> 'ruleVerification') is distinct from 'boolean'
           )
    end
  ) then
    return pg_catalog.jsonb_build_object(
      'ok', false,
      'code', 'INVALID_PAYLOAD',
      'status', 400,
      'message', 'Each item must be a valid object with allowed keys, supported table, UUID id, NN.NN.NNN version, jsonOrdered object, and expectedJsonOrdered object'
    );
  end if;

  if exists (
    select 1
    from pg_catalog.jsonb_array_elements(p_items) as elem(v)
    group by
      elem.v ->> 'table',
      (elem.v ->> 'id')::uuid,
      elem.v ->> 'version'
    having pg_catalog.count(*) > 1
  ) then
    return pg_catalog.jsonb_build_object(
      'ok', false,
      'code', 'INVALID_PAYLOAD',
      'status', 400,
      'message', 'Batch items must not contain duplicate (table, id, version) entries'
    );
  end if;

  v_base_audit := coalesce(p_audit, '{}'::jsonb);

  begin
    for v_item in
      select
        (elem.ord - 1)::integer as item_index,
        elem.v ->> 'table' as item_table,
        (elem.v ->> 'id')::uuid as item_id,
        elem.v ->> 'version' as item_version,
        elem.v -> 'jsonOrdered' as item_json_ordered,
        elem.v -> 'expectedJsonOrdered' as item_expected_json_ordered,
        case
          when elem.v ? 'modelId' and pg_catalog.jsonb_typeof(elem.v -> 'modelId') = 'string'
            then (elem.v ->> 'modelId')::uuid
          else null::uuid
        end as item_model_id,
        case
          when elem.v ? 'modelVersion' and pg_catalog.jsonb_typeof(elem.v -> 'modelVersion') = 'string'
            then elem.v ->> 'modelVersion'
          else null::text
        end as item_model_version,
        case
          when elem.v ? 'ruleVerification' and pg_catalog.jsonb_typeof(elem.v -> 'ruleVerification') = 'boolean'
            then (elem.v ->> 'ruleVerification')::boolean
          else null::boolean
        end as item_rule_verification
      from pg_catalog.jsonb_array_elements(p_items) with ordinality as elem(v, ord)
      order by
        elem.v ->> 'table',
        (elem.v ->> 'id')::uuid,
        elem.v ->> 'version'
    loop
      v_item_result := api.cmd_dataset_save_draft_guarded(
        p_table => v_item.item_table,
        p_id => v_item.item_id,
        p_version => v_item.item_version,
        p_json_ordered => v_item.item_json_ordered,
        p_expected_json_ordered => v_item.item_expected_json_ordered,
        p_model_id => v_item.item_model_id,
        p_rule_verification => v_item.item_rule_verification,
        p_audit => v_base_audit || pg_catalog.jsonb_build_object(
          'batch', true,
          'batchSize', v_batch_size,
          'batchItemIndex', v_item.item_index
        ),
        p_model_version => v_item.item_model_version
      );

      if coalesce((v_item_result ->> 'ok')::boolean, false) is not true then
        v_failure := pg_catalog.jsonb_build_object(
          'ok', false,
          'code', coalesce(v_item_result ->> 'code', 'BATCH_ITEM_FAILED'),
          'status', coalesce((v_item_result ->> 'status')::integer, 400),
          'message', coalesce(v_item_result ->> 'message', 'Batch item failed'),
          'details', coalesce(
            case
              when pg_catalog.jsonb_typeof(v_item_result -> 'details') = 'object'
                then v_item_result -> 'details'
              else null
            end,
            '{}'::jsonb
          ) || pg_catalog.jsonb_build_object(
            'failedItemIndex', v_item.item_index,
            'table', v_item.item_table,
            'id', v_item.item_id,
            'version', v_item.item_version
          )
        );
        raise exception using
          errcode = 'P0001',
          message = 'DATASET_SAVE_DRAFT_BATCH_ROLLBACK',
          detail = v_failure::text;
      end if;

      v_count := v_count + 1;
      v_results := v_results || pg_catalog.jsonb_build_array(
        pg_catalog.jsonb_build_object(
          'index', v_item.item_index,
          'table', v_item.item_table,
          'id', v_item.item_id,
          'version', v_item.item_version,
          'data', v_item_result -> 'data'
        )
      );
    end loop;
  exception
    when sqlstate 'P0001' then
      get stacked diagnostics
        v_err_message = message_text,
        v_err_detail = pg_exception_detail;
      if v_err_message = 'DATASET_SAVE_DRAFT_BATCH_ROLLBACK'
         and v_err_detail is not null then
        return v_err_detail::jsonb;
      end if;
      raise;
  end;

  return pg_catalog.jsonb_build_object(
    'ok', true,
    'data', pg_catalog.jsonb_build_object(
      'count', v_count,
      'items', v_results
    )
  );
end;
$_$;

ALTER FUNCTION "api"."cmd_dataset_save_draft_batch"("p_items" "jsonb", "p_audit" "jsonb") OWNER TO "postgres";

REVOKE ALL ON FUNCTION "api"."cmd_dataset_save_draft_batch"("p_items" "jsonb", "p_audit" "jsonb") FROM PUBLIC, "anon", "authenticated", "service_role";

GRANT EXECUTE ON FUNCTION "api"."cmd_dataset_save_draft_batch"("p_items" "jsonb", "p_audit" "jsonb") TO "authenticated";

INSERT INTO private.api_capability_grants (
  routine_identity,
  capability_id,
  allow_anon,
  allow_authenticated,
  allow_service_role
)
VALUES (
  'api.cmd_dataset_save_draft_batch(jsonb, jsonb)',
  'DB-CORE-WRITE-01',
  false,
  true,
  false
)
ON CONFLICT (routine_identity) DO UPDATE
SET capability_id = excluded.capability_id,
    allow_anon = excluded.allow_anon,
    allow_authenticated = excluded.allow_authenticated,
    allow_service_role = excluded.allow_service_role;

CREATE OR REPLACE FUNCTION "api"."svc_pgmq_queue_backlog_summary"() RETURNS "jsonb"
    LANGUAGE "plpgsql" STABLE SECURITY DEFINER
    SET "search_path" TO ''
    SET "statement_timeout" TO '10s'
    AS $$
declare
  v_observed_at timestamp with time zone := pg_catalog.now();
  v_queue_name text;
  v_queue_regclass regclass;
  v_total_messages bigint;
  v_unread_messages bigint;
  v_oldest_enqueued_at timestamp with time zone;
  v_oldest_age_seconds double precision;
  v_queues jsonb := '{}'::jsonb;
  v_extraction_failure_count bigint := 0;
  v_embedding_failure_count bigint := 0;
begin
  foreach v_queue_name in array array[
    'dataset_extraction_jobs',
    'embedding_jobs',
    'webhook_jobs'
  ]::text[]
  loop
    v_queue_regclass := pg_catalog.to_regclass(
      pg_catalog.format('pgmq.%I', 'q_' || v_queue_name)
    );

    if v_queue_regclass is null then
      v_queues := v_queues || pg_catalog.jsonb_build_object(
        v_queue_name,
        pg_catalog.jsonb_build_object(
          'exists', false,
          'total_messages', 0,
          'unread_messages', 0,
          'oldest_enqueued_at', null,
          'oldest_age_seconds', null
        )
      );
    else
      execute pg_catalog.format(
        'select
           pg_catalog.count(*)::bigint,
           pg_catalog.count(*) filter (where read_ct = 0)::bigint,
           pg_catalog.min(enqueued_at)
         from pgmq.%I',
        'q_' || v_queue_name
      )
        into v_total_messages, v_unread_messages, v_oldest_enqueued_at;

      if v_oldest_enqueued_at is not null then
        v_oldest_age_seconds := greatest(
          0::double precision,
          extract(epoch from (v_observed_at - v_oldest_enqueued_at))::double precision
        );
      else
        v_oldest_age_seconds := null;
      end if;

      v_queues := v_queues || pg_catalog.jsonb_build_object(
        v_queue_name,
        pg_catalog.jsonb_build_object(
          'exists', true,
          'total_messages', coalesce(v_total_messages, 0),
          'unread_messages', coalesce(v_unread_messages, 0),
          'oldest_enqueued_at', case
            when v_oldest_enqueued_at is not null
              then pg_catalog.to_char(
                v_oldest_enqueued_at at time zone 'UTC',
                'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'
              )
            else null
          end,
          'oldest_age_seconds', v_oldest_age_seconds
        )
      );
    end if;
  end loop;

  if pg_catalog.to_regclass('util.dataset_extraction_job_failures') is not null then
    execute 'select pg_catalog.count(*)::bigint from util.dataset_extraction_job_failures'
      into v_extraction_failure_count;
  end if;

  if pg_catalog.to_regclass('util.embedding_job_failures') is not null then
    execute 'select pg_catalog.count(*)::bigint from util.embedding_job_failures'
      into v_embedding_failure_count;
  end if;

  return pg_catalog.jsonb_build_object(
    'observed_at_utc', pg_catalog.to_char(
      v_observed_at at time zone 'UTC',
      'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'
    ),
    'queues', v_queues,
    'failures', pg_catalog.jsonb_build_object(
      'dataset_extraction_job_failures', coalesce(v_extraction_failure_count, 0),
      'embedding_job_failures', coalesce(v_embedding_failure_count, 0)
    )
  );
end;
$$;

ALTER FUNCTION "api"."svc_pgmq_queue_backlog_summary"() OWNER TO "postgres";

REVOKE ALL ON FUNCTION "api"."svc_pgmq_queue_backlog_summary"() FROM PUBLIC, "anon", "authenticated", "service_role";

GRANT EXECUTE ON FUNCTION "api"."svc_pgmq_queue_backlog_summary"() TO "service_role";

INSERT INTO private.api_capability_grants (
  routine_identity,
  capability_id,
  allow_anon,
  allow_authenticated,
  allow_service_role
)
VALUES (
  'api.svc_pgmq_queue_backlog_summary()',
  'DB-VERIFY-01',
  false,
  false,
  true
)
ON CONFLICT (routine_identity) DO UPDATE
SET capability_id = excluded.capability_id,
    allow_anon = excluded.allow_anon,
    allow_authenticated = excluded.allow_authenticated,
    allow_service_role = excluded.allow_service_role;

do $verify_issue_1036_rpcs$
declare
  v_batch regprocedure := 'api.cmd_dataset_save_draft_batch(jsonb,jsonb)'::regprocedure;
  v_pgmq regprocedure := 'api.svc_pgmq_queue_backlog_summary()'::regprocedure;
begin
  if (
    select not (
      routine.proowner = 'postgres'::regrole
      and routine.prosecdef
      and routine.prorettype = 'pg_catalog.jsonb'::regtype
      and coalesce(routine.proconfig, '{}'::text[]) @> array[
        'search_path=""',
        'lock_timeout=5s',
        'statement_timeout=30s'
      ]::text[]
    )
    from pg_catalog.pg_proc as routine
    where routine.oid = v_batch
  ) is not false
  or (
    select not (
      routine.proowner = 'postgres'::regrole
      and routine.prosecdef
      and routine.provolatile = 's'
      and routine.prorettype = 'pg_catalog.jsonb'::regtype
      and coalesce(routine.proconfig, '{}'::text[]) @> array[
        'search_path=""',
        'statement_timeout=10s'
      ]::text[]
    )
    from pg_catalog.pg_proc as routine
    where routine.oid = v_pgmq
  ) is not false
  or (
    select pg_catalog.count(*)
    from private.api_capability_grants as manifest
    where manifest.routine_identity = 'api.cmd_dataset_save_draft_batch(jsonb, jsonb)'
      and manifest.capability_id = 'DB-CORE-WRITE-01'
      and not manifest.allow_anon
      and manifest.allow_authenticated
      and not manifest.allow_service_role
  ) <> 1
  or (
    select pg_catalog.count(*)
    from private.api_capability_grants as manifest
    where manifest.routine_identity = 'api.svc_pgmq_queue_backlog_summary()'
      and manifest.capability_id = 'DB-VERIFY-01'
      and not manifest.allow_anon
      and not manifest.allow_authenticated
      and manifest.allow_service_role
  ) <> 1
  or not pg_catalog.has_function_privilege('authenticated', v_batch, 'EXECUTE')
  or pg_catalog.has_function_privilege('anon', v_batch, 'EXECUTE')
  or pg_catalog.has_function_privilege('service_role', v_batch, 'EXECUTE')
  or not pg_catalog.has_function_privilege('service_role', v_pgmq, 'EXECUTE')
  or pg_catalog.has_function_privilege('anon', v_pgmq, 'EXECUTE')
  or pg_catalog.has_function_privilege('authenticated', v_pgmq, 'EXECUTE')
  or exists (
    select 1
    from pg_catalog.pg_proc as routine
    cross join lateral pg_catalog.aclexplode(
      coalesce(routine.proacl, pg_catalog.acldefault('f', routine.proowner))
    ) as acl
    where routine.oid in (v_batch::oid, v_pgmq::oid)
      and acl.grantee = 0
      and acl.privilege_type = 'EXECUTE'
  ) then
    raise exception using
      errcode = '55000',
      message = 'Database #1036 RPC contract verification failed';
  end if;
end
$verify_issue_1036_rpcs$;

NOTIFY pgrst, 'reload schema';

commit;
