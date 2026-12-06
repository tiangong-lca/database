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

REVOKE ALL ON FUNCTION "api"."svc_pgmq_queue_backlog_summary"() FROM PUBLIC;

GRANT ALL ON FUNCTION "api"."svc_pgmq_queue_backlog_summary"() TO "service_role";
