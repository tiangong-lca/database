CREATE OR REPLACE FUNCTION "api"."qry_review_get_capabilities_v1"() RETURNS "jsonb"
    LANGUAGE "plpgsql" STABLE SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
declare
  v_actor uuid := auth.uid();
  v_is_admin boolean;
  v_is_member boolean;
  v_has_read boolean;
  v_has_author boolean;
  v_has_draft boolean;
  v_has_cmd boolean;
begin
  if v_actor is null then
    raise exception using errcode = '42501', message = 'AUTH_REQUIRED';
  end if;

  v_is_admin := api.cmd_review_is_review_admin(v_actor);
  v_is_member := api.cmd_review_is_review_member(v_actor);
  v_has_read := private.oauth_client_has_capability('CLI-REVIEW-READ-01')
             or private.oauth_client_has_capability('NX-REV-01');
  v_has_author := private.oauth_client_has_capability('CLI-REVIEW-AUTHOR-01') or v_has_read;
  v_has_cmd := private.oauth_client_has_capability('NX-CMD-01');
  v_has_draft := private.oauth_client_has_capability('CLI-REVIEW-DRAFT-01') or v_has_cmd;

  return pg_catalog.jsonb_build_object(
    'roles', pg_catalog.array_remove(array[
      case when v_is_admin then 'review-admin' end,
      case when v_is_member then 'review-member' end
    ], null),
    'capabilities', pg_catalog.jsonb_build_object(
      'listSubmitterReviews', v_has_author,
      'listAdminQueue', v_is_admin and v_has_read,
      'listReviewerQueue', v_is_member and v_has_read,
      'readPackageClosure', (v_is_admin or v_is_member) and v_has_read,
      'readOpinions', v_has_author or ((v_is_admin or v_is_member) and v_has_read),
      'viewReviewerWorkload', v_is_admin and v_has_read,
      'saveCommentDraft', v_is_member and v_has_draft,
      'submitDecision', v_is_member and v_has_cmd,
      'assignReviewers', v_is_admin and v_has_cmd,
      'finalizeReview', v_is_admin and v_has_cmd
    )
  );
end;
$$;

ALTER FUNCTION "api"."qry_review_get_capabilities_v1"() OWNER TO "postgres";

REVOKE ALL ON FUNCTION "api"."qry_review_get_capabilities_v1"() FROM PUBLIC;

GRANT ALL ON FUNCTION "api"."qry_review_get_capabilities_v1"() TO "authenticated";

GRANT ALL ON FUNCTION "api"."qry_review_get_capabilities_v1"() TO "api_internal_executor";
