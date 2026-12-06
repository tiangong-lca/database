#!/usr/bin/env python3
"""Verify docs/reference/dataset-table-schema-reference.md matches public table DDL."""

from __future__ import annotations

import argparse
import re
import sys
from dataclasses import dataclass
from pathlib import Path


REPO_ROOT = Path(__file__).resolve().parents[1]
DEFAULT_TABLES_DIR = (
    REPO_ROOT / "supabase" / "workspace" / "schemas" / "public" / "tables"
)
DEFAULT_DOC_PATH = (
    REPO_ROOT / "docs" / "reference" / "dataset-table-schema-reference.md"
)

REQUIRED_PITFALL_MARKERS = (
    "`search_text` is `text[]`",
    "`json` is `jsonb`, whereas `json_ordered` is `json`",
    "`extracted_md` (`text`)",
    "`embedding_ft` (`extensions.vector(1024)`)",
    "`status`",
    "`schema_name`",
    "`lciamethods.rule_verification`",
)


@dataclass(frozen=True)
class ColumnSpec:
    name: str
    pg_type: str
    nullable: bool
    default: str | None


@dataclass(frozen=True)
class TableSpec:
    name: str
    primary_key: tuple[str, ...]
    columns: tuple[ColumnSpec, ...]


def _unquote_identifiers(expr: str) -> str:
    return re.sub(r'"([^"]+)"', r"\1", expr).strip()


def _split_top_level_comma(block: str) -> list[str]:
    items: list[str] = []
    current: list[str] = []
    depth = 0
    in_single = False
    in_double = False
    i = 0
    while i < len(block):
        ch = block[i]
        nxt = block[i + 1] if i + 1 < len(block) else ""
        if ch == "'" and not in_double:
            if in_single and nxt == "'":
                current.append("''")
                i += 2
                continue
            in_single = not in_single
            current.append(ch)
            i += 1
            continue
        if ch == '"' and not in_single:
            if in_double and nxt == '"':
                current.append('""')
                i += 2
                continue
            in_double = not in_double
            current.append(ch)
            i += 1
            continue
        if not in_single and not in_double:
            if ch == "(":
                depth += 1
            elif ch == ")":
                depth -= 1
            elif ch == "," and depth == 0:
                entry = "".join(current).strip()
                if entry:
                    items.append(entry)
                current = []
                i += 1
                continue
        current.append(ch)
        i += 1
    tail = "".join(current).strip()
    if tail:
        items.append(tail)
    return items


def parse_table_sql(path: Path) -> TableSpec:
    text = path.read_text(encoding="utf-8")
    create_match = re.search(
        r'CREATE\s+TABLE\s+(?:IF\s+NOT\s+EXISTS\s+)?"public"\."(?P<name>[^"]+)"\s*\(',
        text,
        flags=re.IGNORECASE,
    )
    if not create_match:
        raise ValueError(f"Could not find CREATE TABLE public.* in {path}")
    table_name = create_match.group("name")

    start = create_match.end()
    depth = 1
    in_single = False
    in_double = False
    i = start
    while i < len(text) and depth > 0:
        ch = text[i]
        nxt = text[i + 1] if i + 1 < len(text) else ""
        if ch == "'" and not in_double:
            if in_single and nxt == "'":
                i += 2
                continue
            in_single = not in_single
        elif ch == '"' and not in_single:
            if in_double and nxt == '"':
                i += 2
                continue
            in_double = not in_double
        elif not in_single and not in_double:
            if ch == "(":
                depth += 1
            elif ch == ")":
                depth -= 1
        i += 1
    if depth != 0:
        raise ValueError(f"Unbalanced CREATE TABLE parentheses in {path}")
    body = text[start : i - 1]

    columns: list[ColumnSpec] = []
    inline_pk: tuple[str, ...] | None = None
    for entry in _split_top_level_comma(body):
        if re.match(r"^(?:CONSTRAINT\s+|CHECK\s*\(|UNIQUE\s*\(|FOREIGN\s+KEY)", entry, flags=re.IGNORECASE):
            continue
        pk_match = re.match(r"^PRIMARY\s+KEY\s*\((?P<cols>[^)]+)\)", entry, flags=re.IGNORECASE)
        if pk_match:
            inline_pk = tuple(
                _unquote_identifiers(col) for col in pk_match.group("cols").split(",")
            )
            continue
        col_match = re.match(r'^"(?P<col>[^"]+)"\s+(?P<rest>.+)$', entry, flags=re.DOTALL)
        if not col_match:
            raise ValueError(f"Unrecognized column definition in {path}: {entry!r}")
        col_name = col_match.group("col")
        rest = " ".join(col_match.group("rest").split())

        nullable = True
        not_null_match = re.search(r"\bNOT\s+NULL\b", rest, flags=re.IGNORECASE)
        if not_null_match:
            nullable = False
            rest = (rest[: not_null_match.start()] + " " + rest[not_null_match.end() :]).strip()

        default_val: str | None = None
        default_match = re.search(r"\bDEFAULT\s+(.+)$", rest, flags=re.IGNORECASE)
        if default_match:
            default_val = _unquote_identifiers(default_match.group(1))
            rest = rest[: default_match.start()].strip()

        pg_type = _unquote_identifiers(rest)
        columns.append(
            ColumnSpec(
                name=col_name,
                pg_type=pg_type,
                nullable=nullable,
                default=default_val,
            )
        )

    pk_alter = re.search(
        r'ADD\s+CONSTRAINT\s+"[^"]+"\s+PRIMARY\s+KEY\s*\((?P<cols>[^)]+)\)',
        text,
        flags=re.IGNORECASE,
    )
    if pk_alter:
        primary_key = tuple(
            _unquote_identifiers(col) for col in pk_alter.group("cols").split(",")
        )
    elif inline_pk is not None:
        primary_key = inline_pk
    else:
        raise ValueError(f"Could not find PRIMARY KEY for public.{table_name} in {path}")

    return TableSpec(
        name=table_name,
        primary_key=primary_key,
        columns=tuple(columns),
    )


def load_workspace_tables(tables_dir: Path) -> dict[str, TableSpec]:
    if not tables_dir.is_dir():
        raise ValueError(f"Public tables directory does not exist: {tables_dir}")
    table_files = sorted(tables_dir.glob("*/table.sql"))
    if not table_files:
        raise ValueError(f"No table.sql files found under {tables_dir}")
    tables: dict[str, TableSpec] = {}
    for table_file in table_files:
        spec = parse_table_sql(table_file)
        if spec.name in tables:
            raise ValueError(f"Duplicate table definition for public.{spec.name}")
        tables[spec.name] = spec
    return tables


def _strip_backticks(cell: str) -> str:
    value = cell.strip()
    if len(value) >= 2 and value[0] == "`" and value[-1] == "`":
        return value[1:-1]
    return value


def parse_reference_doc(doc_path: Path) -> tuple[dict[str, TableSpec], str]:
    text = doc_path.read_text(encoding="utf-8")
    heading_re = re.compile(r"^### `public\.(?P<name>[a-z0-9_]+)`\s*$", flags=re.MULTILINE)
    matches = list(heading_re.finditer(text))
    tables: dict[str, TableSpec] = {}

    for idx, match in enumerate(matches):
        name = match.group("name")
        if name in tables:
            raise ValueError(f"Duplicate section for public.{name} in {doc_path}")
        section_start = match.end()
        section_end = matches[idx + 1].start() if idx + 1 < len(matches) else len(text)
        section = text[section_start:section_end]

        pk_match = re.search(
            r"^- Primary Key:\s*`\((?P<cols>[^)]+)\)`\s*$",
            section,
            flags=re.MULTILINE,
        )
        if not pk_match:
            raise ValueError(f"Missing Primary Key declaration for public.{name} in {doc_path}")
        primary_key = tuple(col.strip() for col in pk_match.group("cols").split(",") if col.strip())

        lines = section.splitlines()
        columns: list[ColumnSpec] = []
        in_table = False
        for line in lines:
            stripped = line.strip()
            if stripped.startswith("| Column |"):
                in_table = True
                continue
            if not in_table:
                continue
            if not stripped.startswith("|"):
                if columns:
                    break
                continue
            if re.match(r"^\|(?:\s*-+\s*\|)+$", stripped):
                continue
            cells = [cell.strip() for cell in stripped.strip("|").split("|")]
            if len(cells) != 4:
                raise ValueError(
                    f"Malformed column row in public.{name} section of {doc_path}: {line!r}"
                )
            col_name = _strip_backticks(cells[0])
            pg_type = _strip_backticks(cells[1])
            nullable_token = _strip_backticks(cells[2])
            if nullable_token not in {"YES", "NO"}:
                raise ValueError(
                    f"Invalid Nullable value {nullable_token!r} for public.{name}.{col_name}"
                )
            raw_default = cells[3].strip()
            default_val = None if raw_default in {"—", "-", ""} else _strip_backticks(raw_default)
            columns.append(
                ColumnSpec(
                    name=col_name,
                    pg_type=pg_type,
                    nullable=(nullable_token == "YES"),
                    default=default_val,
                )
            )
        if not columns:
            raise ValueError(f"No columns parsed for public.{name} in {doc_path}")
        tables[name] = TableSpec(
            name=name,
            primary_key=primary_key,
            columns=tuple(columns),
        )

    return tables, text


def verify_dataset_schema_reference(
    tables_dir: Path = DEFAULT_TABLES_DIR,
    doc_path: Path = DEFAULT_DOC_PATH,
) -> list[str]:
    errors: list[str] = []
    expected = load_workspace_tables(tables_dir)
    actual, doc_text = parse_reference_doc(doc_path)

    expected_names = set(expected)
    actual_names = set(actual)
    for missing in sorted(expected_names - actual_names):
        errors.append(f"Missing table section in {doc_path}: public.{missing}")
    for extra in sorted(actual_names - expected_names):
        errors.append(f"Unexpected table section in {doc_path}: public.{extra}")

    for table_name in sorted(expected_names & actual_names):
        exp = expected[table_name]
        act = actual[table_name]
        if act.primary_key != exp.primary_key:
            errors.append(
                f"Primary key mismatch for public.{table_name}: "
                f"doc has {act.primary_key}, schema has {exp.primary_key}"
            )
        if act.columns != exp.columns:
            exp_by_name = {col.name: col for col in exp.columns}
            act_by_name = {col.name: col for col in act.columns}
            for missing_col in [c.name for c in exp.columns if c.name not in act_by_name]:
                errors.append(f"Missing column in doc for public.{table_name}: {missing_col}")
            for extra_col in [c.name for c in act.columns if c.name not in exp_by_name]:
                errors.append(f"Extra column in doc for public.{table_name}: {extra_col}")
            for col in exp.columns:
                if col.name in act_by_name and act_by_name[col.name] != col:
                    errors.append(
                        f"Column mismatch for public.{table_name}.{col.name}: "
                        f"doc={act_by_name[col.name]}, schema={col}"
                    )
            if set(exp_by_name) == set(act_by_name) and all(
                act_by_name[c.name] == c for c in exp.columns
            ):
                errors.append(
                    f"Column order mismatch for public.{table_name}: "
                    f"doc={[c.name for c in act.columns]}, schema={[c.name for c in exp.columns]}"
                )

    for marker in REQUIRED_PITFALL_MARKERS:
        if marker not in doc_text:
            errors.append(f"Missing required schema pitfall callout in {doc_path}: {marker}")

    return errors


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description=(
            "Verify docs/reference/dataset-table-schema-reference.md stays "
            "synchronized with supabase/workspace/schemas/public/tables/*/table.sql."
        )
    )
    parser.add_argument(
        "--tables-dir",
        type=Path,
        default=DEFAULT_TABLES_DIR,
        help="Directory containing generated public table DDL directories.",
    )
    parser.add_argument(
        "--doc",
        type=Path,
        default=DEFAULT_DOC_PATH,
        help="Path to the dataset table schema reference Markdown document.",
    )
    args = parser.parse_args(argv)

    try:
        errors = verify_dataset_schema_reference(
            tables_dir=args.tables_dir,
            doc_path=args.doc,
        )
    except ValueError as exc:
        print(f"FAIL: {exc}", file=sys.stderr)
        return 1

    if errors:
        for err in errors:
            print(f"FAIL: {err}", file=sys.stderr)
        return 1

    tables = load_workspace_tables(args.tables_dir)
    total_cols = sum(len(t.columns) for t in tables.values())
    print(
        f"PASS: {len(tables)} public core tables ({total_cols} columns) "
        f"synchronized with {args.doc.relative_to(REPO_ROOT) if args.doc.is_relative_to(REPO_ROOT) else args.doc}"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
