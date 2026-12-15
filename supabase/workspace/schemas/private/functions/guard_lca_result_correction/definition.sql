CREATE OR REPLACE FUNCTION "private"."guard_lca_result_correction"() RETURNS "trigger"
    LANGUAGE "plpgsql"
    SET "search_path" TO ''
    AS $$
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

ALTER FUNCTION "private"."guard_lca_result_correction"() OWNER TO "postgres";

REVOKE ALL ON FUNCTION "private"."guard_lca_result_correction"() FROM PUBLIC;
