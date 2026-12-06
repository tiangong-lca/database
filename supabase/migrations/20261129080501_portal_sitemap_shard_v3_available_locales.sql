-- Database #1034, phase B: backfill available_locales across existing display
-- sitemap rows, validate the canonical-locale constraint, and expose additive
-- api.portal_sitemap_shard_v3 returning portal.public-sitemap-shard.v2.
-- Legacy api.portal_sitemap_shard_v1 and api.portal_sitemap_shard_v2 remain
-- byte-identical for zero-downtime Portal rollout.
begin;
set local lock_timeout = '5s';
set local statement_timeout = '15min';

select private.portal_display_assert_contract_v1();

do $display_sitemap_v3_role_guard$
begin
  if not coalesce(
    (
      select rolsuper or rolbypassrls
      from pg_catalog.pg_roles
      where rolname = current_user
    ),
    false
  ) then
    raise exception using
      errcode = '55000',
      message = 'Display sitemap shard v3 migration requires an RLS-bypassing role';
  end if;
end;
$display_sitemap_v3_role_guard$;

-- Fence display projection writers in established order while admitting live
-- SELECT readers on display_sitemap_rows_v1 throughout backfill.
lock table private.display_catalog_search_rows_v1,
  private.display_catalog_search_rows_v2 in share row exclusive mode;
lock table private.display_sitemap_rows_v1 in share row exclusive mode;

do $display_sitemap_v3_prerequisite_guard$
begin
  if pg_catalog.to_regprocedure('private.display_sitemap_locales_v1(jsonb)') is null
     or pg_catalog.to_regprocedure('private.display_api_sitemap_shard_v2(text)') is not null
     or pg_catalog.to_regprocedure('api.portal_sitemap_shard_v3(text[],text)') is not null
     or not exists (
       select 1
       from pg_catalog.pg_attribute
       where attrelid = 'private.display_sitemap_rows_v1'::regclass
         and attname = 'available_locales'
         and not attisdropped
         and atttypid = 'pg_catalog.text[]'::regtype
         and attnotnull
     )
     or not exists (
       select 1
       from pg_catalog.pg_constraint
       where conrelid = 'private.display_sitemap_rows_v1'::regclass
         and conname = 'd1034_display_sitemap_rows_available_locales_chk'
     ) then
    raise exception using
      errcode = '55000',
      message = 'Display sitemap shard v3 prerequisites are unsafe';
  end if;
end;
$display_sitemap_v3_prerequisite_guard$;

update private.display_sitemap_rows_v1 as target
set available_locales = derived.locales
from (
  select parent.dataset_kind,
    parent.id,
    parent.version,
    private.display_sitemap_locales_v1(parent.card) as locales
  from private.display_catalog_search_rows_v1 as parent
) as derived
where (target.dataset_kind, target.id, target.version) =
      (derived.dataset_kind, derived.id, derived.version)
  and target.available_locales is distinct from derived.locales;

alter table private.display_sitemap_rows_v1
  validate constraint d1034_display_sitemap_rows_available_locales_chk;

do $display_sitemap_v3_backfill_guard$
begin
  if exists (
    select 1
    from private.display_sitemap_rows_v1 as target
    full join private.display_catalog_search_rows_v1 as parent
      using (dataset_kind, id, version)
    where target.id is null
       or parent.id is null
       or target.available_locales is distinct from
          private.display_sitemap_locales_v1(parent.card)
  ) or not exists (
    select 1
    from pg_catalog.pg_constraint
    where conrelid = 'private.display_sitemap_rows_v1'::regclass
      and conname = 'd1034_display_sitemap_rows_available_locales_chk'
      and convalidated
  ) then
    raise exception using
      errcode = '55000',
      message = 'Display sitemap available_locales backfill parity drifted';
  end if;
end;
$display_sitemap_v3_backfill_guard$;

grant create on schema private, api to portal_display_executor;

create function private.display_api_sitemap_shard_v2(p_shard_cursor text)
returns jsonb
language plpgsql
stable
security definer
parallel restricted
set search_path = ''
set statement_timeout = '4s'
set work_mem = '8MB'
set plan_cache_mode = 'force_custom_plan'
set max_parallel_workers_per_gather = '0'
set jit = 'off'
set row_security = 'on'
as $_$
declare
  v_cursor jsonb;
  v_expected_cursor jsonb;
  v_bucket integer;
  v_items jsonb;
  v_result jsonb;
begin
  if p_shard_cursor is null
     or pg_catalog.octet_length(p_shard_cursor) not between 1 and 4096
     or p_shard_cursor ~ '[[:space:]]' then
    raise exception using errcode = '22023', message = 'invalid portal request';
  end if;

  v_cursor := private.display_cursor_decode_v1(p_shard_cursor);
  if v_cursor is null
     or pg_catalog.jsonb_typeof(v_cursor) <> 'object'
     or (select pg_catalog.count(*) from pg_catalog.jsonb_object_keys(v_cursor)) <> 4
     or coalesce(v_cursor ->> 'bucket', '') !~ '^([0-9]|[1-5][0-9]|6[0-3])$' then
    raise exception using errcode = '22023', message = 'invalid portal request';
  end if;
  v_bucket := (v_cursor ->> 'bucket')::integer;
  v_expected_cursor := pg_catalog.jsonb_build_object(
    'v', 1,
    'scope', 'sitemap-shard',
    'bucket', v_bucket,
    'shardCount', 64
  );

  if v_cursor is distinct from v_expected_cursor
     or private.display_cursor_encode_v1(v_expected_cursor) <>
       p_shard_cursor then
    raise exception using errcode = '22023', message = 'invalid portal request';
  end if;

  perform private.display_assert_catalog_projection_contract_v1();
  perform private.display_assert_catalog_facet_contract_v1();
  perform private.display_assert_sitemap_projection_v1();

  with latest as materialized (
    select distinct on (projection.dataset_kind, projection.id)
      projection.dataset_kind,
      projection.id,
      projection.version,
      projection.modified_at,
      projection.available_locales
    from private.display_sitemap_rows_v1 as projection
    where projection.shard_no = v_bucket
      and projection.contract_version = 1
    order by projection.dataset_kind,
      projection.id,
      projection.version desc,
      projection.modified_at desc
    limit 4097
  )
  select coalesce(pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
    'key', pg_catalog.jsonb_build_object(
      'kind', latest.dataset_kind,
      'id', latest.id::text,
      'version', latest.version
    ),
    'modifiedAt', private.display_timestamp_v1(latest.modified_at),
    'availableLocales', pg_catalog.to_jsonb(latest.available_locales)
  ) order by latest.dataset_kind, latest.id), '[]'::jsonb)
  into v_items
  from latest;

  if pg_catalog.jsonb_array_length(v_items) > 4096 then
    raise exception using
      errcode = 'P0001',
      message = 'portal sitemap unavailable';
  end if;

  v_result := pg_catalog.jsonb_build_object(
    'schemaVersion', 'portal.public-sitemap-shard.v2',
    'shardCursor', p_shard_cursor,
    'items', v_items
  );
  if pg_catalog.octet_length(v_result::text) > 2 * 1024 * 1024 then
    raise exception using
      errcode = '54000',
      message = 'portal sitemap response exceeded its budget';
  end if;
  return v_result;
exception
  when sqlstate '22023' then
    raise exception using errcode = '22023', message = 'invalid portal request';
  when query_canceled then
    raise exception using
      errcode = 'P0001',
      message = 'portal sitemap unavailable';
  when others then
    raise exception using
      errcode = 'P0001',
      message = 'portal sitemap unavailable';
end
$_$;

alter function private.display_api_sitemap_shard_v2(text) owner to portal_display_executor;
revoke all on function private.display_api_sitemap_shard_v2(text)
  from public, anon, authenticated, service_role, portal_public_executor, api_internal_executor;

create function api.portal_sitemap_shard_v3(
  p_allowed_brands text[],
  p_shard_cursor text
) returns jsonb
language plpgsql
stable
security definer
set search_path = ''
set statement_timeout = '8s'
as $$
declare
  result jsonb;
  old_brands text := current_setting('portal.display_brands', true);
  old_global text := current_setting('portal.display_global', true);
  old_filter text := current_setting('portal.display_filter_brand', true);
begin
  perform private.portal_display_begin_request_v1(p_allowed_brands, '{}'::jsonb);
  result := private.display_api_sitemap_shard_v2(p_shard_cursor);
  perform set_config('portal.display_brands', coalesce(old_brands, ''), true);
  perform set_config('portal.display_global', coalesce(old_global, ''), true);
  perform set_config('portal.display_filter_brand', coalesce(old_filter, ''), true);
  return result;
end
$$;

comment on function api.portal_sitemap_shard_v3(text[], text) is
  'Brand-scoped, output-bounded latest-visible Process/Flow sitemap shard v2 including per-item canonical availableLocales for one opaque stable-hash shard cursor.';

alter function api.portal_sitemap_shard_v3(text[], text) owner to portal_display_executor;
revoke all on function api.portal_sitemap_shard_v3(text[], text)
  from public, anon, authenticated, service_role;
grant execute on function api.portal_sitemap_shard_v3(text[], text)
  to anon, authenticated;

revoke create on schema private, api from portal_display_executor;

insert into private.api_capability_grants (
  routine_identity,
  capability_id,
  allow_anon,
  allow_authenticated,
  allow_service_role
)
select
  format('%I.%I(%s)', n.nspname, p.proname, pg_catalog.oidvectortypes(p.proargtypes)),
  g.capability_id,
  g.allow_anon,
  g.allow_authenticated,
  g.allow_service_role
from pg_catalog.pg_proc as p
join pg_catalog.pg_namespace as n on n.oid = p.pronamespace
cross join private.api_capability_grants as g
where n.nspname = 'api'
  and p.proname = 'portal_sitemap_shard_v3'
  and g.routine_identity = 'api.portal_sitemap_shard_v2(text[], text)'
on conflict (routine_identity) do update
set capability_id = excluded.capability_id,
    allow_anon = excluded.allow_anon,
    allow_authenticated = excluded.allow_authenticated,
    allow_service_role = excluded.allow_service_role;

update private.portal_display_contract_manifest
set identity = private.portal_display_contract_identity_v1()
where singleton;

select private.portal_display_assert_contract_v1();

do $verify_portal_sitemap_shard_v3$
declare
  v_facade regprocedure := 'api.portal_sitemap_shard_v3(text[],text)'::regprocedure;
  v_impl regprocedure := 'private.display_api_sitemap_shard_v2(text)'::regprocedure;
  v_locales regprocedure := 'private.display_sitemap_locales_v1(jsonb)'::regprocedure;
  v_v2 regprocedure := 'api.portal_sitemap_shard_v2(text[],text)'::regprocedure;
  v_v1 regprocedure := 'api.portal_sitemap_shard_v1(text)'::regprocedure;
begin
  if (
    select not (
      routine.proowner = 'portal_display_executor'::regrole
      and routine.prosecdef
      and routine.provolatile = 's'
      and routine.prorettype = 'pg_catalog.jsonb'::regtype
      and coalesce(routine.proconfig, '{}'::text[]) @> array[
        'search_path=""',
        'statement_timeout=8s'
      ]::text[]
    )
    from pg_catalog.pg_proc as routine
    where routine.oid = v_facade
  ) is not false
  or (
    select not (
      routine.proowner = 'portal_display_executor'::regrole
      and routine.prosecdef
      and routine.provolatile = 's'
      and routine.proparallel = 'r'
      and routine.prorettype = 'pg_catalog.jsonb'::regtype
      and coalesce(routine.proconfig, '{}'::text[]) @> array[
        'search_path=""',
        'statement_timeout=4s',
        'work_mem=8MB',
        'plan_cache_mode=force_custom_plan',
        'max_parallel_workers_per_gather=0',
        'jit=off',
        'row_security=on'
      ]::text[]
    )
    from pg_catalog.pg_proc as routine
    where routine.oid = v_impl
  ) is not false
  or (
    select not (
      routine.proowner = 'postgres'::regrole
      and not routine.prosecdef
      and routine.provolatile = 'i'
      and routine.proparallel = 's'
      and routine.prorettype = 'pg_catalog.text[]'::regtype
      and coalesce(routine.proconfig, '{}'::text[]) @> array['search_path=""']::text[]
    )
    from pg_catalog.pg_proc as routine
    where routine.oid = v_locales
  ) is not false
  or (
    select pg_catalog.count(*)
    from private.api_capability_grants as manifest
    where manifest.routine_identity = 'api.portal_sitemap_shard_v3(text[], text)'
      and manifest.capability_id = 'PORTAL-CATALOG-01'
      and manifest.allow_anon
      and manifest.allow_authenticated
      and not manifest.allow_service_role
  ) <> 1
  or not pg_catalog.has_function_privilege('anon', v_facade, 'EXECUTE')
  or not pg_catalog.has_function_privilege('authenticated', v_facade, 'EXECUTE')
  or pg_catalog.has_function_privilege('service_role', v_facade, 'EXECUTE')
  or pg_catalog.has_function_privilege('anon', v_impl, 'EXECUTE')
  or pg_catalog.has_function_privilege('authenticated', v_impl, 'EXECUTE')
  or pg_catalog.has_function_privilege('service_role', v_impl, 'EXECUTE')
  or pg_catalog.has_function_privilege('portal_public_executor', v_impl, 'EXECUTE')
  or pg_catalog.has_function_privilege('anon', v_locales, 'EXECUTE')
  or pg_catalog.has_function_privilege('authenticated', v_locales, 'EXECUTE')
  or pg_catalog.has_function_privilege('service_role', v_locales, 'EXECUTE')
  or pg_catalog.has_schema_privilege('portal_display_executor', 'private', 'CREATE')
  or pg_catalog.has_schema_privilege('portal_display_executor', 'api', 'CREATE')
  or exists (
    select 1
    from pg_catalog.pg_proc as routine
    cross join lateral pg_catalog.aclexplode(
      coalesce(routine.proacl, pg_catalog.acldefault('f', routine.proowner))
    ) as acl
    where routine.oid in (v_facade::oid, v_impl::oid, v_locales::oid)
      and acl.grantee = 0
      and acl.privilege_type = 'EXECUTE'
  )
  or (
    select routine.prosrc !~ 'display_api_sitemap_shard_v1'
    from pg_catalog.pg_proc as routine
    where routine.oid = v_v2
  )
  or (
    select routine.prosrc !~ 'portal\.public-sitemap-shard\.v1'
    from pg_catalog.pg_proc as routine
    where routine.oid = v_v1
  ) then
    raise exception using
      errcode = '55000',
      message = 'Portal sitemap shard v3 contract drifted';
  end if;
end
$verify_portal_sitemap_shard_v3$;

notify pgrst, 'reload schema';
commit;
