#!/usr/bin/env python3
"""Unit tests for scripts/check_dataset_schema_reference.py."""

from __future__ import annotations

import shutil
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from check_dataset_schema_reference import (
    DEFAULT_DOC_PATH,
    DEFAULT_TABLES_DIR,
    verify_dataset_schema_reference,
)


class DatasetSchemaReferenceCheckTest(unittest.TestCase):
    def test_checked_in_reference_matches_public_workspace_tables(self) -> None:
        errors = verify_dataset_schema_reference(DEFAULT_TABLES_DIR, DEFAULT_DOC_PATH)
        self.assertEqual(errors, [])

    def _copy_fixture(self, tmpdir: str) -> tuple[Path, Path]:
        root = Path(tmpdir)
        tables_copy = root / "tables"
        shutil.copytree(DEFAULT_TABLES_DIR, tables_copy)
        doc_copy = root / "dataset-table-schema-reference.md"
        shutil.copy2(DEFAULT_DOC_PATH, doc_copy)
        return tables_copy, doc_copy

    def test_detects_column_type_drift(self) -> None:
        with tempfile.TemporaryDirectory() as tmpdir:
            tables_copy, doc_copy = self._copy_fixture(tmpdir)
            original = doc_copy.read_text(encoding="utf-8")
            mutated = original.replace(
                "| `search_text` | `text[]` | `YES` | — |",
                "| `search_text` | `text` | `YES` | — |",
                1,
            )
            self.assertNotEqual(original, mutated)
            doc_copy.write_text(mutated, encoding="utf-8")
            errors = verify_dataset_schema_reference(tables_copy, doc_copy)
            self.assertTrue(any("search_text" in err for err in errors), errors)

    def test_detects_missing_column_in_doc(self) -> None:
        with tempfile.TemporaryDirectory() as tmpdir:
            tables_copy, doc_copy = self._copy_fixture(tmpdir)
            table_sql = tables_copy / "lciamethods" / "table.sql"
            sql_text = table_sql.read_text(encoding="utf-8")
            mutated = sql_text.replace(
                '    "modified_at" timestamp with time zone DEFAULT "now"()\n',
                '    "modified_at" timestamp with time zone DEFAULT "now"(),\n'
                '    "extra_col" "text"\n',
                1,
            )
            table_sql.write_text(mutated, encoding="utf-8")
            errors = verify_dataset_schema_reference(tables_copy, doc_copy)
            self.assertTrue(any("extra_col" in err for err in errors), errors)

    def test_detects_primary_key_drift(self) -> None:
        with tempfile.TemporaryDirectory() as tmpdir:
            tables_copy, doc_copy = self._copy_fixture(tmpdir)
            doc_text = doc_copy.read_text(encoding="utf-8")
            mutated = doc_text.replace(
                "### `public.ilcd`\n\n- Primary Key: `(id)`",
                "### `public.ilcd`\n\n- Primary Key: `(id, version)`",
                1,
            )
            doc_copy.write_text(mutated, encoding="utf-8")
            errors = verify_dataset_schema_reference(tables_copy, doc_copy)
            self.assertTrue(any("Primary key mismatch for public.ilcd" in err for err in errors), errors)

    def test_detects_new_undocumented_public_table(self) -> None:
        with tempfile.TemporaryDirectory() as tmpdir:
            tables_copy, doc_copy = self._copy_fixture(tmpdir)
            new_table_dir = tables_copy / "rogue_table"
            new_table_dir.mkdir()
            (new_table_dir / "table.sql").write_text(
                'CREATE TABLE IF NOT EXISTS "public"."rogue_table" (\n'
                '    "id" "uuid" NOT NULL\n'
                ');\n'
                'ALTER TABLE ONLY "public"."rogue_table"\n'
                '    ADD CONSTRAINT "rogue_table_pkey" PRIMARY KEY ("id");\n',
                encoding="utf-8",
            )
            errors = verify_dataset_schema_reference(tables_copy, doc_copy)
            self.assertTrue(any("public.rogue_table" in err for err in errors), errors)

    def test_detects_missing_pitfall_callout(self) -> None:
        with tempfile.TemporaryDirectory() as tmpdir:
            tables_copy, doc_copy = self._copy_fixture(tmpdir)
            doc_text = doc_copy.read_text(encoding="utf-8")
            mutated = doc_text.replace("`lciamethods.rule_verification`", "`removed`")
            doc_copy.write_text(mutated, encoding="utf-8")
            errors = verify_dataset_schema_reference(tables_copy, doc_copy)
            self.assertTrue(
                any("lciamethods.rule_verification" in err for err in errors),
                errors,
            )


if __name__ == "__main__":
    unittest.main()
