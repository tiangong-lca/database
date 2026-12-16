-- Database #1054: real-trigger, rollback-only ordered JSON event regression.
-- Entirely synthetic data and vectors. Run on an isolated migrated database.
-- No Auth identities, claims, trigger changes or manifest refresh. Capture
-- and synthetic key transitions roll back to savepoints before final checks.
begin;
create extension if not exists pgtap with schema extensions;
set local search_path = extensions, public, auth;
select no_plan();

-- Local fixture only, as in the existing adaptive filter suite. The private
-- reader requires its executor. This transaction always ends in ROLLBACK.
grant api_internal_executor to postgres with inherit true, set false;

create temporary table ordered_projection_contract_before on commit drop as
select
  (select to_jsonb(r) from private.portal_display_rollout r where singleton) rollout,
  (select to_jsonb(m) from private.portal_display_contract_manifest m where singleton) manifest,
  (select jsonb_agg(jsonb_build_array(t.tgrelid::regclass::text,
      pg_get_triggerdef(t.oid),t.tgenabled,pg_get_functiondef(t.tgfoid))
      order by t.tgrelid::regclass::text,t.tgname)
   from pg_trigger t join pg_class c on c.oid=t.tgrelid
   join pg_namespace n on n.oid=c.relnamespace
   where n.nspname='public' and t.tgname='review_dataset_content_guard_v1') guards;

select ok((select count(*)=7 and bool_and(t.tgenabled='O')
  from pg_trigger t join pg_class c on c.oid=t.tgrelid
  join pg_namespace n on n.oid=c.relnamespace
  where n.nspname='public' and t.tgname='review_dataset_content_guard_v1'),
  'all seven ordinary review guards are enabled');
select ok(not exists(select 1 from pg_trigger where not tgisinternal
  and tgrelid in ('public.processes'::regclass,'public.flows'::regclass)
  and tgenabled not in ('O','A')), 'all Process/Flow user triggers are enabled');
select lives_ok('select private.portal_display_assert_contract_v1()',
  'the original Portal contract is healthy before the fixture');

create function pg_temp.ordered_projection_type(k text,stage integer)
returns text language sql immutable as $$
  select case when k='process' then
    (array['Unit process, single operation','LCI result',
           'Unit process, black box','Unit process, single operation','LCI result'])[stage+1]
  else (array['Product flow','Waste flow','Elementary flow','Product flow','Waste flow'])[stage+1] end;
$$;

create function pg_temp.ordered_projection_document(k text,stage integer)
returns jsonb language sql immutable as $$
  select jsonb_build_object('orderedProjectionFixture','database-1054',
    k||'DataSet',jsonb_build_object(
      k||'Information',jsonb_build_object('dataSetInformation',jsonb_build_object(
        'name',jsonb_build_object('baseName',jsonb_build_array(
          jsonb_build_object('@xml:lang','en','#text','Ordered fixture '||stage),
          jsonb_build_object('@xml:lang','zh','#text','有序投影样例 '||stage))),
        'classificationInformation',jsonb_build_object(
          'common:classification',jsonb_build_object('common:class',jsonb_build_array(
            jsonb_build_object('@level','0','@classId','fixture-'||stage,'#text','Fixture class '||stage))),
          'common:elementaryFlowCategorization',jsonb_build_object('common:category',jsonb_build_array(
            jsonb_build_object('@level','0','@catId','category-'||stage,
              '#text',case when stage in (1,4) then 'Emissions' else 'Resources' end)))))),
      'modellingAndValidation',jsonb_build_object(
        case when k='process' then 'LCIMethodAndAllocation' else 'LCIMethod' end,
        jsonb_build_object('typeOfDataSet',pg_temp.ordered_projection_type(k,stage))),
      'administrativeInformation',jsonb_build_object('publicationAndOwnership',jsonb_build_object(
        'common:dataSetVersion','01.00.000',
        'common:licenseType','Free of charge for all users and uses'))));
$$;

-- This helper observes the real source tables and all real projection families.
-- The private semantic helper is the genuine public candidate/filter path; it
-- does not impersonate an authenticated actor or replace a consumer function.
create function pg_temp.ordered_projection_assert_current(
  k text,identity uuid,stage integer,label text,
  has_vector boolean default true,public_state boolean default true,
  displayed boolean default true)
returns setof text language plpgsql as $$
declare
  source record;
  projected record;
  payload jsonb;
  expected jsonb:=pg_temp.ordered_projection_document(k,stage);
  current_type text:=pg_temp.ordered_projection_type(k,stage);
  prior_type text:=pg_temp.ordered_projection_type(k,greatest(stage-1,0));
  rows_found bigint;
  family text;
  generation integer;
  expected_candidate boolean:=has_vector and public_state;
begin
  execute format('select json,json_ordered,state_code,modified_at,embedding_ft
    from public.%I where id=$1 and version=''01.00.000''',
    case k when 'process' then 'processes' else 'flows' end)
    into strict source using identity;
  return next is(source.json,expected,label||': canonical JSON is the intended synthetic body');
  return next is(source.json_ordered::jsonb,expected,label||': ordered JSON remains synchronized');
  return next is((select count(*) from private.next_hybrid_public_candidates_v2 c
    where c.dataset_kind=k and c.id=identity and c.version='01.00.000'),
    case when expected_candidate then 1 else 0 end::bigint,label||': exact Next candidate eligibility');
  if expected_candidate then
    select * into strict projected from private.next_hybrid_public_candidates_v2 c
      where c.dataset_kind=k and c.id=identity and c.version='01.00.000';
    return next is(projected.source_modified_at,source.modified_at,label||': Next timestamp is current');
    return next is(projected.dataset_type,current_type,label||': Next type is current');
  end if;
  select count(*) into rows_found
    from private.next_public_semantic_version_candidates_v2(
      k,array_fill(0.01::real,array[1024])::extensions.vector(1024),
      '{"orderedProjectionFixture":"database-1054"}'::jsonb,
      case when k='process' then current_type end,
      case when k='flow' then array[current_type] else '{}'::text[] end,
      false,'{}'::text[],'{}'::text[],'tg',null) r
    where r.id=identity and r.version='01.00.000';
  return next is(rows_found,case when expected_candidate then 1 else 0 end::bigint,
    label||': genuine semantic type filter includes exactly the eligible version');
  if stage>0 and prior_type<>current_type then
    select count(*) into rows_found
      from private.next_public_semantic_version_candidates_v2(
        k,array_fill(0.01::real,array[1024])::extensions.vector(1024),
        '{"orderedProjectionFixture":"database-1054"}'::jsonb,
        case when k='process' then prior_type end,
        case when k='flow' then array[prior_type] else '{}'::text[] end,
        false,'{}'::text[],'{}'::text[],'tg',null) r
      where r.id=identity and r.version='01.00.000';
    return next is(rows_found,0::bigint,label||': prior type filter excludes the changed version');
  end if;
  if k='flow' and expected_candidate then
    return next is(projected.is_emission,stage in (1,4),label||': Flow emission filter fact is current');
    return next is(projected.classification_codes,array['fixture-'||stage],
      label||': Flow classification filter fact is current');
    return next is(projected.elementary_codes,array['category-'||stage],
      label||': Flow elementary category filter fact is current');
    select count(*) into rows_found
      from private.next_public_semantic_version_candidates_v2(
        'flow',array_fill(0.01::real,array[1024])::extensions.vector(1024),
        '{"orderedProjectionFixture":"database-1054"}'::jsonb,null,
        array[current_type],true,array['fixture-'||stage],
        '{}'::text[],'tg',null) r where r.id=identity and r.version='01.00.000';
    return next is(rows_found,case when stage in (1,4) then 0 else 1 end::bigint,
      label||': actual input/emission and classification filters agree');
  end if;

  foreach family in array array['display','portal'] loop
    -- Display keeps V1 for both kinds and CN1/V2 for Process. Legacy keeps
    -- Flow V1 and Process V2. Test every retained display generation.
    for generation in 1..case when k='process' then 2 else 1 end loop
      if family='portal' and k='process' and generation=1 then continue; end if;
      execute format('select count(*) from private.%I where dataset_kind=$1 and id=$2
        and version=''01.00.000''',family||'_catalog_search_rows_v'||generation)
        into rows_found using k,identity;
      return next is(rows_found,case when
        (family='display' and displayed) or (family='portal' and public_state)
        then 1 else 0 end::bigint,label||': '||family||' V'||generation||' exact eligibility');
      if rows_found=0 then continue; end if;
      execute format('select card,document,modified_at from private.%I
        where dataset_kind=$1 and id=$2 and version=''01.00.000''',
        family||'_catalog_search_rows_v'||generation) into strict projected using k,identity;
      if family='display' then
        payload:=case generation when 1 then
          private.display_catalog_projection_payload_v1(k,source.state_code,expected)
          else private.display_catalog_projection_payload_cn1(k,source.state_code,expected) end;
      else
        payload:=case generation when 1 then
          private.catalog_portal_projection_payload_v1(k,source.state_code,expected)
          else private.catalog_portal_projection_payload_cn1(k,source.state_code,expected) end;
      end if;
      return next is(projected.modified_at,source.modified_at,
        label||': '||family||' V'||generation||' timestamp is current');
      return next is(projected.card,payload->'card',
        label||': '||family||' V'||generation||' card uses the current body');
      return next is(projected.document,payload->>'document',
        label||': '||family||' V'||generation||' document uses the current body');
      return next ok(position('ordered fixture '||stage in lower(projected.document))>0,
        label||': '||family||' V'||generation||' document contains the new name');
    end loop;
  end loop;
end;
$$;

-- Eight synthetic rows: per kind, public+vector, public without vector,
-- unselected draft+vector, and unselected under-review without vector.
create temporary table ordered_projection_cases(
  kind text,identity uuid,has_vector boolean,state_code integer,displayed boolean,
  primary key(kind,identity)) on commit drop;
insert into ordered_projection_cases values
 ('process','10540000-0000-4000-8000-000000000001',true,100,true),
 ('flow',   '10540000-0000-4000-8000-000000000002',true,100,true),
 ('process','10540000-0000-4000-8000-000000000011',false,100,true),
 ('flow',   '10540000-0000-4000-8000-000000000012',false,100,true),
 ('process','10540000-0000-4000-8000-000000000021',true,0,false),
 ('flow',   '10540000-0000-4000-8000-000000000022',true,0,false),
 ('process','10540000-0000-4000-8000-000000000031',false,20,false),
 ('flow',   '10540000-0000-4000-8000-000000000032',false,20,false);
do $$declare r record; begin
  for r in select * from ordered_projection_cases loop
    execute format('insert into public.%I(id,version,state_code,user_id,
      rule_verification,json_ordered,embedding_ft,modified_at)
      values($1,''01.00.000'',$2,''10540000-0000-4000-8000-0000000000aa'',
      true,$3::json,$4,now()-interval ''2 days'')',
      case r.kind when 'process' then 'processes' else 'flows' end)
      using r.identity,r.state_code,pg_temp.ordered_projection_document(r.kind,0),
      case when r.has_vector then array_fill(0.01::real,array[1024])::extensions.vector(1024) end;
  end loop;
end $$;
insert into private.dataset_display_settings(dataset_kind,dataset_id,dataset_version,is_visible,brand)
select kind,identity,'01.00.000',true,'tiangong_lca'
from ordered_projection_cases where displayed;

select a.* from ordered_projection_cases c cross join lateral
  pg_temp.ordered_projection_assert_current(c.kind,c.identity,0,c.kind||' initial '||c.state_code,
    c.has_vector,c.state_code in (100,200),c.displayed) a;

-- The authorized maintenance boundary is the existing local transaction context.
-- These statements intentionally name ONLY json_ordered in their target lists.
set local app.review_controlled_write='on';
update public.processes set json_ordered=pg_temp.ordered_projection_document('process',1)::json
where id in (select identity from ordered_projection_cases where kind='process' and state_code<>20);
update public.flows set json_ordered=pg_temp.ordered_projection_document('flow',1)::json
where id in (select identity from ordered_projection_cases where kind='flow' and state_code<>20);
set local app.review_controlled_write='off';
select a.* from ordered_projection_cases c cross join lateral
  pg_temp.ordered_projection_assert_current(c.kind,c.identity,1,c.kind||' ordered-only '||c.state_code,
    c.has_vector,c.state_code in (100,200),c.displayed) a where c.state_code<>20;

create temporary table ordered_projection_first_time on commit drop as
select 'process'::text kind,p.id,p.modified_at from public.processes p
join ordered_projection_cases c on c.kind='process' and c.identity=p.id where c.state_code=100
union all select 'flow',p.id,p.modified_at from public.flows p
join ordered_projection_cases c on c.kind='flow' and c.identity=p.id where c.state_code=100;

-- Existing normal dual-column producers remain valid.
set local app.review_controlled_write='on';
update public.processes set json_ordered=pg_temp.ordered_projection_document('process',2)::json,
 json=pg_temp.ordered_projection_document('process',2)
where id in (select identity from ordered_projection_cases where kind='process' and state_code=100);
update public.flows set json_ordered=pg_temp.ordered_projection_document('flow',2)::json,
 json=pg_temp.ordered_projection_document('flow',2)
where id in (select identity from ordered_projection_cases where kind='flow' and state_code=100);
set local app.review_controlled_write='off';
select a.* from ordered_projection_cases c cross join lateral
  pg_temp.ordered_projection_assert_current(c.kind,c.identity,2,c.kind||' dual-column',
    c.has_vector,true,c.displayed) a where c.state_code=100;

-- now() is fixed for the entire transaction. Different consecutive bodies must
-- propagate even when source modified_at does not advance between updates.
set local app.review_controlled_write='on';
update public.processes set json_ordered=pg_temp.ordered_projection_document('process',3)::json
where id='10540000-0000-4000-8000-000000000001';
update public.flows set json_ordered=pg_temp.ordered_projection_document('flow',3)::json
where id='10540000-0000-4000-8000-000000000002';
set local app.review_controlled_write='off';
select * from pg_temp.ordered_projection_assert_current('process',
 '10540000-0000-4000-8000-000000000001',3,'process same-time first');
select * from pg_temp.ordered_projection_assert_current('flow',
 '10540000-0000-4000-8000-000000000002',3,'flow same-time first');
set local app.review_controlled_write='on';
update public.processes set json_ordered=pg_temp.ordered_projection_document('process',4)::json
where id='10540000-0000-4000-8000-000000000001';
update public.flows set json_ordered=pg_temp.ordered_projection_document('flow',4)::json
where id='10540000-0000-4000-8000-000000000002';
set local app.review_controlled_write='off';
select * from pg_temp.ordered_projection_assert_current('process',
 '10540000-0000-4000-8000-000000000001',4,'process same-time second');
select * from pg_temp.ordered_projection_assert_current('flow',
 '10540000-0000-4000-8000-000000000002',4,'flow same-time second');
select is(p.modified_at,b.modified_at,'Process transaction timestamps are actually identical')
from public.processes p join ordered_projection_first_time b on b.kind='process' and b.id=p.id;
select is(p.modified_at,b.modified_at,'Flow transaction timestamps are actually identical')
from public.flows p join ordered_projection_first_time b on b.kind='flow' and b.id=p.id;

-- Exercise same-time notifications inside a savepoint. Only the disposable
-- fixture captures events and no external delivery is enabled.
savepoint ordered_notifications;
do $capture$
begin
  if private.portal_display_mode_v1() = 'legacy' then
    perform private.portal_display_transition_v1('legacy','display');
  end if;
  perform private.portal_index_configure_v1(
    'https://portal.example', array['tiangong_lca'], true, false);
end;
$capture$;
select is((select count(*) from private.portal_index_outbox),0::bigint,
  'enabling fixture capture does not backfill any event');

-- Only a non-card field changes. The timestamp is still transaction-stable,
-- so the same-time trigger must cover this update even if the card is equal.
set local app.review_controlled_write='on';
update public.processes set json_ordered=(json||'{"fixture_internal":1}'::jsonb)::json
where id='10540000-0000-4000-8000-000000000001';
update public.flows set json_ordered=(json||'{"fixture_internal":1}'::jsonb)::json
where id='10540000-0000-4000-8000-000000000002';
select is((select count(*) from private.portal_index_outbox
    where provider in ('indexnow','baidu') and source_transaction=pg_current_xact_id()
    and dataset_id in ('10540000-0000-4000-8000-000000000001','10540000-0000-4000-8000-000000000002')),
    4::bigint,'same-time non-card updates capture both providers for both records');

update public.processes set json_ordered=(json||'{"fixture_internal":2}'::jsonb)::json,
  json=json||'{"fixture_internal":2}'::jsonb where id='10540000-0000-4000-8000-000000000001';
update public.flows set json_ordered=(json||'{"fixture_internal":2}'::jsonb)::json,
  json=json||'{"fixture_internal":2}'::jsonb where id='10540000-0000-4000-8000-000000000002';
select is((select count(*) from private.portal_index_outbox),4::bigint,
  'repeated dual-column writes do not duplicate provider events');
rollback to ordered_notifications;
release savepoint ordered_notifications;

-- Verify the version derived by the BEFORE trigger. The old visibility must
-- not leak to the successor or leave obsolete search keys behind.
savepoint ordered_version;
set local app.review_controlled_write='on';
update public.processes set json_ordered=jsonb_set(json,
  '{processDataSet,administrativeInformation,publicationAndOwnership,common:dataSetVersion}',
  '"01.00.001"')::json where id='10540000-0000-4000-8000-000000000001';
update public.flows set json_ordered=jsonb_set(json,
  '{flowDataSet,administrativeInformation,publicationAndOwnership,common:dataSetVersion}',
  '"01.00.001"')::json where id='10540000-0000-4000-8000-000000000002';
select is((select count(*) from private.dataset_display_settings
  where dataset_id in ('10540000-0000-4000-8000-000000000001','10540000-0000-4000-8000-000000000002')),
  0::bigint,'derived version changes clear obsolete display settings');
select is((select count(*) from private.display_catalog_search_rows_v1
  where id in ('10540000-0000-4000-8000-000000000001','10540000-0000-4000-8000-000000000002')),
  0::bigint,'neither generation inherits a visible row');
select is((select count(*) from private.display_catalog_search_rows_v2
  where id='10540000-0000-4000-8000-000000000001'),0::bigint,
  'the Process v2 display row also disappears');
select is((select count(*) from private.next_hybrid_public_candidates_v2
  where id in ('10540000-0000-4000-8000-000000000001','10540000-0000-4000-8000-000000000002')
    and version='01.00.000'),0::bigint,'old semantic candidate versions disappear');
select is((select count(*) from private.next_hybrid_public_candidates_v2
  where id in ('10540000-0000-4000-8000-000000000001','10540000-0000-4000-8000-000000000002')
    and version='01.00.001'),2::bigint,'exact replacement candidate versions are present');
rollback to ordered_version;
release savepoint ordered_version;

-- Ordinary protected writes still fail with the real seven-table review guard.
-- throws_ok executes each failing statement in a subtransaction.
select throws_ok(format('update public.%I set json_ordered=%L::json where id=%L and version=''01.00.000''',
 case c.kind when 'process' then 'processes' else 'flows' end,
 pg_temp.ordered_projection_document(c.kind,0)::text,c.identity),
 '55000',case c.state_code when 100 then 'APPROVED_DATASET_IMMUTABLE'
 else 'DATASET_UNDER_REVIEW_IMMUTABLE' end,c.kind||' state '||c.state_code||' ordinary content write is refused')
from ordered_projection_cases c where c.state_code in (20,100);
select * from pg_temp.ordered_projection_assert_current('process',
 '10540000-0000-4000-8000-000000000001',4,'process protected write unchanged');
select * from pg_temp.ordered_projection_assert_current('flow',
 '10540000-0000-4000-8000-000000000002',4,'flow protected write unchanged');
select a.* from ordered_projection_cases c cross join lateral
  pg_temp.ordered_projection_assert_current(c.kind,c.identity,0,c.kind||' review write unchanged',
    false,false,false) a where c.state_code=20;
select a.* from ordered_projection_cases c cross join lateral
  pg_temp.ordered_projection_assert_current(c.kind,c.identity,2,c.kind||' no-vector protected write unchanged',
    false,true,true) a where c.state_code=100 and not c.has_vector;

select lives_ok('select private.portal_display_assert_contract_v1()',
 'the Portal contract is still healthy after all real-trigger writes');
select is((select to_jsonb(r) from private.portal_display_rollout r where singleton),
 (select rollout from ordered_projection_contract_before),'the existing rollout mode and record are unchanged');
select is((select to_jsonb(m) from private.portal_display_contract_manifest m where singleton),
 (select manifest from ordered_projection_contract_before),'the Portal contract baseline was never refreshed');
select is((select jsonb_agg(jsonb_build_array(t.tgrelid::regclass::text,
    pg_get_triggerdef(t.oid),t.tgenabled,pg_get_functiondef(t.tgfoid))
    order by t.tgrelid::regclass::text,t.tgname)
  from pg_trigger t join pg_class c on c.oid=t.tgrelid
  join pg_namespace n on n.oid=c.relnamespace
  where n.nspname='public' and t.tgname='review_dataset_content_guard_v1'),
 (select guards from ordered_projection_contract_before),'all seven guard bindings and bodies remain identical');
select * from finish();
rollback;
