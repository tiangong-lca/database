CREATE TABLE IF NOT EXISTS "private"."lca_result_corrections" (
    "original_id" "uuid" NOT NULL,
    "replacement_id" "uuid" NOT NULL,
    "original_worker_job_id" "uuid" NOT NULL,
    "original_job_id" "uuid" NOT NULL,
    "pair_sha256" "text" NOT NULL,
    CONSTRAINT "lca_result_corrections_check" CHECK (("original_id" <> "replacement_id")),
    CONSTRAINT "lca_result_corrections_pair_sha256_check" CHECK (("pair_sha256" ~ '^[0-9a-f]{64}$'::"text"))
);

ALTER TABLE "private"."lca_result_corrections" OWNER TO "postgres";

ALTER TABLE ONLY "private"."lca_result_corrections"
    ADD CONSTRAINT "lca_result_corrections_original_job_id_key" UNIQUE ("original_job_id");

ALTER TABLE ONLY "private"."lca_result_corrections"
    ADD CONSTRAINT "lca_result_corrections_original_worker_job_id_key" UNIQUE ("original_worker_job_id");

ALTER TABLE ONLY "private"."lca_result_corrections"
    ADD CONSTRAINT "lca_result_corrections_pkey" PRIMARY KEY ("original_id");

ALTER TABLE ONLY "private"."lca_result_corrections"
    ADD CONSTRAINT "lca_result_corrections_replacement_id_key" UNIQUE ("replacement_id");

ALTER TABLE ONLY "private"."lca_result_corrections"
    ADD CONSTRAINT "lca_result_corrections_original_id_fkey" FOREIGN KEY ("original_id") REFERENCES "private"."lca_results"("id") ON DELETE RESTRICT;

ALTER TABLE ONLY "private"."lca_result_corrections"
    ADD CONSTRAINT "lca_result_corrections_replacement_id_fkey" FOREIGN KEY ("replacement_id") REFERENCES "private"."lca_results"("id") ON DELETE RESTRICT;

ALTER TABLE "private"."lca_result_corrections" ENABLE ROW LEVEL SECURITY;
