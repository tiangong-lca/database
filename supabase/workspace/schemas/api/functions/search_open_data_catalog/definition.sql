CREATE OR REPLACE FUNCTION "api"."search_open_data_catalog"("p_dataset_kind" "text", "p_search_mode" "text" DEFAULT 'list'::"text", "p_query_text" "text" DEFAULT ''::"text", "p_query_terms" "text"[] DEFAULT NULL::"text"[], "p_filter_condition" "jsonb" DEFAULT '{}'::"jsonb", "p_source_filter" "text" DEFAULT 'all'::"text", "p_publication_filter" "text" DEFAULT 'all'::"text", "p_page_size" integer DEFAULT 10, "p_page_current" integer DEFAULT 1, "p_sort_by" "text" DEFAULT 'modified_at'::"text", "p_sort_direction" "text" DEFAULT 'desc'::"text") RETURNS TABLE("id" "uuid", "json" "jsonb", "version" character, "modified_at" timestamp with time zone, "team_id" "uuid", "model_id" "uuid", "model_version" character, "is_published" boolean, "total_count" bigint)
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'api', 'private', 'public', 'util', 'extensions', 'pg_temp'
    SET "statement_timeout" TO '60s'
    AS $_$
declare
  v_kind text := lower(btrim(coalesce(p_dataset_kind, '')));
  v_mode text := lower(btrim(coalesce(p_search_mode, 'list')));
  v_source_filter text := lower(btrim(coalesce(p_source_filter, 'all')));
  v_publication_filter text := lower(btrim(coalesce(p_publication_filter, 'all')));
  v_table regclass;
  v_model_id_expression text := 'null::uuid';
  v_model_version_expression text := 'null::character(9)';
  v_source_clause text := '';
  v_filter_clause text := '';
  v_publication_filter_clause text := '';
  v_is_published_expression text := 'false';
  v_match_clause text;
  v_score_expression text := '0::double precision';
  v_paged_order_clause text;
  v_final_order_clause text;
  v_sort_by text := lower(btrim(coalesce(p_sort_by, 'modified_at')));
  v_sort_direction text := lower(btrim(coalesce(p_sort_direction, 'desc')));
  v_page_size integer := least(greatest(coalesce(p_page_size, 10), 1), 100);
  v_page_current integer := greatest(coalesce(p_page_current, 1), 1);
  v_offset bigint;
  v_filter jsonb := coalesce(p_filter_condition, '{}'::jsonb);
  v_filter_check jsonb;
  v_has_json_filter boolean := false;
  v_terms text[];
  v_uuid_pattern text;
  v_sql text;
begin
  v_table := case v_kind
    when 'process' then 'public.processes'::regclass
    when 'flow' then 'public.flows'::regclass
    when 'lifecyclemodel' then 'public.lifecyclemodels'::regclass
    when 'contact' then 'public.contacts'::regclass
    when 'source' then 'public.sources'::regclass
    when 'unitgroup' then 'public.unitgroups'::regclass
    when 'flowproperty' then 'public.flowproperties'::regclass
    else null
  end;
  if v_table is null then
    raise exception using errcode = '22023', message = 'unsupported p_dataset_kind';
  end if;
  if v_mode not in ('list', 'lexical', 'uuid') then
    raise exception using errcode = '22023', message = 'p_search_mode must be list, lexical, or uuid';
  end if;
  if v_source_filter not in ('all', 'literature', 'enterprise') then
    raise exception using errcode = '22023', message = 'p_source_filter must be all, literature, or enterprise';
  end if;
  if v_publication_filter not in ('all', 'published', 'unpublished') then
    raise exception using errcode = '22023', message = 'p_publication_filter must be all, published, or unpublished';
  end if;
  if v_kind <> 'process' and v_publication_filter <> 'all' then
    raise exception using errcode = '22023', message = 'publication filter is supported only for Process data';
  end if;
  if v_sort_by not in ('version', 'created_at', 'modified_at') then
    v_sort_by := 'modified_at';
  end if;
  if v_sort_direction not in ('asc', 'desc') then
    v_sort_direction := 'desc';
  end if;

  v_offset := (v_page_current::bigint - 1) * v_page_size;
  if v_offset > 2147483647 then
    raise exception using errcode = '22023', message = 'normalized offset exceeds 2147483647';
  end if;

  perform private.dataset_catalog_filter_validate(v_filter);
  if v_filter ?| array['datasetId', 'sourceEntityKinds'] then
    raise exception using errcode = '22023', message = 'identity filters require an explicitly bound catalog or UUID route';
  end if;

  v_filter_check := v_filter;
  if v_filter_check ? 'classification' then
    if jsonb_array_length(v_filter_check -> 'classification') > 0 then
      v_has_json_filter := true;
    end if;
    v_filter_check := v_filter_check - 'classification';
  end if;
  if v_filter_check ? 'flowReference' then
    v_has_json_filter := true;
    v_filter_check := v_filter_check - 'flowReference';
  end if;
  if v_kind = 'process' and v_filter_check ? 'typeOfDataSet' then
    if coalesce(nullif(btrim(v_filter_check ->> 'typeOfDataSet'), ''), 'all') <> 'all' then
      v_has_json_filter := true;
    end if;
    v_filter_check := v_filter_check - 'typeOfDataSet';
  elsif v_kind = 'flow' then
    if v_filter_check ? 'flowType' then
      if nullif(btrim(v_filter_check ->> 'flowType'), '') is not null then
        v_has_json_filter := true;
      end if;
      v_filter_check := v_filter_check - 'flowType';
    end if;
    if v_filter_check ? 'asInput' then
      if coalesce(nullif(btrim(v_filter_check ->> 'asInput'), ''), 'false')::boolean then
        v_has_json_filter := true;
      end if;
      v_filter_check := v_filter_check - 'asInput';
    end if;
  end if;
  if v_filter_check <> '{}'::jsonb then
    v_has_json_filter := true;
  end if;

  if v_source_filter = 'literature' then
    v_source_clause := 'and d.user_id is null';
  elsif v_source_filter = 'enterprise' then
    v_source_clause := 'and d.user_id is not null';
  end if;

  if v_has_json_filter then
    v_filter_clause := 'and private.open_data_catalog_filter_matches($3, d.json, $1)';
  end if;

  if v_kind = 'process' then
    v_model_id_expression := 'payload.model_id';
    v_model_version_expression := 'payload.model_version';
    if v_publication_filter = 'published' then
      v_publication_filter_clause := $pub$
        where exists (
          select 1
          from private.dataset_display_settings publication
          where publication.dataset_kind = 'process'
            and publication.is_visible
            and publication.dataset_id = latest_rows.id
            and publication.dataset_version = latest_rows.version
        )
      $pub$;
      v_is_published_expression := 'true';
    elsif v_publication_filter = 'unpublished' then
      v_publication_filter_clause := $pub$
        where not exists (
          select 1
          from private.dataset_display_settings publication
          where publication.dataset_kind = 'process'
            and publication.is_visible
            and publication.dataset_id = latest_rows.id
            and publication.dataset_version = latest_rows.version
        )
      $pub$;
      v_is_published_expression := 'false';
    else
      v_is_published_expression := $pub$
        exists (
          select 1
          from private.dataset_display_settings publication
          where publication.dataset_kind = 'process'
            and publication.is_visible
            and publication.dataset_id = paged_rows.id
            and publication.dataset_version = paged_rows.version
        )
      $pub$;
    end if;
  end if;

  if v_mode = 'lexical' then
    v_terms := private.pgroonga_escape_query_terms(p_query_terms);
    if cardinality(v_terms) = 0 then
      v_terms := private.pgroonga_escape_query_terms(array[p_query_text]);
    end if;
    if cardinality(v_terms) = 0 then
      raise exception using errcode = '22023', message = 'lexical search requires query text';
    end if;
    v_match_clause := 'and d.search_text &@~| $2';
    v_score_expression := 'pgroonga_score(d.tableoid, d.ctid)';
    v_paged_order_clause := 'counted_rows.candidate_score desc, counted_rows.modified_at desc, counted_rows.id';
    v_final_order_clause := 'paged_rows.candidate_score desc, paged_rows.modified_at desc, paged_rows.id';
  elsif v_mode = 'uuid' then
    if not (coalesce(btrim(p_query_text), '') ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$') then
      raise exception using errcode = '22023', message = 'uuid search requires a UUID query';
    end if;
    v_uuid_pattern := '%' || lower(btrim(p_query_text)) || '%';
    v_match_clause := 'and d.json::text like $4';
    v_paged_order_clause := 'counted_rows.modified_at desc, counted_rows.id';
    v_final_order_clause := 'paged_rows.modified_at desc, paged_rows.id';
  else
    v_match_clause := '';
    v_paged_order_clause := format('counted_rows.%I %s nulls last, counted_rows.id', v_sort_by, v_sort_direction);
    v_final_order_clause := format('paged_rows.%I %s nulls last, paged_rows.id', v_sort_by, v_sort_direction);
  end if;

  v_sql := format($sql$
    with candidate_rows as (
      select
        d.id,
        d.version,
        d.created_at,
        d.modified_at,
        %2$s as candidate_score
      from %1$s d
      where d.state_code = 100
        %3$s
        %4$s
        %5$s
    ),
    latest_rows as (
      select distinct on (candidate_rows.id)
        candidate_rows.id,
        candidate_rows.version,
        candidate_rows.created_at,
        candidate_rows.modified_at,
        candidate_rows.candidate_score
      from candidate_rows
      order by candidate_rows.id, candidate_rows.version desc, candidate_rows.modified_at desc
    ),
    filtered_rows as (
      select
        latest_rows.id,
        latest_rows.version,
        latest_rows.created_at,
        latest_rows.modified_at,
        latest_rows.candidate_score
      from latest_rows
      %6$s
    ),
    counted_rows as (
      select filtered_rows.*, count(*) over()::bigint as total_count
      from filtered_rows
    ),
    paged_rows as (
      select
        counted_rows.id,
        counted_rows.version,
        counted_rows.created_at,
        counted_rows.modified_at,
        counted_rows.candidate_score,
        counted_rows.total_count
      from counted_rows
      order by %7$s
      limit $5
      offset $6
    )
    select
      payload.id,
      payload.json,
      payload.version,
      payload.modified_at,
      payload.team_id,
      %8$s as model_id,
      %9$s as model_version,
      %10$s as is_published,
      paged_rows.total_count
    from paged_rows
    join %1$s payload
      on payload.id = paged_rows.id
     and payload.version = paged_rows.version
    order by %11$s
  $sql$,
    v_table,
    v_score_expression,
    v_source_clause,
    v_filter_clause,
    v_match_clause,
    v_publication_filter_clause,
    v_paged_order_clause,
    v_model_id_expression,
    v_model_version_expression,
    v_is_published_expression,
    v_final_order_clause
  );

  return query execute v_sql
    using v_filter, v_terms, v_kind, v_uuid_pattern, v_page_size, v_offset;
end;
$_$;

ALTER FUNCTION "api"."search_open_data_catalog"("p_dataset_kind" "text", "p_search_mode" "text", "p_query_text" "text", "p_query_terms" "text"[], "p_filter_condition" "jsonb", "p_source_filter" "text", "p_publication_filter" "text", "p_page_size" integer, "p_page_current" integer, "p_sort_by" "text", "p_sort_direction" "text") OWNER TO "postgres";

REVOKE ALL ON FUNCTION "api"."search_open_data_catalog"("p_dataset_kind" "text", "p_search_mode" "text", "p_query_text" "text", "p_query_terms" "text"[], "p_filter_condition" "jsonb", "p_source_filter" "text", "p_publication_filter" "text", "p_page_size" integer, "p_page_current" integer, "p_sort_by" "text", "p_sort_direction" "text") FROM PUBLIC;

GRANT ALL ON FUNCTION "api"."search_open_data_catalog"("p_dataset_kind" "text", "p_search_mode" "text", "p_query_text" "text", "p_query_terms" "text"[], "p_filter_condition" "jsonb", "p_source_filter" "text", "p_publication_filter" "text", "p_page_size" integer, "p_page_current" integer, "p_sort_by" "text", "p_sort_direction" "text") TO "api_internal_executor";

GRANT ALL ON FUNCTION "api"."search_open_data_catalog"("p_dataset_kind" "text", "p_search_mode" "text", "p_query_text" "text", "p_query_terms" "text"[], "p_filter_condition" "jsonb", "p_source_filter" "text", "p_publication_filter" "text", "p_page_size" integer, "p_page_current" integer, "p_sort_by" "text", "p_sort_direction" "text") TO "anon";

GRANT ALL ON FUNCTION "api"."search_open_data_catalog"("p_dataset_kind" "text", "p_search_mode" "text", "p_query_text" "text", "p_query_terms" "text"[], "p_filter_condition" "jsonb", "p_source_filter" "text", "p_publication_filter" "text", "p_page_size" integer, "p_page_current" integer, "p_sort_by" "text", "p_sort_direction" "text") TO "authenticated";
