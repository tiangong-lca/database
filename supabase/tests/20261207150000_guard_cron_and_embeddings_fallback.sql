begin;

create extension if not exists pgtap with schema extensions;
set local search_path = extensions, public, auth;

select plan(13);

do $$
begin
  if to_regclass('pgmq.q_dataset_extraction_jobs') is null then
    perform pgmq.create('dataset_extraction_jobs');
  end if;
  if to_regclass('pgmq.q_embedding_jobs') is null then
    perform pgmq.create('embedding_jobs');
  end if;
end
$$;

delete from pgmq.q_dataset_extraction_jobs;
delete from pgmq.q_embedding_jobs;
delete from util.embedding_job_failures;
delete from util.pending_embedding_jobs;

create temporary table edge_invocations (
  name text,
  body jsonb not null,
  timeout_milliseconds integer not null
) on commit drop;

create or replace function util.invoke_edge_function(
  name text,
  body jsonb,
  timeout_milliseconds integer default ((5 * 60) * 1000)
) returns void
language plpgsql
security definer
set search_path to 'pg_temp'
as $$
begin
  insert into edge_invocations (name, body, timeout_milliseconds)
  values ($1, $2, $3);
end;
$$;

-- 1. Empty extraction queue skips Edge invocation
select util.process_dataset_extraction_jobs(5, 300, 5, 60000);

select is(
  (select count(*)::integer from edge_invocations),
  0,
  'process_dataset_extraction_jobs returns early without invoking Edge when queue is empty'
);

-- 2. In-flight / delayed extraction message (vt > clock_timestamp()) skips Edge invocation
select pgmq.send(
  queue_name => 'dataset_extraction_jobs',
  msg => jsonb_build_object(
    'schema', 'public',
    'table', 'flows',
    'id', '00000000-0000-4000-8000-000000001044',
    'version', '01.00.000',
    'entity_kind', 'flow',
    'extraction_kind', 'extracted_md'
  ),
  delay => 300
);

select util.process_dataset_extraction_jobs(5, 300, 5, 60000);

select is(
  (select count(*)::integer from edge_invocations),
  0,
  'process_dataset_extraction_jobs returns early when all queued jobs are in-flight or delayed'
);

-- 3. Non-positive batch_size still returns early even when a visible job exists
update pgmq.q_dataset_extraction_jobs
set vt = pg_catalog.clock_timestamp() - interval '1 second';

select util.process_dataset_extraction_jobs(0, 300, 5, 60000);

select is(
  (select count(*)::integer from edge_invocations),
  0,
  'process_dataset_extraction_jobs returns early when batch_size <= 0'
);

-- 4. Visible extraction job triggers Edge invocation with clamped parameters
select util.process_dataset_extraction_jobs(5, 300, 5, 60000);

select is(
  (select count(*)::integer from edge_invocations),
  1,
  'process_dataset_extraction_jobs invokes Edge when a visible job exists'
);

select is(
  (select name from edge_invocations limit 1),
  'process_dataset_extraction_jobs',
  'process_dataset_extraction_jobs targets the expected Edge function name'
);

select is(
  (select body from edge_invocations limit 1),
  jsonb_build_object(
    'batchSize', 5,
    'visibilityTimeoutSeconds', 300,
    'maxReadCount', 5
  ),
  'process_dataset_extraction_jobs forwards bounded batch configuration'
);

select is(
  (select timeout_milliseconds from edge_invocations limit 1),
  60000,
  'process_dataset_extraction_jobs forwards timeout_milliseconds'
);

-- 5. process_embeddings falls back to 'embedding' when edgeFunction key is omitted
delete from edge_invocations;
delete from pgmq.q_embedding_jobs;

select pgmq.send(
  queue_name => 'embedding_jobs',
  msg => jsonb_build_object(
    'id', '00000000-0000-4000-8000-000000001045'::uuid,
    'version', '01.00.000',
    'schema', 'public',
    'table', 'processes',
    'contentFunction', 'processes_embedding_input',
    'embeddingColumn', 'embedding'
  )
);

update pgmq.q_embedding_jobs
set vt = pg_catalog.clock_timestamp() - interval '1 second';

select util.process_embeddings(3, 3, 120000);

select is(
  (select count(*)::integer from edge_invocations),
  1,
  'process_embeddings dispatches a message omitting edgeFunction'
);

select is(
  (select name from edge_invocations limit 1),
  'embedding',
  'process_embeddings falls back to embedding when edgeFunction key is absent'
);

-- 6. process_embeddings falls back to 'embedding' when edgeFunction is JSON null
delete from edge_invocations;
delete from pgmq.q_embedding_jobs;

select pgmq.send(
  queue_name => 'embedding_jobs',
  msg => jsonb_build_object(
    'id', '00000000-0000-4000-8000-000000001046'::uuid,
    'version', '01.00.000',
    'schema', 'public',
    'table', 'processes',
    'contentFunction', 'processes_embedding_input',
    'embeddingColumn', 'embedding',
    'edgeFunction', null
  )
);

update pgmq.q_embedding_jobs
set vt = pg_catalog.clock_timestamp() - interval '1 second';

select util.process_embeddings(3, 3, 120000);

select is(
  (select name from edge_invocations limit 1),
  'embedding',
  'process_embeddings falls back to embedding when edgeFunction is null'
);

-- 7. process_embeddings preserves explicit non-null edgeFunction names
delete from edge_invocations;
delete from pgmq.q_embedding_jobs;

select pgmq.send(
  queue_name => 'embedding_jobs',
  msg => jsonb_build_object(
    'id', '00000000-0000-4000-8000-000000001047'::uuid,
    'version', '01.00.000',
    'schema', 'public',
    'table', 'flows',
    'contentFunction', 'flows_embedding_ft_input',
    'embeddingColumn', 'embedding_ft',
    'edgeFunction', 'embedding_ft'
  )
);

update pgmq.q_embedding_jobs
set vt = pg_catalog.clock_timestamp() - interval '1 second';

select util.process_embeddings(3, 3, 120000);

select is(
  (select name from edge_invocations limit 1),
  'embedding_ft',
  'process_embeddings preserves explicit edgeFunction values'
);

-- 8. Ownership and ACL invariants preserved on both util dispatchers
select ok(
  (
    select pg_get_userbyid(proowner) = 'postgres'
    from pg_proc
    where oid = 'util.process_dataset_extraction_jobs(integer,integer,integer,integer)'::regprocedure
  )
    and not has_function_privilege(
      'public',
      'util.process_dataset_extraction_jobs(integer,integer,integer,integer)',
      'EXECUTE'
    ),
  'util.process_dataset_extraction_jobs stays postgres-owned with PUBLIC execute revoked'
);

select ok(
  (
    select pg_get_userbyid(proowner) = 'postgres'
    from pg_proc
    where oid = 'util.process_embeddings(integer,integer,integer)'::regprocedure
  )
    and not has_function_privilege(
      'public',
      'util.process_embeddings(integer,integer,integer)',
      'EXECUTE'
    ),
  'util.process_embeddings stays postgres-owned with PUBLIC execute revoked'
);

select * from finish();
rollback;
