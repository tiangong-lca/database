---
title: Dataset Table Schema Reference
docType: reference
scope: repo
status: active
authoritative: true
owner: database-engine
language: en
whenToUse:
  - when writing SQL, RPCs, queries, migrations, or tests against public dataset tables
  - when verifying exact column names, PostgreSQL types, defaults, or primary keys of the nine public core entity tables
  - when checking whether a column exists or requires explicit casting before writing queries
whenToUpdate:
  - when any column, PostgreSQL type, nullability, default, or primary key changes in supabase/workspace/schemas/public/tables/*/table.sql
  - when public core entity table membership changes
checkPaths:
  - docs/reference/dataset-table-schema-reference.md
  - supabase/workspace/schemas/public/tables/*/table.sql
  - scripts/check_dataset_schema_reference.py
  - scripts/test_check_dataset_schema_reference.py
lastReviewedAt: 2026-12-07
lastReviewedCommit: c8c5d182d1b4aa8932817b27fb066d7df44cba0b
lastReviewedNote: "Database #1040 revoked INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, and TRIGGER from anon/authenticated across all 9 public core tables; table columns, PostgreSQL types, defaults, and primary keys are unchanged and verified by check_dataset_schema_reference.py."
related:
  - ../../AGENTS.md
  - ../../.docpact/config.yaml
  - ../agents/repo-architecture.md
  - ../agents/repo-validation.md
---

# Dataset Table Schema Reference

Authoritative column, type, nullability, default, and primary-key reference for all nine `public` core entity tables, derived directly from `supabase/workspace/schemas/public/tables/*/table.sql`.

Run the drift check whenever a migration modifies any `public` table:

```bash
python3 scripts/check_dataset_schema_reference.py
```

## Critical Type and Schema Pitfalls

Check these facts before writing SQL or client queries against `public.*`:

- `search_text` is `text[]` (a PostgreSQL text array, **NOT** `text`). Use PGroonga array operators (`&@~|`) or `unnest(...)` / `array_to_string(...)`; do not compare `search_text` directly to a scalar `text` value with `LIKE` or `ILIKE`.
- `json` is `jsonb`, whereas `json_ordered` is `json`. They are **NOT** equal without an explicit cast (`json_ordered::jsonb = json`), because PostgreSQL defines no `=` operator on the `json` type (`json` preserves raw key order and whitespace, while `jsonb` is binary-decomposed and indexable).
- `extracted_md` (`text`) and `embedding_ft` (`extensions.vector(1024)`) exist on the seven derivative-enabled dataset tables (`processes`, `flows`, `contacts`, `sources`, `unitgroups`, `flowproperties`, `lifecyclemodels`), and do **NOT** exist on `lciamethods` or `ilcd`.
- Commonly confused **non-existent columns** (never reference these on `public` tables):
  - `status` — does **NOT** exist on any `public` dataset table (lifecycle state is `state_code integer`).
  - `schema_name` — does **NOT** exist on any `public` dataset table (it exists only on operational queue/audit tables such as `util.pending_embedding_jobs`).
  - `lciamethods.rule_verification` — does **NOT** exist on `public.lciamethods` (`rule_verification boolean` exists only on the seven ILCD authoring tables `processes`, `flows`, `contacts`, `sources`, `unitgroups`, `flowproperties`, `lifecyclemodels`).
  - `lifecyclemodels.review_id` — does **NOT** exist on `public.lifecyclemodels` (and `lifecyclemodels` has `json_tg jsonb`, which the other tables lack).
  - `ilcd.version` and `ilcd.state_code` — do **NOT** exist on `public.ilcd` (its primary key is single-column `(id)`).

## Core Entity Tables

### `public.processes`

- Primary Key: `(id, version)`

| Column | PostgreSQL Type | Nullable | Default |
| --- | --- | --- | --- |
| `id` | `uuid` | `NO` | — |
| `json` | `jsonb` | `YES` | — |
| `created_at` | `timestamp with time zone` | `YES` | `now()` |
| `json_ordered` | `json` | `YES` | — |
| `user_id` | `uuid` | `YES` | `auth.uid()` |
| `state_code` | `integer` | `YES` | `0` |
| `version` | `character(9)` | `NO` | — |
| `modified_at` | `timestamp with time zone` | `YES` | `now()` |
| `team_id` | `uuid` | `YES` | — |
| `review_id` | `uuid` | `YES` | — |
| `rule_verification` | `boolean` | `YES` | — |
| `reviews` | `jsonb` | `YES` | — |
| `model_id` | `uuid` | `YES` | — |
| `embedding_ft_at` | `timestamp with time zone` | `YES` | — |
| `embedding_ft` | `extensions.vector(1024)` | `YES` | — |
| `extracted_md` | `text` | `YES` | — |
| `search_text` | `text[]` | `YES` | — |
| `model_version` | `character(9)` | `YES` | — |

### `public.flows`

- Primary Key: `(id, version)`

| Column | PostgreSQL Type | Nullable | Default |
| --- | --- | --- | --- |
| `id` | `uuid` | `NO` | — |
| `json` | `jsonb` | `YES` | — |
| `created_at` | `timestamp with time zone` | `YES` | `now()` |
| `json_ordered` | `json` | `YES` | — |
| `user_id` | `uuid` | `YES` | `auth.uid()` |
| `state_code` | `integer` | `YES` | `0` |
| `version` | `character(9)` | `NO` | — |
| `modified_at` | `timestamp with time zone` | `YES` | `now()` |
| `team_id` | `uuid` | `YES` | — |
| `review_id` | `uuid` | `YES` | — |
| `rule_verification` | `boolean` | `YES` | — |
| `reviews` | `jsonb` | `YES` | — |
| `embedding_ft_at` | `timestamp with time zone` | `YES` | — |
| `extracted_md` | `text` | `YES` | — |
| `embedding_ft` | `extensions.vector(1024)` | `YES` | — |
| `search_text` | `text[]` | `YES` | — |

### `public.contacts`

- Primary Key: `(id, version)`

| Column | PostgreSQL Type | Nullable | Default |
| --- | --- | --- | --- |
| `id` | `uuid` | `NO` | — |
| `json` | `jsonb` | `YES` | — |
| `created_at` | `timestamp with time zone` | `YES` | `now()` |
| `json_ordered` | `json` | `YES` | — |
| `user_id` | `uuid` | `YES` | `auth.uid()` |
| `state_code` | `integer` | `YES` | `0` |
| `version` | `character(9)` | `NO` | — |
| `modified_at` | `timestamp with time zone` | `YES` | `now()` |
| `team_id` | `uuid` | `YES` | — |
| `review_id` | `uuid` | `YES` | — |
| `rule_verification` | `boolean` | `YES` | — |
| `reviews` | `jsonb` | `YES` | — |
| `extracted_md` | `text` | `YES` | — |
| `embedding_ft_at` | `timestamp with time zone` | `YES` | — |
| `embedding_ft` | `extensions.vector(1024)` | `YES` | — |
| `search_text` | `text[]` | `YES` | — |

### `public.sources`

- Primary Key: `(id, version)`

| Column | PostgreSQL Type | Nullable | Default |
| --- | --- | --- | --- |
| `id` | `uuid` | `NO` | — |
| `json` | `jsonb` | `YES` | — |
| `created_at` | `timestamp with time zone` | `YES` | `now()` |
| `json_ordered` | `json` | `YES` | — |
| `user_id` | `uuid` | `YES` | `auth.uid()` |
| `state_code` | `integer` | `YES` | `0` |
| `version` | `character(9)` | `NO` | — |
| `modified_at` | `timestamp with time zone` | `YES` | `now()` |
| `team_id` | `uuid` | `YES` | — |
| `review_id` | `uuid` | `YES` | — |
| `rule_verification` | `boolean` | `YES` | — |
| `reviews` | `jsonb` | `YES` | — |
| `extracted_md` | `text` | `YES` | — |
| `embedding_ft_at` | `timestamp with time zone` | `YES` | — |
| `embedding_ft` | `extensions.vector(1024)` | `YES` | — |
| `search_text` | `text[]` | `YES` | — |

### `public.unitgroups`

- Primary Key: `(id, version)`

| Column | PostgreSQL Type | Nullable | Default |
| --- | --- | --- | --- |
| `id` | `uuid` | `NO` | — |
| `json` | `jsonb` | `YES` | — |
| `created_at` | `timestamp with time zone` | `YES` | `now()` |
| `json_ordered` | `json` | `YES` | — |
| `user_id` | `uuid` | `YES` | `auth.uid()` |
| `state_code` | `integer` | `YES` | `0` |
| `version` | `character(9)` | `NO` | — |
| `modified_at` | `timestamp with time zone` | `YES` | `now()` |
| `team_id` | `uuid` | `YES` | — |
| `review_id` | `uuid` | `YES` | — |
| `rule_verification` | `boolean` | `YES` | — |
| `reviews` | `jsonb` | `YES` | — |
| `extracted_md` | `text` | `YES` | — |
| `embedding_ft_at` | `timestamp with time zone` | `YES` | — |
| `embedding_ft` | `extensions.vector(1024)` | `YES` | — |
| `search_text` | `text[]` | `YES` | — |

### `public.flowproperties`

- Primary Key: `(id, version)`

| Column | PostgreSQL Type | Nullable | Default |
| --- | --- | --- | --- |
| `id` | `uuid` | `NO` | — |
| `json` | `jsonb` | `YES` | — |
| `created_at` | `timestamp with time zone` | `YES` | `now()` |
| `json_ordered` | `json` | `YES` | — |
| `user_id` | `uuid` | `YES` | `auth.uid()` |
| `state_code` | `integer` | `YES` | `0` |
| `version` | `character(9)` | `NO` | — |
| `modified_at` | `timestamp with time zone` | `YES` | `now()` |
| `team_id` | `uuid` | `YES` | — |
| `review_id` | `uuid` | `YES` | — |
| `rule_verification` | `boolean` | `YES` | — |
| `reviews` | `jsonb` | `YES` | — |
| `extracted_md` | `text` | `YES` | — |
| `embedding_ft_at` | `timestamp with time zone` | `YES` | — |
| `embedding_ft` | `extensions.vector(1024)` | `YES` | — |
| `search_text` | `text[]` | `YES` | — |

### `public.lifecyclemodels`

- Primary Key: `(id, version)`

| Column | PostgreSQL Type | Nullable | Default |
| --- | --- | --- | --- |
| `id` | `uuid` | `NO` | — |
| `json` | `jsonb` | `YES` | — |
| `created_at` | `timestamp(6) with time zone` | `YES` | `now()` |
| `json_ordered` | `json` | `YES` | — |
| `user_id` | `uuid` | `YES` | `auth.uid()` |
| `state_code` | `integer` | `YES` | `0` |
| `version` | `character(9)` | `NO` | — |
| `json_tg` | `jsonb` | `YES` | — |
| `modified_at` | `timestamp with time zone` | `YES` | `now()` |
| `team_id` | `uuid` | `YES` | — |
| `rule_verification` | `boolean` | `YES` | — |
| `reviews` | `jsonb` | `YES` | — |
| `extracted_md` | `text` | `YES` | — |
| `embedding_ft_at` | `timestamp with time zone` | `YES` | — |
| `embedding_ft` | `extensions.vector(1024)` | `YES` | — |
| `search_text` | `text[]` | `YES` | — |

### `public.lciamethods`

- Primary Key: `(id, version)`

| Column | PostgreSQL Type | Nullable | Default |
| --- | --- | --- | --- |
| `id` | `uuid` | `NO` | — |
| `json` | `jsonb` | `YES` | — |
| `created_at` | `timestamp(6) with time zone` | `YES` | `now()` |
| `json_ordered` | `json` | `YES` | — |
| `user_id` | `uuid` | `YES` | `auth.uid()` |
| `state_code` | `integer` | `YES` | `0` |
| `version` | `character(9)` | `NO` | — |
| `modified_at` | `timestamp with time zone` | `YES` | `now()` |

### `public.ilcd`

- Primary Key: `(id)`

| Column | PostgreSQL Type | Nullable | Default |
| --- | --- | --- | --- |
| `id` | `uuid` | `NO` | `gen_random_uuid()` |
| `file_name` | `character varying(255)` | `YES` | — |
| `json` | `jsonb` | `YES` | — |
| `created_at` | `timestamp(6) with time zone` | `YES` | `now()` |
| `json_ordered` | `json` | `YES` | — |
| `user_id` | `uuid` | `YES` | `auth.uid()` |
| `modified_at` | `timestamp with time zone` | `YES` | `now()` |
