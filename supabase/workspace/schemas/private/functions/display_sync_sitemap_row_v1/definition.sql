CREATE OR REPLACE FUNCTION "private"."display_sync_sitemap_row_v1"() RETURNS "trigger"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    SET "row_security" TO 'on'
    AS $$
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
$$;

ALTER FUNCTION "private"."display_sync_sitemap_row_v1"() OWNER TO "postgres";

REVOKE ALL ON FUNCTION "private"."display_sync_sitemap_row_v1"() FROM PUBLIC;
