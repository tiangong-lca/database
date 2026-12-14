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
select * from finish();
rollback;
