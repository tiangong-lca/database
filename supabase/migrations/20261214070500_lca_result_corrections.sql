-- Current direct lookups only. Keep both jobs, result objects and snapshot-scoped
-- caches under their real identities. No client or service write interface.
create table private.lca_result_corrections (
  original_id uuid primary key references private.lca_results(id) on delete restrict,
  replacement_id uuid not null unique references private.lca_results(id) on delete restrict,
  original_worker_job_id uuid not null unique,
  original_job_id uuid not null unique,
  pair_sha256 text not null check (pair_sha256 ~ '^[0-9a-f]{64}$'),
  check (original_id <> replacement_id)
);
alter table private.lca_result_corrections enable row level security;
revoke all on private.lca_result_corrections from public, anon, authenticated, service_role, api_internal_executor;

-- The caller must verify the external bytes, identical ordered process / impact
-- axes, source scope and numerical evidence before freezing this digest. A
-- digest of database references cannot attest to the contents of an object.
create function private.lca_correction_pair_sha256(
  p_original uuid, p_replacement uuid
) returns text language sql stable strict set search_path = '' as $$
  with candidate as (
    select r.id, r.snapshot_id, r.job_id, w.id worker_id, w.requested_by, w.team_id,
           w.job_kind, r.created_at, r.artifact_url, w.payload_schema_version,
           w.payload_json - array['job_id','snapshot_id','calculation_evidence_binding'] as request,
           c.scope, c.request_payload - array['snapshot_id','calculation_evidence_binding'] as cache_request,
           s.provider_matching_rule, s.lcia_method_id, s.lcia_method_version,
           s.process_filter->'include_user_id' as included_owner,
           a.process_count, a.impact_count,
           jsonb_build_array(
             r.id, r.job_id, r.worker_job_id, r.snapshot_id, r.artifact_url,
             r.artifact_sha256, r.artifact_byte_size, r.artifact_format, r.diagnostics,
             w.requested_by, w.team_id, w.job_kind, w.payload_schema_version, w.payload_json,
             w.result_ref, s.scope, s.provider_matching_rule, s.source_hash, s.process_filter,
             s.lcia_method_id, s.lcia_method_version, a.artifact_url, a.artifact_sha256,
             a.artifact_byte_size, a.snapshot_index_sha256, a.process_count, a.impact_count,
             c.scope, c.request_key, c.request_payload, u.query_artifact_url,
             u.query_artifact_sha256, u.query_artifact_byte_size, u.query_artifact_format
           ) as evidence
    from private.lca_results r
    join private.worker_jobs w on w.id = r.worker_job_id
    join private.lca_network_snapshots s on s.id = r.snapshot_id
    join private.lca_snapshot_artifacts a on a.snapshot_id = s.id and a.artifact_format = 'snapshot-hdf5:v1'
    join private.lca_result_cache c on c.result_id = r.id and c.snapshot_id = s.id
      and c.worker_job_id = w.id and c.job_id = r.job_id and c.status = 'ready'
    left join private.lca_latest_all_unit_results u on w.job_kind = 'lca.solve_all_unit'
      and u.result_id = r.id and u.snapshot_id = s.id and u.job_id = r.job_id
      and u.worker_job_id = w.id and u.status = 'ready'
    where r.id in (p_original,p_replacement)
      and r.is_pinned and r.artifact_format = 'hdf5:v1'
      and r.artifact_sha256 ~ '^[0-9a-f]{64}$' and r.artifact_byte_size > 0 and btrim(r.artifact_url) <> ''
      and w.status = 'completed' and w.requester_type = 'user' and w.visibility = 'user'
      and w.subject_type = 'lca_job' and w.subject_id = r.job_id
      and w.payload_json->>'job_id' = r.job_id::text and w.payload_json->>'snapshot_id' = s.id::text
      and 'lca.' || (w.payload_json->>'type') = w.job_kind
      and w.subject_version = r.snapshot_id::text and w.payload_ref is null
      and w.request_hash = c.request_key and c.request_payload->>'scope' = c.scope
      and c.request_payload->>'version' = 'lca_solve_v2'
      and c.request_payload->'solve' = w.payload_json->'solve'
      and r.diagnostics->>'artifact_sha256' = r.artifact_sha256
      and r.diagnostics->>'artifact_url' = r.artifact_url
      and (s.process_filter->>'include_user_id' is null
           or s.process_filter->>'include_user_id' = w.requested_by::text)
      and (w.payload_json->'calculation_evidence_binding') is not distinct from
          (c.request_payload->'calculation_evidence_binding')
      and (w.payload_json->'calculation_evidence_binding') is not distinct from
          nullif(r.diagnostics->'calculation_evidence','null'::jsonb)
      and case w.payload_schema_version
        when w.job_kind||'.request.v1' then not w.payload_json ? 'calculation_evidence_binding'
        when w.job_kind||'.request.v2' then
          w.payload_json #>> '{calculation_evidence_binding,schema_version}' = 'lca.calculation_evidence.v2'
          and s.process_filter->>'scope_manifest_sha256' ~ '^[0-9a-f]{64}$'
          and w.payload_json #>> '{calculation_evidence_binding,scope_manifest_sha256}'
              = s.process_filter->>'scope_manifest_sha256'
        else false end
      and (w.result_ref->>'resultId' is null or w.result_ref->>'resultId' = r.id::text)
      and s.scope = 'full_library' and a.status = 'ready' and a.snapshot_build_contract_hash is null
      and a.artifact_sha256 ~ '^[0-9a-f]{64}$' and a.snapshot_index_sha256 is not null
      and a.artifact_byte_size > 0 and btrim(a.artifact_url) <> ''
      and a.process_count > 0 and a.impact_count > 0
      and c.request_payload->>'snapshot_id' = s.id::text
      and not exists (select from private.lcia_result_packages p where p.result_id = r.id)
      and not exists (select from private.lca_results other where other.id <> r.id
            and (other.worker_job_id = w.id or other.job_id = r.job_id))
      and case w.job_kind
        when 'lca.solve_one' then
          c.request_payload->>'demand_mode' = 'single'
          and jsonb_typeof(c.request_payload->'demand') = 'object'
          and jsonb_typeof(c.request_payload #> '{demand,amount}') = 'number'
          and jsonb_typeof(c.request_payload #> '{demand,process_index}') = 'number'
          and case when jsonb_typeof(w.payload_json->'rhs') = 'array' then
            jsonb_array_length(w.payload_json->'rhs') = a.process_count and exists (
              select from jsonb_array_elements(w.payload_json->'rhs') with ordinality rhs(value,idx)
              having bool_and(value = case
                when to_jsonb(idx - 1) = c.request_payload #> '{demand,process_index}'
                then c.request_payload #> '{demand,amount}' else '0'::jsonb end)
              and bool_or(to_jsonb(idx - 1) = c.request_payload #> '{demand,process_index}')
            ) else false end
        when 'lca.solve_all_unit' then
          c.request_payload->>'demand_mode' = 'all_unit'
          and u.query_artifact_sha256 ~ '^[0-9a-f]{64}$' and u.query_artifact_byte_size > 0
          and btrim(u.query_artifact_url) <> '' and u.query_artifact_format = 'all-unit-query:v2'
          and (
            r.diagnostics #>> '{calculation_bundle,schemaVersion}' = 'tiangong.calculation-bundle.v2'
            and r.diagnostics #>> '{calculation_bundle,manifestSha256}' ~ '^[0-9a-f]{64}$'
            and r.diagnostics #>> '{calculation_bundle,bundleContentHash}' ~ '^[0-9a-f]{64}$'
            and btrim(r.diagnostics #>> '{calculation_bundle,manifestUrl}') <> ''
            and r.diagnostics #>> '{calculation_bundle,manifestByteSize}' ~ '^[1-9][0-9]*$')
        else false end
  )
  select encode(sha256(convert_to(jsonb_build_array(o.evidence,n.evidence)::text,'UTF8')), 'hex')
  from candidate o join candidate n on o.requested_by = n.requested_by
    and o.team_id is not distinct from n.team_id and o.job_kind = n.job_kind
    and (o.payload_schema_version = n.payload_schema_version
         or (o.payload_schema_version = o.job_kind||'.request.v1'
             and n.payload_schema_version = n.job_kind||'.request.v2'))
    and o.request = n.request
    and o.scope = n.scope and o.cache_request = n.cache_request
    and o.provider_matching_rule = n.provider_matching_rule
    and o.included_owner is not distinct from n.included_owner
    and o.lcia_method_id is not distinct from n.lcia_method_id
    and o.lcia_method_version is not distinct from n.lcia_method_version
    and o.process_count = n.process_count and o.impact_count = n.impact_count
  where o.id = p_original and n.id = p_replacement and o.snapshot_id <> n.snapshot_id
    and o.worker_id <> n.worker_id and o.job_id <> n.job_id
    and o.artifact_url <> n.artifact_url and o.created_at < n.created_at
$$;
revoke all on function private.lca_correction_pair_sha256(uuid,uuid)
  from public, anon, authenticated, service_role, api_internal_executor;

-- Only a database owner can insert or remove an exact binding. Serialize this
-- rare administrative operation across both columns to exclude chains/cycles.
create function private.guard_lca_result_correction()
returns trigger language plpgsql set search_path = '' as $$
begin
  if tg_op <> 'INSERT' then
    raise exception 'lca_correction_replace_requires_removal';
  end if;
  if current_setting('transaction_isolation') <> 'read committed'
     or not pg_try_advisory_xact_lock(1046, 3156) then
    raise exception 'lca_correction_retry_in_new_transaction' using errcode = '40001';
  end if;
  if exists (select from private.lca_result_corrections
             where original_id in (new.original_id, new.replacement_id)
                or replacement_id in (new.original_id, new.replacement_id)) then
    raise exception 'lca_correction_conflict';
  end if;
  -- Hold activation and both result identities through this registration.
  perform 1 from private.lca_active_calculation_contract where singleton for share;
  perform 1 from private.lca_results
    where id in (new.original_id, new.replacement_id) order by id for update;
  perform 1
  from private.lca_results r
  join private.worker_jobs w on w.id = r.worker_job_id
  join private.lca_network_snapshots s on s.id = r.snapshot_id
  join private.lca_snapshot_artifacts a on a.snapshot_id = s.id and a.artifact_format = 'snapshot-hdf5:v1'
  join private.lca_result_cache c on c.result_id = r.id
  where r.id in (new.original_id, new.replacement_id)
  order by r.id for share of w,s,a,c;
  perform 1 from private.lca_latest_all_unit_results
    where result_id in (new.original_id, new.replacement_id) order by id for share;
  if not exists (
    select from private.lca_results r
    where r.id = new.original_id and r.worker_job_id = new.original_worker_job_id
      and r.job_id = new.original_job_id
  ) or not exists (
    select from private.lca_results r
    join private.lca_network_snapshots s on s.id = r.snapshot_id
    join private.lca_active_calculation_contract a on a.singleton
      and a.fingerprint = s.process_filter->>'calculation_fingerprint'
    where r.id = new.replacement_id and s.status = 'ready'
  ) or new.pair_sha256 is null or new.pair_sha256 is distinct from
       private.lca_correction_pair_sha256(new.original_id, new.replacement_id) then
    raise exception 'lca_correction_pair_not_verified';
  end if;
  return new;
end
$$;
revoke all on function private.guard_lca_result_correction()
  from public, anon, authenticated, service_role, api_internal_executor;
create trigger lca_result_correction_guard before insert or update on private.lca_result_corrections
  for each row execute function private.guard_lca_result_correction();

-- These two existing readers issue SELECTs only. Use the same statement
-- snapshot for the original, the pair checks and the replacement projection.
alter function private.lca_read_job_projection(uuid,uuid,uuid,boolean) stable;
alter function private.lca_read_result_projection(uuid,uuid,text,boolean) stable;

-- The ordinary private projection runs first with the caller's identity. Never
-- redirect an internal unscoped read, a denied lookup or a format failure.
create function private.lca_apply_result_correction(
  p_requested_by uuid, p_original jsonb, p_job boolean,
  p_required_artifact_format text, p_include_internal boolean
) returns jsonb language plpgsql stable set search_path = '' as $$
declare
  v_binding private.lca_result_corrections%rowtype;
  v_worker uuid := (p_original #>> '{data,job,workerJobId}')::uuid;
  v_job uuid := (p_original #>> '{data,job,legacyJobId}')::uuid;
  v_result uuid := (p_original #>> '{data,result,resultId}')::uuid;
  v_target private.lca_results%rowtype;
  v_read jsonb;
  v_invalid constant jsonb := '{"ok":false,"code":"LCA_CORRECTION_STALE","status":409,"message":"Corrected calculation evidence needs verification"}'::jsonb;
begin
  if p_requested_by is null or v_worker is null then
    return p_original;
  end if;
  select * into v_binding from private.lca_result_corrections
    where original_id = v_result or original_worker_job_id = v_worker or original_job_id = v_job;
  if not found then
    return p_original;
  end if;
  if v_result is distinct from v_binding.original_id
     or v_worker is distinct from v_binding.original_worker_job_id
     or v_job is distinct from v_binding.original_job_id
     or v_binding.pair_sha256 is distinct from
         private.lca_correction_pair_sha256(v_binding.original_id,v_binding.replacement_id) then
    return v_invalid;
  end if;

  select * into strict v_target from private.lca_results where id = v_binding.replacement_id;
  if p_job then
    v_read := private.lca_read_job_projection(p_requested_by,v_target.worker_job_id,null,p_include_internal);
  else
    v_read := private.lca_read_result_projection(p_requested_by,v_target.id,p_required_artifact_format,p_include_internal);
  end if;
  if v_read #>> '{data,result,resultId}' is distinct from v_target.id::text
     or v_read #>> '{data,job,workerJobId}' is distinct from v_target.worker_job_id::text
     or v_read #>> '{data,job,legacyJobId}' is distinct from v_target.job_id::text then
    return v_invalid;
  end if;
  return v_read;
end
$$;
revoke all on function private.lca_apply_result_correction(uuid,jsonb,boolean,text,boolean)
  from public, anon, authenticated, service_role, api_internal_executor;

-- Preserve the existing API signatures and service-only grants.
create or replace function api.svc_lca_read_job_projection(
  p_requested_by uuid, p_worker_job_id uuid default null,
  p_legacy_job_id uuid default null, p_include_internal boolean default false
) returns jsonb language sql stable security definer set search_path = '' as $$
  select private.lca_apply_result_correction(p_requested_by,
    private.lca_read_job_projection(p_requested_by,p_worker_job_id,p_legacy_job_id,p_include_internal),
    true,null,p_include_internal)
$$;
create or replace function api.svc_lca_read_result_projection(
  p_requested_by uuid, p_result_id uuid,
  p_required_artifact_format text default null, p_include_internal boolean default false
) returns jsonb language sql stable security definer set search_path = '' as $$
  select private.lca_apply_result_correction(p_requested_by,
    private.lca_read_result_projection(p_requested_by,p_result_id,p_required_artifact_format,p_include_internal),
    false,p_required_artifact_format,p_include_internal)
$$;
