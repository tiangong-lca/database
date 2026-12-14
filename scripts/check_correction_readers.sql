-- One explicitly inventoried site reader per fresh psql -X invocation. See scripts/README.md.
\set ON_ERROR_STOP on
begin transaction isolation level repeatable read read only;
set local search_path = pg_catalog;
set local lock_timeout = '2s';
set local statement_timeout = '10s';
set local correction_check.phase = :'phase';
set local correction_check.creator = :'creator';
set local correction_check.reader = :'reader';

do $session$
begin
  if current_setting('transaction_read_only') <> 'on'
     or current_setting('session_replication_role') <> 'origin'
     or current_user <> session_user
     or current_setting('server_version_num')::integer < 160000 then
    raise exception 'Expected a fresh ordinary read-only session';
  end if;
end;
$session$;

do $check$
declare
  phase text := current_setting('correction_check.phase');
  creator_name text := current_setting('correction_check.creator');
  site_reader text := current_setting('correction_check.reader');
  -- The exact REVOKE list in 20261214070500, excluding PUBLIC (OID zero).
  standard constant text[] := array['anon','authenticated','service_role','api_internal_executor'];
  protected_roles oid[];
  creator oid;
  schema_id oid := 'private'::regnamespace;
  relation_id oid := to_regclass('private.lca_result_corrections');
  candidate record;
  via_global boolean;
  via_schema boolean;
  via_read_all boolean;
  via_owner boolean;
  table_read boolean;
  column_read boolean;
  direct_grant boolean;
  paths integer := 0;
  bypass integer := 0;
begin
  if phase not in ('before', 'after') then
    raise exception 'Expected phase before or after';
  end if;
  perform private.portal_display_assert_contract_v1();
  if private.portal_display_mode_v1() is distinct from 'display' then
    raise exception 'Portal display rollout is not active';
  end if;
  select oid into creator from pg_roles where rolname::text = creator_name;
  select array_agg(oid) into protected_roles from pg_roles where rolname::text = any(standard);
  if creator is null or not has_schema_privilege(creator, schema_id, 'CREATE')
     or cardinality(protected_roles) is distinct from cardinality(standard)
     or btrim(site_reader) = '' or site_reader = any(standard)
     or not exists (select from pg_roles where rolname::text = site_reader) then
    raise exception 'Missing or invalid creator, standard role or additional site reader';
  end if;
  if phase = 'before' then
    if relation_id is not null then
      raise exception 'Correction relation already exists, verify actual access separately';
    end if;
  elsif not exists (
    select from pg_class c where c.oid = relation_id and c.relkind = 'r'
      and c.relowner = creator and c.relrowsecurity
      and not exists (select from pg_policy where polrelid = c.oid)
  ) then
    raise exception 'Missing correction table or unexpected owner, row security or policy';
  end if;

  -- SET paths can reach non-inheriting groups. Evaluate USAGE from each
  -- effective identity. Do not inherit the BYPASSRLS attribute itself.
  for candidate in
    select root.oid as reader, effective.oid as actor,
           effective.rolsuper, effective.rolbypassrls
    from pg_roles root join pg_roles effective
      on root.oid = effective.oid or pg_has_role(root.oid, effective.oid, 'SET')
    where root.oid = any(protected_roles) or root.rolname::text = site_reader
  loop
    paths := paths + 1;
    if candidate.rolbypassrls then bypass := bypass + 1; end if;
    via_owner := pg_has_role(candidate.actor, creator, 'USAGE');
    via_read_all := pg_has_role(candidate.actor, 'pg_read_all_data', 'USAGE');
    via_global := false;
    via_schema := false;
    table_read := false;
    column_read := false;
    direct_grant := false;
    if phase = 'before' then
      -- Global defaults replace built-ins. Per-schema defaults add to them.
      -- Remove only grantees the reviewed migration explicitly revokes.
      select coalesce(bool_or(d.defaclnamespace = 0), false),
             coalesce(bool_or(d.defaclnamespace = schema_id), false),
             coalesce(bool_or(a.grantee = candidate.actor), false)
        into via_global, via_schema, direct_grant
      from pg_default_acl d cross join lateral aclexplode(d.defaclacl) a
      where d.defaclrole = creator and d.defaclobjtype = 'r'
        and d.defaclnamespace in (0, schema_id) and a.privilege_type = 'SELECT'
        and a.grantee <> 0 and a.grantee <> all(protected_roles)
        and pg_has_role(candidate.actor, a.grantee, 'USAGE');
    else
      table_read := has_table_privilege(candidate.actor, relation_id, 'SELECT');
      column_read := not table_read and has_any_column_privilege(candidate.actor, relation_id, 'SELECT');
      select exists (
        select from (
          select c.relacl as acl from pg_class c where c.oid = relation_id
          union all
          select a.attacl from pg_attribute a
          where a.attrelid = relation_id and a.attnum > 0 and not a.attisdropped
        ) grants cross join lateral aclexplode(grants.acl) acl
        where acl.grantee = candidate.actor and acl.privilege_type = 'SELECT'
      ) into direct_grant;
    end if;
    -- Fail closed even if schema USAGE or a permissive RLS policy is absent.
    if (candidate.rolsuper or via_owner or via_read_all or via_global
        or via_schema or table_read or column_read) is not false then
      raise exception using errcode = '42501',
        message = format('Correction reader exposure (%s). SET path=%s, superuser=%s, owner=%s, read_all=%s, global default=%s, schema default=%s, table=%s, column only=%s, direct grant=%s, bypassrls=%s',
                         phase, candidate.reader <> candidate.actor, candidate.rolsuper,
                         via_owner, via_read_all, via_global, via_schema, table_read,
                         column_read, direct_grant, candidate.rolbypassrls);
    end if;
  end loop;
  if paths < cardinality(standard) + 1 then
    raise exception 'Correction reader coverage incomplete';
  end if;
  perform private.portal_display_assert_contract_v1();
  if private.portal_display_mode_v1() is distinct from 'display' then
    raise exception 'Portal display rollout is not active';
  end if;
  raise notice 'Correction reader check passed (%), 4 standard roles and 1 site reader, % effective paths, % with BYPASSRLS',
               phase, paths, bypass;
end;
$check$;
rollback;
