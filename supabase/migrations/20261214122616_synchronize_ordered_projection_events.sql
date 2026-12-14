-- Database #1054. The BEFORE mirror updates NEW.json and NEW.modified_at,
-- but UPDATE OF matches the statement's target list. Keep one firing per writer.
-- No data refresh or rollout switch. Temporary ownership access is removed
-- in the same transaction, with no persistent privilege changes.
begin;
set local search_path = '';
set local lock_timeout = '3s';
set local statement_timeout = '30s';

lock table public.flows, public.processes in share row exclusive mode;

do $migration$
declare
  v_membership jsonb;
  v_borrow_owner boolean;
  v_previous text;
  v_expected text;
  v_planned jsonb := '{}'::jsonb;
  v_spec record;
  v_oid oid;
  v_definition text;
  v_replacement text;
begin
  select identity into strict v_previous
  from private.portal_display_contract_manifest where singleton for update;
  perform private.portal_display_assert_contract_v1();

  -- Only reviewed literals can become DDL. Reject drift in all eight writers,
  -- including those outside the Portal manifest, before replacing any of them.
  for v_spec in
    select * from (values
      ('flows', 'dataset_display_source_cleanup',
       $ddl$CREATE TRIGGER dataset_display_source_cleanup AFTER DELETE OR UPDATE OF id, version ON public.flows FOR EACH ROW EXECUTE FUNCTION private.dataset_display_source_cleanup('flow')$ddl$),
      ('flows', 'portal_display_source_sync',
       $ddl$CREATE TRIGGER portal_display_source_sync AFTER INSERT OR DELETE OR UPDATE OF id, version, "json", state_code, modified_at ON public.flows FOR EACH ROW EXECUTE FUNCTION private.portal_display_source_sync_v1('flow')$ddl$),
      ('flows', 'portal_display_z_index_same_timestamp_v1',
       $ddl$CREATE TRIGGER portal_display_z_index_same_timestamp_v1 AFTER UPDATE OF "json" ON public.flows FOR EACH ROW WHEN (((old.id = new.id) AND (old.version = new.version) AND (NOT (old.modified_at IS DISTINCT FROM new.modified_at)) AND (old."json" IS DISTINCT FROM new."json"))) EXECUTE FUNCTION private.portal_display_index_same_timestamp_v1('flow')$ddl$),
      ('flows', 'zz_next_hybrid_public_flow_candidate_v2',
       $ddl$CREATE TRIGGER zz_next_hybrid_public_flow_candidate_v2 AFTER INSERT OR DELETE OR UPDATE OF id, version, state_code, team_id, "json", embedding_ft, modified_at ON public.flows FOR EACH ROW EXECUTE FUNCTION private.sync_next_hybrid_public_flow_candidate_v2()$ddl$),
      ('processes', 'dataset_display_source_cleanup',
       $ddl$CREATE TRIGGER dataset_display_source_cleanup AFTER DELETE OR UPDATE OF id, version ON public.processes FOR EACH ROW EXECUTE FUNCTION private.dataset_display_source_cleanup('process')$ddl$),
      ('processes', 'portal_display_source_sync',
       $ddl$CREATE TRIGGER portal_display_source_sync AFTER INSERT OR DELETE OR UPDATE OF id, version, "json", state_code, modified_at ON public.processes FOR EACH ROW EXECUTE FUNCTION private.portal_display_source_sync_v1('process')$ddl$),
      ('processes', 'portal_display_z_index_same_timestamp_v1',
       $ddl$CREATE TRIGGER portal_display_z_index_same_timestamp_v1 AFTER UPDATE OF "json" ON public.processes FOR EACH ROW WHEN (((old.id = new.id) AND (old.version = new.version) AND (NOT (old.modified_at IS DISTINCT FROM new.modified_at)) AND (old."json" IS DISTINCT FROM new."json"))) EXECUTE FUNCTION private.portal_display_index_same_timestamp_v1('process')$ddl$),
      ('processes', 'zz_next_hybrid_public_process_candidate_v2',
       $ddl$CREATE TRIGGER zz_next_hybrid_public_process_candidate_v2 AFTER INSERT OR DELETE OR UPDATE OF id, version, state_code, team_id, "json", embedding_ft, modified_at ON public.processes FOR EACH ROW EXECUTE FUNCTION private.sync_next_hybrid_public_process_candidate_v2()$ddl$)
    ) as specs(table_name, trigger_name, original)
  loop
    select t.oid, pg_get_triggerdef(t.oid) into strict v_oid, v_definition
    from pg_trigger t
    where t.tgrelid = ('public.' || v_spec.table_name)::regclass
      and t.tgname = v_spec.trigger_name and not t.tgisinternal and t.tgenabled = 'O';
    if v_definition is distinct from v_spec.original then
      raise exception 'Unexpected predecessor on %.%', v_spec.table_name, v_spec.trigger_name;
    end if;
    v_replacement := replace(v_spec.original, ' ON public.', ', json_ordered ON public.');
    v_planned := v_planned || jsonb_build_object(v_oid::text, v_replacement);
  end loop;

  -- Predict the only admissible new identity before touching the triggers.
  -- This is the preceding display identity query with the four protected
  -- writer definitions substituted by OID. All other catalog inputs stay live.
  v_expected := (
    select md5(jsonb_build_object(
     'routines',(select jsonb_agg(jsonb_build_array(p.oid::regprocedure::text,pg_get_functiondef(p.oid),p.proowner::regrole::text,p.proacl::text) order by p.oid::regprocedure::text)
     from pg_proc p join pg_namespace n on n.oid=p.pronamespace
     where (n.nspname='private' and (p.proname like 'display_%' or p.proname like 'portal_display_%')) or (n.nspname='api' and p.proname like 'portal_%')),
     'relations',(select jsonb_agg(jsonb_build_array(c.relname,c.relrowsecurity,c.relforcerowsecurity,c.reloptions,c.relowner::regrole::text,c.relacl::text,case when c.relkind='v' then pg_get_viewdef(c.oid) else null end,
     (select jsonb_agg(jsonb_build_array(a.attname,format_type(a.atttypid,a.atttypmod),a.attnotnull,a.attacl::text) order by a.attnum) from pg_attribute a where a.attrelid=c.oid and a.attnum>0 and not a.attisdropped),
     (select jsonb_agg(pg_get_constraintdef(x.oid) order by x.conname) from pg_constraint x where x.conrelid=c.oid),
     (select jsonb_agg(jsonb_build_array(pg_get_indexdef(i.indexrelid),i.indisvalid,i.indisready) order by i.indexrelid::regclass::text) from pg_index i where i.indrelid=c.oid),
     (select jsonb_agg(jsonb_build_array(p.polname,p.polcmd,p.polpermissive,p.polroles::text,pg_get_expr(p.polqual,p.polrelid),pg_get_expr(p.polwithcheck,p.polrelid)) order by p.polname) from pg_policy p where p.polrelid=c.oid)) order by c.relname)
     from pg_class c join pg_namespace n on n.oid=c.relnamespace where n.nspname='private' and c.relkind in ('r','v') and (c.relname like 'display_%' or c.relname='portal_display_derivation_contract')),
     'writers',(select jsonb_agg(jsonb_build_array(t.tgrelid::regclass::text,coalesce(v_planned ->> t.oid::text, pg_get_triggerdef(t.oid)),t.tgenabled) order by t.tgrelid::regclass::text,t.tgname) from pg_trigger t where t.tgname like 'portal_display_%' or t.tgrelid in (select c.oid from pg_class c join pg_namespace n on n.oid=c.relnamespace where n.nspname='private' and c.relname like 'display_%'))
     )::text)
  );
  if v_expected is null or v_expected = v_previous then
    raise exception 'Expected a distinct Portal writer contract';
  end if;

  -- The two Next Hybrid functions are owned by api_internal_executor.
  -- Use the existing migration administrator only. Never replace an existing
  -- membership or persist new membership, SET authority or routine grants.
  select jsonb_agg(to_jsonb(m) order by m.oid) into v_membership
    from pg_auth_members m
   where m.roleid = 'api_internal_executor'::regrole and m.member = 'postgres'::regrole;
  v_borrow_owner := not (
    has_function_privilege(current_user, 'private.sync_next_hybrid_public_process_candidate_v2()', 'EXECUTE')
    and has_function_privilege(current_user, 'private.sync_next_hybrid_public_flow_candidate_v2()', 'EXECUTE')
  );
  if v_borrow_owner then
    if current_user <> 'postgres' or session_user <> current_user
       or not pg_has_role(current_user, 'api_internal_executor', 'MEMBER')
       or exists (
         select from pg_auth_members m
          where m.roleid = 'api_internal_executor'::regrole
            and m.member = current_user::regrole and m.grantor = current_user::regrole
       ) then
      raise exception 'Unexpected migration role or pre-existing self-grant';
    end if;
    grant api_internal_executor to postgres with inherit true, set false granted by postgres;
  end if;

  for v_spec in select key::oid as trigger_oid, value as planned from jsonb_each_text(v_planned)
  loop
    execute replace(v_spec.planned, 'CREATE TRIGGER ', 'CREATE OR REPLACE TRIGGER ');
    if not exists (
      select from pg_trigger t where t.oid = v_spec.trigger_oid and t.tgenabled = 'O'
      and pg_get_triggerdef(t.oid) = v_spec.planned
    ) then
      raise exception 'Unexpected ordered projection trigger definition';
    end if;
  end loop;

  if v_borrow_owner then
    revoke api_internal_executor from postgres granted by postgres;
  end if;
  if v_membership is distinct from (
    select jsonb_agg(to_jsonb(m) order by m.oid) from pg_auth_members m
     where m.roleid = 'api_internal_executor'::regrole and m.member = 'postgres'::regrole
  ) then
    raise exception 'Migration membership was not restored';
  end if;

  if private.portal_display_contract_identity_v1() is distinct from v_expected then
    raise exception 'Unexpected Portal contract change during ordered projection upgrade';
  end if;
  update private.portal_display_contract_manifest
     set identity = v_expected where singleton and identity = v_previous;
  if not found then
    raise exception 'Original Portal manifest changed during upgrade';
  end if;
  perform private.portal_display_assert_contract_v1();
end;
$migration$;

commit;
