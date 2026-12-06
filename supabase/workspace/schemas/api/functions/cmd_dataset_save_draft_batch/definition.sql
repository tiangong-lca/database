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

REVOKE ALL ON FUNCTION "api"."cmd_dataset_save_draft_batch"("p_items" "jsonb", "p_audit" "jsonb") FROM PUBLIC;

GRANT ALL ON FUNCTION "api"."cmd_dataset_save_draft_batch"("p_items" "jsonb", "p_audit" "jsonb") TO "authenticated";
