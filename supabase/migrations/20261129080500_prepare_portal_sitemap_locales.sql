-- Database #1034, phase A: prepare additive canonical available_locales fact on
-- private.display_sitemap_rows_v1 and synchronize all new/updated display rows.
-- Keep this transaction short so ADD COLUMN's ACCESS EXCLUSIVE lock never spans
-- backfill work. Legacy v1/v2 sitemap readers remain unchanged.
begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

select private.portal_display_assert_contract_v1();

do $display_sitemap_locales_role_guard$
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
      message = 'Display sitemap locales migration requires an RLS-bypassing role';
  end if;
end;
$display_sitemap_locales_role_guard$;

-- Fence display projection writers in established V1-then-V2 order before
-- extending display_sitemap_rows_v1 and its sync trigger helper.
lock table private.display_catalog_search_rows_v1,
  private.display_catalog_search_rows_v2 in share row exclusive mode;

alter table private.display_sitemap_rows_v1
  add column if not exists available_locales text[] not null default '{}'::text[];

comment on column private.display_sitemap_rows_v1.available_locales is
  'Canonical Portal locales (ordered distinct subset of zh-CN, en, de, fr) derived strictly from non-empty authored dataset text.';

do $display_sitemap_locales_column_guard$
begin
  if not exists (
    select 1
    from pg_catalog.pg_attribute
    where attrelid = 'private.display_sitemap_rows_v1'::regclass
      and attname = 'available_locales'
      and not attisdropped
      and atttypid = 'pg_catalog.text[]'::regtype
      and atttypmod = -1
      and attnotnull
      and atthasdef
      and attgenerated = ''
      and attidentity = ''
  ) then
    raise exception using
      errcode = '55000',
      message = 'Display sitemap locales prepare requires available_locales text[] not null';
  end if;

  if not exists (
    select 1
    from pg_catalog.pg_constraint
    where conrelid = 'private.display_sitemap_rows_v1'::regclass
      and conname = 'd1034_display_sitemap_rows_available_locales_chk'
  ) then
    alter table private.display_sitemap_rows_v1
      add constraint d1034_display_sitemap_rows_available_locales_chk
      check (
        pg_catalog.cardinality(available_locales) <= 4
        and available_locales <@ array['zh-CN'::text, 'en'::text, 'de'::text, 'fr'::text]
        and available_locales = pg_catalog.array_remove(
          array[
            case when 'zh-CN' = any(available_locales) then 'zh-CN'::text end,
            case when 'en' = any(available_locales) then 'en'::text end,
            case when 'de' = any(available_locales) then 'de'::text end,
            case when 'fr' = any(available_locales) then 'fr'::text end
          ],
          null
        )
      ) not valid;
  end if;
end;
$display_sitemap_locales_column_guard$;

create or replace function private.display_sitemap_locales_v1(p_card jsonb)
returns text[]
language sql
immutable
parallel safe
set search_path = ''
as $function$
  with raw_items as (
    select item.value
    from pg_catalog.jsonb_array_elements(
      case pg_catalog.jsonb_typeof(p_card -> 'names')
        when 'array' then p_card -> 'names'
        else '[]'::jsonb
      end
    ) as item(value)
    union all
    select item.value
    from pg_catalog.jsonb_array_elements(
      case pg_catalog.jsonb_typeof(p_card -> 'summary')
        when 'array' then p_card -> 'summary'
        else '[]'::jsonb
      end
    ) as item(value)
  ), mapped as (
    select distinct
      case pg_catalog.lower(
        pg_catalog.split_part(pg_catalog.btrim(raw_items.value ->> 'language'), '-', 1)
      )
        when 'zh' then 'zh-CN'
        when 'en' then 'en'
        when 'de' then 'de'
        when 'fr' then 'fr'
        else null
      end as locale
    from raw_items
    where pg_catalog.jsonb_typeof(raw_items.value) = 'object'
      and pg_catalog.jsonb_typeof(raw_items.value -> 'language') = 'string'
      and pg_catalog.jsonb_typeof(raw_items.value -> 'value') = 'string'
      and pg_catalog.btrim(raw_items.value ->> 'language') ~
        '^[A-Za-z]{2,3}(-[A-Za-z0-9]{2,8})*$'
      and pg_catalog.length(pg_catalog.btrim(raw_items.value ->> 'language')) <= 35
      and nullif(pg_catalog.btrim(raw_items.value ->> 'value'), '') is not null
  )
  select coalesce(
    pg_catalog.array_agg(
      mapped.locale
      order by case mapped.locale
        when 'zh-CN' then 1
        when 'en' then 2
        when 'de' then 3
        when 'fr' then 4
      end
    ) filter (where mapped.locale is not null),
    '{}'::text[]
  )
  from mapped
$function$;

alter function private.display_sitemap_locales_v1(jsonb) owner to postgres;
revoke all on function private.display_sitemap_locales_v1(jsonb)
  from public, anon, authenticated, service_role;

create or replace function private.display_sync_sitemap_row_v1()
returns trigger
language plpgsql
security definer
set search_path = ''
set row_security = 'on'
as $function$
declare
  v_locales text[];
begin
  select private.display_sitemap_locales_v1(parent.card)
  into v_locales
  from private.display_catalog_search_rows_v1 as parent
  where parent.dataset_kind = new.dataset_kind
    and parent.id = new.id
    and parent.version = new.version;

  insert into private.display_sitemap_rows_v1 (
    dataset_kind,
    id,
    version,
    modified_at,
    shard_no,
    contract_version,
    available_locales
  ) values (
    new.dataset_kind,
    new.id,
    new.version,
    new.modified_at,
    (
      pg_catalog.get_byte(
        pg_catalog.decode(
          pg_catalog.md5(
            new.dataset_kind || ':'::text || new.id::text
          ),
          'hex'::text
        ),
        0
      ) / 4
    )::smallint,
    1,
    coalesce(v_locales, '{}'::text[])
  )
  on conflict (dataset_kind, id, version) do update
  set modified_at = excluded.modified_at,
      shard_no = excluded.shard_no,
      contract_version = excluded.contract_version,
      available_locales = excluded.available_locales
  where (
    display_sitemap_rows_v1.modified_at,
    display_sitemap_rows_v1.shard_no,
    display_sitemap_rows_v1.contract_version,
    display_sitemap_rows_v1.available_locales
  ) is distinct from (
    excluded.modified_at,
    excluded.shard_no,
    excluded.contract_version,
    excluded.available_locales
  );
  return null;
end
$function$;

alter function private.display_sync_sitemap_row_v1() owner to postgres;
revoke all on function private.display_sync_sitemap_row_v1()
  from public, anon, authenticated, service_role;

update private.portal_display_contract_manifest
set identity = private.portal_display_contract_identity_v1()
where singleton;

select private.portal_display_assert_contract_v1();

notify pgrst, 'reload schema';
commit;
