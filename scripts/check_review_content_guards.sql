-- Run in a fresh psql session, with ON_ERROR_STOP. No reads of dataset rows.
begin transaction isolation level repeatable read read only;
set local search_path = pg_catalog;
set local lock_timeout = '2s';
set local statement_timeout = '10s';

do $check$
declare
  failures text;
begin
  if current_setting('transaction_read_only') <> 'on'
     or current_setting('session_replication_role') <> 'origin'
     or current_setting('app.review_controlled_write', true) = 'on' then
    raise exception 'Run the review guard check in an ordinary read-only session';
  end if;

  -- Anchor each name to its public relation. A count alone misses replica-only
  -- triggers, a substitute function, or a guard on a different table.
  with expected(name) as (
    values ('contacts'), ('flowproperties'), ('flows'), ('lifecyclemodels'),
           ('processes'), ('sources'), ('unitgroups')
  ), observed as (
    select e.name,
      case
        when t.oid is null then 'missing'
        when t.tgenabled <> 'O' then 'mode=' || t.tgenabled::text
        -- 19 = ROW + BEFORE + UPDATE. No column restriction or WHEN filter.
        when t.tgisinternal or t.tgtype <> 19 or t.tgnargs <> 0
          or t.tgattr <> ''::int2vector or t.tgqual is not null then 'definition'
        when n.nspname is distinct from 'private' or p.proname is distinct from 'review_dataset_content_guard_v1'
          or p.pronargs <> 0 or not p.prosecdef or p.prorettype <> 'trigger'::regtype
          or pg_get_userbyid(p.proowner) is distinct from 'postgres'
          or p.prolang <> (select oid from pg_language where lanname = 'plpgsql')
          or p.provolatile <> 'v' or p.proisstrict
          then 'function'
        -- A function-local override can change the guard's behavior without
        -- changing the session defaults or a single byte of the function body.
        when p.proconfig is distinct from array['search_path=""'] then 'settings'
        -- Reviewed migration body, independent of the function OID in each database.
        when encode(sha256(convert_to(replace(p.prosrc, E'\r\n', E'\n'), 'UTF8')), 'hex')
          is distinct from '1dd229d5fa6792c74de2c0309bc9eaf9dbbe82e40b3e789aeba38f1edfba2b66'
          then 'body'
      end as problem
    from expected e
    left join pg_class c on c.relnamespace = 'public'::regnamespace
      and c.relname = e.name and c.relkind = 'r' and not c.relispartition
    left join pg_trigger t on t.tgrelid = c.oid and t.tgname = 'review_dataset_content_guard_v1'
    left join pg_proc p on p.oid = t.tgfoid
    left join pg_namespace n on n.oid = p.pronamespace
  )
  select string_agg(name || ' (' || problem || ')', ', ' order by name)
  into failures from observed where problem is not null;

  if failures is not null then
    raise exception using errcode = '55000',
      message = 'Dataset review guard drift: ' || failures;
  end if;
  raise notice 'Verified 7 ordinary dataset review guards';
end;
$check$;
rollback;
