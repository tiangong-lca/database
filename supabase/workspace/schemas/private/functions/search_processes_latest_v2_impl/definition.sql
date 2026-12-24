CREATE OR REPLACE FUNCTION "private"."search_processes_latest_v2_impl"("query_text" "text", "filter_condition" "jsonb" DEFAULT '{}'::"jsonb", "page_size" bigint DEFAULT 10, "page_current" bigint DEFAULT 1, "data_source" "text" DEFAULT 'tg'::"text", "this_user_id" "text" DEFAULT ''::"text", "team_id_filter" "uuid" DEFAULT NULL::"uuid", "state_code_filter" integer DEFAULT NULL::integer, "type_of_data_set_filter" "text" DEFAULT 'all'::"text", "query_terms" "text"[] DEFAULT NULL::"text"[], "owner_draft_only" boolean DEFAULT false) RETURNS TABLE("rank" bigint, "id" "uuid", "json" "jsonb", "version" character, "modified_at" timestamp with time zone, "team_id" "uuid", "model_id" "uuid", "total_count" bigint)
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'private', 'api', 'public', 'util', 'extensions', 'extensions', 'pg_temp'
    SET "statement_timeout" TO '60s'
    AS $_$
declare
  normalized_page_size bigint;
  normalized_page_current bigint;
  normalized_data_source text;
  effective_user_id uuid;
  can_read_team_filter boolean;
  exact_query_id uuid;
  filter_condition_jsonb jsonb;
  json_filter_clause text;
  visibility_p text;
  visibility_p2 text;
  v_sql text;
  escaped_query_terms text[];
  text_match_clause text;
begin
  normalized_page_size := greatest(coalesce(page_size, 10), 1);
  normalized_page_current := greatest(coalesce(page_current, 1), 1);
  normalized_data_source := coalesce(nullif(lower(btrim(data_source)), ''), 'tg');
  -- Low 3: Keep owner_draft_only guard before filter validation to match predecessor order.
  if owner_draft_only and normalized_data_source <> 'my' then
    return;
  end if;
  filter_condition_jsonb := coalesce(filter_condition, '{}'::jsonb);
  perform private.dataset_catalog_filter_validate(filter_condition_jsonb);
  effective_user_id := private.dataset_search_effective_user_id(this_user_id);
  can_read_team_filter := private.dataset_search_can_read_team_filter(team_id_filter, effective_user_id);
  if normalized_data_source = 'my' and effective_user_id is null then
    return;
  elsif normalized_data_source = 'te' and (team_id_filter is null or not can_read_team_filter) then
    return;
  elsif normalized_data_source = 'ex' and (select auth.uid()) is null then
    return;
  elsif normalized_data_source is null or normalized_data_source not in ('tg', 'ex', 'co', 'my', 'te') then
    return;
  end if;

  exact_query_id := case
    when coalesce(btrim(query_text) ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$', false)
      then btrim(query_text)::uuid
    else null::uuid
  end;
  escaped_query_terms := private.pgroonga_escape_query_terms(query_terms);
  if cardinality(escaped_query_terms) = 0 then
    escaped_query_terms := private.pgroonga_escape_query_terms(array[query_text]);
  end if;

  if exact_query_id is not null then
    return query
      with matched_ids as (
        select p.id, 1.0::double precision as search_score
        from public.processes p
        where p.id = exact_query_id
          and private.dataset_catalog_filter_matches(null, p.json, filter_condition_jsonb)
          and (
            (((normalized_data_source = 'tg' and p.state_code = 100) or (normalized_data_source = 'ex' and p.state_code = -1 and (select auth.uid()) is not null)) and (team_id_filter is null or p.team_id = team_id_filter))
            or (normalized_data_source = 'co' and p.state_code = 200 and (team_id_filter is null or p.team_id = team_id_filter))
            or (normalized_data_source = 'my' and effective_user_id is not null and p.user_id = effective_user_id and (state_code_filter is null or p.state_code = state_code_filter) and (not owner_draft_only or (p.state_code = 0)) and p.state_code is distinct from 120)
            or (normalized_data_source = 'te' and team_id_filter is not null and can_read_team_filter and p.team_id = team_id_filter and (state_code_filter is null or p.state_code = state_code_filter) and p.state_code is distinct from 120)
          )
          and (
            coalesce(type_of_data_set_filter, 'all') = 'all'
            or p.json #>> '{processDataSet,modellingAndValidation,LCIMethodAndAllocation,typeOfDataSet}' = type_of_data_set_filter
          )
        group by p.id
      ),
      latest_rows as (
        select matched_ids.id, latest_row.version, latest_row.modified_at, latest_row.team_id, latest_row.model_id, matched_ids.search_score
        from matched_ids
        join lateral (
          select p2.version, p2.modified_at, p2.team_id, p2.model_id
          from public.processes p2
          where p2.id = matched_ids.id
            and (
              (((normalized_data_source = 'tg' and p2.state_code = 100) or (normalized_data_source = 'ex' and p2.state_code = -1 and (select auth.uid()) is not null)) and (team_id_filter is null or p2.team_id = team_id_filter))
              or (normalized_data_source = 'co' and p2.state_code = 200 and (team_id_filter is null or p2.team_id = team_id_filter))
              or (normalized_data_source = 'my' and effective_user_id is not null and p2.user_id = effective_user_id and (state_code_filter is null or p2.state_code = state_code_filter) and (not owner_draft_only or (p2.state_code = 0)) and p2.state_code is distinct from 120)
              or (normalized_data_source = 'te' and team_id_filter is not null and can_read_team_filter and p2.team_id = team_id_filter and (state_code_filter is null or p2.state_code = state_code_filter) and p2.state_code is distinct from 120)
            )
            and (case when coalesce(filter_condition_jsonb -> 'classification', '[]'::jsonb) = '[]'::jsonb then true else (private.dataset_catalog_filter_matches(null, p2.json, filter_condition_jsonb) and (coalesce(type_of_data_set_filter, 'all') = 'all' or p2.json #>> '{processDataSet,modellingAndValidation,LCIMethodAndAllocation,typeOfDataSet}' = type_of_data_set_filter)) end)
          order by p2.version desc, p2.modified_at desc
          limit 1
        ) latest_row on true
      ),
      counted_rows as (
        select latest_rows.*, count(*) over()::bigint as total_count
        from latest_rows
      ),
      paged_rows as materialized (
        select 1::bigint as rank, counted_rows.id, counted_rows.version, counted_rows.modified_at,
               counted_rows.team_id, counted_rows.model_id, counted_rows.total_count
        from counted_rows
        order by rank, counted_rows.id
        limit normalized_page_size
        offset (normalized_page_current - 1) * normalized_page_size
      )
      select paged_rows.rank, paged_rows.id, payload.json, paged_rows.version,
             paged_rows.modified_at, paged_rows.team_id, paged_rows.model_id, paged_rows.total_count
      from paged_rows
      join public.processes payload
        on payload.id = paged_rows.id
       and payload.version = paged_rows.version
      order by paged_rows.rank, paged_rows.id;
    return;
  end if;

  visibility_p := case normalized_data_source
    when 'tg' then 'p.state_code = 100 and ($7 is null or p.team_id = $7)'
    when 'ex' then 'p.state_code = -1 and (select auth.uid()) is not null and ($7 is null or p.team_id = $7)'
    when 'co' then 'p.state_code = 200 and ($7 is null or p.team_id = $7)'
    when 'my' then '$6 is not null and p.user_id = $6 and ($8 is null or p.state_code = $8) and (not $12 or (p.state_code = 0)) and p.state_code is distinct from 120'
    when 'te' then '$7 is not null and $9 and p.team_id = $7 and ($8 is null or p.state_code = $8) and p.state_code is distinct from 120'
  end;
  visibility_p2 := replace(visibility_p, 'p.', 'p2.');

  text_match_clause := 'where p.search_text &@~| $11';
  json_filter_clause := case
    when filter_condition_jsonb = '{}'::jsonb and coalesce(type_of_data_set_filter, 'all') = 'all' then ''
    when filter_condition_jsonb = '{}'::jsonb then 'and exists (select 1 from public.processes pf where pf.id = p.id and pf.version = p.version and pf.json #>> ''{processDataSet,modellingAndValidation,LCIMethodAndAllocation,typeOfDataSet}'' = $10)'
    when coalesce(type_of_data_set_filter, 'all') = 'all' then 'and exists (select 1 from public.processes pf where pf.id = p.id and pf.version = p.version and private.dataset_catalog_filter_matches(null, pf.json, $2))'
    else 'and exists (select 1 from public.processes pf where pf.id = p.id and pf.version = p.version and private.dataset_catalog_filter_matches(null, pf.json, $2) and pf.json #>> ''{processDataSet,modellingAndValidation,LCIMethodAndAllocation,typeOfDataSet}'' = $10)'
  end;

  -- M1: Keep PGroonga as the sole predicate in text_matches so pgroonga_score() is never
  -- zeroed by a B-tree visibility scan; drop json before sorting/windowing/pagination.
  v_sql := format($sql$
    with text_matches as materialized (
      select p.id,
             p.version,
             p.state_code,
             p.team_id,
             p.user_id,
             pgroonga_score(p.tableoid, p.ctid) as search_score
      from public.processes p
      %1$s
    ),
    matched_ids as (
      select p.id, max(p.search_score) as search_score
      from text_matches p
      where (%2$s)
        %3$s
      group by p.id
    ),
    latest_rows as (
      select matched_ids.id, latest_row.version, latest_row.modified_at, latest_row.team_id, latest_row.model_id, matched_ids.search_score
      from matched_ids
      join lateral (
        select p2.version, p2.modified_at, p2.team_id, p2.model_id
        from public.processes p2
        where p2.id = matched_ids.id
          and (%4$s)
          and (case when coalesce($2 -> 'classification', '[]'::jsonb) = '[]'::jsonb then true else (private.dataset_catalog_filter_matches(null, p2.json, $2) and (coalesce($10, 'all') = 'all' or p2.json #>> '{processDataSet,modellingAndValidation,LCIMethodAndAllocation,typeOfDataSet}' = $10)) end)
        order by p2.version desc, p2.modified_at desc
        limit 1
      ) latest_row on true
    ),
    counted_rows as (
      select latest_rows.*, count(*) over()::bigint as total_count
      from latest_rows
    ),
    ranked_rows as (
      select rank() over (order by counted_rows.search_score desc, counted_rows.modified_at desc, counted_rows.id)::bigint as rank,
             counted_rows.*
      from counted_rows
    ),
    paged_rows as materialized (
      select ranked_rows.rank, ranked_rows.id, ranked_rows.version, ranked_rows.modified_at,
             ranked_rows.team_id, ranked_rows.model_id, ranked_rows.total_count
      from ranked_rows
      order by ranked_rows.rank, ranked_rows.id
      limit $3
      offset ($4 - 1) * $3
    )
    select paged_rows.rank, paged_rows.id, payload.json, paged_rows.version,
           paged_rows.modified_at, paged_rows.team_id, paged_rows.model_id, paged_rows.total_count
    from paged_rows
    join public.processes payload
      on payload.id = paged_rows.id
     and payload.version = paged_rows.version
    order by paged_rows.rank, paged_rows.id
  $sql$, text_match_clause, visibility_p, json_filter_clause, visibility_p2);

  return query execute v_sql
    using query_text, filter_condition_jsonb, normalized_page_size, normalized_page_current,
          normalized_data_source, effective_user_id, team_id_filter, state_code_filter,
          can_read_team_filter, type_of_data_set_filter, escaped_query_terms,
          owner_draft_only;
end;
$_$;

ALTER FUNCTION "private"."search_processes_latest_v2_impl"("query_text" "text", "filter_condition" "jsonb", "page_size" bigint, "page_current" bigint, "data_source" "text", "this_user_id" "text", "team_id_filter" "uuid", "state_code_filter" integer, "type_of_data_set_filter" "text", "query_terms" "text"[], "owner_draft_only" boolean) OWNER TO "postgres";

REVOKE ALL ON FUNCTION "private"."search_processes_latest_v2_impl"("query_text" "text", "filter_condition" "jsonb", "page_size" bigint, "page_current" bigint, "data_source" "text", "this_user_id" "text", "team_id_filter" "uuid", "state_code_filter" integer, "type_of_data_set_filter" "text", "query_terms" "text"[], "owner_draft_only" boolean) FROM PUBLIC;

GRANT ALL ON FUNCTION "private"."search_processes_latest_v2_impl"("query_text" "text", "filter_condition" "jsonb", "page_size" bigint, "page_current" bigint, "data_source" "text", "this_user_id" "text", "team_id_filter" "uuid", "state_code_filter" integer, "type_of_data_set_filter" "text", "query_terms" "text"[], "owner_draft_only" boolean) TO "service_role";

GRANT ALL ON FUNCTION "private"."search_processes_latest_v2_impl"("query_text" "text", "filter_condition" "jsonb", "page_size" bigint, "page_current" bigint, "data_source" "text", "this_user_id" "text", "team_id_filter" "uuid", "state_code_filter" integer, "type_of_data_set_filter" "text", "query_terms" "text"[], "owner_draft_only" boolean) TO "api_internal_executor";
