from __future__ import annotations

import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

REPO_ROOT = Path(__file__).resolve().parents[1]
SCRIPTS_DIR = REPO_ROOT / "scripts"
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

from scripts import _db_workflow as wf
import study_advanced_test_support
import study_method_test_support
import study_review_test_support


class DbWorkflowRedactionTests(unittest.TestCase):
    def test_redact_db_url_masks_standard_postgres_uri_passwords(self) -> None:
        self.assertEqual(
            wf.redact_db_url("postgresql://postgres:s3cr3t@db.example.com:5432/postgres"),
            "postgresql://postgres:***@db.example.com:5432/postgres",
        )
        self.assertEqual(
            wf.redact_db_url("postgres://app_user:top-secret@host.internal/app?sslmode=require"),
            "postgres://app_user:***@host.internal/app?sslmode=require",
        )

    def test_redact_db_url_handles_special_chars_ipv6_and_query_password(self) -> None:
        self.assertEqual(
            wf.redact_db_url("postgresql://user:p@ss:w0rd@db.example.com:5432/postgres"),
            "postgresql://user:***@db.example.com:5432/postgres",
        )
        self.assertEqual(
            wf.redact_db_url("postgresql://user:p@ss:w#rd?x@db.example.com:5432/postgres"),
            "postgresql://user:***@db.example.com:5432/postgres",
        )
        self.assertEqual(
            wf.redact_db_url("postgresql://postgres:secret@[::1]:5432/postgres"),
            "postgresql://postgres:***@[::1]:5432/postgres",
        )
        self.assertEqual(
            wf.redact_db_url(
                "postgresql://db.example.com:5432/postgres?user=postgres&password=secret123&sslmode=require"
            ),
            "postgresql://db.example.com:5432/postgres?user=postgres&password=***&sslmode=require",
        )
        self.assertEqual(
            wf.redact_db_url("postgresql://:onlysecret@db.example.com:5432/postgres"),
            "postgresql://:***@db.example.com:5432/postgres",
        )

    def test_redact_db_url_preserves_passwordless_urls_and_masks_conninfo(self) -> None:
        self.assertEqual(
            wf.redact_db_url("postgresql://postgres@db.example.com:5432/postgres"),
            "postgresql://postgres@db.example.com:5432/postgres",
        )
        self.assertEqual(
            wf.redact_db_url("postgresql://db.example.com:5432/postgres?email=a@b.com"),
            "postgresql://db.example.com:5432/postgres?email=a@b.com",
        )
        self.assertEqual(
            wf.redact_db_url("host=db.example.com user=postgres password=mysecret dbname=postgres"),
            "host=db.example.com user=postgres password=*** dbname=postgres",
        )
        self.assertEqual(
            wf.redact_db_url("host=db.example.com user=postgres password='my secret pass' dbname=postgres"),
            "host=db.example.com user=postgres password=*** dbname=postgres",
        )
        self.assertEqual(
            wf.redact_db_url(r"host=db.example.com password='a\'b\\c' dbname=postgres"),
            "host=db.example.com password=*** dbname=postgres",
        )
        unclosed = "password='" + r"\&" * 500
        self.assertEqual(wf.redact_db_url(unclosed), "password=***")

    def test_redact_command_args_handles_flag_forms_and_embedded_uris(self) -> None:
        secret = "SuperSecret!123"
        cmd = [
            "supabase",
            "db",
            "dump",
            "--db-url",
            f"postgresql://postgres:{secret}@db.example.com:5432/postgres",
            f"--database-url=postgres://reader:{secret}@replica.example.com:5432/postgres",
            f"DSN=postgresql://other:{secret}@other.example.com/db",
        ]
        redacted = wf.redact_command_args(cmd)
        joined = " ".join(redacted)
        self.assertNotIn(secret, joined)
        self.assertEqual(
            redacted[4],
            "postgresql://postgres:***@db.example.com:5432/postgres",
        )
        self.assertEqual(
            redacted[5],
            "--database-url=postgres://reader:***@replica.example.com:5432/postgres",
        )
        self.assertEqual(
            redacted[6],
            "DSN=postgresql://other:***@other.example.com/db",
        )

    def test_run_command_redacts_password_in_runtime_error(self) -> None:
        secret = "DoNotLeakThisPassword"
        cmd = [
            "supabase",
            "db",
            "dump",
            "--db-url",
            f"postgresql://postgres:{secret}@db.example.com:5432/postgres",
        ]
        failed = subprocess.CompletedProcess(args=cmd, returncode=2)
        with mock.patch.object(wf.subprocess, "run", return_value=failed):
            with self.assertRaises(RuntimeError) as ctx:
                wf.run_command(cmd)

        message = str(ctx.exception)
        self.assertIn("exit code 2", message)
        self.assertNotIn(secret, message)
        self.assertIn("postgresql://postgres:***@db.example.com:5432/postgres", message)

    def test_export_remote_schema_failure_redacts_password_and_cleans_temp_file(self) -> None:
        secret = "ExportFailureSecret99"
        with tempfile.TemporaryDirectory() as tmpdir:
            schema_file = Path(tmpdir) / "remote_schema.sql"
            temp_file = schema_file.with_name("remote_schema.tmp.sql")

            def fake_run(cmd: list[str], cwd: Path) -> subprocess.CompletedProcess:
                temp_file.write_text("-- partial dump\n", encoding="utf-8")
                return subprocess.CompletedProcess(args=cmd, returncode=1)

            with (
                mock.patch.object(wf, "resolve_supabase_cli_command", return_value=["supabase"]),
                mock.patch.object(wf.subprocess, "run", side_effect=fake_run),
            ):
                with self.assertRaises(RuntimeError) as ctx:
                    wf.export_remote_schema(
                        "dev",
                        db_url=f"postgresql://postgres:{secret}@db.example.com:5432/postgres",
                        schema_file=schema_file,
                        schemas=["public", "util"],
                    )

            self.assertNotIn(secret, str(ctx.exception))
            self.assertIn("postgresql://postgres:***@db.example.com:5432/postgres", str(ctx.exception))
            self.assertFalse(temp_file.exists())
            self.assertFalse(schema_file.exists())


class DbWorkflowHelperTests(unittest.TestCase):
    def test_validate_environment_and_naming_helpers(self) -> None:
        for env in ("dev", "main", "local"):
            wf.validate_environment(env)
        with self.assertRaises(RuntimeError):
            wf.validate_environment("staging")

        self.assertEqual(wf.safe_name('  "My/Func:Name"  '), "My_Func_Name")
        self.assertEqual(wf.safe_name("   ...  "), "unnamed")
        self.assertEqual(wf.migration_slug("Guard Cron & Embeddings!"), "guard_cron_embeddings")
        self.assertEqual(wf.migration_slug("!!!"), "change")
        self.assertEqual(wf.resolve_schema_list(None), ["public"])
        self.assertEqual(wf.resolve_schema_list("util"), ["util"])
        self.assertEqual(wf.resolve_schema_list(["public", "api"]), ["public", "api"])

    def test_read_env_value_and_resolve_db_url(self) -> None:
        with tempfile.TemporaryDirectory() as tmpdir:
            root = Path(tmpdir)
            env_file = root / ".env.supabase.dev.local"
            env_file.write_text(
                'SUPABASE_DB_URL="postgresql://postgres:pw@db.example.com:5432/postgres"\n'
                "OTHER_KEY='quoted_value'\n"
                "PLAIN_KEY=plain_value\n",
                encoding="utf-8",
            )
            self.assertEqual(
                wf.read_env_value(env_file, "SUPABASE_DB_URL"),
                "postgresql://postgres:pw@db.example.com:5432/postgres",
            )
            self.assertEqual(wf.read_env_value(env_file, "OTHER_KEY"), "quoted_value")
            self.assertEqual(wf.read_env_value(env_file, "PLAIN_KEY"), "plain_value")
            with self.assertRaises(RuntimeError):
                wf.read_env_value(env_file, "MISSING_KEY")

            with mock.patch.object(wf, "repo_root", return_value=root):
                self.assertEqual(
                    wf.resolve_db_url("dev", None),
                    "postgresql://postgres:pw@db.example.com:5432/postgres",
                )
                self.assertEqual(
                    wf.resolve_db_url("dev", "postgresql://override"),
                    "postgresql://override",
                )
                with self.assertRaises(RuntimeError):
                    wf.resolve_db_url("main", None)

    def test_remove_dir_safe_refuses_path_outside_repo_root(self) -> None:
        with tempfile.TemporaryDirectory() as tmpdir:
            outside = Path(tmpdir) / "outside"
            outside.mkdir()
            with self.assertRaises(RuntimeError):
                wf.remove_dir_safe(outside)
            self.assertTrue(outside.exists())

    def test_split_sql_statements_and_statement_destinations(self) -> None:
        sql_text = """
\\restrict abc123
-- leading comment
SET statement_timeout = 0;
CREATE OR REPLACE FUNCTION "util"."sample_fn"() RETURNS void
LANGUAGE plpgsql AS $$
begin
  perform 'a;b';
end;
$$;
CREATE TABLE "public"."flows" (id uuid);
CREATE POLICY "read_all" ON "public"."flows" FOR SELECT USING (true);
CREATE TRIGGER "sync_flow" AFTER INSERT ON "public"."flows" FOR EACH ROW EXECUTE FUNCTION "util"."sample_fn"();
CREATE INDEX "flows_id_idx" ON "public"."flows" (id);
\\unrestrict abc123
"""
        statements = wf.split_sql_statements(sql_text)
        self.assertEqual(len(statements), 6)
        destinations = [wf.statement_destinations(stmt)[0].as_posix() for stmt in statements]
        self.assertEqual(
            destinations,
            [
                "global/preamble.sql",
                "schemas/util/functions/sample_fn/definition.sql",
                "schemas/public/tables/flows/table.sql",
                "schemas/public/tables/flows/policies/read_all.sql",
                "schemas/public/tables/flows/triggers/sync_flow.sql",
                "schemas/public/tables/flows/indexes/flows_id_idx.sql",
            ],
        )

    def test_model_metadata_parses_supported_paths_and_rejects_unknown(self) -> None:
        self.assertEqual(
            wf.model_metadata(Path("util/functions/process_embeddings/definition.sql")),
            {"kind": "function", "schema": "util", "name": "process_embeddings"},
        )
        self.assertEqual(
            wf.model_metadata(Path("public/tables/processes/policies/read.sql")),
            {"kind": "policy", "schema": "public", "table": "processes", "name": "read"},
        )
        with self.assertRaises(RuntimeError):
            wf.model_metadata(Path("public/unknown/file.sql"))


class StudyTestSupportWrapperTests(unittest.TestCase):
    def test_study_support_wrappers_preserve_project_contracts(self) -> None:
        self.assertEqual(study_review_test_support.CONTAINER, "supabase_db_study906")
        self.assertEqual(study_advanced_test_support.CONTAINER, "supabase_db_study909")
        self.assertEqual(study_method_test_support.CONTAINER, "supabase_db_study912")

        self.assertEqual(
            study_review_test_support.request("op.read")["schemaVersion"],
            "lca.study-api.v4",
        )
        self.assertEqual(
            study_advanced_test_support.request("op.read")["schemaVersion"],
            "lca.study-api.v5",
        )
        self.assertEqual(
            study_method_test_support.request("op.read")["schemaVersion"],
            "lca.study-api.v6",
        )
        self.assertIn("supabase_db_study906", study_review_test_support.command())
        self.assertIn("supabase_db_study909", study_advanced_test_support.command())
        self.assertIn("supabase_db_study912", study_method_test_support.command())
        self.assertEqual(
            study_review_test_support.quote("it's"),
            "'it''s'",
        )
        self.assertIn(
            "api.cmd_study_review_v1(",
            study_review_test_support.call({"operation": "test"}, write=True),
        )
        self.assertIn(
            "api.qry_study_review_v1(",
            study_review_test_support.call({"operation": "test"}, write=False),
        )


if __name__ == "__main__":
    unittest.main()
