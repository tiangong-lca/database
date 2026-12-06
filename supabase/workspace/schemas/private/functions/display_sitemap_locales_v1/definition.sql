CREATE OR REPLACE FUNCTION "private"."display_sitemap_locales_v1"("p_card" "jsonb") RETURNS "text"[]
    LANGUAGE "sql" IMMUTABLE PARALLEL SAFE
    SET "search_path" TO ''
    AS $_$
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
$_$;

ALTER FUNCTION "private"."display_sitemap_locales_v1"("p_card" "jsonb") OWNER TO "postgres";

REVOKE ALL ON FUNCTION "private"."display_sitemap_locales_v1"("p_card" "jsonb") FROM PUBLIC;
