CREATE OR REPLACE FUNCTION "private"."lca_correction_pair_sha256"("p_original" "uuid", "p_replacement" "uuid") RETURNS "text"
    LANGUAGE "sql" STABLE STRICT
    SET "search_path" TO ''
    AS $_$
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
$_$;

ALTER FUNCTION "private"."lca_correction_pair_sha256"("p_original" "uuid", "p_replacement" "uuid") OWNER TO "postgres";

REVOKE ALL ON FUNCTION "private"."lca_correction_pair_sha256"("p_original" "uuid", "p_replacement" "uuid") FROM PUBLIC;
