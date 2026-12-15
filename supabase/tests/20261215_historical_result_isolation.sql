begin;
create extension if not exists pgtap with schema extensions;
set local search_path = extensions, public, pg_temp;
select plan(10);

select ok((select relrowsecurity from pg_class where oid = 'storage.objects'::regclass),
  'Storage row security is active');

create temporary table history_policy on commit drop as
select pg_get_expr(polqual,polrelid) as predicate, polpermissive, polcmd, polroles,
       polwithcheck is null as same_check
from pg_policy
where polrelid = 'storage.objects'::regclass and polname = 'lca_reserved_history_objects';
select ok((select not polpermissive and polcmd = '*' and same_check
                  and cardinality(polroles) = 2
                  and polroles @> array['anon'::regrole::oid, 'authenticated'::regrole::oid]
           from history_policy), 'the additional restriction covers both application roles and all object operations');
select ok((select predicate like '%calculation-bundles%' and predicate like '%snapshots%'
                  and predicate like '%split_part%sha256%split_part%<> ALL%' from history_policy),
  'the restriction hashes a complete snapshot or bundle namespace');

-- Pin the entire sets without exposing a real object, result or user key.
create temporary table history_digests on commit drop as
select 'object' as kind, matches[1] as digest
from history_policy, lateral regexp_matches(predicate, '[a-f0-9]{64}', 'g') matches
union all
select 'snapshot', matches[1]
from pg_proc, lateral regexp_matches(prosrc, '[a-f0-9]{64}', 'g') matches
where oid = 'api.svc_lca_snapshot_candidates(text,uuid,jsonb,integer)'::regprocedure;
select is((select encode(sha256(convert_to(string_agg(digest, chr(10) order by digest collate "C"), 'UTF8')), 'hex')
           from history_digests where kind='object'),
  '08431c98c73e76d7b73e42ddfac817868c1bdf9a834bd8441822f6d15af0ec2f',
  'all 113 snapshot and 40 bundle namespaces are protected');
select is((select encode(sha256(convert_to(string_agg(digest, chr(10) order by digest collate "C"), 'UTF8')), 'hex')
           from history_digests where kind='snapshot'),
  'fef10c523b18ca0bfaf33316851f5debc5088a2b2a76ac8d0feb84faffcefa78',
  'only the exact 113 reserved snapshots are omitted from default selection');
select is_empty($q$select digest from history_digests where kind='snapshot'
  except select digest from history_digests where kind='object'$q$,
  'every omitted snapshot has a protected object namespace');
select ok(has_function_privilege('service_role','api.svc_lca_snapshot_candidates(text,uuid,jsonb,integer)','EXECUTE')
  and not has_function_privilege('anon','api.svc_lca_snapshot_candidates(text,uuid,jsonb,integer)','EXECUTE')
  and not has_function_privilege('authenticated','api.svc_lca_snapshot_candidates(text,uuid,jsonb,integer)','EXECUTE'),
  'explicit lookup remains service-only');

insert into private.lca_network_snapshots(id,process_filter,source_hash,status)
values ('10630000-0000-4000-8000-000000000001','{"history_fixture":1063}','fixture-1063','ready');
insert into private.lca_snapshot_artifacts(snapshot_id,artifact_url,artifact_sha256,
  artifact_byte_size,artifact_format,snapshot_index_sha256,process_count,flow_count,impact_count,a_nnz,b_nnz,c_nnz)
values ('10630000-0000-4000-8000-000000000001','storage://fixture/1063',repeat('a',64),500,
  'snapshot-hdf5:v1',repeat('b',64),2,1,1,0,1,1);
select is(api.svc_lca_snapshot_candidates('full_library',null,'{"history_fixture":1063}',1)#>>'{data,0,snapshotId}',
  '10630000-0000-4000-8000-000000000001','normal snapshot keeps its default slot');
select is(api.svc_lca_snapshot_candidates('data_product',null,'{"history_fixture":1063}',100)#>>'{data,0,snapshotId}',
  '10630000-0000-4000-8000-000000000001','data product lookup keeps its ordinary fallback');
select is(api.svc_lca_snapshot_candidates('full_library','10630000-0000-4000-8000-000000000001',null,1)#>>'{data,0,snapshotId}',
  '10630000-0000-4000-8000-000000000001','explicit lookup is unchanged');
select * from finish();
rollback;
