CREATE OR REPLACE FUNCTION "api"."search_dataset_uuid_mentions_page"("p_dataset_kind" "text", "p_uuid" "uuid", "p_data_source" "text" DEFAULT 'tg'::"text", "p_filter_condition" "jsonb" DEFAULT '{}'::"jsonb", "p_state_code" integer DEFAULT NULL::integer, "p_team_id" "uuid" DEFAULT NULL::"uuid", "p_page_size" integer DEFAULT 50, "p_page_current" integer DEFAULT 1, "p_sort_by" "text" DEFAULT 'modified_at'::"text", "p_sort_direction" "text" DEFAULT 'desc'::"text", "p_owner_draft_only" boolean DEFAULT false, "p_version_scope" "text" DEFAULT 'latest'::"text") RETURNS TABLE("rank" bigint, "source_entity_kind" "text", "source_id" "uuid", "source_version" character, "source_name" "text", "source_modified_at" timestamp with time zone, "source_team_id" "uuid", "source_json" "jsonb", "matched_by" "text", "matched_entity_table" "text", "total_count" bigint)
    LANGUAGE "plpgsql" STABLE SECURITY DEFINER
    SET "search_path" TO 'pg_catalog', 'api', 'private', 'public', 'extensions', 'pg_temp'
    SET "row_security" TO 'on'
    SET "statement_timeout" TO '20s'
    AS $_$
declare
  kind text := lower(btrim(p_dataset_kind));
  source text := lower(btrim(p_data_source));
  actor uuid := private.dataset_search_effective_user_id('');
  team_allowed boolean := private.dataset_search_can_read_team_filter(p_team_id, actor);
  relation regclass;
  filter_json jsonb := coalesce(p_filter_condition, '{}'::jsonb);
  filter_residual jsonb;
  filter_check jsonb;
  has_dataset_id boolean := false;
  has_json_filter boolean := false;
  offset_rows bigint;
  entry record;
  branches text[] := array[]::text[];
  hydrate_joins text := '';
  json_coalesce_parts text[] := array[]::text[];
  vis_sql text;
  id_pred text := '';
  branch_sql text;
  sql_query text;
  selected_kinds text[] := array[]::text[];
  filter_expr text;
begin
  relation := case kind
    when 'process' then 'public.processes'::regclass
    when 'flow' then 'public.flows'::regclass
    when 'lifecyclemodel' then 'public.lifecyclemodels'::regclass
    when 'contact' then 'public.contacts'::regclass
    when 'source' then 'public.sources'::regclass
    when 'unitgroup' then 'public.unitgroups'::regclass
    when 'flowproperty' then 'public.flowproperties'::regclass
    else null
  end;
  if kind is null or (relation is null and kind <> 'all') or source not in ('tg', 'co', 'my', 'te', 'ex', 'all_data') or source is null or p_uuid is null then
    raise exception using errcode = '22023', message = 'unsupported UUID mention query';
  end if;
  if p_page_size is null or p_page_size not between 1 and 100 or p_page_current is null or p_page_current < 1 then
    raise exception using errcode = '22023', message = 'invalid dataset pagination';
  end if;
  offset_rows := (p_page_current::bigint - 1) * p_page_size;
  if offset_rows > 2147483647 then
    raise exception using errcode = '22023', message = 'dataset page offset is too large';
  end if;
  if p_version_scope is null or p_version_scope not in ('latest', 'all') then
    raise exception using errcode = '22023', message = 'version scope must be latest or all';
  end if;
  if p_sort_by is null or p_sort_by not in ('id', 'version', 'created_at', 'modified_at')
    or p_sort_direction is null or p_sort_direction not in ('asc', 'desc') then
    raise exception using errcode = '22023', message = 'invalid dataset sort';
  end if;
  perform private.dataset_catalog_filter_validate(filter_json);
  if kind not in ('flow', 'all') and exists (
    select 1
    from jsonb_array_elements(coalesce(filter_json -> 'classification', '[]'::jsonb)) selected
    where selected ->> 'scope' = 'elementary'
  ) then
    raise exception using errcode = '22023', message = 'elementary classification requires Flow data';
  end if;
  if p_owner_draft_only is null then
    return;
  end if;
  if (source in ('my', 'te', 'ex', 'all_data') or p_owner_draft_only) and actor is null then
    return;
  end if;
  if source = 'te' and (p_team_id is null or not team_allowed) then
    return;
  end if;

  has_dataset_id := filter_json ? 'datasetId';
  if has_dataset_id then
    id_pred := ' and d.id = ($6 ->> ''datasetId'')::uuid';
  end if;
  filter_residual := filter_json - 'datasetId' - 'sourceEntityKinds';

  if filter_json ? 'sourceEntityKinds' then
    select coalesce(array_agg(distinct item #>> '{}'), array[]::text[])
    into selected_kinds
    from jsonb_array_elements(filter_json -> 'sourceEntityKinds') item;
    if kind <> 'all' and not (kind = any(selected_kinds)) then
      return;
    end if;
  end if;

  -- Enumerate only the fixed allowlist of dataset tables, pruned by kind / sourceEntityKinds.
  for entry in
    select t.entity_kind as kind, t.table_name, t.alias_name, t.pos
    from (values
      ('process', 'processes', 'h_process', 1),
      ('flow', 'flows', 'h_flow', 2),
      ('lifecyclemodel', 'lifecyclemodels', 'h_lifecyclemodel', 3),
      ('source', 'sources', 'h_source', 4),
      ('contact', 'contacts', 'h_contact', 5),
      ('unitgroup', 'unitgroups', 'h_unitgroup', 6),
      ('flowproperty', 'flowproperties', 'h_flowproperty', 7)
    ) t(entity_kind, table_name, alias_name, pos)
    where (kind = 'all' and (cardinality(selected_kinds) = 0 or t.entity_kind = any(selected_kinds)))
       or (kind <> 'all' and t.entity_kind = kind)
    order by t.pos
  loop
    -- H2: Evaluate no-op/effective filters per actual entity kind so cross-kind keys stay active.
    has_json_filter := false;
    filter_check := filter_residual;
    if filter_check ? 'classification' then
      if jsonb_array_length(filter_check -> 'classification') > 0 then
        has_json_filter := true;
      end if;
      filter_check := filter_check - 'classification';
    end if;
    if filter_check ? 'flowReference' then
      has_json_filter := true;
      filter_check := filter_check - 'flowReference';
    end if;
    if entry.kind = 'process' and filter_check ? 'typeOfDataSet' then
      if coalesce(nullif(btrim(filter_check ->> 'typeOfDataSet'), ''), 'all') <> 'all' then
        has_json_filter := true;
      end if;
      filter_check := filter_check - 'typeOfDataSet';
    elsif entry.kind = 'flow' then
      if filter_check ? 'flowType' then
        if nullif(btrim(filter_check ->> 'flowType'), '') is not null then
          has_json_filter := true;
        end if;
        filter_check := filter_check - 'flowType';
      end if;
      if filter_check ? 'asInput' then
        if coalesce(nullif(btrim(filter_check ->> 'asInput'), ''), 'false')::boolean then
          has_json_filter := true;
        end if;
        filter_check := filter_check - 'asInput';
      end if;
    end if;
    if filter_check <> '{}'::jsonb then
      has_json_filter := true;
    end if;

    filter_expr := case
      when has_json_filter then format(' and private.dataset_catalog_filter_matches(%L, src.json, $6 - ''datasetId'' - ''sourceEntityKinds'')', entry.kind)
      else ''
    end;

    -- M5: For 'all', apply json ILIKE + filter directly on d without a self-join.
    -- For 'latest', use offset 0 fence on key-only DISTINCT ON so Postgres cannot push ILIKE ahead of dedup.
    if p_version_scope = 'latest' then
      if p_owner_draft_only then
        vis_sql := format($v$
          select d.id, d.version, d.modified_at, d.created_at, d.team_id
          from public.%1$I d
          where d.state_code = 100 %2$s
          union all
          select d.id, d.version, d.modified_at, d.created_at, d.team_id
          from public.%1$I d
          where d.user_id = $2 and d.state_code = 0 %2$s
        $v$, entry.table_name, id_pred);
      elsif source = 'all_data' then
        vis_sql := format($v$
          select d.id, d.version, d.modified_at, d.created_at, d.team_id
          from public.%1$I d
          where d.state_code = 100 and ($4 is null or d.state_code = $4) %2$s
          union all
          select d.id, d.version, d.modified_at, d.created_at, d.team_id
          from public.%1$I d
          where d.user_id = $2 and d.state_code is distinct from 100 and ($4 is null or d.state_code = $4) %2$s
        $v$, entry.table_name, id_pred);
      elsif source = 'tg' then
        vis_sql := format($v$
          select d.id, d.version, d.modified_at, d.created_at, d.team_id
          from public.%1$I d
          where d.state_code = 100 and ($3 is null or d.team_id = $3) %2$s
        $v$, entry.table_name, id_pred);
      elsif source = 'co' then
        vis_sql := format($v$
          select d.id, d.version, d.modified_at, d.created_at, d.team_id
          from public.%1$I d
          where d.state_code = 200 and ($3 is null or d.team_id = $3) %2$s
        $v$, entry.table_name, id_pred);
      elsif source = 'my' then
        vis_sql := format($v$
          select d.id, d.version, d.modified_at, d.created_at, d.team_id
          from public.%1$I d
          where d.user_id = $2 and ($4 is null or d.state_code = $4) %2$s
        $v$, entry.table_name, id_pred);
      elsif source = 'te' then
        vis_sql := format($v$
          select d.id, d.version, d.modified_at, d.created_at, d.team_id
          from public.%1$I d
          where $5 and d.team_id = $3 and ($4 is null or d.state_code = $4) %2$s
        $v$, entry.table_name, id_pred);
      else
        vis_sql := format($v$
          select d.id, d.version, d.modified_at, d.created_at, d.team_id
          from public.%1$I d
          where d.state_code = -1 and $2 is not null and ($3 is null or d.team_id = $3) %2$s
        $v$, entry.table_name, id_pred);
      end if;

      branch_sql := format($b$
        select %1$L::text as source_kind, latest.id, latest.version, latest.modified_at, latest.created_at, latest.team_id
        from (
          select distinct on (v.id) v.id, v.version, v.modified_at, v.created_at, v.team_id
          from (%2$s) v
          order by v.id, v.version desc, v.modified_at desc
          offset 0
        ) latest
        join public.%3$I src
          on src.id = latest.id
         and src.version = latest.version
        where src.json::text ilike $8 %4$s
      $b$, entry.kind, vis_sql, entry.table_name, filter_expr);
    else
      filter_expr := replace(filter_expr, 'src.json', 'd.json');
      if p_owner_draft_only then
        branch_sql := format($v$
          select %1$L::text as source_kind, d.id, d.version, d.modified_at, d.created_at, d.team_id
          from public.%2$I d
          where d.state_code = 100 %3$s and d.json::text ilike $8 %4$s
          union all
          select %1$L::text as source_kind, d.id, d.version, d.modified_at, d.created_at, d.team_id
          from public.%2$I d
          where d.user_id = $2 and d.state_code = 0 %3$s and d.json::text ilike $8 %4$s
        $v$, entry.kind, entry.table_name, id_pred, filter_expr);
      elsif source = 'all_data' then
        branch_sql := format($v$
          select %1$L::text as source_kind, d.id, d.version, d.modified_at, d.created_at, d.team_id
          from public.%2$I d
          where d.state_code = 100 and ($4 is null or d.state_code = $4) %3$s and d.json::text ilike $8 %4$s
          union all
          select %1$L::text as source_kind, d.id, d.version, d.modified_at, d.created_at, d.team_id
          from public.%2$I d
          where d.user_id = $2 and d.state_code is distinct from 100 and ($4 is null or d.state_code = $4) %3$s and d.json::text ilike $8 %4$s
        $v$, entry.kind, entry.table_name, id_pred, filter_expr);
      elsif source = 'tg' then
        branch_sql := format($v$
          select %1$L::text as source_kind, d.id, d.version, d.modified_at, d.created_at, d.team_id
          from public.%2$I d
          where d.state_code = 100 and ($3 is null or d.team_id = $3) %3$s and d.json::text ilike $8 %4$s
        $v$, entry.kind, entry.table_name, id_pred, filter_expr);
      elsif source = 'co' then
        branch_sql := format($v$
          select %1$L::text as source_kind, d.id, d.version, d.modified_at, d.created_at, d.team_id
          from public.%2$I d
          where d.state_code = 200 and ($3 is null or d.team_id = $3) %3$s and d.json::text ilike $8 %4$s
        $v$, entry.kind, entry.table_name, id_pred, filter_expr);
      elsif source = 'my' then
        branch_sql := format($v$
          select %1$L::text as source_kind, d.id, d.version, d.modified_at, d.created_at, d.team_id
          from public.%2$I d
          where d.user_id = $2 and ($4 is null or d.state_code = $4) %3$s and d.json::text ilike $8 %4$s
        $v$, entry.kind, entry.table_name, id_pred, filter_expr);
      elsif source = 'te' then
        branch_sql := format($v$
          select %1$L::text as source_kind, d.id, d.version, d.modified_at, d.created_at, d.team_id
          from public.%2$I d
          where $5 and d.team_id = $3 and ($4 is null or d.state_code = $4) %3$s and d.json::text ilike $8 %4$s
        $v$, entry.kind, entry.table_name, id_pred, filter_expr);
      else
        branch_sql := format($v$
          select %1$L::text as source_kind, d.id, d.version, d.modified_at, d.created_at, d.team_id
          from public.%2$I d
          where d.state_code = -1 and $2 is not null and ($3 is null or d.team_id = $3) %3$s and d.json::text ilike $8 %4$s
        $v$, entry.kind, entry.table_name, id_pred, filter_expr);
      end if;
    end if;

    branches := array_append(branches, branch_sql);
    hydrate_joins := hydrate_joins || format(
      ' left join public.%1$I %2$I on paged.source_kind = %3$L and %2$I.id = paged.id and %2$I.version = paged.version',
      entry.table_name, entry.alias_name, entry.kind
    );
    json_coalesce_parts := array_append(json_coalesce_parts, format('%I.json', entry.alias_name));
  end loop;

  if cardinality(branches) = 0 then
    return;
  end if;

  sql_query := format($query$
    with matched as (
      %1$s
    ),
    counted as (
      select matched.*, count(*) over()::bigint as total_count,
             row_number() over(
               order by case matched.source_kind
                 when 'process' then 1 when 'flow' then 2 when 'lifecyclemodel' then 3
                 when 'source' then 4 when 'contact' then 5 when 'unitgroup' then 6 else 7
               end, matched.%2$I %3$s nulls last, matched.id, matched.version desc
             )::bigint as rank
      from matched
    ),
    paged as materialized (
      select counted.rank, counted.source_kind, counted.id, counted.version,
             counted.modified_at, counted.team_id, counted.total_count
      from counted
      order by counted.rank
      limit $9 offset $10
    )
    select paged.rank,
           paged.source_kind,
           paged.id,
           paged.version,
           private.dataset_json_display_name(paged.source_kind, coalesce(%5$s)),
           paged.modified_at,
           paged.team_id,
           coalesce(%5$s),
           'json_uuid_scan'::text,
           case paged.source_kind
             when 'process' then 'public.processes'
             when 'flow' then 'public.flows'
             when 'lifecyclemodel' then 'public.lifecyclemodels'
             when 'source' then 'public.sources'
             when 'contact' then 'public.contacts'
             when 'unitgroup' then 'public.unitgroups'
             else 'public.flowproperties'
           end,
           paged.total_count
    from paged
    %4$s
    order by paged.rank
  $query$, array_to_string(branches, E'\nunion all\n'), p_sort_by, p_sort_direction, hydrate_joins, array_to_string(json_coalesce_parts, ', '));

  return query execute sql_query
    using source, actor, p_team_id, p_state_code, team_allowed, filter_json,
          p_owner_draft_only, '%' || p_uuid::text || '%', p_page_size, offset_rows;
end;
$_$;

ALTER FUNCTION "api"."search_dataset_uuid_mentions_page"("p_dataset_kind" "text", "p_uuid" "uuid", "p_data_source" "text", "p_filter_condition" "jsonb", "p_state_code" integer, "p_team_id" "uuid", "p_page_size" integer, "p_page_current" integer, "p_sort_by" "text", "p_sort_direction" "text", "p_owner_draft_only" boolean, "p_version_scope" "text") OWNER TO "api_internal_executor";

REVOKE ALL ON FUNCTION "api"."search_dataset_uuid_mentions_page"("p_dataset_kind" "text", "p_uuid" "uuid", "p_data_source" "text", "p_filter_condition" "jsonb", "p_state_code" integer, "p_team_id" "uuid", "p_page_size" integer, "p_page_current" integer, "p_sort_by" "text", "p_sort_direction" "text", "p_owner_draft_only" boolean, "p_version_scope" "text") FROM PUBLIC;

GRANT ALL ON FUNCTION "api"."search_dataset_uuid_mentions_page"("p_dataset_kind" "text", "p_uuid" "uuid", "p_data_source" "text", "p_filter_condition" "jsonb", "p_state_code" integer, "p_team_id" "uuid", "p_page_size" integer, "p_page_current" integer, "p_sort_by" "text", "p_sort_direction" "text", "p_owner_draft_only" boolean, "p_version_scope" "text") TO "anon";

GRANT ALL ON FUNCTION "api"."search_dataset_uuid_mentions_page"("p_dataset_kind" "text", "p_uuid" "uuid", "p_data_source" "text", "p_filter_condition" "jsonb", "p_state_code" integer, "p_team_id" "uuid", "p_page_size" integer, "p_page_current" integer, "p_sort_by" "text", "p_sort_direction" "text", "p_owner_draft_only" boolean, "p_version_scope" "text") TO "authenticated";
