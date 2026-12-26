CREATE TABLE IF NOT EXISTS "private"."api_route_capability_aliases" (
    "route_name" "text" NOT NULL,
    "capability_id" "text" NOT NULL,
    CONSTRAINT "api_route_capability_aliases_capability_id_check" CHECK ((("capability_id" = "btrim"("capability_id")) AND (("length"("capability_id") >= 1) AND ("length"("capability_id") <= 128)))),
    CONSTRAINT "api_route_capability_aliases_route_name_check" CHECK ((("route_name" = "btrim"("route_name")) AND (("length"("route_name") >= 1) AND ("length"("route_name") <= 128))))
);

ALTER TABLE ONLY "private"."api_route_capability_aliases" FORCE ROW LEVEL SECURITY;

ALTER TABLE "private"."api_route_capability_aliases" OWNER TO "postgres";

ALTER TABLE ONLY "private"."api_route_capability_aliases"
    ADD CONSTRAINT "api_route_capability_aliases_pkey" PRIMARY KEY ("route_name", "capability_id");

ALTER TABLE "private"."api_route_capability_aliases" ENABLE ROW LEVEL SECURITY;
