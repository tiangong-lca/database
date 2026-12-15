CREATE OR REPLACE TRIGGER "lca_result_correction_guard" BEFORE INSERT OR UPDATE ON "private"."lca_result_corrections" FOR EACH ROW EXECUTE FUNCTION "private"."guard_lca_result_correction"();
