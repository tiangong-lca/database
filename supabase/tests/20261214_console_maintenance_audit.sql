begin;
create extension if not exists pgtap with schema extensions;
set local search_path = extensions, public, pg_temp;
select no_plan();

-- Database #1048. Reference specimens exist only in this rollback transaction.
-- They test data/identity semantics, not a newly installed maintenance RPC.
create temporary table cm_policy(environment_sha256 text, authorization_sha256 text, active boolean);
insert into cm_policy values(repeat('a',64),repeat('b',64),true);
create temporary table cm_target(id uuid primary key, version text, owner_id uuid, body text);
insert into cm_target values(gen_random_uuid(),'01.00.000',gen_random_uuid(),'original');
create temporary table cm_baseline as select count(*) n from private.command_audit_log;

create function pg_temp.cm_sha(value text) returns text language sql immutable as
$$select encode(sha256(convert_to(value,'UTF8')),'hex')$$;

create function pg_temp.cm_identity(environment text) returns jsonb language sql stable as $$
select jsonb_build_object('database_name',current_database(),'database_oid',d.oid::bigint,
  'session_role_name',session_user,'session_role_oid',s.oid::bigint,
  'effective_role_name',current_user,'effective_role_oid',e.oid::bigint,
  'environment_sha256',environment)
from pg_database d join pg_roles s on s.rolname=session_user
join pg_roles e on e.rolname=current_user where d.datname=current_database()
$$;

create function pg_temp.cm_native() returns void language plpgsql as $$
declare k text;
begin
  foreach k in array array['request.jwt.claims','request.jwt.claim.sub','request.jwt.claim.role',
    'request.jwt.claims.sub','request.headers','request.method','request.path'] loop
    if nullif(current_setting(k,true),'') is not null then
      raise exception using errcode='42501',message='Maintenance requires a native database session';
    end if;
  end loop;
  if auth.uid() is not null or current_setting('role') is distinct from 'none' then
    raise exception using errcode='42501',message='Maintenance requires a native database session';
  end if;
end $$;

create function pg_temp.cm_check(expected jsonb) returns void language plpgsql as $$
begin
  perform pg_temp.cm_native();
  if expected is null or expected is distinct from pg_temp.cm_identity((select environment_sha256 from cm_policy)) then
    raise exception using errcode='22023',message='Maintenance identity changed';
  end if;
end $$;

create function pg_temp.cm_register(expected jsonb, authority text) returns bigint language plpgsql as $$
declare event private.command_audit_log%rowtype; payload jsonb; matches bigint; principal uuid;
begin
  perform pg_temp.cm_check(expected);
  if not exists(select from cm_policy p where p.active and p.authorization_sha256=authority) then
    raise exception using errcode='42501',message='Independent authorization required';
  end if;
  perform pg_advisory_xact_lock(hashtextextended('console-maintenance-principal-v1:'||expected::text,0));
  select count(*) into matches from private.command_audit_log a
    where a.command='console_maintenance_principal_v1' and a.payload->'identity'=expected;
  if matches>1 then raise exception using errcode='23505',message='Maintenance registration conflict'; end if;
  if matches=1 then
    select * into event from private.command_audit_log a
      where a.command='console_maintenance_principal_v1' and a.payload->'identity'=expected for share;
    if event.target_table is not null or event.target_id is not null or event.target_version is not null
      or event.payload->>'schema' is distinct from 'console-maintenance-audit.v1'
      or event.payload->>'record_type' is distinct from 'principal'
      or event.payload->>'actor_kind' is distinct from 'database_principal'
      or event.payload->'auth_user_id' is distinct from 'null'::jsonb
      or event.payload->'human_review_claimed' is distinct from 'false'::jsonb
      or coalesce(event.payload->>'registration_authorization_sha256','') !~ '^[0-9a-f]{64}$'
      or exists(select from auth.users u where u.id=event.actor_user_id)
      or exists(select from cm_target t where t.owner_id=event.actor_user_id) then
      raise exception using errcode='22023',message='Maintenance registration invalid';
    end if;
    return event.id;
  end if;
  principal:=gen_random_uuid();
  if exists(select from auth.users u where u.id=principal)
    or exists(select from cm_target t where t.owner_id=principal) then
    raise exception using errcode='23505',message='Maintenance principal collision';
  end if;
  payload:=jsonb_build_object('schema','console-maintenance-audit.v1','record_type','principal',
    'actor_kind','database_principal','auth_user_id',null,'human_review_claimed',false,
    'identity',expected,'registration_authorization_sha256',authority);
  insert into private.command_audit_log(command,actor_user_id,payload)
    values('console_maintenance_principal_v1',principal,payload) returning * into event;
  return event.id;
end $$;

create temporary table cm_registration as select pg_temp.cm_register(pg_temp.cm_identity(repeat('a',64)),repeat('b',64)) id;
create function pg_temp.cm_id() returns bigint language sql stable as $$select id from cm_registration$$;
create function pg_temp.cm_hash() returns text language sql stable as $$
  select pg_temp.cm_sha(payload::text) from private.command_audit_log where id=pg_temp.cm_id()
$$;

create function pg_temp.cm_action(kind text, registry_id bigint, registry_hash text, expected jsonb,
  target uuid, target_version text, batch text, decision text, old_body text, new_body text,
  authority text, original_audit bigint default null, fail_after_write boolean default false)
returns bigint language plpgsql as $$
declare reg private.command_audit_log%rowtype; prior private.command_audit_log%rowtype;
  original private.command_audit_log%rowtype; event bigint; body_now text; payload jsonb; command_name text;
begin
  perform pg_temp.cm_check(expected);
  if kind is null or kind not in ('apply','compensate') then
    raise exception using errcode='22023',message='Maintenance action invalid';
  end if;
  select * into reg from private.command_audit_log where id=registry_id for share;
  if not found or reg.command is distinct from 'console_maintenance_principal_v1'
    or reg.target_table is not null or reg.target_id is not null or reg.target_version is not null
    or reg.payload->>'schema' is distinct from 'console-maintenance-audit.v1'
    or reg.payload->>'record_type' is distinct from 'principal'
    or reg.payload->>'actor_kind' is distinct from 'database_principal'
    or reg.payload->'auth_user_id' is distinct from 'null'::jsonb
    or reg.payload->'human_review_claimed' is distinct from 'false'::jsonb
    or reg.payload->'identity' is distinct from expected
    or pg_temp.cm_sha(reg.payload::text) is distinct from registry_hash
    or exists(select from auth.users u where u.id=reg.actor_user_id)
    or exists(select from cm_target t where t.owner_id=reg.actor_user_id) then
    raise exception using errcode='22023',message='Maintenance registration invalid';
  end if;
  if not exists(select from cm_policy p where p.active and p.authorization_sha256=authority) then
    raise exception using errcode='42501',message='Independent authorization required';
  end if;
  if target is null or target_version is null or batch is null or decision is null
    or old_body is null or new_body is null or batch='' or decision='' then
    raise exception using errcode='22023',message='Maintenance action invalid';
  end if;
  command_name:='console_maintenance_'||kind||'_v1';
  perform pg_advisory_xact_lock(hashtextextended(command_name||':'||registry_id||':'||batch||':'||decision,0));
  payload:=jsonb_build_object('schema','console-maintenance-audit.v1','record_type',kind,
    'actor_kind','database_principal','auth_user_id',null,'human_review_claimed',false,
    'identity',expected,'principal_record_id',registry_id,'principal_sha256',registry_hash,
    'batch_id',batch,'decision_id',decision,'rule_id','synthetic-reference-only',
    'before_sha256',pg_temp.cm_sha(old_body),'after_sha256',pg_temp.cm_sha(new_body),
    'evidence_sha256',repeat('c',64),'authorization_sha256',authority,'grant_sha256',repeat('d',64),
    'inputs_sha256',repeat('e',64),'manifest_sha256',repeat('f',64),'runtime_policy_sha256',repeat('1',64));
  if kind='compensate' then payload:=payload||jsonb_build_object('compensates_audit_id',original_audit); end if;
  select * into prior from private.command_audit_log a where a.command=command_name
    and a.actor_user_id=reg.actor_user_id and a.payload->>'batch_id'=batch and a.payload->>'decision_id'=decision;
  select t.body into body_now from cm_target t where t.id=target and t.version=target_version for update;
  if body_now is null then raise exception using errcode='22023',message='Maintenance target missing'; end if;
  if prior.id is not null then
    if prior.payload is distinct from payload or prior.target_table is distinct from 'processes'
      or prior.target_id is distinct from target or prior.target_version is distinct from target_version
      or body_now is distinct from new_body then
      raise exception using errcode='23505',message='Maintenance replay changed';
    end if;
    return prior.id;
  end if;
  if body_now is distinct from old_body then raise exception using errcode='40001',message='Maintenance preimage changed'; end if;
  if kind='compensate' then
    select * into original from private.command_audit_log a where a.id=original_audit
      and a.command='console_maintenance_apply_v1' and a.target_table='processes'
      and a.target_id=cm_action.target and a.target_version=cm_action.target_version
      and a.actor_user_id=reg.actor_user_id
      and a.payload->'principal_record_id'=to_jsonb(cm_action.registry_id)
      and a.payload->>'principal_sha256'=cm_action.registry_hash
      and a.payload->'identity'=cm_action.expected;
    if not found or original.payload->>'after_sha256' is distinct from pg_temp.cm_sha(old_body)
      or original.payload->>'before_sha256' is distinct from pg_temp.cm_sha(new_body) then
      raise exception using errcode='22023',message='Maintenance compensation changed';
    end if;
  elsif original_audit is not null then raise exception using errcode='22023',message='Maintenance action invalid'; end if;
  update cm_target t set body=new_body where t.id=target;
  insert into private.command_audit_log(command,actor_user_id,target_table,target_id,target_version,payload)
    values(command_name,reg.actor_user_id,'processes',target,target_version,payload) returning id into event;
  if fail_after_write then raise exception using errcode='22023',message='Synthetic downstream failure'; end if;
  return event;
end $$;

create function pg_temp.cm_apply(batch text, decision text, old_body text, new_body text,
  authority text default repeat('b',64), fail_after_write boolean default false)
returns bigint language sql as $$
  select pg_temp.cm_action('apply',pg_temp.cm_id(),pg_temp.cm_hash(),pg_temp.cm_identity(repeat('a',64)),
    (select id from cm_target limit 1),'01.00.000',batch,decision,old_body,new_body,authority,null,fail_after_write)
$$;

select ok((select a.actor_user_id is not null and a.actor_user_id<>t.owner_id
  from private.command_audit_log a cross join cm_target t where a.id=pg_temp.cm_id()),'Server generates a principal distinct from the data owner');
select ok((select target_table is null and target_id is null and target_version is null
  from private.command_audit_log where id=pg_temp.cm_id()),'Registration has no target');
select ok((select payload ? 'auth_user_id' and payload->'auth_user_id'='null'::jsonb
  and payload->'human_review_claimed'='false'::jsonb from private.command_audit_log where id=pg_temp.cm_id()),'Auth null and absence of human review are explicit');
select is(pg_temp.cm_register(pg_temp.cm_identity(repeat('a',64)),repeat('b',64)),pg_temp.cm_id(),'Exact registration replay preserves its audit ID');
select is((select count(*) from private.command_audit_log where command='console_maintenance_principal_v1'
  and payload->'identity'=pg_temp.cm_identity(repeat('a',64))),1::bigint,'Registration replay creates no duplicate');
select throws_ok($$select pg_temp.cm_register(null,repeat('b',64))$$,'22023','Maintenance identity changed','NULL expected identity refuses registration');
select throws_ok($$select pg_temp.cm_register(pg_temp.cm_identity(repeat('z',64)),repeat('b',64))$$,'22023','Maintenance identity changed','Unqualified environment refuses registration');
select throws_ok($$select pg_temp.cm_register(pg_temp.cm_identity(repeat('a',64)),repeat('0',64))$$,'42501','Independent authorization required','Registration requires independent authority');

-- Each observable identity component is compared afresh in the write transaction.
select throws_ok(format($q$select pg_temp.cm_action('apply',pg_temp.cm_id(),pg_temp.cm_hash(),%L::jsonb,
  (select id from cm_target),'01.00.000','drift','d','original','changed',repeat('b',64))$q$,
  (pg_temp.cm_identity(repeat('a',64))||jsonb_build_object(k,v))::text),'22023','Maintenance identity changed',
  'Changed '||k||' refuses before mutation')
from (values('database_name','"other"'::jsonb),('database_oid','0'::jsonb),
 ('session_role_name','"other"'::jsonb),('session_role_oid','0'::jsonb),
 ('effective_role_name','"other"'::jsonb),('effective_role_oid','0'::jsonb),
 ('environment_sha256',to_jsonb(repeat('c',64)))) altered(k,v);

select throws_ok($$select pg_temp.cm_action('apply',pg_temp.cm_id(),null,pg_temp.cm_identity(repeat('a',64)),
  (select id from cm_target),'01.00.000','null','d','original','changed',repeat('b',64))$$,
  '22023','Maintenance registration invalid','NULL registry digest cannot satisfy a binding');
select throws_ok($$select pg_temp.cm_action('apply',pg_temp.cm_id(),repeat('0',64),pg_temp.cm_identity(repeat('a',64)),
  (select id from cm_target),'01.00.000','bad','d','original','changed',repeat('b',64))$$,
  '22023','Maintenance registration invalid','Changed registry digest refuses');
select throws_ok($$select pg_temp.cm_apply('authority','d','original','changed',repeat('0',64))$$,
  '42501','Independent authorization required','A registry key cannot grant write authority');
select throws_ok($$select pg_temp.cm_apply('preimage','d','stale','changed')$$,
  '40001','Maintenance preimage changed','Changed content refuses before mutation');

-- Negative contexts are synthetic local settings and are cleared immediately.
select set_config('request.jwt.claims','{}',true);
select throws_ok($$select pg_temp.cm_register(pg_temp.cm_identity(repeat('a',64)),repeat('b',64))$$,
  '42501','Maintenance requires a native database session','Any JWT context refuses a native maintenance claim');
select set_config('request.jwt.claims','',true);
select set_config('request.headers','{}',true);
select throws_ok($$select pg_temp.cm_apply('http','d','original','changed')$$,
  '42501','Maintenance requires a native database session','An HTTP context refuses maintenance execution');
select set_config('request.headers','',true);

create temporary table cm_saved_registration as select * from private.command_audit_log where id=pg_temp.cm_id();
update private.command_audit_log set actor_user_id=(select owner_id from cm_target) where id=pg_temp.cm_id();
select throws_ok($$select pg_temp.cm_apply('owner','d','original','changed')$$,
  '22023','Maintenance registration invalid','A data owner cannot be substituted as a machine executor');
update private.command_audit_log a set actor_user_id=s.actor_user_id from cm_saved_registration s where a.id=s.id;
update private.command_audit_log set payload=payload-'auth_user_id' where id=pg_temp.cm_id();
select throws_ok($$select pg_temp.cm_apply('flags','d','original','changed')$$,
  '22023','Maintenance registration invalid','An omitted null flag is not an explicit null');
update private.command_audit_log a set payload=s.payload from cm_saved_registration s where a.id=s.id;
insert into private.command_audit_log(command,actor_user_id,payload)
select command,gen_random_uuid(),payload from cm_saved_registration;
select throws_ok($$select pg_temp.cm_register(pg_temp.cm_identity(repeat('a',64)),repeat('b',64))$$,
  '23505','Maintenance registration conflict','Duplicate identity registrations refuse');
delete from private.command_audit_log where command='console_maintenance_principal_v1'
  and payload->'identity'=pg_temp.cm_identity(repeat('a',64)) and id<>pg_temp.cm_id();

select is((select body from cm_target),'original','All refused operations leave target content unchanged');
create temporary table cm_applied as select pg_temp.cm_apply('batch','decision','original','corrected') id;
select is((select body from cm_target),'corrected','Authorized synthetic apply updates its target');
select is(pg_temp.cm_apply('batch','decision','original','corrected'),(select id from cm_applied),'Exact action replay returns its original audit ID');
select is((select count(*) from private.command_audit_log where command='console_maintenance_apply_v1'
  and actor_user_id=(select actor_user_id from cm_saved_registration)),1::bigint,'Exact replay inserts no second action');
select throws_ok($$select pg_temp.cm_apply('batch','decision','original','different')$$,
  '23505','Maintenance replay changed','Changed request under the same replay key refuses');

update cm_policy set active=false;
select throws_ok($$select pg_temp.cm_apply('revoked','decision','corrected','other')$$,
  '42501','Independent authorization required','Revoked authority refuses despite a valid registration');
update cm_policy set active=true;
select throws_ok($$select pg_temp.cm_apply('failure','decision','corrected','other',repeat('b',64),true)$$,
  '22023','Synthetic downstream failure','A downstream exception aborts target and audit together');
select is((select body from cm_target),'corrected','Failed transaction restores the target');
select is((select count(*) from private.command_audit_log where payload->>'batch_id'='failure'
  and command='console_maintenance_apply_v1'),0::bigint,'Failed transaction retains no action audit');

-- Existing readers must first match their original command name.
select ok(position('cmd_review_submit' in pg_get_functiondef(
  'api.qry_review_submit_receipt(text,text,uuid,text)'::regprocedure))>0,
  'The actual review receipt reader retains its command selector');
select is((select count(*) from private.command_audit_log a where a.command='cmd_review_submit'
  and a.actor_user_id=(select actor_user_id from cm_saved_registration)),0::bigint,
  'Maintenance actions cannot become user review receipts');
select is((select count(*) from private.command_audit_log a where a.actor_user_id=(select actor_user_id from cm_saved_registration)
  and a.command in ('cmd_dataset_alias_batch_guarded','cmd_dataset_alias_batch_v2_guarded',
    'cmd_dataset_alias_plan_guarded','cmd_dataset_alias_plan_v2_guarded','cmd_dataset_length_time_v1_guarded',
    'cmd_dataset_derivative_rebuild_plan_guarded','cmd_dataset_derivative_rebuild_terminal',
    'cmd_dataset_flow_identity_process_rewrite_guarded')),0::bigint,
  'Maintenance actions cannot become existing alias or derivative proofs');
select is((select count(*) from private.command_audit_log where id in (pg_temp.cm_id(),(select id from cm_applied))),2::bigint,
  'Registration and the accepted apply remain separately auditable');

update cm_target set body='intervening';
select throws_ok($$select pg_temp.cm_action('compensate',pg_temp.cm_id(),pg_temp.cm_hash(),pg_temp.cm_identity(repeat('a',64)),
  (select id from cm_target),'01.00.000','rollback','decision','corrected','original',repeat('b',64),(select id from cm_applied))$$,
  '40001','Maintenance preimage changed','Compensation cannot overwrite a later change');
update cm_target set body='corrected';
create temporary table cm_compensated as select pg_temp.cm_action('compensate',pg_temp.cm_id(),pg_temp.cm_hash(),
  pg_temp.cm_identity(repeat('a',64)),(select id from cm_target),'01.00.000','rollback','decision',
  'corrected','original',repeat('b',64),(select id from cm_applied)) id;
select is((select body from cm_target),'original','A current authorized compensation restores the exact preimage');
select is((select count(*) from private.command_audit_log where id=(select id from cm_applied)),1::bigint,
  'Compensation preserves the original action');
select is((select (payload->>'compensates_audit_id')::bigint from private.command_audit_log
  where id=(select id from cm_compensated)),(select id from cm_applied),'Compensation binds the original action ID');
select is((select count(*) from private.command_audit_log),
  (select n+3 from cm_baseline),'Only the three accepted maintenance records remain in the rollback transaction');


-- Database #1056: a separate quantity-rule reference specimen. All domain rows,
-- source witnesses, validation and Portal state below are pg_temp only. This is
-- not an installed executor and does not certify the external Console producer.
create temporary table bq_baseline as select count(*) n from private.command_audit_log;
create temporary table bq_target(
  id uuid primary key, version text, owner_id uuid, state_code integer, body jsonb,
  model_id uuid, quality boolean default true, active_review boolean default false,
  frozen boolean default false, excluded boolean default false,
  human_verdict text default 'PENDING', human_note text default '', reviews jsonb
);
create function pg_temp.bq_before() returns jsonb language sql immutable as $b$
select '{"processDataSet":{"processInformation":{"quantitativeReference":{"referenceToReferenceFlow":"1"}},
"exchanges":{"exchange":[
 {"@dataSetInternalID":"1","exchangeDirection":"Output","meanAmount":"1","resultingAmount":"1","referenceToFlowDataSet":{"@refObjectId":"30000000-0000-0000-0000-000000000001","@version":"01.00.000","common:shortDescription":[{"@xml:lang":"en","#text":"Product"},{"@xml:lang":"zh","#text":"产品"}]}},
 {"@dataSetInternalID":"2","exchangeDirection":"Output","meanAmount":"0.25","resultingAmount":"0.25","referenceToFlowDataSet":{"@refObjectId":"7686ec60-fa70-5585-9272-6870bdf1280f","@version":"01.00.000","common:shortDescription":[{"@xml:lang":"en","#text":"Noise"},{"@xml:lang":"zh","#text":"噪声"}]}},
 {"@dataSetInternalID":"3","exchangeDirection":"Output","meanAmount":"2.000","resultingAmount":"2.000","referenceToFlowDataSet":{"@refObjectId":"30000000-0000-0000-0000-000000000003","@version":"01.00.000","common:shortDescription":[{"@xml:lang":"en","#text":"Other"},{"@xml:lang":"zh","#text":"其他"}]}}
]},"untouched":"1.2300000000000000000001"}}'::jsonb
$b$;
create function pg_temp.bq_after() returns jsonb language sql immutable as $b$
select jsonb_set(jsonb_set(jsonb_set(pg_temp.bq_before(),
 '{processDataSet,exchanges,exchange,1,meanAmount}','"250"'),
 '{processDataSet,exchanges,exchange,1,resultingAmount}','"250"'),
 '{processDataSet,exchanges,exchange,1,referenceToFlowDataSet,common:shortDescription}',
 '[{"@xml:lang":"en","#text":"Noise; road"},{"@xml:lang":"zh","#text":"噪声; 道路"}]')
$b$;
insert into bq_target(id,version,owner_id,state_code,body) values(gen_random_uuid(),
 '01.00.000','dab05739-1a42-421b-8170-3b77146d1d64',0,pg_temp.bq_before());
create temporary table bq_frozen_review as select reviews from bq_target;
create function pg_temp.bq_id() returns uuid language sql stable as $$select id from bq_target$$;
create function pg_temp.bq_quantity() returns jsonb language sql immutable as $b$
select jsonb_build_object('position',1,'internal_id','2',
 'flow_id','7686ec60-fa70-5585-9272-6870bdf1280f','flow_version','01.00.000',
 'property_id','838aaa23-0117-11db-92e3-0800200c9a66','property_version','03.00.000',
 'unit_group_id','838aaa22-0117-11db-92e3-0800200c9a66','unit_group_version','03.00.000',
 'source_archive_sha256',repeat('4',64),'source_member_sha256',repeat('5',64),
 'source_number','59935','occurrence',1,'source_unit','km','target_unit','m',
 'factor','1000','source_amount','0.25','before_amount','0.25','after_amount','250','direction','Output')
$b$;
create temporary table bq_source(quantity jsonb, owner_id uuid, state_code integer,
 stage text, original_reference_unit text, final_reference_unit text, km_in_m numeric,
 flow_property_mean numeric, closed boolean, validated boolean, excluded boolean);
insert into bq_source values(pg_temp.bq_quantity(),'dab05739-1a42-421b-8170-3b77146d1d64',0,
 'T7_retained_km_to_m','km','m',1000,1,true,true,false);
create temporary table bq_refs(id text,version text,base_names jsonb,full_names jsonb);
insert into bq_refs values
 ('30000000-0000-0000-0000-000000000001','01.00.000',
  pg_temp.bq_before()#>'{processDataSet,exchanges,exchange,0,referenceToFlowDataSet,common:shortDescription}',
  pg_temp.bq_before()#>'{processDataSet,exchanges,exchange,0,referenceToFlowDataSet,common:shortDescription}'),
 ('7686ec60-fa70-5585-9272-6870bdf1280f','01.00.000',
  pg_temp.bq_before()#>'{processDataSet,exchanges,exchange,1,referenceToFlowDataSet,common:shortDescription}',
  pg_temp.bq_after()#>'{processDataSet,exchanges,exchange,1,referenceToFlowDataSet,common:shortDescription}'),
 ('30000000-0000-0000-0000-000000000003','01.00.000',
  pg_temp.bq_before()#>'{processDataSet,exchanges,exchange,2,referenceToFlowDataSet,common:shortDescription}',
  pg_temp.bq_before()#>'{processDataSet,exchanges,exchange,2,referenceToFlowDataSet,common:shortDescription}');
-- These are literal UTF-8 canonical JSON witnesses from the Console's
-- json.dumps(ensure_ascii=False,sort_keys=True,separators=(',',':')) format.
-- Never substitute PG jsonb::text as that cross-language hash preimage.
create temporary table bq_qualifier_vectors(canonical_text text);
insert into bq_qualifier_vectors values
('[]'),
('[{"after":[{"#text":"Noise; road","@xml:lang":"en"},{"#text":"噪声; 道路","@xml:lang":"zh"}],"before":[{"#text":"Noise","@xml:lang":"en"},{"#text":"噪声","@xml:lang":"zh"}],"flow_id":"7686ec60-fa70-5585-9272-6870bdf1280f","internal_id":"2","position":1,"version":"01.00.000"}]'),
('[{"after":[{"#text":"Noise; road","@xml:lang":"en"},{"#text":"噪声; 道路","@xml:lang":"zh"}],"before":[{"#text":"Noise","@xml:lang":"en"},{"#text":"噪声","@xml:lang":"zh"}],"flow_id":"7686ec60-fa70-5585-9272-6870bdf1280f","internal_id":"2","position":1,"version":"01.00.000"},{"after":[{"#text":"Other; retained","@xml:lang":"en"},{"#text":"其他; 保留","@xml:lang":"zh"}],"before":[{"#text":"Other","@xml:lang":"en"},{"#text":"其他","@xml:lang":"zh"}],"flow_id":"30000000-0000-0000-0000-000000000003","internal_id":"3","position":2,"version":"01.00.000"}]');
create temporary table bq_authority(kind text,authority text,expires_at timestamptz,active boolean);
insert into bq_authority values('apply',repeat('b',64),now()+interval '1 day',true),
 ('compensate',repeat('2',64),now()+interval '1 day',true);
create temporary table bq_portal(healthy boolean,mode text,identity text);
insert into bq_portal values(true,'display',repeat('6',64));
create temporary table bq_batch_targets(batch_id text,target_id uuid);

create function pg_temp.bq_delta(old_doc jsonb,new_doc jsonb) returns jsonb language sql immutable as $b$
select coalesce(jsonb_agg(jsonb_build_object('position',ordinality-1,'internal_id',item->>'@dataSetInternalID',
 'flow_id',item#>>'{referenceToFlowDataSet,@refObjectId}','version',item#>>'{referenceToFlowDataSet,@version}',
 'before',item#>'{referenceToFlowDataSet,common:shortDescription}',
 'after',new_doc#>array['processDataSet','exchanges','exchange',(ordinality-1)::text,'referenceToFlowDataSet','common:shortDescription'])
 order by ordinality),'[]'::jsonb)
from jsonb_array_elements(old_doc#>'{processDataSet,exchanges,exchange}') with ordinality ex(item,ordinality)
where item#>'{referenceToFlowDataSet,common:shortDescription}' is distinct from
 new_doc#>array['processDataSet','exchanges','exchange',(ordinality-1)::text,'referenceToFlowDataSet','common:shortDescription']
$b$;
create function pg_temp.bq_qualifier_sha(evidence jsonb) returns text language sql stable as $b$
select pg_temp.cm_sha(canonical_text) from bq_qualifier_vectors where canonical_text::jsonb=evidence
$b$;
create function pg_temp.bq_packet(kind text,batch text,decision text,old_doc jsonb,new_doc jsonb,
 quantity jsonb default pg_temp.bq_quantity(),authority text default repeat('b',64))
returns jsonb language sql stable as $b$
select jsonb_build_object('schema','console-maintenance-audit.v1','record_type',kind,
 'actor_kind','database_principal','auth_user_id',null,'human_review_claimed',false,
 'identity',pg_temp.cm_identity(repeat('a',64)),'principal_record_id',pg_temp.cm_id(),'principal_sha256',pg_temp.cm_hash(),
 'batch_id',md5('bq:'||batch)::uuid,'decision_id',decision,
 'rule_id','restore_bafu_retained_length_v1','rule','restore_bafu_retained_length_v1',
 'scope_profile','bafu-owner-draft','quantity',quantity,
 'qualifier_count',jsonb_array_length(pg_temp.bq_delta(case when kind='compensate' then new_doc else old_doc end,
   case when kind='compensate' then old_doc else new_doc end)),
 'qualifier_sha256',pg_temp.bq_qualifier_sha(pg_temp.bq_delta(case when kind='compensate' then new_doc else old_doc end,
   case when kind='compensate' then old_doc else new_doc end)),
 'before_sha256',pg_temp.cm_sha(old_doc::text),'after_sha256',pg_temp.cm_sha(new_doc::text),
 'evidence_sha256',repeat('c',64),'authorization_sha256',authority,'grant_sha256',pg_temp.cm_sha(authority||':grant'),
 'inputs_sha256',pg_temp.cm_sha(old_doc::text||new_doc::text||quantity::text),
 'manifest_sha256',repeat('f',64),'runtime_policy_sha256',repeat('1',64))
$b$;
create function pg_temp.bq_amount(value jsonb) returns numeric language plpgsql immutable as $b$
declare n numeric;
begin
 if jsonb_typeof(value) is distinct from 'string' or length(value#>>'{}')>128
   or (value#>>'{}') !~ '^([0-9]+([.][0-9]*)?|[.][0-9]+)([eE][+-]?[0-9]+)?$' then
  raise exception using errcode='22023',message='BAFU length amount invalid';
 end if;
 n:=(value#>>'{}')::numeric;
 if n<=0 then raise exception using errcode='22023',message='BAFU length amount invalid'; end if;
 return n;
exception when numeric_value_out_of_range or invalid_text_representation then
 raise exception using errcode='22023',message='BAFU length amount invalid';
end $b$;
create function pg_temp.bq_documents(quantity jsonb,old_doc jsonb,new_doc jsonb) returns jsonb language plpgsql as $b$
declare source bq_source%rowtype; before_ex jsonb; after_ex jsonb; expected jsonb; delta jsonb;
 qpos integer; i integer; before_names jsonb; after_names jsonb; ref bq_refs%rowtype;
 qkeys text[]:=array['position','internal_id','flow_id','flow_version','property_id','property_version',
 'unit_group_id','unit_group_version','source_archive_sha256','source_member_sha256','source_number',
 'occurrence','source_unit','target_unit','factor','source_amount','before_amount','after_amount','direction'];
begin
 if jsonb_typeof(quantity) is distinct from 'object' then
  raise exception using errcode='22023',message='BAFU length evidence invalid'; end if;
 if (select count(*) from jsonb_object_keys(quantity))<>cardinality(qkeys)
   or quantity-qkeys<>'{}'::jsonb then
  raise exception using errcode='22023',message='BAFU length evidence invalid'; end if;
 select * into strict source from bq_source;
 if source.owner_id is distinct from 'dab05739-1a42-421b-8170-3b77146d1d64'::uuid or source.state_code is distinct from 0
   or source.stage is distinct from 'T7_retained_km_to_m' or source.original_reference_unit is distinct from 'km'
   or source.final_reference_unit is distinct from 'm' or source.km_in_m is distinct from 1000::numeric
   or source.flow_property_mean is distinct from 1::numeric or source.closed is not true
   or source.validated is not true or source.excluded is not false then
  raise exception using errcode='22023',message='BAFU length source invalid'; end if;
 if quantity-array['before_amount','after_amount'] is distinct from source.quantity-array['before_amount','after_amount']
   or quantity->>'flow_id' not in ('7686ec60-fa70-5585-9272-6870bdf1280f','a3dc291c-5d4d-5021-ae06-f4be913ed125')
   or quantity->>'source_unit' is distinct from 'km' or quantity->>'target_unit' is distinct from 'm'
   or quantity->'factor' is distinct from '"1000"'::jsonb or quantity->'direction' is distinct from '"Output"'::jsonb
   or jsonb_typeof(quantity->'position') is distinct from 'number'
   or quantity->>'position' !~ '^[0-9]+$' or (quantity->>'position')::numeric>2147483647
   or jsonb_typeof(quantity->'occurrence') is distinct from 'number'
   or quantity->>'occurrence' !~ '^[1-9][0-9]*$' or (quantity->>'occurrence')::numeric>2147483647
   or quantity->'before_amount' is distinct from quantity->'source_amount'
   or pg_temp.bq_amount(quantity->'after_amount')<>pg_temp.bq_amount(quantity->'source_amount')*1000 then
  raise exception using errcode='22023',message='BAFU length evidence invalid'; end if;
 perform pg_temp.bq_amount(quantity->'before_amount');
 qpos:=(quantity->>'position')::integer;
 before_ex:=old_doc#>'{processDataSet,exchanges,exchange}';after_ex:=new_doc#>'{processDataSet,exchanges,exchange}';
 if jsonb_typeof(before_ex) is distinct from 'array' or jsonb_typeof(after_ex) is distinct from 'array'
   or jsonb_array_length(before_ex)<>jsonb_array_length(after_ex) or qpos>=jsonb_array_length(before_ex)
   or (before_ex->qpos->>'@dataSetInternalID') is distinct from quantity->>'internal_id'
   or old_doc#>>'{processDataSet,processInformation,quantitativeReference,referenceToReferenceFlow}'=quantity->>'internal_id'
   or (select count(*) from jsonb_array_elements(before_ex) e where e->>'@dataSetInternalID'=quantity->>'internal_id')<>1
   or (before_ex->qpos->>'exchangeDirection') is distinct from 'Output'
   or (before_ex->qpos#>>'{referenceToFlowDataSet,@refObjectId}') is distinct from quantity->>'flow_id'
   or (before_ex->qpos#>>'{referenceToFlowDataSet,@version}') is distinct from quantity->>'flow_version'
   or before_ex->qpos ?| array['minimumAmount','maximumAmount','referenceToVariable','allocations']
   or before_ex->qpos->'meanAmount' is distinct from quantity->'before_amount'
   or before_ex->qpos->'resultingAmount' is distinct from quantity->'before_amount' then
  raise exception using errcode='22023',message='BAFU length document changed'; end if;
 expected:=jsonb_set(jsonb_set(old_doc,array['processDataSet','exchanges','exchange',qpos::text,'meanAmount'],quantity->'after_amount'),
  array['processDataSet','exchanges','exchange',qpos::text,'resultingAmount'],quantity->'after_amount');
 for i in 0..jsonb_array_length(before_ex)-1 loop
  select * into ref from bq_refs r where r.id=before_ex->i#>>'{referenceToFlowDataSet,@refObjectId}'
    and r.version=before_ex->i#>>'{referenceToFlowDataSet,@version}';
  if not found then raise exception using errcode='22023',message='BAFU length reference missing'; end if;
  before_names:=before_ex->i#>'{referenceToFlowDataSet,common:shortDescription}';
  after_names:=after_ex->i#>'{referenceToFlowDataSet,common:shortDescription}';
  if after_names is distinct from ref.full_names then
   raise exception using errcode='22023',message='BAFU length qualifier changed'; end if;
  if before_names is distinct from after_names then
   if before_names is distinct from ref.base_names or jsonb_array_length(before_names)<>2
     or jsonb_array_length(after_names)<>2
     or before_names->0->>'@xml:lang' is distinct from after_names->0->>'@xml:lang'
     or before_names->1->>'@xml:lang' is distinct from after_names->1->>'@xml:lang'
     or (select array_agg(e->>'@xml:lang' order by e->>'@xml:lang') from jsonb_array_elements(before_names) e)
          is distinct from array['en','zh']::text[]
     or left(after_names->0->>'#text',length(before_names->0->>'#text')+2) is distinct from (before_names->0->>'#text')||'; '
     or left(after_names->1->>'#text',length(before_names->1->>'#text')+2) is distinct from (before_names->1->>'#text')||'; '
     or length(after_names->0->>'#text')<=length(before_names->0->>'#text')+2
     or length(after_names->1->>'#text')<=length(before_names->1->>'#text')+2 then
    raise exception using errcode='22023',message='BAFU length qualifier changed'; end if;
   expected:=jsonb_set(expected,array['processDataSet','exchanges','exchange',i::text,'referenceToFlowDataSet','common:shortDescription'],after_names);
  end if;
 end loop;
 if new_doc is distinct from expected then
  raise exception using errcode='22023',message='BAFU length protected content changed'; end if;
 delta:=pg_temp.bq_delta(old_doc,new_doc);
 return delta;
end $b$;

create function pg_temp.bq_action(packet jsonb,old_doc jsonb,new_doc jsonb,fault text default '')
returns bigint language plpgsql as $b$
declare reg private.command_audit_log%rowtype; prior private.command_audit_log%rowtype;
 original private.command_audit_log%rowtype; t bq_target%rowtype; v_kind text; cmd text; k text;
 delta jsonb; event bigint; identity_before text; original_id bigint;
begin
 perform pg_temp.cm_check(packet->'identity');
 select * into reg from private.command_audit_log where id=(packet->>'principal_record_id')::bigint for share;
 if not found or reg.id is distinct from pg_temp.cm_id() or reg.command<>'console_maintenance_principal_v1'
   or reg.target_table is not null or reg.target_id is not null or reg.target_version is not null
   or reg.payload->'identity' is distinct from packet->'identity'
   or reg.payload->>'actor_kind' is distinct from 'database_principal'
   or reg.payload->'auth_user_id' is distinct from 'null'::jsonb
   or reg.payload->'human_review_claimed' is distinct from 'false'::jsonb
   or pg_temp.cm_sha(reg.payload::text) is distinct from packet->>'principal_sha256'
   or exists(select from auth.users where id=reg.actor_user_id)
   or exists(select from bq_target where owner_id=reg.actor_user_id)
   or current_setting('session_replication_role') is distinct from 'origin' then
  raise exception using errcode='22023',message='BAFU length principal invalid'; end if;
 v_kind:=packet->>'record_type';
 if v_kind is null or v_kind not in ('apply','compensate')
   or packet->>'schema' is distinct from 'console-maintenance-audit.v1'
   or packet->>'actor_kind' is distinct from 'database_principal'
   or packet->'auth_user_id' is distinct from 'null'::jsonb
   or packet->'human_review_claimed' is distinct from 'false'::jsonb
   or packet->>'rule_id' is distinct from 'restore_bafu_retained_length_v1'
   or packet->>'rule' is distinct from 'restore_bafu_retained_length_v1'
   or packet->>'scope_profile' is distinct from 'bafu-owner-draft'
   or packet ?| array['human_verdict','human_note','reviewer_id','actor_user_id','principal_id']
   or coalesce(packet->>'batch_id','') !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
   or coalesce(packet->>'decision_id','')='' then
  raise exception using errcode='22023',message='BAFU length action invalid'; end if;
 foreach k in array array['principal_sha256','qualifier_sha256','before_sha256','after_sha256','evidence_sha256',
  'authorization_sha256','grant_sha256','inputs_sha256','manifest_sha256','runtime_policy_sha256'] loop
  if jsonb_typeof(packet->k) is distinct from 'string' or coalesce(packet->>k,'') !~ '^[a-f0-9]{64}$' then
   raise exception using errcode='22023',message='BAFU length digest invalid'; end if;
 end loop;
 if not exists(select from bq_authority a where a.kind=v_kind and a.authority=packet->>'authorization_sha256'
   and a.active and a.expires_at>current_timestamp) then
  raise exception using errcode='42501',message='BAFU length authority required'; end if;
 if exists(select from bq_batch_targets b where b.batch_id=packet->>'batch_id'
   group by b.batch_id having count(*)>25 or count(distinct b.target_id)<>count(*)) then
  raise exception using errcode='22023',message='BAFU length batch invalid'; end if;
 select * into strict t from bq_target where id=pg_temp.bq_id() for update;
 if t.owner_id is distinct from 'dab05739-1a42-421b-8170-3b77146d1d64'::uuid or t.state_code is distinct from 0
   or t.version is distinct from '01.00.000' or t.model_id is not null or t.quality is not true
   or t.active_review is not false or t.frozen is not false or t.excluded is not false
   or t.human_verdict is distinct from 'PENDING' or t.human_note is distinct from ''
   or t.reviews is distinct from (select reviews from bq_frozen_review)
   or (t.reviews is not null and (jsonb_typeof(t.reviews) is distinct from 'array' or t.reviews<>'[]'::jsonb)) then
  raise exception using errcode='42501',message='BAFU length target outside scope'; end if;
 if not exists(select from bq_portal where healthy and mode='display') then
  raise exception using errcode='55000',message='Synthetic Portal unavailable'; end if;
 select identity into strict identity_before from bq_portal for share;
 cmd:='console_maintenance_'||v_kind||'_v1';
 perform pg_advisory_xact_lock(hashtextextended(cmd||':'||reg.id||':'||(packet->>'batch_id')||':'||(packet->>'decision_id'),0));
 if (select count(*) from private.command_audit_log a where a.command=cmd and a.actor_user_id=reg.actor_user_id
  and a.payload->>'batch_id'=packet->>'batch_id' and a.payload->>'decision_id'=packet->>'decision_id')>1 then
  raise exception using errcode='23505',message='BAFU length duplicate action audit'; end if;
 select * into prior from private.command_audit_log a where a.command=cmd and a.actor_user_id=reg.actor_user_id
  and a.payload->>'batch_id'=packet->>'batch_id' and a.payload->>'decision_id'=packet->>'decision_id';
 delta:=pg_temp.bq_documents(packet->'quantity',case when v_kind='compensate' then new_doc else old_doc end,
   case when v_kind='compensate' then old_doc else new_doc end);
 if packet->'qualifier_count' is distinct from to_jsonb(jsonb_array_length(delta))
   or packet->>'qualifier_sha256' is distinct from pg_temp.bq_qualifier_sha(delta)
   or packet->>'before_sha256' is distinct from pg_temp.cm_sha(old_doc::text)
   or packet->>'after_sha256' is distinct from pg_temp.cm_sha(new_doc::text) then
  raise exception using errcode='22023',message='BAFU length replay evidence changed'; end if;
 if prior.id is not null then
  if prior.payload is distinct from packet or prior.target_table is distinct from 'processes'
    or prior.target_id is distinct from t.id or prior.target_version is distinct from t.version
    or t.body is distinct from new_doc then
   raise exception using errcode='23505',message='BAFU length replay changed'; end if;
  return prior.id;
 end if;
 if t.body is distinct from old_doc then raise exception using errcode='40001',message='BAFU length preimage changed'; end if;
 if v_kind='compensate' then
  original_id:=(packet->>'compensates_audit_id')::bigint;
  select * into original from private.command_audit_log a where a.id=original_id
   and a.command='console_maintenance_apply_v1' and a.actor_user_id=reg.actor_user_id
   and a.target_table='processes' and a.target_id=t.id and a.target_version=t.version for share;
  if not found or original.payload->>'rule_id' is distinct from 'restore_bafu_retained_length_v1'
    or original.payload->'quantity' is distinct from packet->'quantity'
    or original.payload->'qualifier_count' is distinct from packet->'qualifier_count'
    or original.payload->'qualifier_sha256' is distinct from packet->'qualifier_sha256'
    or original.payload->'principal_record_id' is distinct from packet->'principal_record_id'
    or original.payload->'principal_sha256' is distinct from packet->'principal_sha256'
    or original.payload->>'before_sha256' is distinct from packet->>'after_sha256'
    or original.payload->>'after_sha256' is distinct from packet->>'before_sha256'
    or original.payload->>'batch_id'=packet->>'batch_id'
    or original.payload->>'authorization_sha256'=packet->>'authorization_sha256'
    or original.payload->>'grant_sha256'=packet->>'grant_sha256'
    or exists(select from private.command_audit_log a where a.command='console_maintenance_compensate_v1'
       and a.payload->>'compensates_audit_id'=original_id::text) then
   raise exception using errcode='22023',message='BAFU length compensation invalid'; end if;
 elsif packet ? 'compensates_audit_id' then raise exception using errcode='22023',message='BAFU length apply invalid'; end if;
 update bq_target set body=new_doc where id=t.id;
 insert into private.command_audit_log(command,actor_user_id,target_table,target_id,target_version,payload)
  values(cmd,reg.actor_user_id,'processes',t.id,t.version,packet) returning id into event;
 if fault='after_write' then raise exception using errcode='22023',message='Synthetic downstream failure'; end if;
 if fault='portal_drift' then update bq_portal set identity='drift'; end if;
 if not exists(select from bq_portal where healthy and mode='display' and identity=identity_before) then
  raise exception using errcode='55000',message='Synthetic Portal unavailable'; end if;
 return event;
end $b$;
create function pg_temp.bq_attempt(packet jsonb,old_doc jsonb,new_doc jsonb,fault text default '')
returns text language plpgsql as $b$
begin
 perform pg_temp.bq_action(packet,old_doc,new_doc,fault);return 'accepted';
exception when others then return sqlstate;
end $b$;

-- Every refusal below executes the temporary validator/action, rather than
-- asserting a constant policy label. The caller cannot manufacture human review.
select is(pg_temp.bq_attempt(jsonb_set(pg_temp.bq_packet('apply','bad-rule','d',pg_temp.bq_before(),pg_temp.bq_after()),
 '{rule_id}','"copy_exact_reference_zh"'),pg_temp.bq_before(),pg_temp.bq_after()),'22023','Metadata rules cannot authorize a numeric change');
select is(pg_temp.bq_attempt(jsonb_set(pg_temp.bq_packet('apply','bad-rule2','d',pg_temp.bq_before(),pg_temp.bq_after()),
 '{rule}','"remove_empty_parameters"'),pg_temp.bq_before(),pg_temp.bq_after()),'22023','Both rule fields name the separate quantity rule');
select is(pg_temp.bq_attempt(jsonb_set(pg_temp.bq_packet('apply','scope','d',pg_temp.bq_before(),pg_temp.bq_after()),
 '{scope_profile}','"default"'),pg_temp.bq_before(),pg_temp.bq_after()),'22023','The BAFU draft scope cannot become the default scope');
select is(pg_temp.bq_attempt(pg_temp.bq_packet('apply','bad-quantity-'||k,'d',pg_temp.bq_before(),pg_temp.bq_after(),
 pg_temp.bq_quantity()||jsonb_build_object(k,v)),pg_temp.bq_before(),pg_temp.bq_after()),'22023','Quantity evidence refuses altered '||k)
from (values('position','"1"'::jsonb),('position','-1'::jsonb),('position','1.5'::jsonb),
 ('internal_id','"3"'::jsonb),('flow_id',to_jsonb(gen_random_uuid()::text)),('flow_version','"02.00.000"'::jsonb),
 ('property_id',to_jsonb(gen_random_uuid()::text)),('property_version','"03.00.003"'::jsonb),
 ('unit_group_id',to_jsonb(gen_random_uuid()::text)),('unit_group_version','"00.00.001"'::jsonb),
 ('source_archive_sha256',to_jsonb(repeat('0',64))),('source_member_sha256',to_jsonb(repeat('0',64))),
 ('source_number','"other"'::jsonb),('occurrence','2'::jsonb),('occurrence','0'::jsonb),
 ('source_unit','"m"'::jsonb),('target_unit','"km"'::jsonb),('factor','1000'::jsonb),('factor','"0.001"'::jsonb),
 ('source_amount','"0"'::jsonb),('source_amount','"-0.25"'::jsonb),('source_amount','"NaN"'::jsonb),
 ('before_amount','"250"'::jsonb),('after_amount','"250000"'::jsonb),('direction','"Input"'::jsonb)) bad(k,v);
select is(pg_temp.bq_attempt(pg_temp.bq_packet('apply','missing-'||k,'d',pg_temp.bq_before(),pg_temp.bq_after(),
 pg_temp.bq_quantity()-k),pg_temp.bq_before(),pg_temp.bq_after()),'22023','Missing quantity field refuses: '||k)
from jsonb_object_keys(pg_temp.bq_quantity()) fields(k);
select is(pg_temp.bq_attempt(pg_temp.bq_packet('apply','extra','d',pg_temp.bq_before(),pg_temp.bq_after(),
 pg_temp.bq_quantity()||'{"unexpected":true}'),pg_temp.bq_before(),pg_temp.bq_after()),'22023','Extra quantity evidence keys refuse');
select is(pg_temp.bq_attempt(pg_temp.bq_packet('apply','multiple','d',pg_temp.bq_before(),pg_temp.bq_after(),
 jsonb_build_array(pg_temp.bq_quantity(),pg_temp.bq_quantity())),pg_temp.bq_before(),pg_temp.bq_after()),'22023','A Process cannot carry two quantity decisions');
select is(pg_temp.bq_attempt(pg_temp.bq_packet('apply','protected-'||path::text,'d',pg_temp.bq_before(),
 jsonb_set(pg_temp.bq_after(),path,value)),pg_temp.bq_before(),jsonb_set(pg_temp.bq_after(),path,value)),
 '22023','Protected content refuses alteration at '||path::text)
from (values(array['processDataSet','exchanges','exchange','1','exchangeDirection'],'"Input"'::jsonb),
 (array['processDataSet','exchanges','exchange','1','referenceToFlowDataSet','@refObjectId'],to_jsonb(gen_random_uuid()::text)),
 (array['processDataSet','exchanges','exchange','1','referenceToFlowDataSet','@version'],'"02.00.000"'::jsonb),
 (array['processDataSet','exchanges','exchange','0','meanAmount'],'"99"'::jsonb),
 (array['processDataSet','exchanges','exchange','2','meanAmount'],'"2000"'::jsonb),
 (array['processDataSet','untouched'],'"1.23"'::jsonb)) mutation(path,value);
select is(pg_temp.bq_attempt(pg_temp.bq_packet('apply','forbidden-'||k,'d',
 jsonb_set(pg_temp.bq_before(),array['processDataSet','exchanges','exchange','1',k],v),pg_temp.bq_after()),
 jsonb_set(pg_temp.bq_before(),array['processDataSet','exchanges','exchange','1',k],v),pg_temp.bq_after()),
 '22023','Bounds, variables and allocations cannot enter the initial rule: '||k)
from (values('minimumAmount','"0.1"'::jsonb),('maximumAmount','"1"'::jsonb),
 ('referenceToVariable','"x"'::jsonb),('allocations','[]'::jsonb)) bad(k,v);
select is(pg_temp.bq_attempt(pg_temp.bq_packet('apply','qref','d',
 jsonb_set(pg_temp.bq_before(),'{processDataSet,processInformation,quantitativeReference,referenceToReferenceFlow}','"2"'),
 pg_temp.bq_after()),jsonb_set(pg_temp.bq_before(),'{processDataSet,processInformation,quantitativeReference,referenceToReferenceFlow}','"2"'),
 pg_temp.bq_after()),'22023','The selected quantity cannot be the quantitative reference');
select is(pg_temp.bq_attempt(jsonb_set(pg_temp.bq_packet('apply','flags-'||k,'d',pg_temp.bq_before(),pg_temp.bq_after()),
 array[k],v),pg_temp.bq_before(),pg_temp.bq_after()),'22023','False machine identity or qualifier evidence refuses: '||k)
from (values('human_review_claimed','true'::jsonb),('auth_user_id',to_jsonb(gen_random_uuid()::text)),
 ('principal_sha256',to_jsonb(repeat('0',64))),('qualifier_count','0'::jsonb),('qualifier_count','"1"'::jsonb),
 ('qualifier_sha256',to_jsonb(repeat('0',64)))) bad(k,v);
select is(pg_temp.bq_attempt(pg_temp.bq_packet('apply','false-name','d',pg_temp.bq_before(),
 jsonb_set(pg_temp.bq_after(),'{processDataSet,exchanges,exchange,1,referenceToFlowDataSet,common:shortDescription,0,#text}','"Different; road"')),
 pg_temp.bq_before(),jsonb_set(pg_temp.bq_after(),'{processDataSet,exchanges,exchange,1,referenceToFlowDataSet,common:shortDescription,0,#text}','"Different; road"')),
 '22023','Qualifier completion cannot replace an original language prefix');
select is(pg_temp.bq_attempt(pg_temp.bq_packet('apply','language-order','d',pg_temp.bq_before(),
 jsonb_set(pg_temp.bq_after(),'{processDataSet,exchanges,exchange,1,referenceToFlowDataSet,common:shortDescription}',
 '[{"@xml:lang":"zh","#text":"噪声; 道路"},{"@xml:lang":"en","#text":"Noise; road"}]')),
 pg_temp.bq_before(),jsonb_set(pg_temp.bq_after(),'{processDataSet,exchanges,exchange,1,referenceToFlowDataSet,common:shortDescription}',
 '[{"@xml:lang":"zh","#text":"噪声; 道路"},{"@xml:lang":"en","#text":"Noise; road"}]')),
 '22023','Qualifier completion preserves the original language array order');

update bq_target set owner_id=gen_random_uuid();
select is(pg_temp.bq_attempt(pg_temp.bq_packet('apply','owner','d',pg_temp.bq_before(),pg_temp.bq_after()),pg_temp.bq_before(),pg_temp.bq_after()),'42501','Other owners cannot use this BAFU rule');
update bq_target set owner_id='dab05739-1a42-421b-8170-3b77146d1d64';
update bq_target set state_code=20;
select is(pg_temp.bq_attempt(pg_temp.bq_packet('apply','reviewing','d',pg_temp.bq_before(),pg_temp.bq_after()),pg_temp.bq_before(),pg_temp.bq_after()),'42501','State 20 refuses even for the BAFU owner');
update bq_target set state_code=100;
select is(pg_temp.bq_attempt(pg_temp.bq_packet('apply','public','d',pg_temp.bq_before(),pg_temp.bq_after()),pg_temp.bq_before(),pg_temp.bq_after()),'42501','A public target cannot use the draft rule');
update bq_target set state_code=120;
select is(pg_temp.bq_attempt(pg_temp.bq_packet('apply','result','d',pg_temp.bq_before(),pg_temp.bq_after()),pg_temp.bq_before(),pg_temp.bq_after()),'42501','A frozen Result Process cannot enter this rule');
update bq_target set state_code=200;
select is(pg_temp.bq_attempt(pg_temp.bq_packet('apply','reserved','d',pg_temp.bq_before(),pg_temp.bq_after()),pg_temp.bq_before(),pg_temp.bq_after()),'42501','A reserved state cannot enter this rule');
update bq_target set state_code=0,active_review=true;
select is(pg_temp.bq_attempt(pg_temp.bq_packet('apply','active-review','d',pg_temp.bq_before(),pg_temp.bq_after()),pg_temp.bq_before(),pg_temp.bq_after()),'42501','A live review blocks a draft quantity change');
update bq_target set active_review=false,model_id=gen_random_uuid();
select is(pg_temp.bq_attempt(pg_temp.bq_packet('apply','model','d',pg_temp.bq_before(),pg_temp.bq_after()),pg_temp.bq_before(),pg_temp.bq_after()),'42501','Model-linked records refuse');
update bq_target set model_id=null,quality=false;
select is(pg_temp.bq_attempt(pg_temp.bq_packet('apply','quality','d',pg_temp.bq_before(),pg_temp.bq_after()),pg_temp.bq_before(),pg_temp.bq_after()),'42501','A quantity rule does not waive full input validation');
update bq_target set quality=true,frozen=true;
select is(pg_temp.bq_attempt(pg_temp.bq_packet('apply','frozen','d',pg_temp.bq_before(),pg_temp.bq_after()),pg_temp.bq_before(),pg_temp.bq_after()),'42501','Frozen targets refuse');
update bq_target set frozen=false,excluded=true;
select is(pg_temp.bq_attempt(pg_temp.bq_packet('apply','excluded','d',pg_temp.bq_before(),pg_temp.bq_after()),pg_temp.bq_before(),pg_temp.bq_after()),'42501','Worldsteel or inseparable excluded attribution refuses');
update bq_target set excluded=false;
update bq_source set stage='R3_water_kg_to_m3_div1000';
select is(pg_temp.bq_attempt(pg_temp.bq_packet('apply','stage','d',pg_temp.bq_before(),pg_temp.bq_after()),pg_temp.bq_before(),pg_temp.bq_after()),'22023','Water or other conversion stages are outside the first rule');
update bq_source set stage='T7_retained_km_to_m',closed=false;
select is(pg_temp.bq_attempt(pg_temp.bq_packet('apply','closure','d',pg_temp.bq_before(),pg_temp.bq_after()),pg_temp.bq_before(),pg_temp.bq_after()),'22023','Incomplete source closure refuses');
update bq_source set closed=true,excluded=true;
select is(pg_temp.bq_attempt(pg_temp.bq_packet('apply','source-excluded','d',pg_temp.bq_before(),pg_temp.bq_after()),pg_temp.bq_before(),pg_temp.bq_after()),'22023','Excluded supporting evidence refuses');
update bq_source set excluded=false;
update bq_portal set healthy=false,mode='unavailable';
select is(pg_temp.bq_attempt(pg_temp.bq_packet('apply','portal','d',pg_temp.bq_before(),pg_temp.bq_after()),pg_temp.bq_before(),pg_temp.bq_after()),'55000','An unavailable Portal blocks before mutation');
update bq_portal set healthy=true,mode='display';
update bq_authority set expires_at=now()-interval '1 second' where kind='apply';
select is(pg_temp.bq_attempt(pg_temp.bq_packet('apply','expired','d',pg_temp.bq_before(),pg_temp.bq_after()),pg_temp.bq_before(),pg_temp.bq_after()),'42501','An expired quantity grant refuses');
update bq_authority set expires_at=now()+interval '1 day' where kind='apply';
insert into bq_batch_targets select md5('bq:too-many')::uuid::text,gen_random_uuid() from generate_series(1,26);
select is(pg_temp.bq_attempt(pg_temp.bq_packet('apply','too-many','d',pg_temp.bq_before(),pg_temp.bq_after()),pg_temp.bq_before(),pg_temp.bq_after()),'22023','A real 26-entity batch witness exceeds the cap');

select is(pg_temp.bq_attempt(pg_temp.bq_packet('apply','human-'||k,'d',pg_temp.bq_before(),pg_temp.bq_after())||jsonb_build_object(k,v),
 pg_temp.bq_before(),pg_temp.bq_after()),'22023','A machine request cannot smuggle a human or actor field: '||k)
from (values('human_verdict','"APPROVE"'::jsonb),('human_note','"human approved"'::jsonb),
 ('reviewer_id',to_jsonb(gen_random_uuid()::text)),('actor_user_id',to_jsonb(gen_random_uuid()::text))) forbidden(k,v);
update bq_target set reviews='[]'::jsonb;
select is(pg_temp.bq_attempt(pg_temp.bq_packet('apply','review-shape','d',pg_temp.bq_before(),pg_temp.bq_after()),pg_temp.bq_before(),pg_temp.bq_after()),'42501','SQL NULL and an empty review array are distinct frozen snapshots');
update bq_target set reviews='null'::jsonb;
select is(pg_temp.bq_attempt(pg_temp.bq_packet('apply','review-json-null','d',pg_temp.bq_before(),pg_temp.bq_after()),pg_temp.bq_before(),pg_temp.bq_after()),'42501','A JSON null review value is not SQL NULL');
update bq_target set reviews=null;
update bq_source set owner_id=gen_random_uuid();
select is(pg_temp.bq_attempt(pg_temp.bq_packet('apply','source-owner','d',pg_temp.bq_before(),pg_temp.bq_after()),pg_temp.bq_before(),pg_temp.bq_after()),'22023','A foreign private support owner refuses');
update bq_source set owner_id='dab05739-1a42-421b-8170-3b77146d1d64',validated=false;
select is(pg_temp.bq_attempt(pg_temp.bq_packet('apply','source-validation','d',pg_temp.bq_before(),pg_temp.bq_after()),pg_temp.bq_before(),pg_temp.bq_after()),'22023','Unverified source witnesses cannot authorize a length correction');
update bq_source set validated=true,flow_property_mean=1000;
select is(pg_temp.bq_attempt(pg_temp.bq_packet('apply','source-property-scale','d',pg_temp.bq_before(),pg_temp.bq_after()),pg_temp.bq_before(),pg_temp.bq_after()),'22023','A changed reference-property basis cannot be scaled again');
update bq_source set flow_property_mean=1;
select set_config('request.headers','{}',true);
select is(pg_temp.bq_attempt(pg_temp.bq_packet('apply','http-length','d',pg_temp.bq_before(),pg_temp.bq_after()),pg_temp.bq_before(),pg_temp.bq_after()),'42501','The quantity namespace retains the native-session boundary');
select set_config('request.headers','',true);
select is((select body from bq_target),pg_temp.bq_before(),'Every refused request preserves the original draft');
select is((select count(*) from private.command_audit_log),(select n from bq_baseline),'Refusals add no maintenance audit');

select is(pg_temp.bq_attempt(pg_temp.bq_packet('apply','failure','d',pg_temp.bq_before(),pg_temp.bq_after()),pg_temp.bq_before(),pg_temp.bq_after(),'after_write'),'22023','A downstream exception rolls target and quantity audit back');
select is(pg_temp.bq_attempt(pg_temp.bq_packet('apply','portal-drift','d',pg_temp.bq_before(),pg_temp.bq_after()),pg_temp.bq_before(),pg_temp.bq_after(),'portal_drift'),'55000','Portal drift after the write aborts the whole specimen');
select is((select body from bq_target),pg_temp.bq_before(),'Failed postconditions preserve the preimage');
select is((select count(*) from private.command_audit_log),(select n from bq_baseline),'Failed postconditions retain no action audit');
select is((select identity from bq_portal),repeat('6',64),'A failed Portal drift injection leaves its original fixture');

create temporary table bq_apply_packet as select pg_temp.bq_packet('apply','quantity-batch','length-1',pg_temp.bq_before(),pg_temp.bq_after()) packet;
create temporary table bq_applied as select pg_temp.bq_action((select packet from bq_apply_packet),pg_temp.bq_before(),pg_temp.bq_after()) id;
select is((select body from bq_target),pg_temp.bq_after(),'One retained length and its necessary bilingual suffix apply together');
select is(pg_temp.bq_action((select packet from bq_apply_packet),pg_temp.bq_before(),pg_temp.bq_after()),(select id from bq_applied),'Exact quantity replay returns the original real audit ID');
select is((select count(*) from private.command_audit_log),(select n+1 from bq_baseline),'Quantity replay creates no second apply');
select ok((select a.command='console_maintenance_apply_v1' and a.actor_user_id<>t.owner_id
 and a.payload->>'rule_id'='restore_bafu_retained_length_v1' and a.payload->>'rule'='restore_bafu_retained_length_v1'
 and a.payload->>'scope_profile'='bafu-owner-draft' and a.payload->'quantity'=pg_temp.bq_quantity()
 and a.payload->'human_review_claimed'='false'::jsonb and a.payload->'auth_user_id'='null'::jsonb
 from private.command_audit_log a cross join bq_target t where a.id=(select id from bq_applied)),
 'The native audit records the exact rule/evidence without becoming the author or a human reviewer');
select ok((select human_verdict='PENDING' and human_note='' and state_code=0 and quality and reviews is null
 from bq_target),'Quantity correction preserves approval, lifecycle and quality fields');
select isnt((select packet->>'qualifier_sha256' from bq_apply_packet),
 pg_temp.cm_sha(pg_temp.bq_delta(pg_temp.bq_before(),pg_temp.bq_after())::text),
 'Console canonical qualifier UTF-8 hash is distinct from PG JSONB representation hash');
select is(pg_temp.bq_attempt((select packet||jsonb_build_object('inputs_sha256',repeat('0',64)) from bq_apply_packet),
 pg_temp.bq_before(),pg_temp.bq_after()),'23505','A reused replay key cannot change its input evidence');
select is(pg_temp.bq_attempt(pg_temp.bq_packet('apply','repeat-scale','d',pg_temp.bq_after(),
 jsonb_set(jsonb_set(pg_temp.bq_after(),'{processDataSet,exchanges,exchange,1,meanAmount}','"250000"'),
 '{processDataSet,exchanges,exchange,1,resultingAmount}','"250000"')),
 pg_temp.bq_after(),jsonb_set(jsonb_set(pg_temp.bq_after(),'{processDataSet,exchanges,exchange,1,meanAmount}','"250000"'),
 '{processDataSet,exchanges,exchange,1,resultingAmount}','"250000"')),'22023','A new batch cannot apply the same scale twice');

create temporary table bq_compensate_packet as select pg_temp.bq_packet('compensate','quantity-compensate','restore-1',
 pg_temp.bq_after(),pg_temp.bq_before(),pg_temp.bq_quantity(),repeat('2',64))
 ||jsonb_build_object('compensates_audit_id',(select id from bq_applied)) packet;
select is(pg_temp.bq_attempt((select jsonb_set(packet,'{compensates_audit_id}',to_jsonb(pg_temp.cm_id())) from bq_compensate_packet),
 pg_temp.bq_after(),pg_temp.bq_before()),'22023','A registration ID cannot masquerade as an apply event');
select is(pg_temp.bq_attempt((select jsonb_set(packet,'{batch_id}',(select packet->'batch_id' from bq_apply_packet)) from bq_compensate_packet),
 pg_temp.bq_after(),pg_temp.bq_before()),'22023','Compensation needs a distinct batch');
select is(pg_temp.bq_attempt((select jsonb_set(packet,'{authorization_sha256}',to_jsonb(repeat('b',64))) from bq_compensate_packet),
 pg_temp.bq_after(),pg_temp.bq_before()),'42501','Compensation cannot reuse the forward authority');
select is(pg_temp.bq_attempt((select jsonb_set(packet,'{grant_sha256}',(select packet->'grant_sha256' from bq_apply_packet)) from bq_compensate_packet),
 pg_temp.bq_after(),pg_temp.bq_before()),'22023','A new compensation authority cannot reuse the original grant');
select is(pg_temp.bq_attempt((select jsonb_set(packet,'{before_sha256}',(select packet->'before_sha256' from bq_apply_packet)) from bq_compensate_packet),
 pg_temp.bq_after(),pg_temp.bq_before()),'22023','Compensation cannot retain a forward-direction content digest');
select is(pg_temp.bq_attempt((select jsonb_set(packet,'{quantity,source_member_sha256}',to_jsonb(repeat('0',64))) from bq_compensate_packet),
 pg_temp.bq_after(),pg_temp.bq_before()),'22023','Compensation retains the original forward quantity evidence');
update bq_target set body=jsonb_set(body,'{processDataSet,untouched}','"later"');
select is(pg_temp.bq_attempt((select packet from bq_compensate_packet),pg_temp.bq_after(),pg_temp.bq_before()),'40001','Compensation refuses intervening content');
update bq_target set body=pg_temp.bq_after();
create temporary table bq_compensated as select pg_temp.bq_action((select packet from bq_compensate_packet),pg_temp.bq_after(),pg_temp.bq_before()) id;
select is((select body from bq_target),pg_temp.bq_before(),'A separately authorized compensation restores the exact synthetic preimage');
select is(pg_temp.bq_action((select packet from bq_compensate_packet),pg_temp.bq_after(),pg_temp.bq_before()),(select id from bq_compensated),'Exact compensation replay returns its original audit ID');
select ok((select c.payload->'quantity'=a.payload->'quantity'
 and c.payload->>'before_sha256'=a.payload->>'after_sha256'
 and c.payload->>'after_sha256'=a.payload->>'before_sha256'
 and c.payload->'qualifier_sha256'=a.payload->'qualifier_sha256'
 and c.payload->>'authorization_sha256'<>a.payload->>'authorization_sha256'
 and (c.payload->>'compensates_audit_id')::bigint=a.id
 from private.command_audit_log c join private.command_audit_log a on a.id=(select id from bq_applied)
 where c.id=(select id from bq_compensated)),
 'Compensation binds the actual apply, forward evidence and reversed content digests');
select is((select count(*) from private.command_audit_log where id=(select id from bq_applied)),1::bigint,'The original length apply remains immutable evidence');
select is((select count(*) from private.command_audit_log),(select n+2 from bq_baseline),'Only the accepted apply and compensation remain until outer rollback');


-- A valid target may already have complete names: zero qualifier locations.
create temporary table bq_zero_before as select jsonb_set(pg_temp.bq_before(),
 '{processDataSet,exchanges,exchange,1,referenceToFlowDataSet,common:shortDescription}',
 pg_temp.bq_after()#>'{processDataSet,exchanges,exchange,1,referenceToFlowDataSet,common:shortDescription}') body;
update bq_target set body=(select body from bq_zero_before),reviews='[]'::jsonb;
update bq_frozen_review set reviews='[]'::jsonb;
create temporary table bq_zero_apply as select pg_temp.bq_action(pg_temp.bq_packet('apply','zero-qualifiers','d',
 (select body from bq_zero_before),pg_temp.bq_after()),(select body from bq_zero_before),pg_temp.bq_after()) id;
select is((select (payload->>'qualifier_count')::integer from private.command_audit_log where id=(select id from bq_zero_apply)),0,'Complete original names require no synthetic qualifier event');
select ok((select reviews='[]'::jsonb from bq_target),'An independently frozen empty review array stays unchanged');
create temporary table bq_zero_compensated as select pg_temp.bq_action(pg_temp.bq_packet('compensate','zero-compensate','d',pg_temp.bq_after(),
 (select body from bq_zero_before),pg_temp.bq_quantity(),repeat('2',64))||
 jsonb_build_object('compensates_audit_id',(select id from bq_zero_apply)),pg_temp.bq_after(),(select body from bq_zero_before)) id;
select is((select body from bq_target),(select body from bq_zero_before),'Zero-qualifier compensation restores its own original evidence');
update bq_target set body=pg_temp.bq_before(),reviews=null;
update bq_frozen_review set reviews=null;

-- The independent evidence can also require two ordered bilingual locations.
update bq_refs set full_names='[{"@xml:lang":"en","#text":"Other; retained"},{"@xml:lang":"zh","#text":"其他; 保留"}]'
 where id='30000000-0000-0000-0000-000000000003';
create temporary table bq_two_after as select jsonb_set(pg_temp.bq_after(),
 '{processDataSet,exchanges,exchange,2,referenceToFlowDataSet,common:shortDescription}',
 (select full_names from bq_refs where id='30000000-0000-0000-0000-000000000003')) body;
create temporary table bq_two_apply as select pg_temp.bq_action(pg_temp.bq_packet('apply','two-qualifiers','d',
 pg_temp.bq_before(),(select body from bq_two_after)),pg_temp.bq_before(),(select body from bq_two_after)) id;
select is((select (payload->>'qualifier_count')::integer from private.command_audit_log where id=(select id from bq_two_apply)),2,'Qualifier count measures changed exchange pairs, not language items');
select is((select body#>>'{processDataSet,exchanges,exchange,2,meanAmount}' from bq_target),'2.000','Another completed name never changes that exchange quantity');
create temporary table bq_two_compensated as select pg_temp.bq_action(pg_temp.bq_packet('compensate','two-compensate','d',(select body from bq_two_after),
 pg_temp.bq_before(),pg_temp.bq_quantity(),repeat('2',64))||
 jsonb_build_object('compensates_audit_id',(select id from bq_two_apply)),(select body from bq_two_after),pg_temp.bq_before()) id;
select is((select body from bq_target),pg_temp.bq_before(),'Two-qualifier compensation restores both original pairs and the length');
select is((select count(*) from private.command_audit_log),(select n+6 from bq_baseline),'Only three accepted quantity applies and their separate compensations remain');
select * from finish();
rollback;
