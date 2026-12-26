CREATE OR REPLACE FUNCTION "api"."qry_review_get_member_workload_summary_v1"("p_page" integer DEFAULT 1, "p_page_size" integer DEFAULT 50, "p_sort_by" "text" DEFAULT 'created_at'::"text", "p_sort_order" "text" DEFAULT 'desc'::"text", "p_role" "text" DEFAULT NULL::"text") RETURNS TABLE("user_id" "uuid", "team_id" "uuid", "role" "text", "display_name" "text", "pending_count" bigint, "reviewed_count" bigint, "created_at" timestamp with time zone, "modified_at" timestamp with time zone, "total_count" bigint)
    LANGUAGE "plpgsql" STABLE SECURITY DEFINER
    SET "search_path" TO ''
    AS $_$
declare
  v_actor uuid := auth.uid();
  v_limit integer := greatest(1, least(coalesce(p_page_size, 50), 100));
  v_offset bigint := (greatest(coalesce(p_page, 1), 1)::bigint - 1) * v_limit;
  v_order_by text := api.cmd_membership_resolve_member_order_by(p_sort_by, true);
  v_order_dir text := api.cmd_membership_resolve_sort_direction(p_sort_order);
begin
  if v_actor is null then
    raise exception using errcode = '42501', message = 'AUTH_REQUIRED';
  end if;
  if not api.cmd_review_is_review_admin(v_actor) then
    raise exception using errcode = '42501', message = 'REVIEW_ROLE_REQUIRED';
  end if;
  if p_role is not null and p_role not in ('review-admin', 'review-member') then
    raise exception using errcode = '22023', message = 'INVALID_REVIEW_ROLE_FILTER';
  end if;

  -- Use only the resolvers' fixed SQL fragments. Email is not a summary
  -- column or a sort key, even when the caller requests the legacy sort.
  if v_order_by = 'm.email' then
    v_order_by := 'm.created_at';
  end if;
  return query execute pg_catalog.format(
    $sql$
      with members as (
        select
          role_row.user_id,
          role_row.team_id,
          role_row.role::text as role,
          coalesce(nullif(pg_catalog.btrim(user_row.raw_user_meta_data->>'display_name'), ''), '-') as display_name,
          workload.pending_count,
          workload.reviewed_count,
          role_row.created_at,
          role_row.modified_at
        from private.roles as role_row
        left join private.users as user_row on user_row.id = role_row.user_id
        cross join lateral (
          select
            count(*) filter (where item.workload_status = 'pending') as pending_count,
            count(*) filter (where item.workload_status = 'reviewed') as reviewed_count
          from private.review_member_workload_classification_v1(role_row.user_id) as item
        ) as workload
        where role_row.team_id = '00000000-0000-0000-0000-000000000000'::uuid
          and role_row.role in ('review-admin', 'review-member')
          and ($1::text is null or role_row.role = $1)
      )
      select m.*, count(*) over () as total_count
      from members as m
      order by %s %s nulls last, m.user_id asc
      limit $2 offset $3
    $sql$,
    v_order_by, v_order_dir
  ) using p_role, v_limit, v_offset;
end;
$_$;

ALTER FUNCTION "api"."qry_review_get_member_workload_summary_v1"("p_page" integer, "p_page_size" integer, "p_sort_by" "text", "p_sort_order" "text", "p_role" "text") OWNER TO "postgres";

REVOKE ALL ON FUNCTION "api"."qry_review_get_member_workload_summary_v1"("p_page" integer, "p_page_size" integer, "p_sort_by" "text", "p_sort_order" "text", "p_role" "text") FROM PUBLIC;

GRANT ALL ON FUNCTION "api"."qry_review_get_member_workload_summary_v1"("p_page" integer, "p_page_size" integer, "p_sort_by" "text", "p_sort_order" "text", "p_role" "text") TO "authenticated";

GRANT ALL ON FUNCTION "api"."qry_review_get_member_workload_summary_v1"("p_page" integer, "p_page_size" integer, "p_sort_by" "text", "p_sort_order" "text", "p_role" "text") TO "api_internal_executor";
