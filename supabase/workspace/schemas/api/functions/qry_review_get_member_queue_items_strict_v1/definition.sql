CREATE OR REPLACE FUNCTION "api"."qry_review_get_member_queue_items_strict_v1"("p_status" "text" DEFAULT 'pending'::"text", "p_page" integer DEFAULT 1, "p_page_size" integer DEFAULT 50, "p_sort_by" "text" DEFAULT 'modified_at'::"text", "p_sort_order" "text" DEFAULT 'desc'::"text", "p_display_mode" "text" DEFAULT 'all'::"text", "p_target_table" "text" DEFAULT NULL::"text", "p_query" "text" DEFAULT NULL::"text") RETURNS TABLE("id" "uuid", "data_id" "uuid", "data_version" "text", "review_state_code" integer, "review_kind" "text", "target_table" "text", "reviewer_id" "jsonb", "json" "jsonb", "deadline" timestamp with time zone, "created_at" timestamp with time zone, "modified_at" timestamp with time zone, "comment_state_code" integer, "comment_json" "jsonb", "comment_created_at" timestamp with time zone, "comment_modified_at" timestamp with time zone, "reviewer_count" integer, "completed_reviewer_count" integer, "approve_opinion_count" integer, "reject_opinion_count" integer, "root_matches_status" boolean, "root_can_read" boolean, "actor_has_rejection_info" boolean, "total_count" bigint)
    LANGUAGE "plpgsql" STABLE SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
declare
  v_actor uuid := auth.uid();
  v_status text := pg_catalog.lower(pg_catalog.btrim(coalesce(p_status, 'pending')));
begin
  if v_actor is null then
    raise exception using errcode = '42501', message = 'AUTH_REQUIRED';
  end if;
  if not api.cmd_review_is_review_member(v_actor) then
    raise exception using errcode = '42501', message = 'REVIEW_ROLE_REQUIRED';
  end if;
  if v_status not in ('pending', 'submitted', 'completed') then
    raise exception using errcode = '22023', message = 'INVALID_REVIEW_QUEUE_STATUS';
  end if;

  return query select * from api.qry_review_get_member_queue_items_v6(
    v_status, p_page, p_page_size, p_sort_by, p_sort_order, p_display_mode, p_target_table, p_query
  );
end;
$$;

ALTER FUNCTION "api"."qry_review_get_member_queue_items_strict_v1"("p_status" "text", "p_page" integer, "p_page_size" integer, "p_sort_by" "text", "p_sort_order" "text", "p_display_mode" "text", "p_target_table" "text", "p_query" "text") OWNER TO "postgres";

REVOKE ALL ON FUNCTION "api"."qry_review_get_member_queue_items_strict_v1"("p_status" "text", "p_page" integer, "p_page_size" integer, "p_sort_by" "text", "p_sort_order" "text", "p_display_mode" "text", "p_target_table" "text", "p_query" "text") FROM PUBLIC;

GRANT ALL ON FUNCTION "api"."qry_review_get_member_queue_items_strict_v1"("p_status" "text", "p_page" integer, "p_page_size" integer, "p_sort_by" "text", "p_sort_order" "text", "p_display_mode" "text", "p_target_table" "text", "p_query" "text") TO "authenticated";

GRANT ALL ON FUNCTION "api"."qry_review_get_member_queue_items_strict_v1"("p_status" "text", "p_page" integer, "p_page_size" integer, "p_sort_by" "text", "p_sort_order" "text", "p_display_mode" "text", "p_target_table" "text", "p_query" "text") TO "api_internal_executor";
