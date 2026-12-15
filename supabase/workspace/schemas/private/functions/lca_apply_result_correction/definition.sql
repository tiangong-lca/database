CREATE OR REPLACE FUNCTION "private"."lca_apply_result_correction"("p_requested_by" "uuid", "p_original" "jsonb", "p_job" boolean, "p_required_artifact_format" "text", "p_include_internal" boolean) RETURNS "jsonb"
    LANGUAGE "plpgsql" STABLE
    SET "search_path" TO ''
    AS $$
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

ALTER FUNCTION "private"."lca_apply_result_correction"("p_requested_by" "uuid", "p_original" "jsonb", "p_job" boolean, "p_required_artifact_format" "text", "p_include_internal" boolean) OWNER TO "postgres";

REVOKE ALL ON FUNCTION "private"."lca_apply_result_correction"("p_requested_by" "uuid", "p_original" "jsonb", "p_job" boolean, "p_required_artifact_format" "text", "p_include_internal" boolean) FROM PUBLIC;
