CREATE OR REPLACE FUNCTION "private"."search_lifecyclemodels_latest_impl"("query_text" "text", "filter_condition" "jsonb" DEFAULT '{}'::"jsonb", "page_size" bigint DEFAULT 10, "page_current" bigint DEFAULT 1, "data_source" "text" DEFAULT 'tg'::"text", "this_user_id" "text" DEFAULT ''::"text", "team_id_filter" "uuid" DEFAULT NULL::"uuid", "state_code_filter" integer DEFAULT NULL::integer, "query_terms" "text"[] DEFAULT NULL::"text"[]) RETURNS TABLE("rank" bigint, "id" "uuid", "json" "jsonb", "version" character, "modified_at" timestamp with time zone, "team_id" "uuid", "total_count" bigint)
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
  visibility_l text;
  visibility_l2 text;
  v_sql text;
  escaped_query_terms text[];
  text_match_clause text;
begin
  normalized_page_size := greatest(coalesce(page_size, 10), 1);
  normalized_page_current := greatest(coalesce(page_current, 1), 1);
  normalized_data_source := coalesce(nullif(lower(btrim(data_source)), ''), 'tg');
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
        select l.id, 1.0::double precision as search_score
        from public.lifecyclemodels l
        where l.id = exact_query_id
          and private.dataset_catalog_filter_matches(null, l.json, filter_condition_jsonb)
          and (
            (((normalized_data_source = 'tg' and l.state_code = 100) or (normalized_data_source = 'ex' and l.state_code = -1 and (select auth.uid()) is not null)) and (team_id_filter is null or l.team_id = team_id_filter))
            or (normalized_data_source = 'co' and l.state_code = 200 and (team_id_filter is null or l.team_id = team_id_filter))
            or (normalized_data_source = 'my' and effective_user_id is not null and l.user_id = effective_user_id and (state_code_filter is null or l.state_code = state_code_filter))
            or (normalized_data_source = 'te' and team_id_filter is not null and can_read_team_filter and l.team_id = team_id_filter and (state_code_filter is null or l.state_code = state_code_filter))
          )
        group by l.id
      ),
      latest_rows as (
        select matched_ids.id, latest_row.version, latest_row.modified_at, latest_row.team_id, matched_ids.search_score
        from matched_ids
        join lateral (
          select l2.version, l2.modified_at, l2.team_id
          from public.lifecyclemodels l2
          where l2.id = matched_ids.id
            and (
              (((normalized_data_source = 'tg' and l2.state_code = 100) or (normalized_data_source = 'ex' and l2.state_code = -1 and (select auth.uid()) is not null)) and (team_id_filter is null or l2.team_id = team_id_filter))
              or (normalized_data_source = 'co' and l2.state_code = 200 and (team_id_filter is null or l2.team_id = team_id_filter))
              or (normalized_data_source = 'my' and effective_user_id is not null and l2.user_id = effective_user_id and (state_code_filter is null or l2.state_code = state_code_filter))
              or (normalized_data_source = 'te' and team_id_filter is not null and can_read_team_filter and l2.team_id = team_id_filter and (state_code_filter is null or l2.state_code = state_code_filter))
            )
            and (case when coalesce(filter_condition_jsonb -> 'classification', '[]'::jsonb) = '[]'::jsonb then true else private.dataset_catalog_filter_matches(null, l2.json, filter_condition_jsonb) end)
          order by l2.version desc, l2.modified_at desc
          limit 1
        ) latest_row on true
      ),
      counted_rows as (
        select latest_rows.*, count(*) over()::bigint as total_count
        from latest_rows
      ),
      paged_rows as materialized (
        select 1::bigint as rank, counted_rows.id, counted_rows.version, counted_rows.modified_at,
               counted_rows.team_id, counted_rows.total_count
        from counted_rows
        order by rank, counted_rows.id
        limit normalized_page_size
        offset (normalized_page_current - 1) * normalized_page_size
      )
      select paged_rows.rank, paged_rows.id, payload.json, paged_rows.version,
             paged_rows.modified_at, paged_rows.team_id, paged_rows.total_count
      from paged_rows
      join public.lifecyclemodels payload
        on payload.id = paged_rows.id
       and payload.version = paged_rows.version
      order by paged_rows.rank, paged_rows.id;
    return;
  end if;

  visibility_l := case normalized_data_source
    when 'tg' then 'l.state_code = 100 and ($7 is null or l.team_id = $7)'
    when 'ex' then 'l.state_code = -1 and (select auth.uid()) is not null and ($7 is null or l.team_id = $7)'
    when 'co' then 'l.state_code = 200 and ($7 is null or l.team_id = $7)'
    when 'my' then '$6 is not null and l.user_id = $6 and ($8 is null or l.state_code = $8)'
    when 'te' then '$7 is not null and $9 and l.team_id = $7 and ($8 is null or l.state_code = $8)'
  end;
  visibility_l2 := replace(visibility_l, 'l.', 'l2.');

  text_match_clause := 'where l.search_text &@~| $10';
  json_filter_clause := case
    when filter_condition_jsonb = '{}'::jsonb then ''
    else 'and exists (select 1 from public.lifecyclemodels lf where lf.id = l.id and lf.version = l.version and private.dataset_catalog_filter_matches(null, lf.json, $2))'
  end;

  -- M1: Keep PGroonga as the sole predicate in text_matches so pgroonga_score() is preserved.
  v_sql := format($sql$
    with text_matches as materialized (
      select l.id,
             l.version,
             l.state_code,
             l.team_id,
             l.user_id,
             pgroonga_score(l.tableoid, l.ctid) as search_score
      from public.lifecyclemodels l
      %1$s
    ),
    matched_ids as (
      select l.id, max(l.search_score) as search_score
      from text_matches l
      where (%2$s)
        %3$s
      group by l.id
    ),
    latest_rows as (
      select matched_ids.id, latest_row.version, latest_row.modified_at, latest_row.team_id, matched_ids.search_score
      from matched_ids
      join lateral (
        select l2.version, l2.modified_at, l2.team_id
        from public.lifecyclemodels l2
        where l2.id = matched_ids.id
          and (%4$s)
          and (case when coalesce($2 -> 'classification', '[]'::jsonb) = '[]'::jsonb then true else private.dataset_catalog_filter_matches(null, l2.json, $2) end)
        order by l2.version desc, l2.modified_at desc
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
             ranked_rows.team_id, ranked_rows.total_count
      from ranked_rows
      order by ranked_rows.rank, ranked_rows.id
      limit $3
      offset ($4 - 1) * $3
    )
    select paged_rows.rank, paged_rows.id, payload.json, paged_rows.version,
           paged_rows.modified_at, paged_rows.team_id, paged_rows.total_count
    from paged_rows
    join public.lifecyclemodels payload
      on payload.id = paged_rows.id
     and payload.version = paged_rows.version
    order by paged_rows.rank, paged_rows.id
  $sql$, text_match_clause, visibility_l, json_filter_clause, visibility_l2);

  return query execute v_sql
    using query_text, filter_condition_jsonb, normalized_page_size, normalized_page_current,
          normalized_data_source, effective_user_id, team_id_filter, state_code_filter,
          can_read_team_filter, escaped_query_terms;
end;
$_$;

ALTER FUNCTION "private"."search_lifecyclemodels_latest_impl"("query_text" "text", "filter_condition" "jsonb", "page_size" bigint, "page_current" bigint, "data_source" "text", "this_user_id" "text", "team_id_filter" "uuid", "state_code_filter" integer, "query_terms" "text"[]) OWNER TO "postgres";

REVOKE ALL ON FUNCTION "private"."search_lifecyclemodels_latest_impl"("query_text" "text", "filter_condition" "jsonb", "page_size" bigint, "page_current" bigint, "data_source" "text", "this_user_id" "text", "team_id_filter" "uuid", "state_code_filter" integer, "query_terms" "text"[]) FROM PUBLIC;

GRANT ALL ON FUNCTION "private"."search_lifecyclemodels_latest_impl"("query_text" "text", "filter_condition" "jsonb", "page_size" bigint, "page_current" bigint, "data_source" "text", "this_user_id" "text", "team_id_filter" "uuid", "state_code_filter" integer, "query_terms" "text"[]) TO "service_role";

GRANT ALL ON FUNCTION "private"."search_lifecyclemodels_latest_impl"("query_text" "text", "filter_condition" "jsonb", "page_size" bigint, "page_current" bigint, "data_source" "text", "this_user_id" "text", "team_id_filter" "uuid", "state_code_filter" integer, "query_terms" "text"[]) TO "api_internal_executor";
