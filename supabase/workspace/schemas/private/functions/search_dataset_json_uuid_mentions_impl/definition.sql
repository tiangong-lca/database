CREATE OR REPLACE FUNCTION "private"."search_dataset_json_uuid_mentions_impl"("p_uuid" "uuid", "p_source_entity_kinds" "text"[] DEFAULT NULL::"text"[], "p_data_source" "text" DEFAULT 'tg'::"text", "p_this_user_id" "text" DEFAULT ''::"text", "p_team_id_filter" "uuid" DEFAULT NULL::"uuid", "p_state_code_filter" integer DEFAULT NULL::integer, "p_limit" integer DEFAULT 20) RETURNS TABLE("rank" bigint, "source_entity_kind" "text", "source_id" "uuid", "source_version" character, "source_name" "text", "source_modified_at" timestamp with time zone, "source_team_id" "uuid", "source_json" "jsonb", "matched_by" "text", "matched_entity_table" "text")
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'private', 'api', 'public', 'util', 'extensions', 'extensions', 'pg_temp'
    SET "statement_timeout" TO '20s'
    AS $_$
declare
  normalized_data_source text;
  effective_user_id uuid;
  can_read_team_filter boolean;
  normalized_limit integer;
  per_entity_limit integer;
  uuid_pattern text;
  normalized_source_entity_kinds text[];
  branches text[] := array[]::text[];
  hydrate_joins text := '';
  json_coalesce_parts text[] := array[]::text[];
  entry record;
  vis_where text;
  v_sql text;
begin
  normalized_data_source := coalesce(nullif(lower(btrim(p_data_source)), ''), 'tg');
  effective_user_id := private.dataset_search_effective_user_id(p_this_user_id);
  can_read_team_filter := private.dataset_search_can_read_team_filter(p_team_id_filter, effective_user_id);
  normalized_limit := least(greatest(coalesce(p_limit, 20), 1), 50);
  per_entity_limit := normalized_limit;
  uuid_pattern := '%' || p_uuid::text || '%';

  if p_source_entity_kinds is not null then
    select array_agg(distinct normalized_kind order by normalized_kind)
    into normalized_source_entity_kinds
    from (
      select case lower(btrim(kind))
        when 'flow' then 'flow'
        when 'flows' then 'flow'
        when 'process' then 'process'
        when 'processes' then 'process'
        when 'lifecyclemodel' then 'lifecyclemodel'
        when 'lifecyclemodels' then 'lifecyclemodel'
        when 'model' then 'lifecyclemodel'
        when 'models' then 'lifecyclemodel'
        when 'source' then 'source'
        when 'sources' then 'source'
        when 'contact' then 'contact'
        when 'contacts' then 'contact'
        when 'unitgroup' then 'unitgroup'
        when 'unitgroups' then 'unitgroup'
        when 'flowproperty' then 'flowproperty'
        when 'flowproperties' then 'flowproperty'
        else null
      end as normalized_kind
      from unnest(p_source_entity_kinds) as requested(kind)
    ) normalized
    where normalized_kind is not null;

    if coalesce(array_length(normalized_source_entity_kinds, 1), 0) = 0 then
      return;
    end if;
  end if;

  if normalized_data_source = 'ex' and (select auth.uid()) is null then
    return;
  elsif normalized_data_source = 'my' and effective_user_id is null then
    return;
  elsif normalized_data_source = 'te' and (p_team_id_filter is null or not can_read_team_filter) then
    return;
  elsif normalized_data_source not in ('tg', 'ex', 'co', 'my', 'te') then
    return;
  end if;

  for entry in
    select t.kind, t.table_name, t.alias_name, t.entity_rank
    from (values
      ('process', 'processes', 'h_process', 10),
      ('flow', 'flows', 'h_flow', 20),
      ('lifecyclemodel', 'lifecyclemodels', 'h_lifecyclemodel', 30),
      ('source', 'sources', 'h_source', 40),
      ('contact', 'contacts', 'h_contact', 50),
      ('unitgroup', 'unitgroups', 'h_unitgroup', 60),
      ('flowproperty', 'flowproperties', 'h_flowproperty', 70)
    ) t(kind, table_name, alias_name, entity_rank)
    where normalized_source_entity_kinds is null or t.kind = any(normalized_source_entity_kinds)
    order by t.entity_rank
  loop
    vis_where := case normalized_data_source
      when 'tg' then 'd.state_code = 100 and ($3 is null or d.team_id = $3)'
      when 'ex' then 'd.state_code = -1 and (select auth.uid()) is not null and ($3 is null or d.team_id = $3)'
      when 'co' then 'd.state_code = 200 and ($3 is null or d.team_id = $3)'
      when 'my' then
        case when entry.kind = 'process'
          then 'd.user_id = $2 and ($4 is null or d.state_code = $4) and d.state_code is distinct from 120'
          else 'd.user_id = $2 and ($4 is null or d.state_code = $4)'
        end
      when 'te' then
        case when entry.kind = 'process'
          then '$5 and d.team_id = $3 and ($4 is null or d.state_code = $4) and d.state_code is distinct from 120'
          else '$5 and d.team_id = $3 and ($4 is null or d.state_code = $4)'
        end
    end;

    branches := branches || array[format($branch$
      (select
         %1$s::integer as entity_rank,
         %2$L::text as source_entity_kind,
         latest.id as source_id,
         latest.version as source_version,
         latest.modified_at as source_modified_at,
         latest.team_id as source_team_id
       from (
         select distinct on (d.id) d.id, d.version, d.modified_at, d.team_id
         from public.%3$I d
         where %4$s
         order by d.id, d.version desc, d.modified_at desc
         offset 0
       ) latest
       join public.%3$I src
         on src.id = latest.id
        and src.version = latest.version
       where src.json::text ilike $6
       order by latest.modified_at desc nulls last, latest.id
       limit $8)
    $branch$, entry.entity_rank, entry.kind, entry.table_name, vis_where)];

    hydrate_joins := hydrate_joins || format(
      ' left join public.%1$I %2$I on paged.source_entity_kind = %3$L and %2$I.id = paged.source_id and %2$I.version = paged.source_version',
      entry.table_name, entry.alias_name, entry.kind
    );
    json_coalesce_parts := array_append(json_coalesce_parts, format('%I.json', entry.alias_name));
  end loop;

  if coalesce(array_length(branches, 1), 0) = 0 then
    return;
  end if;

  v_sql := format($sql$
    with matched_rows as (
      %1$s
    ),
    paged as materialized (
      select
        row_number() over (
          order by entity_rank, source_modified_at desc nulls last, source_entity_kind, source_id
        )::bigint as rank,
        source_entity_kind,
        source_id,
        source_version,
        source_modified_at,
        source_team_id
      from matched_rows
      order by entity_rank, source_modified_at desc nulls last, source_entity_kind, source_id
      limit $7
    )
    select
      paged.rank,
      paged.source_entity_kind,
      paged.source_id,
      paged.source_version,
      private.dataset_json_display_name(paged.source_entity_kind, coalesce(%3$s)) as source_name,
      paged.source_modified_at,
      paged.source_team_id,
      coalesce(%3$s) as source_json,
      'json_uuid_scan'::text as matched_by,
      case paged.source_entity_kind
        when 'process' then 'public.processes'
        when 'flow' then 'public.flows'
        when 'lifecyclemodel' then 'public.lifecyclemodels'
        when 'source' then 'public.sources'
        when 'contact' then 'public.contacts'
        when 'unitgroup' then 'public.unitgroups'
        else 'public.flowproperties'
      end as matched_entity_table
    from paged
    %2$s
    order by paged.rank
  $sql$, array_to_string(branches, E'\nunion all\n'), hydrate_joins, array_to_string(json_coalesce_parts, ', '));

  return query execute v_sql
    using normalized_data_source, effective_user_id, p_team_id_filter, p_state_code_filter,
          can_read_team_filter, uuid_pattern, normalized_limit, per_entity_limit;
end;
$_$;

ALTER FUNCTION "private"."search_dataset_json_uuid_mentions_impl"("p_uuid" "uuid", "p_source_entity_kinds" "text"[], "p_data_source" "text", "p_this_user_id" "text", "p_team_id_filter" "uuid", "p_state_code_filter" integer, "p_limit" integer) OWNER TO "postgres";

REVOKE ALL ON FUNCTION "private"."search_dataset_json_uuid_mentions_impl"("p_uuid" "uuid", "p_source_entity_kinds" "text"[], "p_data_source" "text", "p_this_user_id" "text", "p_team_id_filter" "uuid", "p_state_code_filter" integer, "p_limit" integer) FROM PUBLIC;

GRANT ALL ON FUNCTION "private"."search_dataset_json_uuid_mentions_impl"("p_uuid" "uuid", "p_source_entity_kinds" "text"[], "p_data_source" "text", "p_this_user_id" "text", "p_team_id_filter" "uuid", "p_state_code_filter" integer, "p_limit" integer) TO "service_role";

GRANT ALL ON FUNCTION "private"."search_dataset_json_uuid_mentions_impl"("p_uuid" "uuid", "p_source_entity_kinds" "text"[], "p_data_source" "text", "p_this_user_id" "text", "p_team_id_filter" "uuid", "p_state_code_filter" integer, "p_limit" integer) TO "api_internal_executor";
