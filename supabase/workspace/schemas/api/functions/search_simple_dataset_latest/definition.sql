CREATE OR REPLACE FUNCTION "api"."_search_simple_dataset_latest"("p_table" "regclass", "query_text" "text", "filter_condition" "jsonb" DEFAULT '{}'::"jsonb", "page_size" bigint DEFAULT 10, "page_current" bigint DEFAULT 1, "data_source" "text" DEFAULT 'tg'::"text", "this_user_id" "text" DEFAULT ''::"text", "team_id_filter" "uuid" DEFAULT NULL::"uuid", "state_code_filter" integer DEFAULT NULL::integer) RETURNS TABLE("rank" bigint, "id" "uuid", "json" "jsonb", "version" character, "modified_at" timestamp with time zone, "team_id" "uuid", "total_count" bigint)
    LANGUAGE "plpgsql"
    SET "search_path" TO 'api', 'private', 'public', 'util', 'extensions', 'extensions', 'pg_temp'
    SET "statement_timeout" TO '60s'
    AS $_$
declare
  normalized_page_size bigint;
  normalized_page_current bigint;
  normalized_data_source text;
  normalized_this_user_id uuid;
  exact_query_id uuid;
  filter_condition_jsonb jsonb;
  json_filter_clause text;
  visibility_d text;
  visibility_d2 text;
  v_sql text;
begin
  normalized_page_size := greatest(coalesce(page_size, 10), 1);
  normalized_page_current := greatest(coalesce(page_current, 1), 1);
  -- M3: Preserve exact literal data_source comparison (NULL/empty/'TG' return 0 rows).
  normalized_data_source := data_source;
  normalized_this_user_id := case
    when coalesce(btrim(this_user_id) ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$', false)
      then btrim(this_user_id)::uuid
    else null::uuid
  end;
  exact_query_id := case
    when coalesce(btrim(query_text) ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$', false)
      then btrim(query_text)::uuid
    else null::uuid
  end;
  filter_condition_jsonb := coalesce(filter_condition, '{}'::jsonb);
  perform private.dataset_catalog_filter_validate(filter_condition_jsonb);

  if normalized_data_source = 'my' and normalized_this_user_id is null then
    return;
  elsif normalized_data_source = 'te' and team_id_filter is null then
    return;
  elsif normalized_data_source = 'ex' and (select auth.uid()) is null then
    return;
  elsif normalized_data_source is null or normalized_data_source not in ('tg', 'ex', 'co', 'my', 'te') then
    return;
  end if;

  if exact_query_id is not null then
    visibility_d := case normalized_data_source
      when 'tg' then 'd.state_code = 100 and ($6 is null or d.team_id = $6)'
      when 'ex' then 'd.state_code = -1 and (select auth.uid()) is not null and ($6 is null or d.team_id = $6)'
      when 'co' then 'd.state_code = 200 and ($6 is null or d.team_id = $6)'
      when 'my' then '$5 is not null and d.user_id = $5 and ($7 is null or d.state_code = $7)'
      when 'te' then '$6 is not null and d.team_id = $6 and ($7 is null or d.state_code = $7)'
    end;
    visibility_d2 := replace(visibility_d, 'd.', 'd2.');
    json_filter_clause := case
      when filter_condition_jsonb = '{}'::jsonb then ''
      else 'and private.dataset_catalog_filter_matches(null, d.json, $8)'
    end;

    v_sql := format($sql$
      with matched_ids as (
        select d.id, 1.0::double precision as search_score
        from %1$s d
        where d.id = $1
          and (%2$s)
          %3$s
        group by d.id
      ),
      latest_rows as (
        select matched_ids.id, latest_row.version, latest_row.modified_at, latest_row.team_id, matched_ids.search_score
        from matched_ids
        join lateral (
          select d2.version, d2.modified_at, d2.team_id
          from %1$s d2
          where d2.id = matched_ids.id
            and (%4$s)
            and (case when coalesce($8 -> 'classification', '[]'::jsonb) = '[]'::jsonb then true else private.dataset_catalog_filter_matches(null, d2.json, $8) end)
          order by d2.version desc, d2.modified_at desc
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
        limit $2
        offset ($3 - 1) * $2
      )
      select paged_rows.rank, paged_rows.id, payload.json, paged_rows.version,
             paged_rows.modified_at, paged_rows.team_id, paged_rows.total_count
      from paged_rows
      join %1$s payload
        on payload.id = paged_rows.id
       and payload.version = paged_rows.version
      order by paged_rows.rank, paged_rows.id
    $sql$, p_table, visibility_d, json_filter_clause, visibility_d2);

    return query execute v_sql
      using exact_query_id, normalized_page_size, normalized_page_current,
            normalized_data_source, normalized_this_user_id, team_id_filter, state_code_filter,
            filter_condition_jsonb;
    return;
  end if;

  visibility_d := case normalized_data_source
    when 'tg' then 'd.state_code = 100 and ($7 is null or d.team_id = $7)'
    when 'ex' then 'd.state_code = -1 and (select auth.uid()) is not null and ($7 is null or d.team_id = $7)'
    when 'co' then 'd.state_code = 200 and ($7 is null or d.team_id = $7)'
    when 'my' then '$6 is not null and d.user_id = $6 and ($8 is null or d.state_code = $8)'
    when 'te' then '$7 is not null and d.team_id = $7 and ($8 is null or d.state_code = $8)'
  end;
  visibility_d2 := replace(visibility_d, 'd.', 'd2.');
  json_filter_clause := case
    when filter_condition_jsonb = '{}'::jsonb then ''
    else format('and exists (select 1 from %1$s df where df.id = d.id and df.version = d.version and private.dataset_catalog_filter_matches(null, df.json, $2))', p_table)
  end;

  -- M1: Keep PGroonga as the sole predicate in text_matches so pgroonga_score() is preserved.
  v_sql := format($sql$
    with text_matches as materialized (
      select d.id,
             d.version,
             d.state_code,
             d.team_id,
             d.user_id,
             pgroonga_score(d.tableoid, d.ctid) as search_score
      from %1$s d
      where d.search_text &@~ $1
    ),
    matched_ids as (
      select d.id, max(d.search_score) as search_score
      from text_matches d
      where (%2$s)
        %3$s
      group by d.id
    ),
    latest_rows as (
      select matched_ids.id, latest_row.version, latest_row.modified_at, latest_row.team_id, matched_ids.search_score
      from matched_ids
      join lateral (
        select d2.version, d2.modified_at, d2.team_id
        from %1$s d2
        where d2.id = matched_ids.id
          and (%4$s)
          and (case when coalesce($2 -> 'classification', '[]'::jsonb) = '[]'::jsonb then true else private.dataset_catalog_filter_matches(null, d2.json, $2) end)
        order by d2.version desc, d2.modified_at desc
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
    join %1$s payload
      on payload.id = paged_rows.id
     and payload.version = paged_rows.version
    order by paged_rows.rank, paged_rows.id
  $sql$, p_table, visibility_d, json_filter_clause, visibility_d2);

  return query execute v_sql
    using query_text, filter_condition_jsonb, normalized_page_size, normalized_page_current,
          normalized_data_source, normalized_this_user_id, team_id_filter, state_code_filter;
end;
$_$;

ALTER FUNCTION "api"."_search_simple_dataset_latest"("p_table" "regclass", "query_text" "text", "filter_condition" "jsonb", "page_size" bigint, "page_current" bigint, "data_source" "text", "this_user_id" "text", "team_id_filter" "uuid", "state_code_filter" integer) OWNER TO "postgres";

REVOKE ALL ON FUNCTION "api"."_search_simple_dataset_latest"("p_table" "regclass", "query_text" "text", "filter_condition" "jsonb", "page_size" bigint, "page_current" bigint, "data_source" "text", "this_user_id" "text", "team_id_filter" "uuid", "state_code_filter" integer) FROM PUBLIC;

GRANT ALL ON FUNCTION "api"."_search_simple_dataset_latest"("p_table" "regclass", "query_text" "text", "filter_condition" "jsonb", "page_size" bigint, "page_current" bigint, "data_source" "text", "this_user_id" "text", "team_id_filter" "uuid", "state_code_filter" integer) TO "api_internal_executor";
