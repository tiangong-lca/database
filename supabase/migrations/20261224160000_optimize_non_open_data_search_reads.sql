-- Optimize non-Open-Data search, list, UUID-mention, and display-list RPCs:
-- 1. Add missing user_id latest-version covering indexes on flows, processes, and lifecyclemodels.
-- 2. api.query_dataset_catalog: split giant OR into source-specific branches / disjoint UNION ALL,
--    skip no-op JSON filters, push Flow typeOfDataSet expression, and late-materialize payload json.
-- 3. api.search_dataset_uuid_mentions_page and private.search_dataset_json_uuid_mentions_impl:
--    prune entity tables, split data_source OR, deduplicate keys before JSON scan, and hydrate json/name
--    only for the bounded page/limit rows.
-- 4. private.dataset_display_list_filtered: detect no-op filters, inline literal p_kind for UNION ALL
--    pruning, and direct-join target table for single-kind filtering instead of per-row lookup helper.
-- 5. Lexical search RPCs (search_processes_latest_v2_impl, search_lifecyclemodels_latest_impl,
--    api._search_simple_dataset_latest, search_flows_latest_impl): push source-specific visibility
--    into PGroonga scan, remove redundant filter validation in search_flows_latest_impl, and
--    late-materialize payload json.
-- 6. Hybrid search RPCs (hybrid_search_*_v2_impl, hybrid_search_lifecyclemodels_catalog,
--    hybrid_search_simple_dataset_v2, hybrid_search_flow_versions_v2, hybrid_search_process_versions_v2):
--    late-materialize payload json after DISTINCT ON / count(*) OVER() / ORDER BY / LIMIT OFFSET.
-- 7. api.get_latest_flow_versions: allow asInput=false to hit the existing covering-index fast path.
--
-- Preserves all function signatures, owners, SECURITY DEFINER/INVOKER modes, row_security=on,
-- statement_timeout settings, ACLs, frozen legacy 12-arg Hybrid te semantics, and #761 semantics.
begin;

set local lock_timeout = '5s';
set local statement_timeout = '60s';

-- 1. Missing user_id latest-version covering indexes on the 3 largest dataset tables
--    (matching contacts, sources, unitgroups, and flowproperties).
create index if not exists flows_user_id_id_version_modified_at_latest_idx
  on public.flows using btree (user_id, id, version desc, modified_at desc)
  include (created_at, team_id, state_code);

create index if not exists processes_user_id_id_version_modified_at_latest_idx
  on public.processes using btree (user_id, id, version desc, modified_at desc)
  include (created_at, team_id, state_code, model_id, model_version);

create index if not exists lifecyclemodels_user_id_id_version_modified_at_latest_idx
  on public.lifecyclemodels using btree (user_id, id, version desc, modified_at desc)
  include (created_at, team_id, state_code);

-- 2. api.query_dataset_catalog: source-specific visibility, no-op filter skip, late materialization.
-- Borrow transaction-local SET authority for api_internal_executor-owned routines, then restore.
-- H1: Snapshot complete membership and schema ACL facts before borrowing SET/CREATE authority.
create temp table dataset1224_owner_authority on commit drop as
select role_name,
  (select to_jsonb(m) from pg_catalog.pg_auth_members m where m.roleid = role_name::regrole
    and m.member = 'postgres'::regrole and m.grantor = current_user::regrole) as own_grant,
  (select coalesce(jsonb_agg(to_jsonb(m) order by m.grantor, m.oid), '[]'::jsonb)
    from pg_catalog.pg_auth_members m where m.roleid = role_name::regrole and m.member = 'postgres'::regrole) as memberships
from (values ('api_internal_executor')) owners(role_name);

create temp table dataset1224_schema_authority on commit drop as
select oid, nspowner, nspacl
from pg_catalog.pg_namespace
where oid in ('private'::regnamespace, 'api'::regnamespace);

do $borrow_1224$
begin
  if current_user <> 'postgres' then
    raise exception using errcode = '42501', message = 'non-open-data search upgrade requires postgres migration actor';
  end if;
  grant api_internal_executor to postgres with inherit false, set true;
  grant create on schema api, private to api_internal_executor;
end;
$borrow_1224$;

set local role api_internal_executor;

create or replace function api.query_dataset_catalog(
  p_dataset_kind text,
  p_data_source text default 'tg'::text,
  p_filter_condition jsonb default '{}'::jsonb,
  p_state_code integer default null::integer,
  p_team_id uuid default null::uuid,
  p_page_size integer default 50,
  p_page_current integer default 1,
  p_sort_by text default 'modified_at'::text,
  p_sort_direction text default 'desc'::text,
  p_owner_draft_only boolean default false,
  p_version_scope text default 'latest'::text
)
returns table(
  id uuid,
  "json" jsonb,
  version character,
  modified_at timestamp with time zone,
  created_at timestamp with time zone,
  state_code integer,
  team_id uuid,
  model_id uuid,
  model_version character,
  total_count bigint
)
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'api', 'private', 'public', 'extensions', 'pg_temp'
set row_security to 'on'
set statement_timeout to '20s'
as $_$
declare
  kind text := lower(btrim(p_dataset_kind));
  source text := lower(btrim(p_data_source));
  actor uuid := private.dataset_search_effective_user_id('');
  team_allowed boolean := private.dataset_search_can_read_team_filter(p_team_id, actor);
  relation regclass;
  model_select text := 'null::uuid as model_id, null::character(9) as model_version';
  filter_json jsonb := coalesce(p_filter_condition, '{}'::jsonb);
  filter_residual jsonb;
  filter_check jsonb;
  has_json_filter boolean := false;
  has_dataset_id boolean := false;
  flow_type text;
  flow_type_array text[];
  offset_rows bigint;
  extra_pred text := '';
  matching_sql text;
  selection text;
  sql_query text;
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
  if relation is null or source not in ('tg', 'co', 'my', 'te', 'ex', 'all_data') or source is null then
    raise exception using errcode = '22023', message = 'unsupported dataset kind or data source';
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
  if filter_json ? 'sourceEntityKinds' then
    raise exception using errcode = '22023', message = 'sourceEntityKinds requires the UUID route';
  end if;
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
  filter_residual := filter_json - 'datasetId';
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
  if kind = 'process' and filter_check ? 'typeOfDataSet' then
    if coalesce(nullif(btrim(filter_check ->> 'typeOfDataSet'), ''), 'all') <> 'all' then
      has_json_filter := true;
    end if;
    filter_check := filter_check - 'typeOfDataSet';
  elsif kind = 'flow' then
    if filter_check ? 'flowType' then
      flow_type := nullif(btrim(filter_check ->> 'flowType'), '');
      if flow_type is not null then
        has_json_filter := true;
        flow_type_array := string_to_array(flow_type, ',');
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

  if has_dataset_id then
    extra_pred := extra_pred || ' and d.id = ($6 ->> ''datasetId'')::uuid';
  end if;
  if flow_type_array is not null then
    extra_pred := extra_pred || ' and (d.json -> ''flowDataSet'' -> ''modellingAndValidation'' -> ''LCIMethod'' ->> ''typeOfDataSet'') = any($10)';
  end if;
  if has_json_filter then
    extra_pred := extra_pred || format(' and private.dataset_catalog_filter_matches(%L, d.json, $6 - ''datasetId'')', kind);
  end if;

  if p_owner_draft_only then
    matching_sql := format($q$
      select d.id, d.version, d.modified_at, d.created_at, d.state_code, d.team_id
      from %1$s d
      where d.state_code = 100 %2$s
      union all
      select d.id, d.version, d.modified_at, d.created_at, d.state_code, d.team_id
      from %1$s d
      where d.user_id = $2 and d.state_code = 0 %2$s
    $q$, relation, extra_pred);
  elsif source = 'all_data' then
    matching_sql := format($q$
      select d.id, d.version, d.modified_at, d.created_at, d.state_code, d.team_id
      from %1$s d
      where d.state_code = 100 and ($4 is null or d.state_code = $4) %2$s
      union all
      select d.id, d.version, d.modified_at, d.created_at, d.state_code, d.team_id
      from %1$s d
      where d.user_id = $2 and d.state_code is distinct from 100 and ($4 is null or d.state_code = $4) %2$s
    $q$, relation, extra_pred);
  elsif source = 'tg' then
    matching_sql := format($q$
      select d.id, d.version, d.modified_at, d.created_at, d.state_code, d.team_id
      from %1$s d
      where d.state_code = 100 and ($3 is null or d.team_id = $3) %2$s
    $q$, relation, extra_pred);
  elsif source = 'co' then
    matching_sql := format($q$
      select d.id, d.version, d.modified_at, d.created_at, d.state_code, d.team_id
      from %1$s d
      where d.state_code = 200 and ($3 is null or d.team_id = $3) %2$s
    $q$, relation, extra_pred);
  elsif source = 'my' then
    matching_sql := format($q$
      select d.id, d.version, d.modified_at, d.created_at, d.state_code, d.team_id
      from %1$s d
      where d.user_id = $2 and ($4 is null or d.state_code = $4) %2$s
    $q$, relation, extra_pred);
  elsif source = 'te' then
    matching_sql := format($q$
      select d.id, d.version, d.modified_at, d.created_at, d.state_code, d.team_id
      from %1$s d
      where $5 and d.team_id = $3 and ($4 is null or d.state_code = $4) %2$s
    $q$, relation, extra_pred);
  else
    matching_sql := format($q$
      select d.id, d.version, d.modified_at, d.created_at, d.state_code, d.team_id
      from %1$s d
      where d.state_code = -1 and $2 is not null and ($3 is null or d.team_id = $3) %2$s
    $q$, relation, extra_pred);
  end if;

  if kind = 'process' then
    model_select := 'payload.model_id, payload.model_version';
  end if;
  selection := case p_version_scope
    when 'all' then 'select * from matching'
    else 'select distinct on (id) * from matching order by id, version desc, modified_at desc'
  end;

  sql_query := format($query$
    with matching as (
      %1$s
    ),
    selected as (
      %2$s
    ),
    counted as (
      select selected.*, count(*) over()::bigint as total_count
      from selected
    ),
    paged as materialized (
      select counted.id, counted.version, counted.modified_at, counted.created_at,
             counted.state_code, counted.team_id, counted.total_count
      from counted
      order by counted.%3$I %4$s nulls last, counted.id, counted.version desc
      limit $8 offset $9
    )
    select payload.id, payload.json, payload.version, payload.modified_at, payload.created_at,
           payload.state_code, payload.team_id, %5$s, paged.total_count
    from paged
    join %6$s payload
      on payload.id = paged.id
     and payload.version = paged.version
    order by paged.%3$I %4$s nulls last, paged.id, paged.version desc
  $query$, matching_sql, selection, p_sort_by, p_sort_direction, model_select, relation);

  return query execute sql_query
    using source, actor, p_team_id, p_state_code, team_allowed, filter_json,
          p_owner_draft_only, p_page_size, offset_rows, flow_type_array;
end;
$_$;

-- 3a. api.search_dataset_uuid_mentions_page: prune tables, split OR, key-only latest dedup, late hydrate.
create or replace function api.search_dataset_uuid_mentions_page(
  p_dataset_kind text,
  p_uuid uuid,
  p_data_source text default 'tg'::text,
  p_filter_condition jsonb default '{}'::jsonb,
  p_state_code integer default null::integer,
  p_team_id uuid default null::uuid,
  p_page_size integer default 50,
  p_page_current integer default 1,
  p_sort_by text default 'modified_at'::text,
  p_sort_direction text default 'desc'::text,
  p_owner_draft_only boolean default false,
  p_version_scope text default 'latest'::text
)
returns table(
  rank bigint,
  source_entity_kind text,
  source_id uuid,
  source_version character,
  source_name text,
  source_modified_at timestamp with time zone,
  source_team_id uuid,
  source_json jsonb,
  matched_by text,
  matched_entity_table text,
  total_count bigint
)
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'api', 'private', 'public', 'extensions', 'pg_temp'
set row_security to 'on'
set statement_timeout to '20s'
as $_$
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

-- 3b. private.search_dataset_json_uuid_mentions_impl: source-specific visibility, key-only latest dedup,
--     and late hydration of source_json and dataset_json_display_name.
reset role;

create or replace function private.search_dataset_json_uuid_mentions_impl(
  p_uuid uuid,
  p_source_entity_kinds text[] default null::text[],
  p_data_source text default 'tg'::text,
  p_this_user_id text default ''::text,
  p_team_id_filter uuid default null::uuid,
  p_state_code_filter integer default null::integer,
  p_limit integer default 20
)
returns table(
  rank bigint,
  source_entity_kind text,
  source_id uuid,
  source_version character,
  source_name text,
  source_modified_at timestamp with time zone,
  source_team_id uuid,
  source_json jsonb,
  matched_by text,
  matched_entity_table text
)
language plpgsql
security definer
set search_path to 'private', 'api', 'public', 'util', 'extensions', 'extensions', 'pg_temp'
set statement_timeout to '20s'
as $_$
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

-- 4. private.dataset_display_list_filtered: effective no-op filter detection, literal p_kind pruning,
--    and direct table join for single-kind filtering.
create or replace function private.dataset_display_list_filtered(
  p_kind text,
  p_visibility text,
  p_query text,
  p_page_size integer,
  p_page integer,
  p_candidates boolean,
  p_filter_condition jsonb
)
returns jsonb
language plpgsql
stable
security definer
set search_path to ''
set statement_timeout to '20s'
set plan_cache_mode to 'force_custom_plan'
as $_$
declare
  result_json jsonb;
  filter_json jsonb := coalesce(p_filter_condition, '{}'::jsonb);
  filter_check jsonb;
  has_filter boolean := false;
  kind_sql text := '';
  search_sql text := '';
  filter_join_sql text := '';
  filter_sql text := '';
  target_table text;
begin
  if auth.uid() is null then
    raise exception using errcode = '28000', message = 'authentication required';
  end if;
  if p_candidates then
    perform private.dataset_display_require_manager();
  end if;
  if p_kind is null or p_kind not in ('all', 'lifecyclemodel', 'process', 'flow', 'flowproperty', 'unitgroup', 'source', 'contact')
    or p_visibility is null or p_visibility not in ('all', 'visible', 'hidden')
    or p_query is null or pg_catalog.octet_length(p_query) > 512
    or p_page_size is null or p_page_size not between 1 and 100
    or p_page is null or p_page not between 1 and 1000000 then
    raise exception using errcode = '22023', message = 'invalid display list filters or pagination';
  end if;
  perform private.dataset_catalog_filter_validate(filter_json);
  if filter_json ?| array['datasetId', 'sourceEntityKinds'] then
    raise exception using errcode = '22023', message = 'display lists do not accept identity filters';
  end if;
  if p_kind = 'all' and pg_catalog.jsonb_array_length(coalesce(filter_json -> 'classification', '[]'::jsonb)) > 0 then
    raise exception using errcode = '22023', message = 'select a dataset kind before classification';
  end if;

  -- H2: Only treat typeOfDataSet as Process-specific and flowType/asInput as Flow-specific.
  -- When p_kind = 'all', any of these keys remains a JSON containment filter for the other kinds.
  filter_check := filter_json;
  if filter_check ? 'classification' then
    if pg_catalog.jsonb_array_length(filter_check -> 'classification') > 0 then
      has_filter := true;
    end if;
    filter_check := filter_check - 'classification';
  end if;
  if filter_check ? 'flowReference' then
    has_filter := true;
    filter_check := filter_check - 'flowReference';
  end if;
  if p_kind = 'process' and filter_check ? 'typeOfDataSet' then
    if coalesce(nullif(pg_catalog.btrim(filter_check ->> 'typeOfDataSet'), ''), 'all') <> 'all' then
      has_filter := true;
    end if;
    filter_check := filter_check - 'typeOfDataSet';
  elsif p_kind = 'flow' then
    if filter_check ? 'flowType' then
      if nullif(pg_catalog.btrim(filter_check ->> 'flowType'), '') is not null then
        has_filter := true;
      end if;
      filter_check := filter_check - 'flowType';
    end if;
    if filter_check ? 'asInput' then
      if coalesce(nullif(pg_catalog.btrim(filter_check ->> 'asInput'), ''), 'false')::boolean then
        has_filter := true;
      end if;
      filter_check := filter_check - 'asInput';
    end if;
  end if;
  if filter_check <> '{}'::jsonb then
    has_filter := true;
  end if;

  if p_kind <> 'all' then
    kind_sql := pg_catalog.format(' and c.dataset_kind = %L', p_kind);
    target_table := case p_kind
      when 'lifecyclemodel' then 'lifecyclemodels'
      when 'process' then 'processes'
      when 'flow' then 'flows'
      when 'flowproperty' then 'flowproperties'
      when 'unitgroup' then 'unitgroups'
      when 'source' then 'sources'
      else 'contacts'
    end;
  end if;
  if p_query <> '' then
    search_sql := ' and (strpos(lower(coalesce(c.name::text, '''')), lower($3)) > 0 or strpos(c.dataset_id::text, lower($3)) > 0)';
  end if;
  if has_filter then
    if target_table is not null then
      filter_join_sql := pg_catalog.format(
        ' join public.%I src on src.id = c.dataset_id and src.version = c.dataset_version::character(9)',
        target_table
      );
      filter_sql := ' and private.dataset_catalog_filter_matches(c.dataset_kind, src.json, $7)';
    else
      filter_sql := ' and private.dataset_catalog_filter_matches(c.dataset_kind, private.dataset_catalog_source_json(c.dataset_kind, c.dataset_id, c.dataset_version), $7)';
    end if;
  end if;

  execute $query$
    with eligible as materialized (
      select c.dataset_kind, c.dataset_id, c.dataset_version, coalesce(s.is_visible, false) as is_visible
      from private.dataset_display_catalog c
      left join private.dataset_display_settings s using(dataset_kind, dataset_id, dataset_version)
      $query$ || filter_join_sql || $query$
      where true
        $query$ || kind_sql || $query$
        and ($6 or s.is_visible)
        and ($2 = 'all' or ($2 = 'visible' and s.is_visible) or ($2 = 'hidden' and not coalesce(s.is_visible, false)))
    $query$ || search_sql || filter_sql || $query$
    ), page as materialized (
      select * from eligible order by dataset_kind, dataset_id, dataset_version desc limit $4 offset ($5::bigint - 1) * $4
    ), hydrated as (
      select page.*, case when octet_length(c.name::text) <= 16384 then c.name else null end as name,
        private.dataset_catalog_display_metadata(
          page.dataset_kind,
          private.dataset_catalog_source_json(page.dataset_kind, page.dataset_id, page.dataset_version)
        ) as metadata
      from page cross join lateral (
        select source.name from private.dataset_display_catalog source
        where source.dataset_kind = page.dataset_kind
          and source.dataset_id = page.dataset_id
          and source.dataset_version = page.dataset_version
        offset 0
      ) c
    ) select jsonb_build_object(
      'data', coalesce((
        select jsonb_agg(
          (case when $6 then to_jsonb(hydrated) - 'metadata' else to_jsonb(hydrated) - 'metadata' - 'is_visible' end) || hydrated.metadata
          order by dataset_kind, dataset_id, dataset_version desc
        ) from hydrated
      ), '[]'::jsonb),
      'total', (select count(*) from eligible)
    )
  $query$ into result_json using p_kind, p_visibility, p_query, p_page_size, p_page, p_candidates, filter_json;
  return result_json;
end;
$_$;

-- 5a. private.search_processes_latest_v2_impl: push source-specific visibility into PGroonga scan
--     and late-materialize json. Preserves 'p.search_text &@~| $11', 'exact_query_id', 'join lateral'.
create or replace function private.search_processes_latest_v2_impl(
  query_text text,
  filter_condition jsonb default '{}'::jsonb,
  page_size bigint default 10,
  page_current bigint default 1,
  data_source text default 'tg'::text,
  this_user_id text default ''::text,
  team_id_filter uuid default null::uuid,
  state_code_filter integer default null::integer,
  type_of_data_set_filter text default 'all'::text,
  query_terms text[] default null::text[],
  owner_draft_only boolean default false
)
returns table(
  rank bigint,
  id uuid,
  "json" jsonb,
  version character,
  modified_at timestamp with time zone,
  team_id uuid,
  model_id uuid,
  total_count bigint
)
language plpgsql
security definer
set search_path to 'private', 'api', 'public', 'util', 'extensions', 'extensions', 'pg_temp'
set statement_timeout to '60s'
as $_$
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

-- 5b. private.search_lifecyclemodels_latest_impl: push source-specific visibility into PGroonga scan
--     and late-materialize json. Preserves 'l.search_text &@~| $10', 'with text_matches as materialized',
--     'from text_matches l', 'join lateral', 'exact_query_id'.
create or replace function private.search_lifecyclemodels_latest_impl(
  query_text text,
  filter_condition jsonb default '{}'::jsonb,
  page_size bigint default 10,
  page_current bigint default 1,
  data_source text default 'tg'::text,
  this_user_id text default ''::text,
  team_id_filter uuid default null::uuid,
  state_code_filter integer default null::integer,
  query_terms text[] default null::text[]
)
returns table(
  rank bigint,
  id uuid,
  "json" jsonb,
  version character,
  modified_at timestamp with time zone,
  team_id uuid,
  total_count bigint
)
language plpgsql
security definer
set search_path to 'private', 'api', 'public', 'util', 'extensions', 'extensions', 'pg_temp'
set statement_timeout to '60s'
as $_$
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

-- 5c. api._search_simple_dataset_latest: push source-specific visibility into PGroonga scan
--     and late-materialize json. Preserves 'd.search_text &@~ $1', 'join lateral', 'exact_query_id'.
create or replace function api._search_simple_dataset_latest(
  p_table regclass,
  query_text text,
  filter_condition jsonb default '{}'::jsonb,
  page_size bigint default 10,
  page_current bigint default 1,
  data_source text default 'tg'::text,
  this_user_id text default ''::text,
  team_id_filter uuid default null::uuid,
  state_code_filter integer default null::integer
)
returns table(
  rank bigint,
  id uuid,
  "json" jsonb,
  version character,
  modified_at timestamp with time zone,
  team_id uuid,
  total_count bigint
)
language plpgsql
set search_path to 'api', 'private', 'public', 'util', 'extensions', 'extensions', 'pg_temp'
set statement_timeout to '60s'
as $_$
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

-- 5d. private.search_flows_latest_impl: remove redundant validations, push source-specific visibility
--     into PGroonga scan. Preserves exact raw_793_type_gate prelude markers and 'f.search_text &@~| $14'.
create or replace function private.search_flows_latest_impl(
  query_text text,
  filter_condition jsonb default '{}'::jsonb,
  page_size bigint default 10,
  page_current bigint default 1,
  data_source text default 'tg'::text,
  this_user_id text default ''::text,
  team_id_filter uuid default null::uuid,
  state_code_filter integer default null::integer,
  query_terms text[] default null::text[]
)
returns table(
  rank bigint,
  id uuid,
  "json" jsonb,
  version character,
  modified_at timestamp with time zone,
  team_id uuid,
  total_count bigint
)
language plpgsql
security definer
set search_path to 'private', 'api', 'public', 'util', 'extensions', 'extensions', 'pg_temp'
set statement_timeout to '60s'
as $_$
declare
  normalized_page_size bigint;
  normalized_page_current bigint;
  normalized_data_source text;
  effective_user_id uuid;
  can_read_team_filter boolean;
  exact_query_id uuid;
  filter_condition_jsonb jsonb;
  flow_type text;
  flow_type_array text[];
  as_input boolean;
  classification_filter jsonb;
  json_filter_clause text;
  visibility_f text;
  visibility_f2 text;
  v_sql text;
  escaped_query_terms text[];
  text_match_clause text;
  use_type_keys boolean := false;
begin
  normalized_page_size := greatest(coalesce(page_size, 10), 1);
  normalized_page_current := greatest(coalesce(page_current, 1), 1);
  normalized_data_source := coalesce(nullif(lower(btrim(data_source)), ''), 'tg');
  effective_user_id := private.dataset_search_effective_user_id(this_user_id);
  can_read_team_filter := private.dataset_search_can_read_team_filter(team_id_filter, effective_user_id);
  exact_query_id := case
    when coalesce(btrim(query_text) ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$', false)
      then btrim(query_text)::uuid
    else null::uuid
  end;
  filter_condition_jsonb := coalesce(filter_condition, '{}'::jsonb);
  perform private.dataset_catalog_filter_validate(filter_condition_jsonb);
  escaped_query_terms := private.pgroonga_escape_query_terms(query_terms);
  if cardinality(escaped_query_terms) = 0 then
    escaped_query_terms := private.pgroonga_escape_query_terms(array[query_text]);
  end if;
  text_match_clause := 'where f.search_text &@~| $14';

  flow_type := nullif(btrim(filter_condition_jsonb ->> 'flowType'), '');
  if flow_type is not null then
    flow_type_array := string_to_array(flow_type, ',');
  else
    flow_type_array := null;
  end if;
  filter_condition_jsonb := filter_condition_jsonb - 'flowType';

  if filter_condition_jsonb ? 'asInput' then
    as_input := nullif(btrim(filter_condition_jsonb ->> 'asInput'), '')::boolean;
  else
    as_input := null;
  end if;
  filter_condition_jsonb := filter_condition_jsonb - 'asInput';

  classification_filter := '[]'::jsonb;

  if exact_query_id is not null then
    return query
      with matched_ids as (
        select f.id, 1.0::double precision as search_score
        from public.flows f
        where f.id = exact_query_id
          and private.dataset_catalog_filter_matches(null, f.json, filter_condition_jsonb)
          and (
            (((normalized_data_source = 'tg' and f.state_code = 100) or (normalized_data_source = 'ex' and f.state_code = -1 and (select auth.uid()) is not null)) and (team_id_filter is null or f.team_id = team_id_filter))
            or (normalized_data_source = 'co' and f.state_code = 200 and (team_id_filter is null or f.team_id = team_id_filter))
            or (normalized_data_source = 'my' and effective_user_id is not null and f.user_id = effective_user_id and (state_code_filter is null or f.state_code = state_code_filter))
            or (normalized_data_source = 'te' and team_id_filter is not null and can_read_team_filter and f.team_id = team_id_filter and (state_code_filter is null or f.state_code = state_code_filter))
          )
          and (
            flow_type is null
            or (f.json #>> '{flowDataSet,modellingAndValidation,LCIMethod,typeOfDataSet}') = any(flow_type_array)
          )
          and (
            as_input is null
            or as_input = false
            or not (
              f.json @> '{"flowDataSet":{"flowInformation":{"dataSetInformation":{"classificationInformation":{"common:elementaryFlowCategorization":{"common:category":[{"#text":"Emissions","@level":"0"}]}}}}}}'
            )
          )
        group by f.id
      ),
      latest_rows as (
        select matched_ids.id, latest_row.version, latest_row.modified_at, latest_row.team_id, matched_ids.search_score
        from matched_ids
        join lateral (
          select f2.version, f2.modified_at, f2.team_id
          from public.flows f2
          where f2.id = matched_ids.id
            and (
              (((normalized_data_source = 'tg' and f2.state_code = 100) or (normalized_data_source = 'ex' and f2.state_code = -1 and (select auth.uid()) is not null)) and (team_id_filter is null or f2.team_id = team_id_filter))
              or (normalized_data_source = 'co' and f2.state_code = 200 and (team_id_filter is null or f2.team_id = team_id_filter))
              or (normalized_data_source = 'my' and effective_user_id is not null and f2.user_id = effective_user_id and (state_code_filter is null or f2.state_code = state_code_filter))
              or (normalized_data_source = 'te' and team_id_filter is not null and can_read_team_filter and f2.team_id = team_id_filter and (state_code_filter is null or f2.state_code = state_code_filter))
            )
            and (case when coalesce(filter_condition_jsonb -> 'classification', '[]'::jsonb) = '[]'::jsonb then true else private.dataset_catalog_filter_matches(null, f2.json, filter_condition_jsonb || jsonb_strip_nulls(jsonb_build_object('flowType', flow_type, 'asInput', as_input))) end)
          order by f2.version desc, f2.modified_at desc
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
      join public.flows payload
        on payload.id = paged_rows.id
       and payload.version = paged_rows.version
      order by paged_rows.rank, paged_rows.id;
    return;
  end if;

  json_filter_clause := case
    when filter_condition_jsonb = '{}'::jsonb then ''
    else 'and private.dataset_catalog_filter_matches(NULL, f.json, $2)'
  end;

  -- Statistics choose only the execution strategy, never the result universe.
  -- Retain the original filter path when type statistics are absent or broad.
  if flow_type is not null then
    select coalesce((
      select sum(coalesce(
        (select stats.most_common_freqs[item.ordinality::integer]
         from unnest(stats.most_common_vals::text::text[]) with ordinality item(value, ordinality)
         where item.value = requested.value limit 1),
        greatest(1.0 - stats.null_frac - coalesce(
          (select sum(frequency) from unnest(stats.most_common_freqs) frequency), 0.0), 0.0)
        / greatest(stats.n_distinct - coalesce(array_length(stats.most_common_freqs, 1), 0), 1.0)
      ))
      from (select distinct unnest(flow_type_array) as value) requested
    ), 1.0) <= 0.20
    into use_type_keys
    from pg_catalog.pg_stats stats
    where stats.schemaname = 'public' and stats.tablename = 'flows_json_typeofdataset'
      and stats.attname = 'expr' and stats.n_distinct > 0
      and stats.most_common_vals is not null
    limit 1;
    use_type_keys := coalesce(use_type_keys, false);
  end if;

  visibility_f := case normalized_data_source
    when 'tg' then 'f.state_code = 100 and ($7 is null or f.team_id = $7)'
    when 'ex' then 'f.state_code = -1 and (select auth.uid()) is not null and ($7 is null or f.team_id = $7)'
    when 'co' then 'f.state_code = 200 and ($7 is null or f.team_id = $7)'
    when 'my' then '$6 is not null and f.user_id = $6 and ($8 is null or f.state_code = $8)'
    when 'te' then '$7 is not null and $9 and f.team_id = $7 and ($8 is null or f.state_code = $8)'
    else 'false'
  end;
  visibility_f2 := replace(visibility_f, 'f.', 'f2.');

  v_sql := format($sql$
    with type_keys as materialized (
      select f.id, f.version
      from public.flows f
      where $15 and $10 is not null
        and (%3$s)
        and (f.json -> 'flowDataSet' -> 'modellingAndValidation' -> 'LCIMethod' ->> 'typeOfDataSet') = any($11)
    ),
    text_matches as materialized (
      select f.id,
             case when (%3$s)
        %1$s
        and (
          $10 is null
          or case when $15 then (f.id, f.version) in (select type_keys.id, type_keys.version from type_keys)
                  else (f.json #>> '{flowDataSet,modellingAndValidation,LCIMethod,typeOfDataSet}') = any($11) end
        )
        and (
          $12 is null
          or $12 = false
          or not (
            f.json @> '{"flowDataSet":{"flowInformation":{"dataSetInformation":{"classificationInformation":{"common:elementaryFlowCategorization":{"common:category":[{"#text":"Emissions","@level":"0"}]}}}}}}'
          )
        )
        then true else false end as accepted,
             pgroonga_score(f.tableoid, f.ctid) as search_score
      from public.flows f
      %2$s
    ),
    matched_ids as (
      select f.id, max(f.search_score) as search_score
      from text_matches f
      where f.accepted
      group by f.id
    ),
    latest_rows as (
      select matched_ids.id, latest_row.version, latest_row.modified_at, matched_ids.search_score
      from matched_ids
      join lateral (
        select f2.version, f2.modified_at
        from public.flows f2
        where f2.id = matched_ids.id
          and (%4$s)
          and (case when coalesce($2 -> 'classification', '[]'::jsonb) = '[]'::jsonb then true else (private.dataset_catalog_filter_matches(NULL, f2.json, ($2 || jsonb_strip_nulls(jsonb_build_object('flowType', $10, 'asInput', $12))))) end)
        order by f2.version desc, f2.modified_at desc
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
      select ranked_rows.*
      from ranked_rows
      order by ranked_rows.rank, ranked_rows.id
      limit $3
      offset ($4 - 1) * $3
    )
    select paged_rows.rank, paged_rows.id, payload.json, paged_rows.version,
           paged_rows.modified_at, payload.team_id, paged_rows.total_count
    from paged_rows
    join public.flows payload
      on payload.id = paged_rows.id
     and payload.version = paged_rows.version
    order by paged_rows.rank, paged_rows.id
  $sql$, json_filter_clause, text_match_clause, visibility_f, visibility_f2);

  return query execute v_sql
    using query_text, filter_condition_jsonb, normalized_page_size, normalized_page_current,
          normalized_data_source, effective_user_id, team_id_filter, state_code_filter,
          can_read_team_filter, flow_type, flow_type_array, as_input, classification_filter,
          escaped_query_terms, use_type_keys;
end;
$_$;

-- 6a. private.hybrid_search_flows_v2_impl: late-materialize json (keep frozen 12-arg signature & guards).
create or replace function private.hybrid_search_flows_v2_impl(
  query_text text,
  query_embedding text,
  filter_condition text default ''::text,
  match_threshold double precision default 0.5,
  match_count integer default 20,
  lexical_weight double precision default 0.5,
  semantic_weight double precision default 0.5,
  rrf_k integer default 10,
  data_source text default 'tg'::text,
  page_size integer default 10,
  page_current integer default 1,
  query_terms text[] default null::text[]
)
returns table(
  id uuid,
  "json" jsonb,
  version character,
  modified_at timestamp with time zone,
  team_id uuid,
  total_count bigint
)
language plpgsql
set statement_timeout to '60s'
set search_path to 'private', 'api', 'public', 'util', 'extensions', 'extensions', 'pg_temp'
as $$
declare
  candidate_limit integer;
  semantic_match_count integer;
  filter_condition_jsonb jsonb;
  text_weight double precision;
begin
  candidate_limit := greatest(coalesce(match_count, 20), coalesce(page_size, 10)) * 10;
  semantic_match_count := greatest(coalesce(match_count, 20), coalesce(page_size, 10));
  filter_condition_jsonb := coalesce(nullif(btrim(filter_condition), ''), '{}')::jsonb;
  perform private.dataset_catalog_filter_validate(filter_condition_jsonb);
  text_weight := coalesce(lexical_weight, 0);

  return query
    with text_matches as (
      select ts.rank as text_rank, ts.id as text_id
      from api.search_flows_latest(
        query_text,
        filter_condition_jsonb,
        '{}'::jsonb,
        candidate_limit,
        1,
        data_source,
        '',
        null::uuid,
        null::integer,
        query_terms
      ) ts
    ),
    semantic as (
      select ss.rank as ss_rank, ss.id as ss_id
      from private.semantic_flow_candidates(
        query_embedding,
        filter_condition,
        match_threshold,
        semantic_match_count,
        data_source
      ) ss
    ),
    fused_raw as (
      select
        coalesce(text_matches.text_id, semantic.ss_id) as id,
        coalesce(1.0 / (rrf_k + text_matches.text_rank), 0.0) * text_weight
          + coalesce(1.0 / (rrf_k + semantic.ss_rank), 0.0) * semantic_weight as score
      from text_matches
      full outer join semantic on text_matches.text_id = semantic.ss_id
    ),
    fused as (
      select fused_raw.id, sum(fused_raw.score) as score
      from fused_raw
      where fused_raw.id is not null
      group by fused_raw.id
    ),
    visible_rows as (
      select f.id, f.version, f.modified_at, f.team_id, fused.score
      from public.flows f
      join fused on fused.id = f.id
      where (
        (((data_source = 'tg' and f.state_code = 100) or (data_source = 'ex' and f.state_code = -1 and (select auth.uid()) is not null)))
        or (data_source = 'co' and f.state_code = 200)
        or (data_source = 'my' and f.user_id = auth.uid())
        or (
          data_source = 'te'
          and exists (
            select 1
            from private.roles r
            where r.user_id = auth.uid()
              and r.team_id = f.team_id
              and r.role::text in ('admin', 'member', 'owner')
          )
        )
      ) and (case when coalesce(filter_condition_jsonb -> 'classification', '[]'::jsonb) = '[]'::jsonb then true else private.dataset_catalog_filter_matches(null, f.json, filter_condition_jsonb) end)
    ),
    latest_rows as (
      select distinct on (visible_rows.id)
        visible_rows.id,
        visible_rows.version,
        visible_rows.modified_at,
        visible_rows.team_id,
        visible_rows.score
      from visible_rows
      order by visible_rows.id, visible_rows.version desc, visible_rows.modified_at desc
    ),
    counted_rows as (
      select latest_rows.*, count(*) over()::bigint as total_count
      from latest_rows
    ),
    paged_rows as materialized (
      select
        counted_rows.id,
        counted_rows.version,
        counted_rows.modified_at,
        counted_rows.team_id,
        counted_rows.score,
        counted_rows.total_count
      from counted_rows
      order by counted_rows.score desc, counted_rows.modified_at desc, counted_rows.id
      limit greatest(coalesce(page_size, 10), 1)
      offset (greatest(coalesce(page_current, 1), 1) - 1) * greatest(coalesce(page_size, 10), 1)
    )
    select
      paged_rows.id,
      payload.json,
      paged_rows.version,
      paged_rows.modified_at,
      paged_rows.team_id,
      paged_rows.total_count
    from paged_rows
    join public.flows payload
      on payload.id = paged_rows.id
     and payload.version = paged_rows.version
    order by paged_rows.score desc, paged_rows.modified_at desc, paged_rows.id;
end;
$$;

-- 6b. private.hybrid_search_processes_v2_impl: late-materialize json (keep frozen 12-arg signature & guards).
create or replace function private.hybrid_search_processes_v2_impl(
  query_text text,
  query_embedding text,
  filter_condition text default ''::text,
  match_threshold double precision default 0.5,
  match_count integer default 20,
  lexical_weight double precision default 0.5,
  semantic_weight double precision default 0.5,
  rrf_k integer default 10,
  data_source text default 'tg'::text,
  page_size integer default 10,
  page_current integer default 1,
  query_terms text[] default null::text[]
)
returns table(
  id uuid,
  "json" jsonb,
  version character,
  modified_at timestamp with time zone,
  model_id uuid,
  team_id uuid,
  total_count bigint
)
language plpgsql
set statement_timeout to '60s'
set search_path to 'private', 'api', 'public', 'util', 'extensions', 'extensions', 'pg_temp'
as $$
declare
  candidate_limit integer;
  semantic_match_count integer;
  filter_condition_jsonb jsonb;
  text_weight double precision;
begin
  candidate_limit := greatest(coalesce(match_count, 20), coalesce(page_size, 10)) * 10;
  semantic_match_count := greatest(coalesce(match_count, 20), coalesce(page_size, 10));
  filter_condition_jsonb := coalesce(nullif(btrim(filter_condition), ''), '{}')::jsonb;
  perform private.dataset_catalog_filter_validate(filter_condition_jsonb);
  text_weight := coalesce(lexical_weight, 0);

  return query
    with text_matches as (
      select ts.rank as text_rank, ts.id as text_id
      from api.search_processes_latest(
        query_text,
        filter_condition_jsonb,
        '{}'::jsonb,
        candidate_limit,
        1,
        data_source,
        '',
        null::uuid,
        null::integer,
        'all',
        query_terms
      ) ts
    ),
    semantic as (
      select ss.rank as ss_rank, ss.id as ss_id
      from private.semantic_process_candidates(
        query_embedding,
        filter_condition,
        match_threshold,
        semantic_match_count,
        data_source
      ) ss
    ),
    fused_raw as (
      select
        coalesce(text_matches.text_id, semantic.ss_id) as id,
        coalesce(1.0 / (rrf_k + text_matches.text_rank), 0.0) * text_weight
          + coalesce(1.0 / (rrf_k + semantic.ss_rank), 0.0) * semantic_weight as score
      from text_matches
      full outer join semantic on text_matches.text_id = semantic.ss_id
    ),
    fused as (
      select fused_raw.id, sum(fused_raw.score) as score
      from fused_raw
      where fused_raw.id is not null
      group by fused_raw.id
    ),
    visible_rows as (
      select p.id, p.version, p.modified_at, p.model_id, p.team_id, fused.score
      from public.processes p
      join fused on fused.id = p.id
      where (
        (((data_source = 'tg' and p.state_code = 100) or (data_source = 'ex' and p.state_code = -1 and (select auth.uid()) is not null)))
        or (data_source = 'co' and p.state_code = 200)
        or (data_source = 'my' and p.user_id = auth.uid())
        or (
          data_source = 'te'
          and exists (
            select 1
            from private.roles r
            where r.user_id = auth.uid()
              and r.team_id = p.team_id
              and r.role::text in ('admin', 'member', 'owner')
          )
        )
      ) and (case when coalesce(filter_condition_jsonb -> 'classification', '[]'::jsonb) = '[]'::jsonb then true else private.dataset_catalog_filter_matches(null, p.json, filter_condition_jsonb) end)
    ),
    latest_rows as (
      select distinct on (visible_rows.id)
        visible_rows.id,
        visible_rows.version,
        visible_rows.modified_at,
        visible_rows.model_id,
        visible_rows.team_id,
        visible_rows.score
      from visible_rows
      order by visible_rows.id, visible_rows.version desc, visible_rows.modified_at desc
    ),
    counted_rows as (
      select latest_rows.*, count(*) over()::bigint as total_count
      from latest_rows
    ),
    paged_rows as materialized (
      select
        counted_rows.id,
        counted_rows.version,
        counted_rows.modified_at,
        counted_rows.model_id,
        counted_rows.team_id,
        counted_rows.score,
        counted_rows.total_count
      from counted_rows
      order by counted_rows.score desc, counted_rows.modified_at desc, counted_rows.id
      limit greatest(coalesce(page_size, 10), 1)
      offset (greatest(coalesce(page_current, 1), 1) - 1) * greatest(coalesce(page_size, 10), 1)
    )
    select
      paged_rows.id,
      payload.json,
      paged_rows.version,
      paged_rows.modified_at,
      paged_rows.model_id,
      paged_rows.team_id,
      paged_rows.total_count
    from paged_rows
    join public.processes payload
      on payload.id = paged_rows.id
     and payload.version = paged_rows.version
    order by paged_rows.score desc, paged_rows.modified_at desc, paged_rows.id;
end;
$$;

-- 6c. private.hybrid_search_lifecyclemodels_v2_impl: late-materialize json.
create or replace function private.hybrid_search_lifecyclemodels_v2_impl(
  query_text text,
  query_embedding text,
  filter_condition text default ''::text,
  match_threshold double precision default 0.5,
  match_count integer default 20,
  lexical_weight double precision default 0.5,
  semantic_weight double precision default 0.5,
  rrf_k integer default 10,
  data_source text default 'tg'::text,
  page_size integer default 10,
  page_current integer default 1,
  query_terms text[] default null::text[]
)
returns table(
  id uuid,
  "json" jsonb,
  version character,
  modified_at timestamp with time zone,
  team_id uuid,
  total_count bigint
)
language plpgsql
set statement_timeout to '60s'
set search_path to 'private', 'api', 'public', 'util', 'extensions', 'extensions', 'pg_temp'
as $$
declare
  candidate_limit integer;
  semantic_match_count integer;
  filter_condition_jsonb jsonb;
  text_weight double precision;
begin
  candidate_limit := greatest(coalesce(match_count, 20), coalesce(page_size, 10)) * 10;
  semantic_match_count := greatest(coalesce(match_count, 20), coalesce(page_size, 10));
  filter_condition_jsonb := coalesce(nullif(btrim(filter_condition), ''), '{}')::jsonb;
  perform private.dataset_catalog_filter_validate(filter_condition_jsonb);
  text_weight := coalesce(lexical_weight, 0);

  return query
    with text_matches as (
      select ts.rank as text_rank, ts.id as text_id
      from api.search_lifecyclemodels_latest(
        query_text,
        filter_condition_jsonb,
        '{}'::jsonb,
        candidate_limit,
        1,
        data_source,
        '',
        null::uuid,
        null::integer,
        query_terms
      ) ts
    ),
    semantic as (
      select ss.rank as ss_rank, ss.id as ss_id
      from private.semantic_lifecyclemodel_candidates(
        query_embedding,
        filter_condition,
        match_threshold,
        semantic_match_count,
        data_source
      ) ss
    ),
    fused_raw as (
      select
        coalesce(text_matches.text_id, semantic.ss_id) as id,
        coalesce(1.0 / (rrf_k + text_matches.text_rank), 0.0) * text_weight
          + coalesce(1.0 / (rrf_k + semantic.ss_rank), 0.0) * semantic_weight as score
      from text_matches
      full outer join semantic on text_matches.text_id = semantic.ss_id
    ),
    fused as (
      select fused_raw.id, sum(fused_raw.score) as score
      from fused_raw
      where fused_raw.id is not null
      group by fused_raw.id
    ),
    visible_rows as (
      select l.id, l.version, l.modified_at, l.team_id, fused.score
      from public.lifecyclemodels l
      join fused on fused.id = l.id
      where (
        (((data_source = 'tg' and l.state_code = 100) or (data_source = 'ex' and l.state_code = -1 and (select auth.uid()) is not null)))
        or (data_source = 'co' and l.state_code = 200)
        or (data_source = 'my' and l.user_id = auth.uid())
        or (
          data_source = 'te'
          and exists (
            select 1
            from private.roles r
            where r.user_id = auth.uid()
              and r.team_id = l.team_id
              and r.role::text in ('admin', 'member', 'owner')
          )
        )
      ) and (case when coalesce(filter_condition_jsonb -> 'classification', '[]'::jsonb) = '[]'::jsonb then true else private.dataset_catalog_filter_matches(null, l.json, filter_condition_jsonb) end)
    ),
    latest_rows as (
      select distinct on (visible_rows.id)
        visible_rows.id,
        visible_rows.version,
        visible_rows.modified_at,
        visible_rows.team_id,
        visible_rows.score
      from visible_rows
      order by visible_rows.id, visible_rows.version desc, visible_rows.modified_at desc
    ),
    counted_rows as (
      select latest_rows.*, count(*) over()::bigint as total_count
      from latest_rows
    ),
    paged_rows as materialized (
      select
        counted_rows.id,
        counted_rows.version,
        counted_rows.modified_at,
        counted_rows.team_id,
        counted_rows.score,
        counted_rows.total_count
      from counted_rows
      order by counted_rows.score desc, counted_rows.modified_at desc, counted_rows.id
      limit greatest(coalesce(page_size, 10), 1)
      offset (greatest(coalesce(page_current, 1), 1) - 1) * greatest(coalesce(page_size, 10), 1)
    )
    select
      paged_rows.id,
      payload.json,
      paged_rows.version,
      paged_rows.modified_at,
      paged_rows.team_id,
      paged_rows.total_count
    from paged_rows
    join public.lifecyclemodels payload
      on payload.id = paged_rows.id
     and payload.version = paged_rows.version
    order by paged_rows.score desc, paged_rows.modified_at desc, paged_rows.id;
end;
$$;

-- 6d. private.hybrid_search_lifecyclemodels_catalog: late-materialize json (keep INVOKER & row_security=on).
set local role api_internal_executor;

create or replace function private.hybrid_search_lifecyclemodels_catalog(
  p_table regclass,
  query_text text,
  query_embedding text,
  filter_condition text default ''::text,
  match_threshold double precision default 0.5,
  match_count integer default 20,
  lexical_weight double precision default 0.5,
  semantic_weight double precision default 0.5,
  rrf_k integer default 10,
  data_source text default 'tg'::text,
  page_size integer default 10,
  page_current integer default 1,
  query_terms text[] default null::text[],
  state_code_filter integer default null::integer,
  team_id_filter uuid default null::uuid
)
returns table(
  id uuid,
  "json" jsonb,
  version character,
  modified_at timestamp with time zone,
  team_id uuid,
  total_count bigint
)
language plpgsql
set row_security to 'on'
set search_path to 'private', 'api', 'public', 'util', 'extensions', 'extensions', 'pg_temp'
set statement_timeout to '60s'
set plan_cache_mode to 'force_custom_plan'
as $_$
declare
  normalized_data_source text;
  normalized_match_count integer;
  semantic_match_count integer;
  normalized_page_size integer;
  normalized_page_current integer;
  candidate_limit integer;
  normalized_rrf_k integer;
  filter_condition_jsonb jsonb;
  escaped_query_terms text[];
  effective_user_id uuid;
  can_read_team_filter boolean;
  visibility_clause text;
  json_filter_clause text;
  text_match_clause text;
  text_weight double precision;
  hybrid_sql text;
begin
  if p_table is distinct from 'public.lifecyclemodels'::regclass then
    raise exception 'unsupported hybrid dataset table: %', p_table;
  end if;

  normalized_data_source := coalesce(nullif(lower(btrim(data_source)), ''), 'tg');
  normalized_match_count := least(greatest(coalesce(match_count, 20), 1), 200);
  normalized_page_size := least(greatest(coalesce(page_size, 10), 1), 200);
  normalized_page_current := greatest(coalesce(page_current, 1), 1);
  semantic_match_count := greatest(normalized_match_count, normalized_page_size);
  candidate_limit := least(greatest(normalized_match_count, normalized_page_size) * 10, 5000);
  normalized_rrf_k := greatest(coalesce(rrf_k, 10), 1);
  filter_condition_jsonb := coalesce(nullif(btrim(filter_condition), ''), '{}')::jsonb;
  perform private.dataset_catalog_filter_validate(filter_condition_jsonb);
  escaped_query_terms := private.pgroonga_escape_query_terms(query_terms);
  if cardinality(escaped_query_terms) = 0 then
    escaped_query_terms := private.pgroonga_escape_query_terms(array[query_text]);
  end if;
  effective_user_id := private.dataset_search_effective_user_id('');
  can_read_team_filter := private.dataset_search_can_read_team_filter(
    team_id_filter,
    effective_user_id
  );
  text_weight := coalesce(lexical_weight, 0);

  if normalized_data_source = 'tg' then
    visibility_clause := 'd.state_code = 100 and ($5::uuid is null or d.team_id = $5)';
  elsif normalized_data_source = 'ex' then
    if auth.uid() is null then return; end if;
    visibility_clause := 'd.state_code = -1 and ($5::uuid is null or d.team_id = $5)';
  elsif normalized_data_source = 'co' then
    visibility_clause := 'd.state_code = 200 and ($5::uuid is null or d.team_id = $5)';
  elsif normalized_data_source = 'my' then
    if effective_user_id is null then
      return;
    end if;
    visibility_clause := 'd.user_id = $4 and ($6::integer is null or d.state_code = $6)';
  elsif normalized_data_source = 'te' then
    if team_id_filter is null or not can_read_team_filter then
      return;
    end if;
    visibility_clause := 'd.team_id = $5 and ($6::integer is null or d.state_code = $6)';
  else
    return;
  end if;

  json_filter_clause := case
    when filter_condition_jsonb = '{}'::jsonb then ''
    else 'and private.dataset_catalog_filter_matches(NULL, d.json, $2)'
  end;
  text_match_clause := case
    when cardinality(escaped_query_terms) = 0 then 'false'
    else 'd.search_text &@~| $1'
  end;

  hybrid_sql := format(
    $sql$
      with text_rows as materialized (
        select
          d.id,
          pgroonga_score(d.tableoid, d.ctid) as search_score
        from %1$s d
        where %2$s
          and %3$s
          %4$s
      ),
      text_scores as (
        select text_rows.id, max(text_rows.search_score) as search_score
        from text_rows
        group by text_rows.id
      ),
      text_matches as materialized (
        select
          rank() over (
            order by text_scores.search_score desc, text_scores.id
          )::bigint as text_rank,
          text_scores.id as text_id
        from text_scores
        order by text_scores.search_score desc, text_scores.id
        limit $7
      ),
      semantic as materialized (
        select
          candidate.rank as semantic_rank,
          candidate.id as semantic_id
        from private.semantic_lifecyclemodel_catalog_candidates(
          $8, $9, $10, $11, $12, $3, $6, $5
        ) candidate
      ),
      fused_raw as (
        select
          coalesce(text_matches.text_id, semantic.semantic_id) as id,
          coalesce(1.0 / ($13 + text_matches.text_rank), 0.0) * $14
          + coalesce(1.0 / ($13 + semantic.semantic_rank), 0.0) * $15 as score
        from text_matches
        full outer join semantic
          on text_matches.text_id = semantic.semantic_id
      ),
      fused as (
        select fused_raw.id, sum(fused_raw.score) as score
        from fused_raw
        where fused_raw.id is not null
        group by fused_raw.id
      ),
      visible_rows as (
        select d.id, d.version, d.modified_at, d.team_id, fused.score
        from %1$s d
        join fused on fused.id = d.id
        where %3$s and (case when coalesce($2 -> 'classification', '[]'::jsonb) = '[]'::jsonb then true else private.dataset_catalog_filter_matches(null, d.json, $2) end)
      ),
      latest_rows as (
        select distinct on (visible_rows.id)
          visible_rows.id,
          visible_rows.version,
          visible_rows.modified_at,
          visible_rows.team_id,
          visible_rows.score
        from visible_rows
        order by visible_rows.id, visible_rows.version desc, visible_rows.modified_at desc
      ),
      counted_rows as (
        select latest_rows.*, count(*) over()::bigint as total_count
        from latest_rows
      ),
      paged_rows as materialized (
        select
          counted_rows.id,
          counted_rows.version,
          counted_rows.modified_at,
          counted_rows.team_id,
          counted_rows.score,
          counted_rows.total_count
        from counted_rows
        order by counted_rows.score desc, counted_rows.modified_at desc, counted_rows.id
        limit $16
        offset ($17 - 1) * $16
      )
      select
        paged_rows.id,
        payload.json,
        paged_rows.version,
        paged_rows.modified_at,
        paged_rows.team_id,
        paged_rows.total_count
      from paged_rows
      join %1$s payload
        on payload.id = paged_rows.id
       and payload.version = paged_rows.version
      order by paged_rows.score desc, paged_rows.modified_at desc, paged_rows.id
    $sql$,
    p_table,
    text_match_clause,
    visibility_clause,
    json_filter_clause
  );

  return query execute hybrid_sql
    using escaped_query_terms, filter_condition_jsonb, normalized_data_source,
          effective_user_id, team_id_filter, state_code_filter, candidate_limit,
          p_table, query_embedding, filter_condition, match_threshold,
          semantic_match_count, normalized_rrf_k, text_weight,
          coalesce(semantic_weight, 0), normalized_page_size,
          normalized_page_current;
end;
$_$;

-- 6e. private.hybrid_search_simple_dataset_v2: late-materialize json.
reset role;

create or replace function private.hybrid_search_simple_dataset_v2(
  p_table regclass,
  query_text text,
  query_embedding text,
  filter_condition text default ''::text,
  match_threshold double precision default 0.5,
  match_count integer default 20,
  lexical_weight double precision default 0.5,
  semantic_weight double precision default 0.5,
  rrf_k integer default 10,
  data_source text default 'tg'::text,
  page_size integer default 10,
  page_current integer default 1,
  query_terms text[] default null::text[],
  state_code_filter integer default null::integer,
  team_id_filter uuid default null::uuid
)
returns table(
  id uuid,
  "json" jsonb,
  version character,
  modified_at timestamp with time zone,
  team_id uuid,
  total_count bigint
)
language plpgsql
security definer
set search_path to 'private', 'api', 'public', 'util', 'extensions', 'extensions', 'pg_temp'
set statement_timeout to '60s'
set plan_cache_mode to 'force_custom_plan'
as $_$
declare
  normalized_data_source text;
  normalized_match_count integer;
  semantic_match_count integer;
  normalized_page_size integer;
  normalized_page_current integer;
  candidate_limit integer;
  normalized_rrf_k integer;
  filter_condition_jsonb jsonb;
  escaped_query_terms text[];
  effective_user_id uuid;
  can_read_team_filter boolean;
  visibility_clause text;
  json_filter_clause text;
  text_match_clause text;
  text_weight double precision;
  hybrid_sql text;
begin
  if p_table not in (
    'public.contacts'::regclass,
    'public.flowproperties'::regclass,
    'public.sources'::regclass,
    'public.unitgroups'::regclass
  ) then
    raise exception 'unsupported hybrid dataset table: %', p_table;
  end if;

  normalized_data_source := coalesce(nullif(lower(btrim(data_source)), ''), 'tg');
  normalized_match_count := least(greatest(coalesce(match_count, 20), 1), 200);
  normalized_page_size := least(greatest(coalesce(page_size, 10), 1), 200);
  normalized_page_current := greatest(coalesce(page_current, 1), 1);
  semantic_match_count := greatest(normalized_match_count, normalized_page_size);
  candidate_limit := least(greatest(normalized_match_count, normalized_page_size) * 10, 5000);
  normalized_rrf_k := greatest(coalesce(rrf_k, 10), 1);
  filter_condition_jsonb := coalesce(nullif(btrim(filter_condition), ''), '{}')::jsonb;
  perform private.dataset_catalog_filter_validate(filter_condition_jsonb);
  escaped_query_terms := private.pgroonga_escape_query_terms(query_terms);
  if cardinality(escaped_query_terms) = 0 then
    escaped_query_terms := private.pgroonga_escape_query_terms(array[query_text]);
  end if;
  effective_user_id := private.dataset_search_effective_user_id('');
  can_read_team_filter := private.dataset_search_can_read_team_filter(
    team_id_filter,
    effective_user_id
  );
  text_weight := coalesce(lexical_weight, 0);

  if normalized_data_source = 'tg' then
    visibility_clause := 'd.state_code = 100 and ($5::uuid is null or d.team_id = $5)';
  elsif normalized_data_source = 'ex' then
    if auth.uid() is null then return; end if;
    visibility_clause := 'd.state_code = -1 and ($5::uuid is null or d.team_id = $5)';
  elsif normalized_data_source = 'co' then
    visibility_clause := 'd.state_code = 200 and ($5::uuid is null or d.team_id = $5)';
  elsif normalized_data_source = 'my' then
    if effective_user_id is null then
      return;
    end if;
    visibility_clause := 'd.user_id = $4 and ($6::integer is null or d.state_code = $6)';
  elsif normalized_data_source = 'te' then
    if team_id_filter is null or not can_read_team_filter then
      return;
    end if;
    visibility_clause := 'd.team_id = $5 and ($6::integer is null or d.state_code = $6)';
  else
    return;
  end if;

  json_filter_clause := case
    when filter_condition_jsonb = '{}'::jsonb then ''
    else 'and private.dataset_catalog_filter_matches(NULL, d.json, $2)'
  end;
  text_match_clause := case
    when cardinality(escaped_query_terms) = 0 then 'false'
    else 'd.search_text &@~| $1'
  end;

  hybrid_sql := format(
    $sql$
      with text_rows as materialized (
        select
          d.id,
          pgroonga_score(d.tableoid, d.ctid) as search_score
        from %1$s d
        where %2$s
          and %3$s
          %4$s
      ),
      text_scores as (
        select text_rows.id, max(text_rows.search_score) as search_score
        from text_rows
        group by text_rows.id
      ),
      text_matches as materialized (
        select
          rank() over (
            order by text_scores.search_score desc, text_scores.id
          )::bigint as text_rank,
          text_scores.id as text_id
        from text_scores
        order by text_scores.search_score desc, text_scores.id
        limit $7
      ),
      semantic as materialized (
        select
          candidate.rank as semantic_rank,
          candidate.id as semantic_id
        from private.semantic_simple_dataset_candidates(
          $8, $9, $10, $11, $12, $3, $6, $5
        ) candidate
      ),
      fused_raw as (
        select
          coalesce(text_matches.text_id, semantic.semantic_id) as id,
          coalesce(1.0 / ($13 + text_matches.text_rank), 0.0) * $14
          + coalesce(1.0 / ($13 + semantic.semantic_rank), 0.0) * $15 as score
        from text_matches
        full outer join semantic
          on text_matches.text_id = semantic.semantic_id
      ),
      fused as (
        select fused_raw.id, sum(fused_raw.score) as score
        from fused_raw
        where fused_raw.id is not null
        group by fused_raw.id
      ),
      visible_rows as (
        select d.id, d.version, d.modified_at, d.team_id, fused.score
        from %1$s d
        join fused on fused.id = d.id
        where %3$s and (case when coalesce($2 -> 'classification', '[]'::jsonb) = '[]'::jsonb then true else private.dataset_catalog_filter_matches(null, d.json, $2) end)
      ),
      latest_rows as (
        select distinct on (visible_rows.id)
          visible_rows.id,
          visible_rows.version,
          visible_rows.modified_at,
          visible_rows.team_id,
          visible_rows.score
        from visible_rows
        order by visible_rows.id, visible_rows.version desc, visible_rows.modified_at desc
      ),
      counted_rows as (
        select latest_rows.*, count(*) over()::bigint as total_count
        from latest_rows
      ),
      paged_rows as materialized (
        select
          counted_rows.id,
          counted_rows.version,
          counted_rows.modified_at,
          counted_rows.team_id,
          counted_rows.score,
          counted_rows.total_count
        from counted_rows
        order by counted_rows.score desc, counted_rows.modified_at desc, counted_rows.id
        limit $16
        offset ($17 - 1) * $16
      )
      select
        paged_rows.id,
        payload.json,
        paged_rows.version,
        paged_rows.modified_at,
        paged_rows.team_id,
        paged_rows.total_count
      from paged_rows
      join %1$s payload
        on payload.id = paged_rows.id
       and payload.version = paged_rows.version
      order by paged_rows.score desc, paged_rows.modified_at desc, paged_rows.id
    $sql$,
    p_table,
    text_match_clause,
    visibility_clause,
    json_filter_clause
  );

  return query execute hybrid_sql
    using escaped_query_terms, filter_condition_jsonb, normalized_data_source,
          effective_user_id, team_id_filter, state_code_filter, candidate_limit,
          p_table, query_embedding, filter_condition, match_threshold,
          semantic_match_count, normalized_rrf_k, text_weight,
          coalesce(semantic_weight, 0), normalized_page_size,
          normalized_page_current;
end;
$_$;

-- 6f. api.hybrid_search_flow_versions_v2: late-materialize payload json (keep SECURITY DEFINER & row_security=on).
set local role api_internal_executor;

create or replace function api.hybrid_search_flow_versions_v2(
  query_text text,
  query_embedding text,
  filter_condition jsonb default '{}'::jsonb,
  match_threshold double precision default 0.5,
  match_count integer default 200,
  lexical_weight double precision default 0.5,
  semantic_weight double precision default 0.5,
  rrf_k integer default 10,
  data_source text default 'tg'::text,
  page_size integer default 10,
  page_current integer default 1,
  query_terms text[] default null::text[],
  state_code_filter integer default null::integer,
  team_id_filter uuid default null::uuid
)
returns table(
  id uuid,
  "json" jsonb,
  version character,
  modified_at timestamp with time zone,
  team_id uuid,
  total_count bigint,
  semantic_route text,
  semantic_candidate_population integer,
  semantic_fallback_used boolean
)
language plpgsql
stable
security definer
parallel restricted
set search_path to ''
set statement_timeout to '60s'
set plan_cache_mode to 'force_custom_plan'
set jit to 'off'
set row_security to 'on'
as $$
declare
  v_source text := coalesce(nullif(pg_catalog.lower(pg_catalog.btrim(data_source)), ''), 'tg');
  v_actor uuid := private.dataset_search_effective_user_id('');
  v_filter jsonb := coalesce(filter_condition, '{}'::jsonb);
  v_residual jsonb;
  v_flow_types text[] := '{}'::text[];
  v_as_input boolean := false;
  v_classification jsonb := '[]'::jsonb;
  v_classification_codes text[] := '{}'::text[];
  v_elementary_codes text[] := '{}'::text[];
  v_query_embedding extensions.vector(1024);
begin
  if v_source not in ('tg', 'co', 'my', 'te', 'ex')
     or query_text is null or pg_catalog.btrim(query_text) = ''
     or match_count is distinct from 200
     or page_size is null or page_size not between 1 and 100
     or page_current is null or page_current not between 1 and 400
     or match_threshold is null or match_threshold not between 0 and 1
     or lexical_weight is null or lexical_weight not between 0 and 1
     or semantic_weight is null or semantic_weight not between 0 and 1
     or lexical_weight + semantic_weight <= 0
     or rrf_k is null or rrf_k not between 1 and 1000
     or pg_catalog.jsonb_typeof(v_filter) is distinct from 'object'
     or (state_code_filter < 0 and not (v_source = 'ex' and state_code_filter = -1))
     or (v_source = 'ex' and state_code_filter is not null and state_code_filter <> -1) then
    raise exception using errcode = '22023', message = 'invalid Next Flow Hybrid V2 request';
  end if;

  if v_filter ? 'flowType' then
    if pg_catalog.jsonb_typeof(v_filter -> 'flowType') <> 'string' then
      raise exception using errcode = '22023', message = 'invalid Next Flow Hybrid V2 request';
    end if;
    select coalesce(pg_catalog.array_agg(value order by value), '{}'::text[])
    into v_flow_types
    from (
      select distinct nullif(pg_catalog.btrim(item), '') as value
      from pg_catalog.regexp_split_to_table(v_filter ->> 'flowType', ',') as item
    ) as values
    where value is not null;
    if pg_catalog.cardinality(v_flow_types) = 0 or exists (
      select 1 from pg_catalog.unnest(v_flow_types) as value
      where value not in ('Elementary flow', 'Product flow', 'Waste flow', 'Other flow')
    ) then
      raise exception using errcode = '22023', message = 'invalid Next Flow Hybrid V2 request';
    end if;
  end if;

  if v_filter ? 'asInput' then
    if pg_catalog.jsonb_typeof(v_filter -> 'asInput') = 'boolean'
       or (
         pg_catalog.jsonb_typeof(v_filter -> 'asInput') = 'string'
         and pg_catalog.lower(v_filter ->> 'asInput') in ('true', 'false')
       ) then
      v_as_input := (v_filter ->> 'asInput')::boolean;
    else
      raise exception using errcode = '22023', message = 'invalid Next Flow Hybrid V2 request';
    end if;
  end if;

  if v_filter ? 'classification' then
    if pg_catalog.jsonb_typeof(v_filter -> 'classification') <> 'array'
       or pg_catalog.jsonb_array_length(v_filter -> 'classification') > 50
       or exists (
         select 1
         from pg_catalog.jsonb_array_elements(v_filter -> 'classification') as selected(item)
         where pg_catalog.jsonb_typeof(selected.item) <> 'object'
           or selected.item ->> 'scope' not in ('classification', 'elementary')
           or nullif(pg_catalog.btrim(selected.item ->> 'code'), '') is null
           or pg_catalog.length(selected.item ->> 'code') > 200
       ) then
      raise exception using errcode = '22023', message = 'invalid Next Flow Hybrid V2 request';
    end if;
    v_classification := v_filter -> 'classification';
  end if;

  -- Multi-system/path predicates run against each source before recall.
  -- The flat code sidecar cannot represent a complete system/path selector.
  v_classification_codes := '{}'::text[];
  v_elementary_codes := '{}'::text[];
  v_residual := v_filter - 'flowType' - 'asInput';
  perform private.dataset_catalog_filter_validate(v_filter);

  if v_source in ('my', 'te', 'ex') and v_actor is null then return; end if;
  if v_source = 'te' and (
    team_id_filter is null
    or not private.dataset_search_can_read_team_filter(team_id_filter, v_actor)
  ) then
    return;
  end if;
  if (v_source = 'tg' and state_code_filter is not null and state_code_filter <> 100)
     or (v_source = 'co' and state_code_filter is not null and state_code_filter <> 200) then
    return;
  end if;

  v_query_embedding := query_embedding::extensions.vector(1024);

  return query
  with fused as materialized (
    select candidate.*
    from private.next_hybrid_version_keys_v2(
      'flow', query_text, query_terms, v_query_embedding,
      v_residual, null, v_flow_types, v_as_input,
      v_classification_codes, v_elementary_codes, match_threshold,
      lexical_weight, semantic_weight, rrf_k, v_source,
      state_code_filter, team_id_filter
    ) as candidate
  ), eligible as materialized (
    select
      source.id,
      source.version,
      source.modified_at,
      source.team_id,
      fused.score,
      fused.semantic_route,
      fused.semantic_candidate_population,
      fused.semantic_fallback_used
    from fused
    join public.flows as source
      on source.id = fused.id
     and source.version::text = fused.version
    where (
        (((v_source = 'tg' and source.state_code = 100) or (v_source = 'ex' and source.state_code = -1 and (select auth.uid()) is not null))
          and (team_id_filter is null or source.team_id = team_id_filter))
        or (v_source = 'co' and source.state_code = 200
          and (team_id_filter is null or source.team_id = team_id_filter))
        or (v_source = 'my' and source.user_id = v_actor
          and (state_code_filter is null or source.state_code = state_code_filter))
        or (v_source = 'te' and source.team_id = team_id_filter
          and (state_code_filter is null or source.state_code = state_code_filter)
          and private.dataset_search_can_read_team_filter(team_id_filter, v_actor))
      )
      and (v_residual = '{}'::jsonb or private.dataset_catalog_filter_matches(null, source.json, v_residual))
      and (
        pg_catalog.cardinality(v_flow_types) = 0
        or source.json #>> '{flowDataSet,modellingAndValidation,LCIMethod,typeOfDataSet}' = any(v_flow_types)
      )
      and (
        not v_as_input
        or not (
          source.json @> '{"flowDataSet":{"flowInformation":{"dataSetInformation":{"classificationInformation":{"common:elementaryFlowCategorization":{"common:category":[{"#text":"Emissions","@level":"0"}]}}}}}}'::jsonb
        )
      )
  ), counted as (
    select eligible.*, pg_catalog.count(*) over()::bigint as total_count
    from eligible
  ), paged as materialized (
    select
      rows.id,
      rows.version,
      rows.modified_at,
      rows.team_id,
      rows.score,
      rows.total_count,
      rows.semantic_route,
      rows.semantic_candidate_population,
      rows.semantic_fallback_used
    from counted as rows
    order by rows.score desc, rows.id, rows.version desc
    limit page_size offset (page_current - 1) * page_size
  )
  select
    paged.id,
    payload.json,
    paged.version,
    paged.modified_at,
    paged.team_id,
    paged.total_count,
    paged.semantic_route,
    paged.semantic_candidate_population,
    paged.semantic_fallback_used
  from paged
  join public.flows as payload
    on payload.id = paged.id
   and payload.version = paged.version
  order by paged.score desc, paged.id, paged.version desc;
end;
$$;

-- 6g. api.hybrid_search_process_versions_v2: late-materialize payload json.
create or replace function api.hybrid_search_process_versions_v2(
  query_text text,
  query_embedding text,
  filter_condition jsonb default '{}'::jsonb,
  match_threshold double precision default 0.5,
  match_count integer default 200,
  lexical_weight double precision default 0.5,
  semantic_weight double precision default 0.5,
  rrf_k integer default 10,
  data_source text default 'tg'::text,
  page_size integer default 10,
  page_current integer default 1,
  query_terms text[] default null::text[],
  state_code_filter integer default null::integer,
  team_id_filter uuid default null::uuid,
  type_of_data_set_filter text default null::text
)
returns table(
  id uuid,
  "json" jsonb,
  version character,
  modified_at timestamp with time zone,
  model_id uuid,
  model_version character,
  team_id uuid,
  total_count bigint,
  semantic_route text,
  semantic_candidate_population integer,
  semantic_fallback_used boolean
)
language plpgsql
stable
security definer
parallel restricted
set search_path to ''
set statement_timeout to '60s'
set plan_cache_mode to 'force_custom_plan'
set jit to 'off'
set row_security to 'on'
as $$
declare
  v_source text := coalesce(nullif(pg_catalog.lower(pg_catalog.btrim(data_source)), ''), 'tg');
  v_actor uuid := private.dataset_search_effective_user_id('');
  v_process_type text := nullif(pg_catalog.btrim(type_of_data_set_filter), '');
  v_query_embedding extensions.vector(1024);
begin
  if v_process_type = 'all' then v_process_type := null; end if;
  if v_source not in ('tg', 'co', 'my', 'te', 'ex')
     or query_text is null or pg_catalog.btrim(query_text) = ''
     or match_count is distinct from 200
     or page_size is null or page_size not between 1 and 100
     or page_current is null or page_current not between 1 and 400
     or match_threshold is null or match_threshold not between 0 and 1
     or lexical_weight is null or lexical_weight not between 0 and 1
     or semantic_weight is null or semantic_weight not between 0 and 1
     or lexical_weight + semantic_weight <= 0
     or rrf_k is null or rrf_k not between 1 and 1000
     or pg_catalog.jsonb_typeof(filter_condition) is distinct from 'object'
     or (state_code_filter < 0 and not (v_source = 'ex' and state_code_filter = -1))
     or (v_source = 'ex' and state_code_filter is not null and state_code_filter <> -1)
     or (
       v_process_type is not null
       and v_process_type not in (
         'Unit process, single operation',
         'Unit process, black box',
         'LCI result',
         'Partly terminated system',
         'Avoided product system'
       )
     ) then
    raise exception using errcode = '22023', message = 'invalid Next Process Hybrid V2 request';
  end if;
  if v_source in ('my', 'te', 'ex') and v_actor is null then return; end if;
  if v_source = 'te' and (
    team_id_filter is null
    or not private.dataset_search_can_read_team_filter(team_id_filter, v_actor)
  ) then
    return;
  end if;
  if (v_source = 'tg' and state_code_filter is not null and state_code_filter <> 100)
     or (v_source = 'co' and state_code_filter is not null and state_code_filter <> 200) then
    return;
  end if;

  v_query_embedding := query_embedding::extensions.vector(1024);

  return query
  with fused as materialized (
    select candidate.*
    from private.next_hybrid_version_keys_v2(
      'process', query_text, query_terms, v_query_embedding,
      filter_condition, v_process_type, '{}'::text[], false,
      '{}'::text[], '{}'::text[], match_threshold, lexical_weight,
      semantic_weight, rrf_k, v_source, state_code_filter, team_id_filter
    ) as candidate
  ), eligible as materialized (
    select
      source.id,
      source.version,
      source.modified_at,
      source.model_id,
      source.model_version,
      source.team_id,
      fused.score,
      fused.semantic_route,
      fused.semantic_candidate_population,
      fused.semantic_fallback_used
    from fused
    join public.processes as source
      on source.id = fused.id
     and source.version::text = fused.version
    where (
        (((v_source = 'tg' and source.state_code = 100) or (v_source = 'ex' and source.state_code = -1 and (select auth.uid()) is not null))
          and (team_id_filter is null or source.team_id = team_id_filter))
        or (v_source = 'co' and source.state_code = 200
          and (team_id_filter is null or source.team_id = team_id_filter))
        or (v_source = 'my' and source.user_id = v_actor
          and (state_code_filter is null or source.state_code = state_code_filter))
        or (v_source = 'te' and source.team_id = team_id_filter
          and (state_code_filter is null or source.state_code = state_code_filter)
          and private.dataset_search_can_read_team_filter(team_id_filter, v_actor))
      )
      and (filter_condition = '{}'::jsonb or private.dataset_catalog_filter_matches(null, source.json, filter_condition))
      and (
        v_process_type is null
        or source.json #>> '{processDataSet,modellingAndValidation,LCIMethodAndAllocation,typeOfDataSet}' = v_process_type
      )
  ), counted as (
    select eligible.*, pg_catalog.count(*) over()::bigint as total_count
    from eligible
  ), paged as materialized (
    select
      rows.id,
      rows.version,
      rows.modified_at,
      rows.model_id,
      rows.model_version,
      rows.team_id,
      rows.score,
      rows.total_count,
      rows.semantic_route,
      rows.semantic_candidate_population,
      rows.semantic_fallback_used
    from counted as rows
    order by rows.score desc, rows.id, rows.version desc
    limit page_size offset (page_current - 1) * page_size
  )
  select
    paged.id,
    payload.json,
    paged.version,
    paged.modified_at,
    paged.model_id,
    paged.model_version,
    paged.team_id,
    paged.total_count,
    paged.semantic_route,
    paged.semantic_candidate_population,
    paged.semantic_fallback_used
  from paged
  join public.processes as payload
    on payload.id = paged.id
   and payload.version = paged.version
  order by paged.score desc, paged.id, paged.version desc;
end;
$$;

-- 7. api.get_latest_flow_versions: allow asInput=false to use the existing covering-index fast path
--    (keeps SECURITY INVOKER, 60s timeout, and #761 historical-match semantics intact).
reset role;

-- H1: Restore exact membership and schema ACL snapshots and fail closed on drift.
revoke create on schema api, private from api_internal_executor;
do $restore_1224$
declare
  owner_record record;
  memberships_after jsonb;
begin
  for owner_record in select * from dataset1224_owner_authority loop
    if owner_record.own_grant is null then
      execute format('revoke %I from postgres', owner_record.role_name);
    else
      execute format(
        'grant %I to postgres with admin %s, inherit %s, set %s',
        owner_record.role_name,
        owner_record.own_grant ->> 'admin_option',
        owner_record.own_grant ->> 'inherit_option',
        owner_record.own_grant ->> 'set_option'
      );
    end if;
    select coalesce(jsonb_agg(to_jsonb(m) order by m.grantor, m.oid), '[]'::jsonb)
    into memberships_after
    from pg_catalog.pg_auth_members m
    where m.roleid = owner_record.role_name::regrole
      and m.member = 'postgres'::regrole;
    if memberships_after is distinct from owner_record.memberships then
      raise exception using errcode = '55000', message = 'non-open-data search owner authority did not restore';
    end if;
  end loop;
  if exists (
    select 1
    from dataset1224_schema_authority before_snapshot
    join pg_catalog.pg_namespace after_snapshot using (oid)
    where before_snapshot.nspowner is distinct from after_snapshot.nspowner
       or before_snapshot.nspacl is distinct from after_snapshot.nspacl
  ) then
    raise exception using errcode = '55000', message = 'non-open-data search schema authority did not restore';
  end if;
end;
$restore_1224$;

create or replace function api.get_latest_flow_versions(
  page_size bigint default 10,
  page_current bigint default 1,
  data_source text default 'tg'::text,
  this_user_id text default ''::text,
  team_id_filter uuid default null::uuid,
  state_code_filter integer default null::integer,
  filter_condition jsonb default '{}'::jsonb,
  sort_by text default 'modified_at'::text,
  sort_direction text default 'desc'::text
)
returns table(
  id uuid,
  "json" jsonb,
  version character,
  modified_at timestamp with time zone,
  team_id uuid,
  total_count bigint
)
language plpgsql
set search_path to 'api', 'private', 'public', 'util', 'extensions', 'pg_temp'
set statement_timeout to '60s'
as $_$
DECLARE
  normalized_page_size bigint;
  normalized_page_current bigint;
  normalized_sort_by text;
  normalized_sort_direction text;
  normalized_this_user_id uuid;
  filter_condition_jsonb jsonb;
  flow_type text;
  flow_type_array text[];
  as_input boolean;
  classification_filter jsonb;
BEGIN
  normalized_page_size := greatest(coalesce(page_size, 10), 1);
  normalized_page_current := greatest(coalesce(page_current, 1), 1);
  IF normalized_page_size > 1000 THEN
    RAISE EXCEPTION USING errcode = '22023', message = 'page_size exceeds 1000';
  END IF;
  IF normalized_page_current - 1 > 2147483647::bigint / normalized_page_size THEN
    RAISE EXCEPTION USING errcode = '22023', message = 'normalized offset exceeds 2147483647';
  END IF;
  normalized_sort_by := lower(coalesce(sort_by, 'modified_at'));
  normalized_sort_direction := lower(coalesce(sort_direction, 'desc'));
  normalized_this_user_id := CASE
    WHEN coalesce(btrim(this_user_id) ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$', false)
      THEN btrim(this_user_id)::uuid
    ELSE NULL::uuid
  END;
  filter_condition_jsonb := coalesce(filter_condition, '{}'::jsonb);
  -- Preserve this raw invoker's RLS/ACL; validate before boolean casts.
  if filter_condition_jsonb ? 'flowType' and jsonb_typeof(filter_condition_jsonb->'flowType') is distinct from 'string' then
    raise exception using errcode='22023',message='flowType must be a string';
  end if;
  if filter_condition_jsonb ? 'asInput' and not (
    jsonb_typeof(filter_condition_jsonb->'asInput')='boolean'
    or (jsonb_typeof(filter_condition_jsonb->'asInput')='string' and lower(btrim(filter_condition_jsonb->>'asInput')) in ('true','false'))
  ) then raise exception using errcode='22023',message='asInput must be boolean or true/false string'; end if;

  flow_type := nullif(btrim(filter_condition_jsonb->>'flowType'), '');
  IF flow_type IS NOT NULL THEN
    flow_type_array := string_to_array(flow_type, ',');
  ELSE
    flow_type_array := NULL;
  END IF;
  filter_condition_jsonb := filter_condition_jsonb - 'flowType';

  IF filter_condition_jsonb ? 'asInput' THEN
    as_input := nullif(btrim(filter_condition_jsonb->>'asInput'), '')::boolean;
  ELSE
    as_input := NULL;
  END IF;
  filter_condition_jsonb := filter_condition_jsonb - 'asInput';

  IF jsonb_typeof(filter_condition_jsonb->'classification') = 'array' THEN
    classification_filter := filter_condition_jsonb->'classification';
  ELSE
    classification_filter := '[]'::jsonb;
  END IF;
  filter_condition_jsonb := filter_condition_jsonb - 'classification';

  IF filter_condition_jsonb = '{}'::jsonb
    AND flow_type IS NULL
    AND NOT coalesce(as_input, false)
    AND jsonb_array_length(classification_filter) = 0
  THEN
    RETURN QUERY
      WITH visible_keys AS (
        SELECT f.id, f.version, f.created_at, f.modified_at, f.team_id
        FROM public.flows f
        WHERE ((data_source = 'tg' AND f.state_code = 100) OR (data_source = 'ex' AND f.state_code = -1 AND (SELECT auth.uid()) IS NOT NULL))
          AND (team_id_filter IS NULL OR f.team_id = team_id_filter)
        UNION ALL
        SELECT f.id, f.version, f.created_at, f.modified_at, f.team_id
        FROM public.flows f
        WHERE data_source = 'co'
          AND f.state_code = 200
          AND (team_id_filter IS NULL OR f.team_id = team_id_filter)
        UNION ALL
        SELECT f.id, f.version, f.created_at, f.modified_at, f.team_id
        FROM public.flows f
        WHERE data_source = 'my'
          AND normalized_this_user_id IS NOT NULL
          AND f.user_id = normalized_this_user_id
          AND (state_code_filter IS NULL OR f.state_code = state_code_filter)
        UNION ALL
        SELECT f.id, f.version, f.created_at, f.modified_at, f.team_id
        FROM public.flows f
        WHERE data_source = 'te'
          AND team_id_filter IS NOT NULL
          AND f.team_id = team_id_filter
          AND (state_code_filter IS NULL OR f.state_code = state_code_filter)
      ),
      latest_keys AS (
        SELECT DISTINCT ON (visible_keys.id)
          visible_keys.id,
          visible_keys.version,
          visible_keys.created_at,
          visible_keys.modified_at,
          visible_keys.team_id
        FROM visible_keys
        ORDER BY visible_keys.id, visible_keys.version DESC, visible_keys.modified_at DESC
      ),
      counted_keys AS (
        SELECT latest_keys.*, count(*) OVER()::bigint AS total_count
        FROM latest_keys
      ),
      paged_keys AS (
        SELECT counted_keys.*
        FROM counted_keys
        ORDER BY
          CASE
            WHEN normalized_sort_by = 'version' AND normalized_sort_direction = 'asc' THEN counted_keys.version
          END ASC NULLS LAST,
          CASE
            WHEN normalized_sort_by = 'version' AND normalized_sort_direction <> 'asc' THEN counted_keys.version
          END DESC NULLS LAST,
          CASE
            WHEN normalized_sort_by = 'created_at' AND normalized_sort_direction = 'asc' THEN counted_keys.created_at
          END ASC NULLS LAST,
          CASE
            WHEN normalized_sort_by = 'created_at' AND normalized_sort_direction <> 'asc' THEN counted_keys.created_at
          END DESC NULLS LAST,
          CASE
            WHEN normalized_sort_by = 'modified_at' AND normalized_sort_direction = 'asc' THEN counted_keys.modified_at
          END ASC NULLS LAST,
          CASE
            WHEN normalized_sort_by = 'modified_at' AND normalized_sort_direction <> 'asc' THEN counted_keys.modified_at
          END DESC NULLS LAST,
          counted_keys.id
        LIMIT normalized_page_size
        OFFSET (normalized_page_current - 1) * normalized_page_size
      )
      SELECT
        payload.id,
        payload.json,
        payload.version,
        payload.modified_at,
        payload.team_id,
        paged_keys.total_count
      FROM paged_keys
      JOIN public.flows payload
        ON payload.id = paged_keys.id
       AND payload.version = paged_keys.version
      ORDER BY
        CASE
          WHEN normalized_sort_by = 'version' AND normalized_sort_direction = 'asc' THEN paged_keys.version
        END ASC NULLS LAST,
        CASE
          WHEN normalized_sort_by = 'version' AND normalized_sort_direction <> 'asc' THEN paged_keys.version
        END DESC NULLS LAST,
        CASE
          WHEN normalized_sort_by = 'created_at' AND normalized_sort_direction = 'asc' THEN paged_keys.created_at
        END ASC NULLS LAST,
        CASE
          WHEN normalized_sort_by = 'created_at' AND normalized_sort_direction <> 'asc' THEN paged_keys.created_at
        END DESC NULLS LAST,
        CASE
          WHEN normalized_sort_by = 'modified_at' AND normalized_sort_direction = 'asc' THEN paged_keys.modified_at
        END ASC NULLS LAST,
        CASE
          WHEN normalized_sort_by = 'modified_at' AND normalized_sort_direction <> 'asc' THEN paged_keys.modified_at
        END DESC NULLS LAST,
        paged_keys.id;
    RETURN;
  END IF;

  RETURN QUERY
    WITH visible_rows AS (
      SELECT f.id, f.json
      FROM public.flows f
      WHERE ((data_source = 'tg' AND f.state_code = 100) OR (data_source = 'ex' AND f.state_code = -1 AND (SELECT auth.uid()) IS NOT NULL))
        AND (team_id_filter IS NULL OR f.team_id = team_id_filter)
      UNION ALL
      SELECT f.id, f.json
      FROM public.flows f
      WHERE data_source = 'co'
        AND f.state_code = 200
        AND (team_id_filter IS NULL OR f.team_id = team_id_filter)
      UNION ALL
      SELECT f.id, f.json
      FROM public.flows f
      WHERE data_source = 'my'
        AND normalized_this_user_id IS NOT NULL
        AND f.user_id = normalized_this_user_id
        AND (state_code_filter IS NULL OR f.state_code = state_code_filter)
      UNION ALL
      SELECT f.id, f.json
      FROM public.flows f
      WHERE data_source = 'te'
        AND team_id_filter IS NOT NULL
        AND f.team_id = team_id_filter
        AND (state_code_filter IS NULL OR f.state_code = state_code_filter)
    ),
    matched_ids AS (
      SELECT DISTINCT visible_rows.id
      FROM visible_rows
      WHERE visible_rows.json @> filter_condition_jsonb
        AND (
          flow_type IS NULL
          OR (visible_rows.json -> 'flowDataSet' -> 'modellingAndValidation' -> 'LCIMethod' ->> 'typeOfDataSet') = ANY(flow_type_array)
        )
        AND (
          as_input IS NULL
          OR as_input = false
          OR NOT (
            visible_rows.json @> '{"flowDataSet":{"flowInformation":{"dataSetInformation":{"classificationInformation":{"common:elementaryFlowCategorization":{"common:category":[{"#text":"Emissions","@level":"0"}]}}}}}}'
          )
        )
        AND (
          jsonb_array_length(classification_filter) = 0
          OR EXISTS (
            SELECT 1
            FROM jsonb_array_elements(classification_filter) AS selected_class(item)
            WHERE
              (
                selected_class.item->>'scope' = 'elementary'
                AND EXISTS (
                  SELECT 1
                  FROM jsonb_array_elements(
                    CASE jsonb_typeof(visible_rows.json #> '{flowDataSet,flowInformation,dataSetInformation,classificationInformation,common:elementaryFlowCategorization,common:category}')
                      WHEN 'array' THEN visible_rows.json #> '{flowDataSet,flowInformation,dataSetInformation,classificationInformation,common:elementaryFlowCategorization,common:category}'
                      WHEN 'object' THEN jsonb_build_array(visible_rows.json #> '{flowDataSet,flowInformation,dataSetInformation,classificationInformation,common:elementaryFlowCategorization,common:category}')
                      ELSE '[]'::jsonb
                    END
                  ) AS category(item)
                  WHERE category.item->>'@catId' = selected_class.item->>'code'
                )
              )
              OR (
                selected_class.item->>'scope' = 'classification'
                AND EXISTS (
                  SELECT 1
                  FROM jsonb_array_elements(
                    CASE jsonb_typeof(visible_rows.json #> '{flowDataSet,flowInformation,dataSetInformation,classificationInformation,common:classification,common:class}')
                      WHEN 'array' THEN visible_rows.json #> '{flowDataSet,flowInformation,dataSetInformation,classificationInformation,common:classification,common:class}'
                      WHEN 'object' THEN jsonb_build_array(visible_rows.json #> '{flowDataSet,flowInformation,dataSetInformation,classificationInformation,common:classification,common:class}')
                      ELSE '[]'::jsonb
                    END
                  ) AS class_item(item)
                  WHERE class_item.item->>'@classId' = selected_class.item->>'code'
                )
              )
          )
        )
    ),
    visible_keys AS (
        SELECT f.id, f.version, f.created_at, f.modified_at, f.team_id
        FROM public.flows f
        WHERE ((data_source = 'tg' AND f.state_code = 100) OR (data_source = 'ex' AND f.state_code = -1 AND (SELECT auth.uid()) IS NOT NULL))
          AND (team_id_filter IS NULL OR f.team_id = team_id_filter)
        UNION ALL
        SELECT f.id, f.version, f.created_at, f.modified_at, f.team_id
        FROM public.flows f
        WHERE data_source = 'co'
          AND f.state_code = 200
          AND (team_id_filter IS NULL OR f.team_id = team_id_filter)
        UNION ALL
        SELECT f.id, f.version, f.created_at, f.modified_at, f.team_id
        FROM public.flows f
        WHERE data_source = 'my'
          AND normalized_this_user_id IS NOT NULL
          AND f.user_id = normalized_this_user_id
          AND (state_code_filter IS NULL OR f.state_code = state_code_filter)
        UNION ALL
        SELECT f.id, f.version, f.created_at, f.modified_at, f.team_id
        FROM public.flows f
        WHERE data_source = 'te'
          AND team_id_filter IS NOT NULL
          AND f.team_id = team_id_filter
          AND (state_code_filter IS NULL OR f.state_code = state_code_filter)
      ),
      latest_keys AS (
        SELECT DISTINCT ON (visible_keys.id)
          visible_keys.id,
          visible_keys.version,
          visible_keys.created_at,
          visible_keys.modified_at,
          visible_keys.team_id
        FROM visible_keys
        JOIN matched_ids ON matched_ids.id = visible_keys.id
        ORDER BY visible_keys.id, visible_keys.version DESC, visible_keys.modified_at DESC
      ),
      counted_keys AS (
        SELECT latest_keys.*, count(*) OVER()::bigint AS total_count
        FROM latest_keys
      ),
      paged_keys AS (
        SELECT counted_keys.*
        FROM counted_keys
        ORDER BY
          CASE
            WHEN normalized_sort_by = 'version' AND normalized_sort_direction = 'asc' THEN counted_keys.version
          END ASC NULLS LAST,
          CASE
            WHEN normalized_sort_by = 'version' AND normalized_sort_direction <> 'asc' THEN counted_keys.version
          END DESC NULLS LAST,
          CASE
            WHEN normalized_sort_by = 'created_at' AND normalized_sort_direction = 'asc' THEN counted_keys.created_at
          END ASC NULLS LAST,
          CASE
            WHEN normalized_sort_by = 'created_at' AND normalized_sort_direction <> 'asc' THEN counted_keys.created_at
          END DESC NULLS LAST,
          CASE
            WHEN normalized_sort_by = 'modified_at' AND normalized_sort_direction = 'asc' THEN counted_keys.modified_at
          END ASC NULLS LAST,
          CASE
            WHEN normalized_sort_by = 'modified_at' AND normalized_sort_direction <> 'asc' THEN counted_keys.modified_at
          END DESC NULLS LAST,
          counted_keys.id
        LIMIT normalized_page_size
        OFFSET (normalized_page_current - 1) * normalized_page_size
      )
      SELECT
        payload.id,
        payload.json,
        payload.version,
        payload.modified_at,
        payload.team_id,
        paged_keys.total_count
      FROM paged_keys
      JOIN public.flows payload
        ON payload.id = paged_keys.id
       AND payload.version = paged_keys.version
      ORDER BY
        CASE
          WHEN normalized_sort_by = 'version' AND normalized_sort_direction = 'asc' THEN paged_keys.version
        END ASC NULLS LAST,
        CASE
          WHEN normalized_sort_by = 'version' AND normalized_sort_direction <> 'asc' THEN paged_keys.version
        END DESC NULLS LAST,
        CASE
          WHEN normalized_sort_by = 'created_at' AND normalized_sort_direction = 'asc' THEN paged_keys.created_at
        END ASC NULLS LAST,
        CASE
          WHEN normalized_sort_by = 'created_at' AND normalized_sort_direction <> 'asc' THEN paged_keys.created_at
        END DESC NULLS LAST,
        CASE
          WHEN normalized_sort_by = 'modified_at' AND normalized_sort_direction = 'asc' THEN paged_keys.modified_at
        END ASC NULLS LAST,
        CASE
          WHEN normalized_sort_by = 'modified_at' AND normalized_sort_direction <> 'asc' THEN paged_keys.modified_at
        END DESC NULLS LAST,
        paged_keys.id;
END;
$_$;

commit;
