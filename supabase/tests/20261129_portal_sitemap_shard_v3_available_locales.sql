-- Rollback-only pgTAP contract proof for Database #1034:
-- per-item canonical availableLocales on display sitemap projection and
-- additive api.portal_sitemap_shard_v3 (portal.public-sitemap-shard.v2).
begin;

create extension if not exists pgtap with schema extensions;
set local search_path = extensions, public, auth;
set local statement_timeout = '90s';

select extensions.no_plan();

-- 1. ACL, capability manifest, and constraint boundary checks.
select ok(
  has_function_privilege('anon', 'api.portal_sitemap_shard_v3(text[],text)', 'EXECUTE'),
  'anon can execute api.portal_sitemap_shard_v3'
);
select ok(
  has_function_privilege('authenticated', 'api.portal_sitemap_shard_v3(text[],text)', 'EXECUTE'),
  'authenticated can execute api.portal_sitemap_shard_v3'
);
select ok(
  not has_function_privilege('service_role', 'api.portal_sitemap_shard_v3(text[],text)', 'EXECUTE'),
  'service_role cannot execute api.portal_sitemap_shard_v3'
);
select ok(
  not has_function_privilege('anon', 'private.display_api_sitemap_shard_v2(text)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'private.display_api_sitemap_shard_v2(text)', 'EXECUTE')
    and not has_function_privilege('service_role', 'private.display_api_sitemap_shard_v2(text)', 'EXECUTE')
    and not has_function_privilege('portal_public_executor', 'private.display_api_sitemap_shard_v2(text)', 'EXECUTE'),
  'private.display_api_sitemap_shard_v2 stays closed to external and legacy roles'
);
select ok(
  not has_function_privilege('anon', 'private.display_sitemap_locales_v1(jsonb)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'private.display_sitemap_locales_v1(jsonb)', 'EXECUTE')
    and not has_function_privilege('service_role', 'private.display_sitemap_locales_v1(jsonb)', 'EXECUTE'),
  'private.display_sitemap_locales_v1 stays closed to external roles'
);
select is(
  (
    select count(*)
    from private.api_capability_grants
    where routine_identity = 'api.portal_sitemap_shard_v3(text[], text)'
      and capability_id = 'PORTAL-CATALOG-01'
      and allow_anon
      and allow_authenticated
      and not allow_service_role
  ),
  1::bigint,
  'capability manifest binds api.portal_sitemap_shard_v3 to PORTAL-CATALOG-01 for anon and authenticated only'
);
select ok(
  exists (
    select 1
    from pg_catalog.pg_constraint
    where conrelid = 'private.display_sitemap_rows_v1'::regclass
      and conname = 'd1034_display_sitemap_rows_available_locales_chk'
      and convalidated
  ),
  'available_locales canonical check constraint is validated'
);

-- 2. Direct unit checks for private.display_sitemap_locales_v1.
select is(
  private.display_sitemap_locales_v1('{}'::jsonb),
  '{}'::text[],
  'empty card yields empty availableLocales without fabricating locales'
);
select is(
  private.display_sitemap_locales_v1(jsonb_build_object(
    'names', jsonb_build_array(
      jsonb_build_object('language', 'en-US', 'value', 'Steel'),
      jsonb_build_object('language', 'zh', 'value', '钢铁')
    )
  )),
  array['zh-CN', 'en']::text[],
  'zh and en-US normalize to canonical ordered [zh-CN, en]'
);
select is(
  private.display_sitemap_locales_v1(jsonb_build_object(
    'names', jsonb_build_array(
      jsonb_build_object('language', 'fr-FR', 'value', 'Acier'),
      jsonb_build_object('language', 'de-CH', 'value', 'Stahl'),
      jsonb_build_object('language', 'en', 'value', 'Steel'),
      jsonb_build_object('language', 'zh-Hans', 'value', '钢'),
      jsonb_build_object('language', 'zh-CN', 'value', '钢铁')
    )
  )),
  array['zh-CN', 'en', 'de', 'fr']::text[],
  'all four locales deduplicate and follow canonical Portal order'
);
select is(
  private.display_sitemap_locales_v1(jsonb_build_object(
    'names', jsonb_build_array(
      jsonb_build_object('language', 'en', 'value', '   '),
      jsonb_build_object('language', 'und', 'value', 'Untagged'),
      jsonb_build_object('language', 'ja', 'value', '鉄')
    ),
    'summary', jsonb_build_array(
      jsonb_build_object('language', 'de', 'value', '   ')
    )
  )),
  '{}'::text[],
  'whitespace-only, und, and unsupported languages never fabricate Portal locales'
);

-- 3. Rollout gate: legacy mode closes v3 before activation.
set local role anon;
select throws_ok(
  $$select api.portal_sitemap_shard_v3(array['tiangong_lca'], 'invalid')$$,
  'P0001',
  'portal catalog unavailable',
  'legacy rollout mode keeps api.portal_sitemap_shard_v3 fail-closed'
);
reset role;

-- 4. Build synthetic Process/Flow fixtures exercising every authored locale shape.
create or replace function util.invoke_edge_function(
  name text,
  body jsonb,
  timeout_milliseconds integer default 300000
) returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  return;
end
$$;

create or replace function pg_temp.make_process_json(
  p_version text,
  p_base_names jsonb,
  p_comments jsonb default '[]'::jsonb
) returns jsonb
language sql
immutable
set search_path = ''
as $$
  select pg_catalog.jsonb_build_object(
    'processDataSet', pg_catalog.jsonb_build_object(
      'processInformation', pg_catalog.jsonb_build_object(
        'dataSetInformation', pg_catalog.jsonb_build_object(
          'name', pg_catalog.jsonb_build_object('baseName', p_base_names),
          'common:generalComment', p_comments
        ),
        'time', pg_catalog.jsonb_build_object('common:referenceYear', '2026'),
        'geography', pg_catalog.jsonb_build_object(
          'locationOfOperationSupplyOrProduction', pg_catalog.jsonb_build_object(
            '@location', 'CN',
            'descriptionOfRestrictions', pg_catalog.jsonb_build_array(
              pg_catalog.jsonb_build_object('@xml:lang', 'fr', '#text', 'Geography boilerplate must not leak locale')
            )
          )
        )
      ),
      'modellingAndValidation', pg_catalog.jsonb_build_object(
        'LCIMethodAndAllocation', pg_catalog.jsonb_build_object(
          'typeOfDataSet', 'Unit process, single operation'
        )
      ),
      'administrativeInformation', pg_catalog.jsonb_build_object(
        'publicationAndOwnership', pg_catalog.jsonb_build_object(
          'common:dataSetVersion', p_version,
          'common:licenseType', 'Free of charge for all users and uses'
        )
      ),
      'privateLocator', 's3://private-bucket/process-should-never-appear'
    )
  )
$$;

create or replace function pg_temp.make_flow_json(
  p_version text,
  p_base_names jsonb,
  p_comments jsonb default '[]'::jsonb
) returns jsonb
language sql
immutable
set search_path = ''
as $$
  select pg_catalog.jsonb_build_object(
    'flowDataSet', pg_catalog.jsonb_build_object(
      'flowInformation', pg_catalog.jsonb_build_object(
        'dataSetInformation', pg_catalog.jsonb_build_object(
          'name', pg_catalog.jsonb_build_object('baseName', p_base_names),
          'common:generalComment', p_comments
        )
      ),
      'modellingAndValidation', pg_catalog.jsonb_build_object(
        'LCIMethod', pg_catalog.jsonb_build_object('typeOfDataSet', 'Product flow')
      ),
      'administrativeInformation', pg_catalog.jsonb_build_object(
        'publicationAndOwnership', pg_catalog.jsonb_build_object(
          'common:dataSetVersion', p_version,
          'common:licenseType', 'Free of charge for all users and uses'
        )
      ),
      'objectLocator', 's3://private-bucket/flow-should-never-appear'
    )
  )
$$;

create or replace function pg_temp.shard_bucket(p_kind text, p_id uuid)
returns integer
language sql
immutable
set search_path = ''
as $$
  select (
    pg_catalog.get_byte(
      pg_catalog.decode(pg_catalog.md5(p_kind || ':' || p_id::text), 'hex'),
      0
    ) / 4
  )::integer
$$;

insert into public.processes (id, version, state_code, modified_at, json) values
  -- A: zh + en
  (
    '10340000-0000-4000-8000-000000000001',
    '01.00.000',
    100,
    '2026-11-29T01:00:00Z',
    pg_temp.make_process_json(
      '01.00.000',
      '[{"@xml:lang":"en","#text":"Electricity mix"},{"@xml:lang":"zh","#text":"电力组合"}]'::jsonb
    )
  ),
  -- B: en only (draft visible in display mode; updated later to add de)
  (
    '10340000-0000-4000-8000-000000000002',
    '01.00.000',
    0,
    '2026-11-29T01:01:00Z',
    pg_temp.make_process_json(
      '01.00.000',
      '[{"@xml:lang":"en-US","#text":"English only process"}]'::jsonb
    )
  ),
  -- C: zh-CN + en + de
  (
    '10340000-0000-4000-8000-000000000003',
    '01.00.000',
    100,
    '2026-11-29T01:02:00Z',
    pg_temp.make_process_json(
      '01.00.000',
      '[{"@xml:lang":"de-CH","#text":"Stahl"},{"@xml:lang":"en","#text":"Steel"},{"@xml:lang":"zh-CN","#text":"钢"}]'::jsonb
    )
  ),
  -- D: all 4 locales
  (
    '10340000-0000-4000-8000-000000000004',
    '01.00.000',
    100,
    '2026-11-29T01:03:00Z',
    pg_temp.make_process_json(
      '01.00.000',
      '[{"@xml:lang":"fr-FR","#text":"Ciment"},{"@xml:lang":"de","#text":"Zement"},{"@xml:lang":"en","#text":"Cement"},{"@xml:lang":"zh-Hans","#text":"水泥"}]'::jsonb
    )
  ),
  -- E: whitespace-only en + unsupported ja/und -> only zh-CN
  (
    '10340000-0000-4000-8000-000000000005',
    '01.00.000',
    100,
    '2026-11-29T01:04:00Z',
    pg_temp.make_process_json(
      '01.00.000',
      '[{"@xml:lang":"zh","#text":"铝"},{"@xml:lang":"en","#text":"   "},{"@xml:lang":"ja","#text":"アルミニウム"},{"@xml:lang":"und","#text":"Aluminum"}]'::jsonb
    )
  ),
  -- F: unsupported ja + und only -> empty []
  (
    '10340000-0000-4000-8000-000000000006',
    '01.00.000',
    100,
    '2026-11-29T01:05:00Z',
    pg_temp.make_process_json(
      '01.00.000',
      '[{"@xml:lang":"ja","#text":"銅"},{"#text":"Untagged copper"}]'::jsonb
    )
  ),
  -- G: en name + fr-CH summary -> [en, fr]
  (
    '10340000-0000-4000-8000-000000000007',
    '01.00.000',
    100,
    '2026-11-29T01:06:00Z',
    pg_temp.make_process_json(
      '01.00.000',
      '[{"@xml:lang":"en","#text":"Glass"}]'::jsonb,
      '[{"@xml:lang":"fr-CH","#text":"Fabrication du verre"}]'::jsonb
    )
  ),
  -- Multi-version cross-brand identity: v1 tiangong_lca [zh-CN, en], v2 bafu [de]
  (
    '10340000-0000-4000-8000-000000000008',
    '01.00.000',
    100,
    '2026-11-29T01:07:00Z',
    pg_temp.make_process_json(
      '01.00.000',
      '[{"@xml:lang":"zh","#text":"版本一"},{"@xml:lang":"en","#text":"Version one"}]'::jsonb
    )
  ),
  (
    '10340000-0000-4000-8000-000000000008',
    '02.00.000',
    100,
    '2026-11-29T01:08:00Z',
    pg_temp.make_process_json(
      '02.00.000',
      '[{"@xml:lang":"de","#text":"Version zwei"}]'::jsonb
    )
  );

insert into public.flows (id, version, state_code, modified_at, json) values
  -- H: Flow in bafu with de + fr
  (
    '10340000-0000-4000-8000-000000000009',
    '01.00.000',
    100,
    '2026-11-29T01:09:00Z',
    pg_temp.make_flow_json(
      '01.00.000',
      '[{"@xml:lang":"fr","#text":"Eau"},{"@xml:lang":"de","#text":"Wasser"}]'::jsonb
    )
  );

insert into private.dataset_display_settings (
  dataset_kind, dataset_id, dataset_version, is_visible, brand
) values
  ('process', '10340000-0000-4000-8000-000000000001', '01.00.000', true, 'tiangong_lca'),
  ('process', '10340000-0000-4000-8000-000000000002', '01.00.000', true, 'tiangong_lca'),
  ('process', '10340000-0000-4000-8000-000000000003', '01.00.000', true, 'tiangong_lca'),
  ('process', '10340000-0000-4000-8000-000000000004', '01.00.000', true, 'tiangong_lca'),
  ('process', '10340000-0000-4000-8000-000000000005', '01.00.000', true, 'tiangong_lca'),
  ('process', '10340000-0000-4000-8000-000000000006', '01.00.000', true, 'tiangong_lca'),
  ('process', '10340000-0000-4000-8000-000000000007', '01.00.000', true, 'tiangong_lca'),
  ('process', '10340000-0000-4000-8000-000000000008', '01.00.000', true, 'tiangong_lca'),
  ('process', '10340000-0000-4000-8000-000000000008', '02.00.000', true, 'bafu'),
  ('flow',    '10340000-0000-4000-8000-000000000009', '01.00.000', true, 'bafu');

-- 5. Verify CHECK constraint rejects invalid locale arrays on display_sitemap_rows_v1.
select throws_ok(
  $$update private.display_sitemap_rows_v1
    set available_locales = array['en', 'zh-CN']::text[]
    where id = '10340000-0000-4000-8000-000000000001'$$,
  '23514',
  null,
  'CHECK constraint rejects non-canonical locale ordering'
);
select throws_ok(
  $$update private.display_sitemap_rows_v1
    set available_locales = array['en', 'en']::text[]
    where id = '10340000-0000-4000-8000-000000000001'$$,
  '23514',
  null,
  'CHECK constraint rejects duplicate locales'
);
select throws_ok(
  $$update private.display_sitemap_rows_v1
    set available_locales = array['ja']::text[]
    where id = '10340000-0000-4000-8000-000000000001'$$,
  '23514',
  null,
  'CHECK constraint rejects unsupported locale codes'
);

-- Activate display mode for anonymous & authenticated RPC verification.
update private.portal_display_rollout set mode = 'display' where singleton;

-- Helper to fetch one item from api.portal_sitemap_shard_v3 for a scope and identity.
create or replace function pg_temp.fetch_v3_item(
  p_brands text[],
  p_kind text,
  p_id uuid
) returns jsonb
language plpgsql
as $$
declare
  v_manifest jsonb := api.portal_sitemap_manifest_v2(p_brands);
  v_bucket integer := pg_temp.shard_bucket(p_kind, p_id);
  v_cursor text := v_manifest #>> array['shards', v_bucket::text, 'shardCursor'];
  v_shard jsonb := api.portal_sitemap_shard_v3(p_brands, v_cursor);
begin
  return (
    select item.value
    from pg_catalog.jsonb_array_elements(v_shard -> 'items') as item(value)
    where item.value #>> '{key,kind}' = p_kind
      and item.value #>> '{key,id}' = p_id::text
  );
end
$$;
grant execute on function pg_temp.fetch_v3_item(text[], text, uuid) to anon, authenticated;
grant execute on function pg_temp.shard_bucket(text, uuid) to anon, authenticated;

set local role anon;

-- Empty brand scope returns empty shard with v2 schemaVersion.
select is(
  api.portal_sitemap_shard_v3(
    array['uslci'],
    api.portal_sitemap_manifest_v2(array['uslci']) #>> '{shards,0,shardCursor}'
  ) ->> 'schemaVersion',
  'portal.public-sitemap-shard.v2',
  'empty v3 shard emits schemaVersion portal.public-sitemap-shard.v2'
);
select is(
  api.portal_sitemap_shard_v3(
    array['uslci'],
    api.portal_sitemap_manifest_v2(array['uslci']) #>> '{shards,0,shardCursor}'
  ) -> 'items',
  '[]'::jsonb,
  'empty v3 shard emits empty items array'
);

-- Input and scope validation.
select throws_ok(
  $$select api.portal_sitemap_shard_v3(array[]::text[], 'not-a-cursor')$$,
  '22023',
  'invalid portal brand scope',
  'v3 rejects empty brand scope'
);
select throws_ok(
  $$select api.portal_sitemap_shard_v3(array['tiangong_lca'], 'not-a-cursor')$$,
  '22023',
  'invalid portal request',
  'v3 rejects malformed shard cursor'
);
select throws_ok(
  format(
    'select api.portal_sitemap_shard_v3(array[''bafu''], %L)',
    api.portal_sitemap_manifest_v2(array['tiangong_lca']) #>> '{shards,0,shardCursor}'
  ),
  '22023',
  'invalid portal request',
  'v3 rejects shard cursor from a different brand scope'
);

-- Exact availableLocales verification across all authored fixtures.
select is(
  pg_temp.fetch_v3_item(array['tiangong_lca'], 'process', '10340000-0000-4000-8000-000000000001') -> 'availableLocales',
  '["zh-CN", "en"]'::jsonb,
  'zh + en Process reports exact ["zh-CN", "en"] (geography fr boilerplate excluded)'
);
select is(
  pg_temp.fetch_v3_item(array['tiangong_lca'], 'process', '10340000-0000-4000-8000-000000000002') -> 'availableLocales',
  '["en"]'::jsonb,
  'English-only Process reports exact ["en"] without fabricating other locales'
);
select is(
  pg_temp.fetch_v3_item(array['tiangong_lca'], 'process', '10340000-0000-4000-8000-000000000003') -> 'availableLocales',
  '["zh-CN", "en", "de"]'::jsonb,
  'zh-CN + en + de-CH Process reports canonical ["zh-CN", "en", "de"]'
);
select is(
  pg_temp.fetch_v3_item(array['tiangong_lca'], 'process', '10340000-0000-4000-8000-000000000004') -> 'availableLocales',
  '["zh-CN", "en", "de", "fr"]'::jsonb,
  '4-locale Process reports exact ["zh-CN", "en", "de", "fr"]'
);
select is(
  pg_temp.fetch_v3_item(array['tiangong_lca'], 'process', '10340000-0000-4000-8000-000000000005') -> 'availableLocales',
  '["zh-CN"]'::jsonb,
  'whitespace-only en and unsupported ja/und yield exact ["zh-CN"]'
);
select is(
  pg_temp.fetch_v3_item(array['tiangong_lca'], 'process', '10340000-0000-4000-8000-000000000006') -> 'availableLocales',
  '[]'::jsonb,
  'dataset with only ja/und text returns empty [] without fabricating locales'
);
select is(
  pg_temp.fetch_v3_item(array['tiangong_lca'], 'process', '10340000-0000-4000-8000-000000000007') -> 'availableLocales',
  '["en", "fr"]'::jsonb,
  'summary generalComment contributes authored fr locale alongside en baseName'
);
select is(
  pg_temp.fetch_v3_item(array['bafu'], 'flow', '10340000-0000-4000-8000-000000000009') -> 'availableLocales',
  '["de", "fr"]'::jsonb,
  'Flow reports exact authored ["de", "fr"] inside its brand scope'
);
select is(
  pg_temp.fetch_v3_item(array['tiangong_lca'], 'flow', '10340000-0000-4000-8000-000000000009'),
  null::jsonb,
  'out-of-scope Flow is absent from tiangong_lca v3 shard'
);

-- Brand scope precedes latest version selection and matches that exact version's locales.
select is(
  pg_temp.fetch_v3_item(array['tiangong_lca'], 'process', '10340000-0000-4000-8000-000000000008') #>> '{key,version}',
  '01.00.000',
  'tiangong_lca scope picks v1 of multi-brand Process'
);
select is(
  pg_temp.fetch_v3_item(array['tiangong_lca'], 'process', '10340000-0000-4000-8000-000000000008') -> 'availableLocales',
  '["zh-CN", "en"]'::jsonb,
  'tiangong_lca scope reports v1 availableLocales'
);
select is(
  pg_temp.fetch_v3_item(array['bafu', 'tiangong_lca'], 'process', '10340000-0000-4000-8000-000000000008') #>> '{key,version}',
  '02.00.000',
  'combined scope picks latest visible v2 of multi-brand Process'
);
select is(
  pg_temp.fetch_v3_item(array['bafu', 'tiangong_lca'], 'process', '10340000-0000-4000-8000-000000000008') -> 'availableLocales',
  '["de"]'::jsonb,
  'combined scope reports v2 availableLocales'
);

-- Backward compatibility: legacy v2 and v1 preserve exact v1 shape (no availableLocales!).
select is(
  (
    select api.portal_sitemap_shard_v2(
      array['tiangong_lca'],
      api.portal_sitemap_manifest_v2(array['tiangong_lca']) #>>
        array['shards', pg_temp.shard_bucket('process', '10340000-0000-4000-8000-000000000001')::text, 'shardCursor']
    ) ->> 'schemaVersion'
  ),
  'portal.public-sitemap-shard.v1',
  'api.portal_sitemap_shard_v2 keeps schemaVersion portal.public-sitemap-shard.v1'
);
select is(
  (
    select array_agg(k order by k)
    from jsonb_object_keys(
      (
        select item.value
        from jsonb_array_elements(
          api.portal_sitemap_shard_v2(
            array['tiangong_lca'],
            api.portal_sitemap_manifest_v2(array['tiangong_lca']) #>>
              array['shards', pg_temp.shard_bucket('process', '10340000-0000-4000-8000-000000000001')::text, 'shardCursor']
          ) -> 'items'
        ) as item(value)
        where item.value #>> '{key,id}' = '10340000-0000-4000-8000-000000000001'
      )
    ) as k
  ),
  array['key', 'modifiedAt']::text[],
  'api.portal_sitemap_shard_v2 emits strictly key and modifiedAt (no unknown fields for strict-Zod Portal)'
);
select is(
  (
    select array_agg(k order by k)
    from jsonb_object_keys(
      (
        select item.value
        from jsonb_array_elements(
          api.portal_sitemap_shard_v1(
            api.portal_sitemap_manifest_v1() #>>
              array['shards', pg_temp.shard_bucket('process', '10340000-0000-4000-8000-000000000001')::text, 'shardCursor']
          ) -> 'items'
        ) as item(value)
        where item.value #>> '{key,id}' = '10340000-0000-4000-8000-000000000001'
      )
    ) as k
  ),
  array['key', 'modifiedAt']::text[],
  'api.portal_sitemap_shard_v1 emits strictly key and modifiedAt'
);

reset role;

-- 6. Synchronous trigger update when authored translations change (even with unchanged modified_at).
update public.processes
set json = pg_temp.make_process_json(
  '01.00.000',
  '[{"@xml:lang":"en-US","#text":"English only process"},{"@xml:lang":"de","#text":"Jetzt auch Deutsch"}]'::jsonb
)
where id = '10340000-0000-4000-8000-000000000002'
  and version = '01.00.000';

set local role authenticated;
select is(
  pg_temp.fetch_v3_item(array['tiangong_lca'], 'process', '10340000-0000-4000-8000-000000000002') -> 'availableLocales',
  '["en", "de"]'::jsonb,
  'authenticated caller sees synchronously updated availableLocales after source translation edit'
);
reset role;

-- 7. Full 4096-item 4-locale capacity, 2 MiB response budget, and 4097 overflow fail-closed proof.
create temporary table portal_sitemap_v3_capacity_ids (
  ordinal integer primary key,
  id uuid not null unique
) on commit drop;

with candidates as materialized (
  select
    series.ordinal,
    (
      pg_catalog.substr(candidate.hash, 1, 8) || '-' ||
      pg_catalog.substr(candidate.hash, 9, 4) || '-' ||
      pg_catalog.substr(candidate.hash, 13, 4) || '-' ||
      pg_catalog.substr(candidate.hash, 17, 4) || '-' ||
      pg_catalog.substr(candidate.hash, 21, 12)
    )::uuid as id
  from pg_catalog.generate_series(1, 400000) as series(ordinal)
  cross join lateral (
    select pg_catalog.md5('portal-sitemap-v3-capacity:' || series.ordinal::text) as hash
  ) as candidate
), bucket_zero as (
  select candidate.id
  from candidates as candidate
  where pg_temp.shard_bucket('process', candidate.id) = 0
  order by candidate.id
  limit 4097
)
insert into portal_sitemap_v3_capacity_ids (ordinal, id)
select pg_catalog.row_number() over (order by bucket_zero.id)::integer,
  bucket_zero.id
from bucket_zero;

insert into private.dataset_display_settings (
  dataset_kind, dataset_id, dataset_version, is_visible, brand
)
select 'process', fixture.id, '01.00.000', true, 'worldsteel'
from portal_sitemap_v3_capacity_ids as fixture
where fixture.ordinal <= 4096;

insert into private.display_catalog_search_rows_v1 (
  dataset_kind, id, version, state_code, modified_at, card, document, projection_contract_version, brand
)
select
  'process',
  fixture.id,
  '01.00.000',
  100,
  '2026-11-29 02:00:00+00'::timestamptz + fixture.ordinal * interval '1 millisecond',
  pg_catalog.jsonb_build_object(
    'document', 'v3 capacity fixture',
    'accessLevel', 'open',
    'names', '[{"language":"zh-CN","value":"测试"},{"language":"en","value":"Test"},{"language":"de","value":"Test"},{"language":"fr","value":"Test"}]'::jsonb,
    'summary', '[]'::jsonb,
    'geography', pg_catalog.jsonb_build_object('code', null),
    'classifications', '[]'::jsonb
  ),
  'v3 capacity fixture',
  1,
  'worldsteel'
from portal_sitemap_v3_capacity_ids as fixture
where fixture.ordinal <= 4096;

set local role anon;
select is(
  pg_catalog.jsonb_array_length(
    api.portal_sitemap_shard_v3(
      array['worldsteel'],
      api.portal_sitemap_manifest_v2(array['worldsteel']) #>> '{shards,0,shardCursor}'
    ) -> 'items'
  ),
  4096,
  '4096-item 4-locale shard returns complete set without truncation'
);
select is(
  (
    select count(*)
    from pg_catalog.jsonb_array_elements(
      api.portal_sitemap_shard_v3(
        array['worldsteel'],
        api.portal_sitemap_manifest_v2(array['worldsteel']) #>> '{shards,0,shardCursor}'
      ) -> 'items'
    ) as item(value)
    where item.value -> 'availableLocales' = '["zh-CN", "en", "de", "fr"]'::jsonb
  ),
  4096::bigint,
  'all 4096 capacity items carry exact 4-locale availableLocales'
);
select ok(
  pg_catalog.octet_length(
    api.portal_sitemap_shard_v3(
      array['worldsteel'],
      api.portal_sitemap_manifest_v2(array['worldsteel']) #>> '{shards,0,shardCursor}'
    )::text
  ) < 2 * 1024 * 1024,
  'worst-case 4096-item 4-locale v3 shard remains well below the 2 MiB JSON budget'
);
select ok(
  api.portal_sitemap_shard_v3(
    array['worldsteel'],
    api.portal_sitemap_manifest_v2(array['worldsteel']) #>> '{shards,0,shardCursor}'
  )::text !~ 'json|document|card|actor|team|review|embedding|credential|locator|bucket',
  'v3 shard exposes only locator-free sitemap identities, timestamps, and canonical locale codes'
);
reset role;

-- 4097th identity overflows shard 0 fail-closed while leaving shard 1 readable.
insert into private.dataset_display_settings (
  dataset_kind, dataset_id, dataset_version, is_visible, brand
)
select 'process', fixture.id, '01.00.000', true, 'worldsteel'
from portal_sitemap_v3_capacity_ids as fixture
where fixture.ordinal = 4097;

insert into private.display_catalog_search_rows_v1 (
  dataset_kind, id, version, state_code, modified_at, card, document, projection_contract_version, brand
)
select
  'process',
  fixture.id,
  '01.00.000',
  100,
  '2026-11-29 03:00:00+00'::timestamptz,
  pg_catalog.jsonb_build_object(
    'document', 'v3 overflow fixture',
    'accessLevel', 'open',
    'names', '[{"language":"en","value":"Overflow"}]'::jsonb,
    'summary', '[]'::jsonb,
    'geography', pg_catalog.jsonb_build_object('code', null),
    'classifications', '[]'::jsonb
  ),
  'v3 overflow fixture',
  1,
  'worldsteel'
from portal_sitemap_v3_capacity_ids as fixture
where fixture.ordinal = 4097;

set local role anon;
select throws_ok(
  format(
    'select api.portal_sitemap_shard_v3(array[''worldsteel''], %L)',
    api.portal_sitemap_manifest_v2(array['worldsteel']) #>> '{shards,0,shardCursor}'
  ),
  'P0001',
  'portal sitemap unavailable',
  '4097th identity fails shard 0 closed instead of truncating'
);
select is(
  pg_catalog.jsonb_array_length(
    api.portal_sitemap_shard_v3(
      array['worldsteel'],
      api.portal_sitemap_manifest_v2(array['worldsteel']) #>> '{shards,1,shardCursor}'
    ) -> 'items'
  ),
  0,
  'unrelated shard 1 stays readable during shard 0 overflow'
);
reset role;

delete from private.display_catalog_search_rows_v1
where dataset_kind = 'process'
  and id = (select id from portal_sitemap_v3_capacity_ids where ordinal = 4097)
  and version = '01.00.000';

set local role anon;
select is(
  pg_catalog.jsonb_array_length(
    api.portal_sitemap_shard_v3(
      array['worldsteel'],
      api.portal_sitemap_manifest_v2(array['worldsteel']) #>> '{shards,0,shardCursor}'
    ) -> 'items'
  ),
  4096,
  'removing the 4097th identity immediately restores shard 0'
);
reset role;

select * from extensions.finish();
rollback;
