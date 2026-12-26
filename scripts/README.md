---
title: Scripts
docType: guide
scope: repo
status: active
authoritative: false
owner: database-engine
language: en
whenToUse:
  - when the task touches schema-workspace helper scripts
  - when you need the supported command surface for workspace refresh or migration generation
whenToUpdate:
  - when script entrypoints, supported source shapes, or workspace refresh behavior changes
checkPaths:
  - scripts/README.md
  - scripts/**
  - supabase/workspace/**
  - docs/agents/repo-architecture.md
  - .githooks/pre-push
  - scripts/docpact
  - scripts/docpact-gate.sh
  - scripts/install-git-hooks.sh
lastReviewedAt: 2026-12-26
lastReviewedCommit: 0afec647cb28a85a92f610e2b574f2751fab1c1a
lastReviewedNote: "Database #1081 optimizes non-Open-Data catalog, UUID-mention, display-list, PGroonga lexical, and Hybrid RPC reads with 3 user_id latest-version covering indexes, exact executor privilege restoration, PGroonga score-boundary preservation, registered pgTAP suite, and refreshed schema workspace; existing RPC signatures, security modes, and branch policy remain unchanged."
related:
  - ../AGENTS.md
  - ../.docpact/config.yaml
  - ../docs/agents/repo-architecture.md
  - ../docs/agents/repo-validation.md
  - README.zh-CN.md
---

# Scripts

This directory contains the command-line helpers used for remote schema export, workspace refresh, change-copying, migration generation, and controlled data migrations.

`check_dataset_schema_reference.py` (tested by `test_check_dataset_schema_reference.py`) parses `supabase/workspace/schemas/public/tables/*/table.sql` offline and fails closed if `docs/reference/dataset-table-schema-reference.md` drifts on any public table, column, PostgreSQL type, nullability, default, primary key, or required pitfall callout.

`render_calculation_admission_proof.py upgrade|transactions --output <new-sql>`
expands the checked-in calculation-admission SQL's sibling includes into one
container-runnable proof without connecting to a database. Existing output paths
are refused. The validation guide owns predecessor, isolation and reset rules.

Database #785's `benchmark_advisor_invoker_paths.py` and
`benchmark_advisor_navigation_indexes.py` accept only the explicitly reused
`workspace-1701` / `supabase_db_database-engine-777-pg1711` local17.11 stack and
new evidence paths. They keep synthetic fixtures in rollback transactions,
alternate predecessor/candidate samples, preserve natural plans and verify
cleanup. Invoker proof includes ordinary-schema hostile canaries and real Alias
applications; Navigation proof includes full JSON/cursors plus storage/write
cost. These are local qualification profiles, not hosted performance evidence.

`check_advisor_dispositions.py` validates the public exact-object source contract.
Its optional `--snapshot <private-cli-advisor.json>` checks baseline correspondence
without printing or copying live operating values. Release/source decisions and
future review conditions live in `supabase/tests/fixtures/20261006_advisor_dispositions.json`;
actual deployment/hosted qualification state remains in Issue/PR receipts.


`benchmark_portal_display_scope.py` qualifies the #807 private scope bridge and
bounded summary against their exact predecessor on 140,000 synthetic versions.
It requires the named task-owned empty local stack, accepts `--samples` (1–5)
and a new `--report` path, alternates baseline/candidate order and rolls back all
fixtures and DDL. See the repo validation guide for the complete proof boundary.

`benchmark_portal_lexical_keys.py` and `test_portal_lexical_upgrade.py` qualify
Database #925 on its explicitly owned `portal-query-925-pg1711` local stack.
They accept an exact `--base-ref` and new evidence paths; run them serially and
reset between volume and writer profiles. The validation guide owns the proof
boundary and separates local receipts from actual hosted recovery.
The optional `--compare-validation` profile counts actual catalog-guard calls
using local PG17 transaction statistics and adds filtered/sorted/predecessor-cursor
Search cases. `check_portal_read_failure_diagnostics.py --log <captured-suite-log>`
checks actual exception-log JSON against closed values and complete privacy-canary
coverage; the CI local-contract job runs it after the diagnostic SQL suite.
`--compare-filtered-search` adds broad filtered public API shapes and counts
full card-facts calls against the page boundary. The upgrade harness accepts
the same flag to cover all filter families and predecessor cursors.

`--compare-filter-scope` compares selective/broad native filters across Search,
Facets and navigation. It restores the predecessor key reader and removes the
new closed bridge for baseline measurements, then reinstates its exact grants.
The upgrade harness also checks exact native key sets across current/legacy
scopes. See the validation guide for the unchanged latency and isolation gates.

## Layout

Durable helper entry points remain at the top level of this directory.
One-off or dated data remediation runners live under:

- `scripts/data_migrations/<topic>_<yyyymm>/`

Those runners should keep their own `README.md` with dry-run, apply, and validation examples.
Local migration outputs and audit JSONL files should be written under `_artifacts/`, which is intentionally ignored by Git.

## Script List

### `check_correction_readers.sql`

Use an existing connection profile for the independently identified database in display mode.
Verify the actual migration creator, the exact `20261214070500` migration and the complete site reader inventory first.
For each additional role run the check in a fresh session before promotion. Repeat with `phase=after`
on the migrated isolated candidate and after any separately authorized rollout.

```sh
psql -X -v ON_ERROR_STOP=1 -v phase=before -v creator="$MIGRATION_CREATOR" -v reader="$SITE_READER" -f scripts/check_correction_readers.sql
```

Both phases include the four standard application roles, the specified reader and their reachable roles.
The first projects SELECT from global and private defaults after the reviewed revokes.
The second checks actual table and column access, ownership, RLS and policies.
Either refuses unexpected read privileges even without schema usage or an allowing policy.
A role with BYPASSRLS alone need not have SELECT. No result data, grants or settings are changed.
A pass covers this catalog snapshot only. It cannot establish future DDL safety, reader inventory
completeness, mediated access through functions or views, or operational approval.
Stop on refusal or drift and follow the [verification procedure](../docs/agents/repo-validation.md#correction-reader-verification).

### `check_review_content_guards.sql`

Run `psql -X -v ON_ERROR_STOP=1 -f scripts/check_review_content_guards.sql` in a fresh session with the intended database selected through the existing credential profile. The script opens a read-only transaction, inspects catalogs and rolls back. It reads no dataset rows. Only the ordinary session and expected seven unrestricted row-level BEFORE UPDATE triggers, bound to the reviewed function, pass. A failed check identifies the relation and reason. Preserve the output and investigate drift separately. The script changes no guard, permission or Portal setting.

### `test_search_request_identity_http.py`

Runs real Auth/PostgREST search-identity regressions only against an explicitly
owned local Database #777 stack. The workdir config, project ID, loopback API
port and Kong container must agree. It verifies anonymous/outsider denial,
owner/team/public reads and immediate team-membership revocation, then signs out
and removes its synthetic identities and fixtures with a zero-residue check.
Credentials and raw HTTP bodies are never printed.
Environment proxies are disabled. If session revocation or identity ownership
cannot be verified, the harness retains the affected actor and reports an
incomplete cleanup receipt instead of claiming zero residuals.

```bash
python3 scripts/test_search_request_identity_http.py \
  --workdir <absolute-isolated-workdir> --task-owned-local-stack \
  --supabase-cli <repository-pinned-supabase-executable>
```

The harness admits `database-engine-advisor-777` or `database-engine-777-*`
project IDs. It does not reset a database and cannot target a hosted project or
the shared `database-engine` stack. Run the SQL request-identity suite separately.

### `test_release_manifest_drift.py`

Runs 23 rollback-only pgTAP assertions against the real forward release-manifest
migration and frozen predecessors. It checks both known vectors, zero-write replay,
the four-row legacy repair, exact identity/ACL refusal and unchanged client grants.
It accepts only an explicitly selected task-owned local Database container.

```bash
python3 scripts/test_release_manifest_drift.py --local-container <isolated-container>
```

### `test_oauth_release_migration_guard.py`

Runs seven pgTAP assertions against the actual committed CLI release migration DO block,
loaded on the client. It proves canonical replay and refuses missing, duplicate or balanced
missing-plus-duplicate semantic routine identities. Every fixture edit, optional pgTAP
extension creation and replay stays inside one transaction that rolls back.

```bash
python3 scripts/test_oauth_release_migration_guard.py --local-container <isolated-container>
```

Select an explicit task-owned local Database container. The harness supports no hosted DSN
or credential arguments and emits TAP results; local-contract CI runs it after the OAuth
release capability suite.

### `test_oauth_cli_author_review_upgrade.py`

Runs the actual author Review migration guard against both populated predecessor
vectors in a rollback-only transaction. Pass the exact task-owned local Database
container via `--local-container`.

### `configure_derivative_scheduler.py`

Installs no schema and writes no dataset. It changes only the protected derivative
cron command between five and 25 request visits after the #703 migration has
been deployed. The one-minute cadence, active flag, owner and all other job
fields must match the reviewed snapshot and remain identical. Five combined
external transitions remain the coordinator's independent upper bound.

Use the repository-pinned, already authenticated Supabase CLI. Set
`SCHEDULER_PROJECT_REF`, `SCHEDULER_COORDINATOR_SHA256` and
`SCHEDULER_SELECTOR_SHA256` from the intended project and the independently
qualified clean migration build, not by accepting arbitrary remote definitions.
`SCHEDULER_EVIDENCE` must name a new directory whose parent already exists.

```bash
python3 scripts/configure_derivative_scheduler.py plan \
  --project-ref "$SCHEDULER_PROJECT_REF" --operation enable25 \
  --expected-coordinator-sha256 "$SCHEDULER_COORDINATOR_SHA256" \
  --expected-selector-sha256 "$SCHEDULER_SELECTOR_SHA256" \
  --out-dir "$SCHEDULER_EVIDENCE"
```

Review `plan.json`, the complete before job and `review.sql`; store the returned
`approve_sha256` as `SCHEDULER_PLAN_SHA256`. The default exact migration head is
`20260923053141`; a later qualified deployment must supply its exact head using
`--expected-migration-version`.

```bash
python3 scripts/configure_derivative_scheduler.py apply \
  --project-ref "$SCHEDULER_PROJECT_REF" \
  --plan "$SCHEDULER_EVIDENCE/plan.json" \
  --approve-sha256 "$SCHEDULER_PLAN_SHA256"
```

The SQL template uses REPEATABLE READ and `cron.alter_job`, with complete source,
project, schema and before/after checks. Concurrent admin edits cause refusal or
SQLSTATE 40001, never a retry. A create-only, fsynced attempt file is recorded
before dispatch; a copied plan or an existing attempt cannot be used again.
Credentials and raw command failures are not printed. Keep the private evidence
directory through closeout. Every command accepts `--supabase-cli /path/to/supabase`.

After a timeout or uncertain response, use a NEW readback directory:

```bash
python3 scripts/configure_derivative_scheduler.py verify \
  --project-ref "$SCHEDULER_PROJECT_REF" \
  --plan "$SCHEDULER_EVIDENCE/plan.json" \
  --out-dir "$SCHEDULER_READBACK"
```

This reports current `desired`, `before` or `changed` state, not attribution of
an uncertain commit. Do not replay or replace the uncertain plan to force a
write. For rollback, first create and review a fresh `rollback5` plan against
the current 25-visit job, then apply it once. Rollback restores the default `()`
command (five visits), including when the old source used explicit `(5)`, and
must precede any schema/code rollback. Qualify enable/rollback/enable on the
exact Preview, then activate production and use a new native test-account
request with actual worker completion proof.

Offline transport tests: `python3 scripts/test_configure_derivative_scheduler.py`.
The dedicated local concurrency and populated-upgrade harnesses live under
`supabase/tests/regression/20260923_derivative_scheduler_*.py`; their hardcoded
isolated container and black-hole endpoint guards must not be relaxed to target
shared or hosted data. Release the task-owned stack after preserving evidence.

### `benchmark_hybrid_versions.mjs`

Runs rollback-only, explicitly isolated Database #600 synthetic comparison
fixtures, 20-sample V1/V2 timings, top-10/20 identity overlap, restored
historical-version coverage, Process zero/selective/2,000/2,001/broad/unfiltered
route timings, and natural broad/unfiltered V2 semantic plans. Both Process and
Flow HNSW plans must run under `portal_public_executor` and naturally name
their respective `processes_embedding_ft_hnsw_idx` and
`flows_embedding_ft_hnsw_idx`. It
accepts only a named local Docker container; there is no remote URL or
credential option.
Output contains summary counts/timings/index names, not queries or vectors.
Reset that isolated stack before and after. This diagnostic is not hosted
relevance or production-cardinality release evidence.

`node scripts/benchmark_hybrid_versions.mjs --help`

### Raw search and index follow-up qualification

Database #793 has three task-bound local entrypoints. They refuse hosted URLs
and shared local stacks. Read the corresponding architecture and validation
sections before interpreting synthetic results as release proof.

- `benchmark_raw_flow_hybrid.py`: create and clean a production-shaped synthetic
  Flow fixture; compare the full raw API and lexical/vector/frozen-fusion stages,
  keeping first-call and repeated measurements separate. Inspect `--help` for
  exact candidate-file, sample-count and output arguments.
- `benchmark_search_index_retirement.py --local-container
  supabase_db_database-engine-793 --output <new-private-json>`: rollback-only
  PK-prefix and large nested JSON GIN read/write comparison. It refuses an
  existing fixture namespace and verifies its removal.
- `test_raw_search_request_bounds_http.py --workdir <isolated-workdir>
  --supabase-cli <exact-cli> --task-owned-local-stack`: real Auth and PostgREST
  boundary proof with exact actor/session/profile cleanup. Its
  `--upgrade-authority-only` mode rehearses the migration's temporary DDL
  authority under the actual non-superuser local migration role.

`supabase/tests/upgrade/test_issue_793_search_index_retirement.py` exercises
retirement/replay and refusal of drift under absent/SET-false/SET-true own
membership grants. Every case rolls back; inspect its help for the exact target
and new evidence output. The old 299-migration Portal benchmark remains a
historical prefix runner and is not a terminal-head V2 retirement test.

### `benchmark_flow_lexical_payloads.py`

Isolated legacy latest-Flow lexical before/after profile for an explicitly
named isolated Database #774 container. Reset that project to migration
`20261002154951` first. It commits 134,608 synthetic rows by default, vacuums
them and dirties a bounded 16% range. The artifact reports actual heap visibility
for this conservative partially-visible fixture. The candidate migration
runs only inside a rollback transaction. The profile compares complete page
payload/rank/version/total digests and captures natural `EXPLAIN (ANALYZE, BUFFERS)`
plans. The profile rejects remote URLs and verifies page-bounded exact hydration
and reduced temporary writes. `--output` saves machine-readable and raw synthetic
evidence; reset the isolated project to head afterward.

`python3 scripts/benchmark_flow_lexical_payloads.py --help`

### `benchmark_next_hybrid_v2.mjs`

Runs the rollback-only Database #624 Next Process/Flow segmented benchmark
against an explicitly named isolated local Docker database. It proves the
zero/one/2,000/2,001/broad/unfiltered route boundary, stable ordered-result
digests, exact-filter and public-institution team indexes, existing PGroonga
indexes, and the eligible broad semantic plan. The runner accepts no database
URL or credential and rejects every container outside its fixed local naming
contract. Synthetic timings are local route evidence; persistent Dev remains
the production-cardinality release gate.

`node scripts/benchmark_next_hybrid_v2.mjs --help`

### `check_auth_email_templates.py`

Validates the password-recovery email contract without contacting Supabase. It
requires the exact `supabase/config.toml` binding, a non-empty subject, and both
a button and visible copyable link targeting the same complete
`{{ .ConfirmationURL }}`. It rejects hand-built token-hash magic links.

```bash
python3 scripts/check_auth_email_templates.py
python3 scripts/test_check_auth_email_templates.py
```

### `test_scope_closure_scanner_upgrade.sh`

Both the scanner and export upgrade fixtures use `verify_upgrade_prefix.py`.
The helper verifies the migration inventory and each historical Git blob.
Only the pinned PostgreSQL column-marker compatibility change is recognized.
The isolated reset always receives the original SQL in a new temporary directory.
Run `python3 -B scripts/test_verify_upgrade_prefix.py` for offline checks.

The existing CI local-contract job invokes this helper with
`SCOPE_CLOSURE_UPGRADE_ALLOW_RESET=isolated`. It also requires a matching GitHub-hosted
workspace and a local Unix Docker context; normal local checkouts, self-hosted runners
and overridden Docker targets are rejected before reset. It resets to the frozen
canonical R4 schema, reuses the Scope Closure pgTAP history fixture, applies the
actual R5 singleton migration twice inside a rollback transaction, and restores
current migrations after the assertions. CI runs it in the existing local-contract
job without hosted credentials. It does not validate original R1 browser inputs.
See `docs/agents/repo-validation.md` for the required evidence and related suites.

### `test_full_schema_cutover_upgrade.sh`

Rebuilds the local database to the migration immediately before the full
Schema cutover, adds a representative business row, snapshots relation and
routine identities plus trigger, RLS-policy, constraint, and exact row-count
state, reproduces the production ledger where the later reuse-binding hotfix
was already applied, runs the fail-closed bridge, applies the cutover and
contract-closure migrations, and verifies
complete preservation, capability-manifest installation, idempotency-index
creation, Data Product consumer-facade installation, and removal of PostgreSQL
`PUBLIC` execution from the API surface. It also applies the Issue #422 runtime
ACL repair and verifies the exact authenticated RLS-helper and Edge release
façade grants after a populated upgrade, then proves the bridge is a strict
no-op on an already-cut-over database.

Usage:

```bash
scripts/test_full_schema_cutover_upgrade.sh
```

This script is local-only and resets the local Supabase database.

### `test_search_text_array_upgrade.sh`

Rebuilds the local database to `20260810200000`, exercises the exact
production `search_text` migration, and proves that all seven table OIDs and
heap relfilenodes remain stable while an unrelated business row is preserved.
It checks that an explicit `n_distinct` option on the last table stops the
entire conversion, even when PostgreSQL supplies an internal `pg_attver`.
It then rebuilds the pre-migration state with one populated scalar and proves
the migration fails before changing any column or discarding the value. The
script finishes with a clean reset to the checked-out migration head.

```bash
scripts/test_search_text_array_upgrade.sh
```

### `test_portal_projection_upgrade_recovery.sh`

Exercises the Issue 531/532/539/543/551/563 Portal projection rollout against an explicitly
attested, isolated local Supabase project. It uses live concurrent connections
to prove valid-update, delete, state-invalidation, key-change, and
embedding-only races; forces card/facet reconcile lock-timeout and cutover-guard
failures; verifies facet expand COMMIT/history failure, four-shard idempotent
retry, controlled same-name concurrent-index cleanup, post-cutover Flow
eligibility guard rollback, transactional sitemap expand COMMIT-gap/reset and
public-cutover/forward-repair rollback and retry, the exact-version child
PK/FK/index, the sole exact-key upsert trigger, and retirement of every obsolete
winner object. Real same-identity exact-version inserts, updates, and deletes
must all commit without a writer-side retry while child rows remain exactly
equal to the committed public facet-version set. The runner also proves a no-op
repeat does not rebuild eight indexes and rejects noncanonical cursor numeric
scales. A SHA-pinned exact old-Preview fixture additionally proves a populated,
recorded `134101`/`134102` state converges by applying only `134103`.
See
`docs/agents/portal-projection-migration-recovery.md` for the required
environment and recovery boundaries. Formal evidence additionally requires
clean HEAD, Supabase CLI `2.109.1`, and byte equality plus aggregate SHA-256 for
the complete 299-file migration tree.

### `test_portal_facet_projection_populated_upgrade.sh`

Rehearses the seven facet migrations verbatim over 126,246 pre-existing parent
cards in the same explicitly isolated Issue-531/532/539/543/551/563 project. It requires every
backfill statement to retain at least 2x headroom under its 120-second timeout,
each complete UUID-quarter file to stay below 120 seconds, the successful
reconcile fence to finish within five seconds, plus exact key coverage,
deterministic sampled facts, and aggregate DTO counts.
It then times the three sitemap migrations over all 126,246 rows against exact
60/15/15-second evidence budgets (120/30/30-second outer timeouts) and requires
facet/sitemap exact-version row parity, composite PK/FK parity, the ordered
history index, the sole exact-key trigger, shard capacity, and exact public-RPC
parity.
The runner always resets the isolated project to full HEAD on exit.

### `run_portal_projection_benchmark.sh`

Runs the Issue 531 representative Process/Flow Search, Hybrid, Facets, writer,
fence, plan, and ANN-recall benchmark only against an explicitly attested
Issue-531/532/539/543/551/563 local Supabase project. The runner byte-compares the complete
299-file migration tree with the repository, writes into a new operator-selected private
directory, and resets the isolated database before and after the run so rolled
back HNSW pages cannot accumulate. Its environment contract mirrors the
recovery runner and additionally requires
`PORTAL_PROJECTION_BENCHMARK_OUTPUT_DIR`.

The separate catalog-summary cardinality SQL also measures the dynamically
selected classification and Flow CAS examples for 20 samples. Its temporary
writer clone records the combined eligibility index and exact Flow CAS index
independently, including build time, bytes, and incremental four-update p95;
the real projection and its indexes are never dropped or rebuilt by that probe.
Its `cas-pressure` profile assigns one CAS to 10,000 current Flow cards while
retaining one unique CAS, then requires the bounded selector to keep summary
p95 below 250 ms and the emitted CAS to return exactly one item. The same
representative fixture captures the natural forced-RLS exact-CAS plan and fails
unless the CAS equality is in `portal_catalog_search_flow_cas_v1_idx`'s
`Index Cond` with no CAS JSON filter.

The full candidate benchmark also records 20-sample
`process_single_character` and `flow_single_character` labels. They exercise
the synchronized narrow character pre-limit for one unescaped code point and
must keep Search
p95 below two seconds; all multi-code-point and escaped literal labels retain
the existing PGroonga-backed template. Writer evidence includes the sole child
upsert Trigger, and populated/recovery runners prove child/parent parity.

`PORTAL_PROJECTION_BENCHMARK_PROFILE` selects a fail-closed named profile:

- `release` uses representative rows/vectors plus the 21,000-old-Flow pressure,
  records the natural raw-ANN branch, directly gates both full-cardinality
  exact helpers, and captures the production 5,000-to-200 ANN phase;
- `sparse-zero` uses representative rows with zero embeddings;
- `sparse-199` uses representative rows with 199 embeddings per dataset;
- `diagnostic` permits explicitly supplied smaller counts and is not release
  evidence; `auto` recognizes an exact named profile from its counts.

All named gates require a clean exact HEAD. They cover the complete public
request shapes and retain Search/Facets p95 <= 2 seconds. Hybrid samples must
complete with the exact public schema under the bounded 20-second statement
budget; their latency is recorded for optimization but is not a release gate.
Formal semantic plans must include parseable shared-buffer evidence, remain
below 750,000 total and 250,000 read blocks, and show no temp/disk spill. Use a new
mode-0700 output directory for every run. Formal lexical plans use the exact
Process/Flow pattern-helper leaf with every normal planner path enabled. The
representative Flow cardinality must naturally select its PGroonga scan node;
the smaller Process cardinality records its natural-cost plan without forcing
one index, while the migration catalog guard proves its PGroonga index and the
named timings independently cover Process performance, ordering, and cursors.
Both lexical probes require the exact needle fixture identity and no spill.
Every profile with at least 10,000 Process rows also requires the exact-name/
classification probe to naturally name
`portal_catalog_search_process_exact_rank_v1_gin`, records its bytes, and
keeps the existing Process writer delta/ratio gate so the query gain cannot
hide unsafe projection-write amplification.
The benchmark also captures anonymous Process/Flow empty and filtered Facets
plans, requires the independent empty path to use its 32-MB workspace without
temp/disk spill, measures the parent-first facet reconcile fence, and includes
the facet child upsert in the existing writer delta/ratio gate.
Every profile also records the exact Flow embedding-universe probe. Sparse
profiles must naturally use the narrow partial eligibility B-tree and may not
scan the wide Flow heap; release records the natural full-vector plan without
forcing that index. Only release must name both source HNSW indexes; sparse
source probes may choose an eligibility/empty-set plan but still require
buffers, execution time, and no temp/disk spill.

All named profiles build evidence-complete card context: each Process resolves
an exact public reference Flow plus the real FlowProperty/UnitGroup functional
unit chain, while Process/Flow rows carry the public source/database and
Process review/technology fields. Four dedicated Search-50/Hybrid-20 labels
must each produce exactly 50/20 complete items, 20 timing samples, and a full
wrapper `EXPLAIN (ANALYZE, BUFFERS)`. The runner rejects missing evidence,
records temp-buffer use, rejects more than 750,000 total or 250,000 read shared
blocks, and applies the existing
2-second Search / 6-second Hybrid budgets.
The evidence file also carries a dedicated full plan for empty-query,
`geography=cn` Flow Search-50, the representative filtered worst case; its
timing label must also return exactly 50 complete cards so an empty or narrowed
result cannot make the performance gate pass.

The sitemap profile keeps the 126,246-row single-version fixture at a maximum
2,066 identities in one shard and records roughly 11 ms shard-read p95. A
separate history-density probe expands 2,048 identities to 64 versions each
(131,072 rows). Its natural `DISTINCT ON` plan must use the exact history-order
index as an index-only path, contain no `Sort` or `Incremental Sort`, spill no
temp data, and finish below four seconds. Response cardinality, bytes, and
timeout remain bounded even though scanned rows grow with retained versions.

### `check_portal_projection_manifest.py`

Checks the committed Portal digests: the exact eleven-function stored-card
closure, the exact two-function narrow-facet closure, and the independent
selected-row context/decorator closure. It rejects later mutation of any
closure/control set, validates the four facet shards plus reconcile/cutover,
requires the context migration to add no table/index/trigger, and retains the
Flow eligibility index catalog guard without changing either #531 digest. It
also requires the Flow geography Search follow-up to remain a single
query-only kernel replacement with no table/index/trigger/writer rewrite. The
runtime path independently validates the Facet manifest before reading that
child projection.

The checker also freezes the Issue #563 three-step sequence: dormant immutable
rank helpers, one standalone concurrent partial expression GIN, and an atomic
coordinator cutover limited to multi-code-point, non-UUID, unfiltered Process
relevance. It requires the internal writer and `postgres` maintenance ACLs,
rejects any public wrapper/trigger/table rewrite, and protects the helper
closure from later mutation.

It also freezes the Issue #539 64-bucket exact-version child: table/PK, exact
facet FK with `ON UPDATE RESTRICT`/`ON DELETE CASCADE`, history-order index, and
sole `AFTER INSERT OR UPDATE` same-key upsert trigger. The public shard reader
must retain its index-ordered `DISTINCT ON (dataset_kind,id)` selection,
4,096-item/2-MiB/four-second bounds, and explicit history-density plan gate.
The `134103` forward repair must atomically lock the facet writer, build and
fully backfill the shadow child, replace the assertion/reader, and retire the
obsolete winner table/helpers. Shard cursor bytes must equal a fresh encoding
of the exact expected object, so JSONB-equivalent numeric scales such as `1.0`
and `64.0` are rejected. The retained sitemap façade remains byte-identical.

```bash
python3 scripts/check_portal_projection_manifest.py
```

### `check_portal_card_schema_parity.py`

Fails unless lexical Search and Hybrid candidate items have byte-identical,
exhaustive card properties outside their versioned `match` objects and both
reference the exact five-field `PublicCardContext` definition.

```bash
python3 scripts/check_portal_card_schema_parity.py
```

### `resolve_migration_head.py`

Prints the latest valid migration version from the checked-out
`supabase/migrations` directory. It rejects an empty directory, malformed SQL
migration names, and duplicate 14-digit versions so hosted verification cannot
silently select an ambiguous head.

```bash
python scripts/resolve_migration_head.py
```

Run its regression suite with:

```bash
python scripts/test_resolve_migration_head.py
```

### `test_supabase_dev_workflow_contract.py`

Twelve event/base/repository cases evaluate the actual Preview job condition:
routine Dev PRs, forks and non-PR events cannot enter; same-repository Main PRs
retain their existing classifier and authority checks.

The same script executes the actual push and Preview classifier Bash bodies
against disposable local Git history. It covers all five deployable path
families, repository-only changes, mixed deletions/renames, zero/unknown bases,
stale checkouts, unrelated history and diff errors. The push job must expose
its verified scope from the secretless local job, and the persistent-Dev job
must require that output plus both mandatory checks before credentials. Missing
Preview authority fails even for a same-repository dependency-bot fixture.
The fixtures also fetch an explicitly disposable local Git remote to test a
queued deployable A followed by docs-only B, newer deployable C finishing first,
a late older A, later docs-only D, and fetch/history/diff failures. Distinct push
run groups preserve checks; the single persistent-Dev deployment queue preserves
pending jobs up to GitHub's 100-job bound. Every hosted step requires a fresh
current-tree match under that lock. Complete folded/plain expressions are checked,
including negative same-line/continued OR bypasses. These tests use no Supabase
process, external network request or hosted credential.

Fails closed unless `.github/workflows/supabase-dev.yml` keeps two isolated
hosted paths. The push-only persistent-Dev job must link the configured Dev
project, run exactly one `supabase db push --include-all`, derive its migration
head, and apply exactly one three-field PostgREST PATCH. The pull-request-only
Preview job admits only same-repository Main PRs. Routine Dev PRs and forks
skip at the job boundary before credentials or hosted operations; full local
contract/upgrade and ARM64 checks remain required. Eligible Main PRs validate
the event base/head commits plus
the exact deployable-input allowlist: config, migrations, root/extra seeds,
and Functions. Workspace, tests, Auth templates, and docs are excluded. A
zero-diff PR emits `required=false` and performs no hosted Preview work. The
exact same-repository `dev -> main` promotion also emits `required=false`
after exact commit/branch validation, reuses persistent-Dev proof, and receives no Preview authority or mutation. Any other eligible Main PR
allowlisted change still fails when its access token, main-parent ref, or
persistent-Dev ref is absent, then binds one
successful check from the exact official Supabase App/head to a unique
non-default, non-persistent `branches list` row for the same Git branch, PR
number, and parent. The check ref and BranchResponse ref must match and differ
from both main and Dev before the Preview's one identical PATCH/readback.

The contract also requires one separate no-reveal Management API key read using
the raw `disabled` state and exact public-key shape. Only a masked enabled
publishable or legacy anon key crosses into the next step; raw JSON and PAT are
cleared first. The anonymous Hybrid step itself may contain no PAT,
`Authorization`, `Cookie`, or service credential. Across the workflow, the only
Management API mutations are the one persistent-Dev and one Preview PostgREST
PATCH; Functions commands, broad `config push`, pinned migration heads, and any
other mutation remain rejected.

The contract also requires failure diagnostics to emit only the HTTP status
and a shape-validated PostgREST/SQLSTATE code. It rejects raw response-body
printing; malformed or unexpected error envelopes must become `unclassified`.

The same anonymous credential boundary polls the sitemap manifest for no more
than 300 seconds, validates exactly 64 opaque descriptors, passes one cursor
byte-for-byte into the shard RPC, validates both exhaustive JSON Schemas, and
requires a forged cursor to return only the bounded `22023` envelope.

```bash
python scripts/test_supabase_dev_workflow_contract.py
```

### `data_migrations/tidas_schema_202606/runner.py`

Plans, applies, and validates the TIDAS schema 2026-06 JSON data remediation for remote database rows.

Usage:

```bash
python scripts/data_migrations/tidas_schema_202606/runner.py plan --environment dev --run-id tidas-schema-202606-dev --out _artifacts/tidas-schema-202606/dev-plan.jsonl --dry-run
```

See `scripts/data_migrations/tidas_schema_202606/README.md` for the complete command surface and safety notes.

### `data_migrations/root_reference_review_v2_local.sh`

Creates the local encrypted backup and performs the operator-controlled legacy
review migration for the Root/Reference Review v2 cutover.

The backup includes a full custom-format dump, a review-table dump, and only
affected rows from the seven business tables. It must be stored outside the Git
worktree. `apply` remains locked until the operator has completed an independent
restore check, verified a second local copy, and generated the dry-run manifest.

Usage:

```bash
DATABASE_URL='postgresql://...' \
REVIEW_BACKUP_PASSWORD_FILE='<absolute-path-to-local-password-file>' \
scripts/data_migrations/root_reference_review_v2_local.sh backup \
  '/absolute/path/review-v2-backup'

DATABASE_URL='postgresql://...' \
scripts/data_migrations/root_reference_review_v2_local.sh dry-run \
  '/absolute/path/review-v2-backup'

DATABASE_URL='postgresql://...' \
scripts/data_migrations/root_reference_review_v2_local.sh verify \
  '/absolute/path/review-v2-backup'

DATABASE_URL='postgresql://...' \
scripts/data_migrations/root_reference_review_v2_local.sh apply \
  '/absolute/path/review-v2-backup'
```

The operator must create `RESTORE_VERIFIED` and
`SECOND_LOCAL_COPY_VERIFIED` only after those checks actually pass. Never
commit the password file, encrypted backup, markers, or migration manifest.

### `export_remote_schema.py`

Exports the target remote database schema to:

- `supabase/workspace/remote_schema.sql`

Usage:

```bash
python scripts/export_remote_schema.py --environment dev
```

Notes:

- Default environment: `dev`
- Default schema list: `public`
- You can override the destination with `--schema-file`
- `--environment local` without `--db-url` uses Supabase CLI `db dump --local`; an explicit `--db-url` still uses that URL

### Isolated Study runtime proof (Database #894/#895)

`prepare_study_runtime_project.py --destination <new-owned-directory>/study894`
copies the pinned migrations/templates/seeds and rewrites a separate project
configuration for API56421/DB56422/PG17, strips remote bindings and records an
ownership manifest. It performs no database operation and refuses an existing
destination. Tracked configuration and the shared database-engine project remain
untouched.

After starting only that owned project with Supabase2.117.0, run:

```sh
STUDY_RUNTIME_UPGRADE_ALLOW_RESET=isolated python3 -B scripts/test_study_runtime_upgrade.py \
  --workdir <owned-study894> --report <new-upgrade-json>
python3 -B supabase/tests/regression/20261103_study_runtime_concurrency.py \
  --report <new-concurrency-json>
```

The upgrade proof resets the verified task project to its exact predecessor,
preserves a legacy dataset/job and persistent Study across W03→W06, binds the
exact13 reviewed routine changes and unchanged surrounding authority/manifest,
then reconstructs the complete candidate migration ledger. Producer/disclosure
flags must remain off after reconstruction.
The concurrency proof observes two real sessions waiting on controlled advisory
and row locks; it retains exact synthetic fixtures for the owner's later reset.
It never resets a database itself. Preserve both receipts and release/adopt exact
task resources through the workspace resource workflow. CLI startup logs contain
generated local keys and must remain private; do not publish raw status/env/logs.
These SQL proofs do not qualify real source export, compilation or disclosure.

### Study P2 populated upgrade and observed races

```sh
STUDY_RUNTIME_UPGRADE_ALLOW_RESET=isolated python3 -B scripts/test_study_runtime_reporting_upgrade.py \
  --workdir <owned-study894> --ownership-manifest <exact-owned-project-json> \
  --report <new-upgrade-json>
python3 -B supabase/tests/regression/20261103_study_analysis_concurrency.py \
  --database <owned-study904_clone> --report <new-analysis-races-json>
python3 -B supabase/tests/regression/20261103_study_report_concurrency.py \
  --database <owned-study904_clone> --report <new-report-races-json>
```

The upgrade runner verifies the exact retained study894/PG17 project and its
ownership receipt, refuses live actor/client/job state, checks populated upgrade
from `20261103110000`, and blank-rebuilds the ordered P2 migrations with all flags
off. Set `SUPABASE_CLI` to the exact pinned2.117.0 executable if it is outside PATH.
The race runners require separate explicitly owned clones with empty fixture
namespaces and observe actual advisory/row-lock overlap. They never create or
destroy resources. Their synthetic producer evidence proves SQL binding/CAS only;
retain receipts and remove only the reviewed owned clones after verification.
See the [validation guide](../docs/agents/repo-validation.md) for the full P2 bar.

### Study P3 review qualification

The following runners operate only the separately owned `study906` project
(PG17, API56621/DB56622). They never touch retained `study894` or shared
`database-engine`. Use the pinned underlying Supabase2.117.0 executable as
`SUPABASE_CLI`; a wrapper hardcoded to another project is not suitable.

```bash
python3 -B scripts/prepare_study_review_project.py --destination <new-owned-dir>/study906
supabase start --workdir <owned-study906>
STUDY_REVIEW_ALLOW_RESET=owned-study906 python3 -B scripts/test_study_review_upgrade.py \
  --workdir <owned-study906> --report <new-upgrade-json>
python3 -B supabase/tests/regression/20261103_study_review_concurrency.py \
  --workdir <owned-study906> --report <new-race-json>
python3 -B supabase/tests/regression/20261103_study_review_transport.py \
  --workdir <owned-study906> --race-receipt <race-json> --report <new-http-json>
```

The upgrade runner resets only the verified owned project. Race/HTTP runners
retain their exact synthetic fixture namespace and never reset/drop anything.
After preserving receipts, explicitly reset that project before generation and
stop it with `supabase stop --project-id study906 --no-backup`; verify zero
resources with its exact `com.supabase.cli.project=study906` label. See the
[validation guide](../docs/agents/repo-validation.md) for proof boundaries.

### Study P4 advanced qualification

Use the dedicated `study909` PG17 project (API56821/DB56822), pinned CLI 2.117.0
and exact ownership receipt. Every CLI invocation uses explicit `--workdir`.
The helper creates only files; upgrade is the only runner that resets a project.

```bash
python3 -B scripts/prepare_study_advanced_project.py --destination <new-owned-dir>/study909
supabase start --workdir <owned-study909>
python3 -B scripts/test_study_advanced_serialization.py --workdir <owned-study909> --report <new-goldens-json>
STUDY_ADVANCED_ALLOW_RESET=owned-study909 python3 -B scripts/test_study_advanced_upgrade.py \
  --workdir <owned-study909> --report <new-upgrade-json>
python3 -B supabase/tests/regression/20261104_study_advanced_concurrency.py \
  --workdir <owned-study909> --report <new-race-json>
python3 -B supabase/tests/regression/20261104_study_advanced_transport.py \
  --workdir <owned-study909> --race-receipt <race-json> --report <new-http-json>
```

Set `SUPABASE_CLI` to the pinned underlying executable when it is outside PATH.
Race/HTTP runners retain exact synthetic fixtures and cannot reset/drop a project.
For schema export, `build_schema_workspace.py` has no workdir option: pass
`--environment local --db-url <verified-study909-db-url> --schemas public api
private util archive` explicitly. Its bare `--environment local` targets the
repository project and is not an isolated-study909 export. Generate public/api
types with the CLI's explicit `--local --workdir <owned-study909>` and preserve
`rstrip()` plus one trailing newline as described below.
After preserving receipts, dispose the owned namespace explicitly and blank-reset
before schema generation. Release the exact owned group through the workspace
resource workflow, retaining a cleanup receipt. No hosted, native/Storage-byte or
cryptographic qualification follows from these SQL/JWT fixtures. See the
[validation guide](../docs/agents/repo-validation.md) for the complete proof bar.

### Study method/evidence qualification (Database #912)

Use only the separately owned PG17 `study912` project, API 56921/DB 56922 and
pinned Supabase CLI 2.117.0. The helper writes configuration and an ownership
manifest; `--through-version` optionally selects an exact existing predecessor.
Every CLI operation passes the explicit task workdir. No retained parent stack
or shared database-engine project is an implied target.

```bash
python3 -B scripts/prepare_study_method_project.py --destination <new-owned-dir>/study912
supabase start --workdir <owned-study912> \
  -x studio,imgproxy,mailpit,postgres-meta,edge-runtime,logflare,vector,supavisor,realtime
STUDY_METHOD_ALLOW_RESET=owned-study912 python3 -B scripts/test_study_method_upgrade.py \
  --workdir <owned-study912> --report <new-upgrade-json>
python3 -B supabase/tests/regression/20261104_study_method_concurrency.py \
  --workdir <owned-study912> --report <new-race-json> --vectors-report <new-service-dtos-json>
python3 -B scripts/test_study_method_serialization.py --workdir <owned-study912> \
  --vectors <service-dtos-json> --report <new-serialization-json>
python3 -B supabase/tests/regression/20261104_study_method_transport.py \
  --workdir <owned-study912> --race-receipt <race-json> --report <new-http-json>
```

The upgrade runner resets to the exact Study migration prefix. The main
database contract job verifies the latest checkout head. Race and HTTP runners retain
the exact synthetic namespace and release their sessions. The schema verifier
uses installed pg_jsonschema 0.3.3: original contained Worker bytes remain hashed;
only an absolute root base URI is supplied in memory after every reference is
proved local. This compatibility annotation does not modify constraints or
vendor files and adds no dependency. Unicode field limits and the 64KiB total
evidence bound are tested separately. These SQL/signed-local-JWT fixtures do
not qualify GoTrue consent, native computation, actual Storage bytes, signing,
scientific conformance or hosted activation. Preserve the receipt distinctions.

After preserving proof, explicitly dispose/reset only this owned synthetic
namespace before generation. Export the five schemas with the explicit verified
study912 DB URL; bare local export selects the repository's shared project.
Generate public/api types through `supabase gen types typescript --local
--workdir <owned-study912> --schema public --schema api` and retain deterministic
second-generation comparison. Release only the verified project label through
`supabase stop --project-id study912 --no-backup`; retain the zero-container,
zero-volume and zero-network cleanup receipt, or an explicit retention handoff.

### `build_schema_workspace.py`

Refreshes the human-readable schema workspace under:

- `supabase/workspace/remote_schema.sql`
- `supabase/workspace/global/`
- `supabase/workspace/schemas/`

Usage:

```bash
python scripts/build_schema_workspace.py --environment dev \
  --schemas public api private util archive
```

For an exact local migration-state reconstruction:

```bash
python scripts/build_schema_workspace.py --environment local \
  --schemas public api private util archive
```

Behavior:

- Exports the latest remote schema first
- Canonicalizes trailing whitespace in the generated SQL view for deterministic review diffs
- Rebuilds `global/` and `schemas/`
- Preserves `supabase/workspace/README.md`
- Preserves `supabase/workspace/README.zh-CN.md`
- Preserves `supabase/workspace/changes/`

Warnings:

- Manual edits inside `remote_schema.sql`, `global/`, and `schemas/` are not stable
- Refresh can overwrite uncommitted Git changes in generated workspace files
- If you want `--git-changes` to reflect only later hand edits, commit the refreshed `supabase/workspace/schemas` to Git after syncing the remote database and before editing files.
- Remote `dev` remains the canonical generated-schema target. A schema-changing PR may commit an exact-local review snapshot after a blank migration rebuild, targeted contract tests, and a second deterministic regeneration show no drift. After merge, the database-only Dev deployment must reach the exact head, hosted catalog checks must pass, and a remote-Dev refresh must be compared with the review snapshot; commit any resulting drift as a follow-up.

### `build_database_types.py`

Generates the checked-in TypeScript contract for the two schemas exposed through the Data API: `public` and `api`.

```bash
python scripts/build_database_types.py --environment local
```

Use `--environment linked` only when the linked Supabase target is intentionally the source. CI regenerates the local contract and fails when `supabase/workspace/database.types.ts` drifts.

This script resolves the repository's own Supabase target and accepts no workdir or database-URL
override. To regenerate the same contract from an isolated task workdir, use the equivalent CLI
form and install its output mechanically, preserving the generator's `rstrip()` + trailing
newline handling:

```bash
supabase gen types typescript --local --workdir <isolated-workdir> --schema public --schema api
```

### `build_portal_contract_types.py`

Generates one committed TypeScript module per exhaustive Portal JSON Schema.
The repository has no Node package manifest, so the script follows the existing
CI dependency policy and invokes exact-pinned
`json-schema-to-typescript@15.0.4` through `npx`.

```bash
python3 scripts/build_portal_contract_types.py
python3 scripts/build_portal_contract_types.py --check
```

Normal generation synchronizes `contracts/portal/generated/*.d.ts` with the
sorted `contracts/portal/*.schema.json` source set. `--check` renders into a
temporary directory and fails on missing, changed, or unexpected generated
modules without modifying the checkout. Independent `--check` always performs full generation.

CI captures the initial source, generated-file inventory, generator bytes and
Node/npx identity with `--capture-inputs "$RUNNER_TEMP/portal-type-inputs.json"`.
This is an input snapshot, not a successful-validation receipt. The later
`--check --input-snapshot "$RUNNER_TEMP/portal-type-inputs.json"` still renders
all schemas and compares every generated module; it also rejects source,
output, inventory or tool drift both before and after generation. Missing or
incompatible snapshots fail. No snapshot can suppress generation. This avoids
running the same generator twice while preserving both observation points.

### `check_generated_workspace_legacy_tables.py`

Checks that generated schema workspace output no longer advertises retired public legacy job tables:

- `public.lca_jobs`
- `public.lca_package_jobs`
- `public.dataset_review_submit_jobs`

Usage:

```bash
python scripts/check_generated_workspace_legacy_tables.py
```

Use this after refreshing `supabase/workspace/**` from a remote branch where the `worker_jobs` cutover and legacy table retirement migrations have applied.

### `copy_workspace_file_to_changes.py`

Copies files from generated workspace content into the stable manual-edit area:

- from `supabase/workspace/schemas/...`
- to `supabase/workspace/changes/...`

Usage:

```bash
python scripts/copy_workspace_file_to_changes.py --source-path "supabase/workspace/schemas/public/tables/comments/table.sql"
```

```bash
python scripts/copy_workspace_file_to_changes.py --source-path "supabase/workspace/schemas/public/tables/comments"
```

```bash
python scripts/copy_workspace_file_to_changes.py --git-changes
```

Behavior:

- Preserves relative paths
- Supports a single file or a directory
- `--git-changes` copies every uncommitted file currently detected under `supabase/workspace/schemas`
- Recommended workflow: refresh the workspace, commit the generated `supabase/workspace/schemas` state to Git, then edit files and use `--git-changes`

### `new_migration.py`

Generates a migration SQL file from a supported schema object file under:

- `supabase/model/schemas/...`
- `supabase/workspace/changes/...`

Usage:

```bash
python scripts/new_migration.py --name "update policy roles update" --source-path "supabase/workspace/changes/public/functions/policy_roles_update/definition.sql"
```

Output:

- `supabase/migrations/<timestamp>_<slug>.sql`

Currently supported source path shapes:

- `functions/<name>/definition.sql`
- `views/<name>/definition.sql`
- `materialized_views/<name>/definition.sql`
- `tables/<table>/policies/<name>.sql`
- `tables/<table>/triggers/<name>.sql`

Not currently supported:

- `table.sql`
- indexes
- sequences
- schema-level SQL
- other generated workspace files

### `_db_workflow.py`

Internal shared module used by the scripts above. Command failures redact
passwords from `--db-url` / `--database-url` arguments and PostgreSQL URIs
before raising `RuntimeError` (unit-tested in `tests/test_db_workflow.py`).

It is not intended to be the primary entry point for routine command-line use.

### `_study_test_support.py`

Internal shared module backing `study_review_test_support.py`,
`study_advanced_test_support.py`, and `study_method_test_support.py` without
changing any owned-project wrapper entrypoint or exported symbol.

### `test_scope_closure_staged_write_set_v2_fixture.sh`

Validates the byte-shared Worker/database staged write-set v2 fixture, including
canonical JSON, descriptor-set SHA-256, bounded batch limits, status-field
opacity, state transitions, and the retained one-shot compatibility window.

Usage:

```bash
scripts/test_scope_closure_staged_write_set_v2_fixture.sh
```

This is a read-only local contract check. It does not refresh generated schema
workspace files or connect to a remote database.

### Scope-closure provider qualification adapters

`run_scope_closure_database_qualification.sh` and
`run_scope_closure_storage_qualification.sh` emit the exact
`lcia.scope-closure-provider-owned-result.v1` records consumed by the Worker
provider aggregator. Both adapters require a Worker-supplied `--run-id`, bind
`componentSha` to the checked-out database-engine commit, accept either
loopback targets or positively allowlisted non-production target fingerprints,
reject production or ambiguous targets, and emit `productionMutation=false`.

The database adapter runs the #308/#316 pgTAP contracts against the explicit
`QUALIFICATION_DATABASE_URL`, then the current private SQL service-role fixture with real asynchronous register/seal sessions, independent stored-state status checks and negative PostgREST isolation. Its setup is atomic under the deferred Auth profile mirror. The storage adapter uses an explicit
S3-compatible endpoint, bounded generated files, live and expired signed
HEAD/range requests, multipart boundaries, retries, and exact-prefix garbage
collection.
Neither adapter writes credentials, object locators, signed URLs, or payload
contents to its result.

Under exact Worker commit `e5a7f769`, loopback execution is protocol,
fault-injection, and adapter evidence only. It is not the final
provider-specific non-production qualification. Run that later with the same
owner adapters after Worker #188 supplies verified non-production target
classification; ambiguous or production targets must still fail closed.

Usage:

```bash
scripts/run_scope_closure_database_qualification.sh \
  --output <new-result-path> \
  --run-id <worker-supplied-uuid>

scripts/run_scope_closure_storage_qualification.sh \
  --output <new-result-path> \
  --run-id <same-worker-supplied-uuid>
```

Required environment variables are intentionally qualification-scoped:

- both adapters: `QUALIFICATION_NON_PRODUCTION_CONFIRMATION`
- database: `QUALIFICATION_DATABASE_URL`, `QUALIFICATION_SUPABASE_URL`,
  `QUALIFICATION_SUPABASE_SERVICE_ROLE_KEY`
- storage: `QUALIFICATION_DATABASE_URL`, `QUALIFICATION_S3_ENDPOINT`,
  `QUALIFICATION_S3_ACCESS_KEY_ID`,
  `QUALIFICATION_S3_SECRET_ACCESS_KEY`, `QUALIFICATION_S3_BUCKET`, and optional
  `QUALIFICATION_S3_REGION`
- non-loopback targets: `QUALIFICATION_VERIFIED_NON_PRODUCTION_FINGERPRINTS`,
  containing the exact comma-separated SHA-256 target identities approved by
  the qualification coordinator; remote database and provider endpoints must
  use TLS

Feed both records to the exact Worker compatibility verifier without adapting
their schema:

```bash
scripts/verify_scope_closure_worker_aggregator.py \
  --worker-repo <worker-checkout-containing-e5a7f769> \
  <database-result> <storage-result>
```

Run the offline control-flow and safety regressions with:

```bash
python3 -m unittest scripts/test_scope_closure_provider_qualification.py
```

## Local Docpact Push Gate

The repository now includes a local pre-push docpact gate in `scripts/docpact-gate.sh`. The gate resolves the CLI through `scripts/docpact`. It is documentation-governance tooling and does not change database schema workspace behavior.

## Portal navigation tooling

`python3 scripts/generate_portal_navigation_vocabulary.py --check` verifies the offline, receipted vocabulary without modifying generated artifacts. Omit `--check` and pass `--seed-dir supabase/migrations` to regenerate an intentionally reviewed source change. `--vendor --platform-root <path> --archive-locations <path>` refreshes source copies only after exact platform-commit verification; this is separate from ordinary builds. Source receipts, schemas, types and seed migrations must be reviewed together.

Later hierarchy changes must use `data/portal-navigation-revisions.json`; generation verifies the original seed bytes and emits only the new CLI-created revision. `python3 scripts/test_portal_navigation_revisions.py` checks the source-backed bindings and revision boundary. `python3 scripts/test_portal_china_navigation_upgrade.py --local-container supabase_db_database-engine-662-isolated` requires an empty, uniquely named local project initialized from the pre-revision base. It creates 160 synthetic public versions, applies the revision to committed old memberships, proves exact counts and unchanged source rows, then removes its fixtures. It rejects hosted Docker contexts and nonempty sources; reset that disposable project to the full migration history afterwards.

`python3 scripts/benchmark_portal_summary_bounded.py --help` describes the explicitly local, rollback-only performance fixture. It refuses remote Docker contexts and nonempty public projections. Read-scale results do not qualify production latency or source-writer throughput.

`python3 scripts/check_portal_json_schemas.py` compiles every Portal schema in strict Draft 2020-12 mode with all sibling references registered. It uses the pinned existing AJV CLI/format versions and excludes each root from its own reference list, avoiding both filename-order dependency and duplicate IDs. It changes no schemas.

### `benchmark_portal_catalog_bounded.py`

Runs a rollback-only, same-fixture comparison of retained and candidate Portal
readers. It rejects hosted Docker contexts, nonempty projections and names outside
`supabase_db_database-engine-723-*`. The fixture has two versions per dataset and
configurable summary width; direct projection seeding is read-scale evidence,
while the SQL suite independently exercises real writers. Reports include exact
response hashes, predecessor-issued continuation, cutover guard fault injection,
timings and aggregate buffer/temporary-I/O plans. Name sorting remains a measured
matched-name read, not a bounded-card-access claim.

```bash
python3 scripts/benchmark_portal_catalog_bounded.py \
  --container supabase_db_database-engine-723-isolated \
  --process-datasets 9000 --flow-datasets 55000 --card-padding 2048 \
  --samples 5 --report /tmp/portal-catalog-serial.json
```

### `profile_portal_catalog_concurrency.py`

Uses the exact candidate/fixture bound by a successful serial report. It requires
an empty explicitly isolated local database. Rebuild that owned project after
the serial profile so rollback-created physical pages do not affect the next
fixture. The command commits only synthetic fixture rows
so separate connections can share them, and runs the predecessor and candidate
at the requested bounded concurrency. It restores candidate readers even on
failure and writes a disposition receipt. Unlike the serial benchmark, rows are
retained for inspection: reset that owned project after recording the result.

```bash
python3 scripts/profile_portal_catalog_concurrency.py \
  --container supabase_db_database-engine-723-isolated \
  --reference-report /tmp/portal-catalog-serial.json \
  --concurrency 4 --requests 24 --report /tmp/portal-catalog-concurrent.json
```

Neither command accepts a hosted URL or raises public execution budgets. See
`docs/agents/repo-validation.md` for required semantic and release proof.

## Portal empty-read comparison

`benchmark_portal_empty_reads.py` compares exact predecessor/candidate Navigation
and Facets responses with alternating sample order and nested natural plans.
It admits only the explicitly reused `workspace-1701` PostgreSQL17.11 local stack
and empty projections. Use `--help` for bounded fixture options; the report, SQL
and plan log must have new paths. The rollback-only synthetic fixture is reader
evidence; real writer/RLS suites and hosted performance remain separate proof.

The obsolete Process V1 rank-reader retirement has an exact DROP-only exception
in `check_portal_projection_manifest.py`; run
`python3 scripts/test_portal_rank_retirement_governance.py` to verify that it
cannot waive shared/current helpers, replacement DDL or later migrations.

### Dataset display list benchmark

`python3 scripts/benchmark_dataset_display_list.py --local-container supabase_db_codex-display-801 --output <new-private-json>` accepts only the exact
task-owned local Unix Docker target and an empty seven-table source. The default
profile has 200,000 exact-version rows with unique TOAST-backed JSON, old/current
RPC response digests, seven request shapes and the current physical plan. All
fixtures and temporary trigger suppression roll back. Current queries must meet
the existing 15-second budget and hydrate only ten page names; output is private
and an existing output path is refused. These are synthetic local measurements.

The #807 display migration adds a narrow, named exception for the two public sitemap dispatchers in `check_portal_projection_manifest.py`. It does not exempt legacy private derivation helpers or future migrations. The populated upgrade rehearsal in `supabase/tests/upgrade/test_portal_display_upgrade.py` proves legacy body/owner/ACL/config preservation on an explicitly task-owned disposable stack.

### `benchmark_portal_display_sitemap.py`

Rollback-only Database #807 local sitemap comparison, with 140,000 matching
synthetic source/projection rows, six scope settings and three kind filters.
Requires the fixed owned local container and a new report path; checks exact
response digests and the unchanged eight-second candidate budget. See the
Portal display qualification section in `docs/agents/repo-validation.md`.


### `benchmark_portal_scoped_tail.py` (Database #829)

This full-RPC, order-balanced comparison admits only task-labelled local
`supabase_db_database-829-portal-tail`, PostgreSQL 17.11, an empty synthetic
fixture target and new evidence paths. It accepts no remote URL or credentials.
The imported read-scale fixture builder is not its historical CLI admission
path; the #829 guard independently admits this exact local target. It does not
increase public timeouts or force planner settings. Reader fixtures and variant
DDL roll back; real-writer and request-scope tests remain separate proof.

```bash
python3 scripts/benchmark_portal_scoped_tail.py \
  --container supabase_db_database-829-portal-tail --base-ref <exact-predecessor> \
  --samples 20 --report <new-private-json>
python3 supabase/tests/upgrade/test_portal_scoped_settings_upgrade.py \
  --container supabase_db_database-829-portal-tail --base-ref <exact-predecessor> \
  --report <new-private-json>
```

The upgrade harness temporarily closes source connections only in the exact
labelled local task container to clone through PostgreSQL `FILE_COPY`, retaining
PGroonga index files. It admits only the image workers and local autovacuum,
restores source connections immediately, and owns only its fixed local clone
`portal829_scope_concurrency`; it refuses an existing clone, verifies overlapping
sessions with independent scopes, and removes the clone before recording success.
Release the task-owned Docker group through the workspace resource controller
once qualification evidence is preserved.

### Facets and Navigation qualification (Database #864)

These collectors admit only the owned local `portal-facets-864` project,
PostgreSQL 17.11, its explicit ownership receipt and new private output paths.
They accept no hosted DSN or credentials. `--smoke` uses a small correctness
fixture; omit it for read-scale evidence. `--case` selects repeatable shapes.

```bash
python3 scripts/benchmark_portal_facets_navigation.py \
  --container supabase_db_portal-facets-864 --base-ref <exact-predecessor> \
  --candidate supabase/migrations/20261025052607_optimize_portal_facets_navigation.sql \
  --process-datasets 10000 --flow-datasets 69000 --card-padding 3072 \
  --samples 10 --report <new-private-serial-json>
python3 supabase/tests/upgrade/test_portal_facets_navigation_upgrade.py \
  --container supabase_db_portal-facets-864 --base-ref <exact-predecessor> \
  --report <new-private-upgrade-json>
python3 supabase/tests/upgrade/test_portal_facets_navigation_upgrade.py \
  --container supabase_db_portal-facets-864 --base-ref <exact-predecessor> \
  --committed-visibility --report <new-private-visibility-json>
```

The committed-visibility mode retains real fixtures for an owned reset. After
that reset, the concurrent profile consumes the exact successful
serial report and candidate file:

```bash
python3 scripts/benchmark_portal_facets_navigation_concurrent.py \
  --container supabase_db_portal-facets-864 --base-ref <exact-predecessor> \
  --reference-report <successful-serial-json> \
  --candidate supabase/migrations/20261025052607_optimize_portal_facets_navigation.sql \
  --rounds 3 --report <new-private-concurrent-json>
```

The serial profile rolls back; concurrency restores candidate readers but keeps
its committed synthetic fixture for the main agent's owned reset. Both preserve
4 MB session work memory, existing routine overrides and eight-second requests.
See the validation guide for complete correctness, performance and cleanup gates.

### Native Flow CAS qualification (Database #869)

The same owned local project admits the explicit CAS profile. Begin upgrade and
each cutover mode from a fresh canonical empty Main predecessor; neither command
accepts a hosted target. The upgrade profile loads the ordered prepare/activate
migrations itself and records raw SQL rehearsal separately from migration history.

```bash
python3 supabase/tests/upgrade/test_portal_facets_navigation_upgrade.py \
  --profile 869 --container supabase_db_portal-facets-864 \
  --base-ref 6a880838efbf4d453103a1141e9282db130171e8 \
  --report <new-private-upgrade-json>
python3 supabase/tests/upgrade/collect_portal_flow_cas_cutover.py \
  --mode reader-cutover --container supabase_db_portal-facets-864 \
  --base-ref 6a880838efbf4d453103a1141e9282db130171e8 \
  --report <new-private-cutover-json>
```

The cutover collector also supports `--mode fence` for observed real-writer
ordering and `--mode cost` for root-statement buffers/WAL and trigger-inclusive
execution time. Root ModifyTable WAL excludes navigation writes performed by
AFTER triggers, so this mode cannot establish native-index write amplification.
Reset only this owned project between modes; committed modes retain their fixture and
verify session/helper/lock cleanup. See the validation guide for the full proof
requirements and the distinction between real committed lock duration and a
rollback-only rehearsal.

The separate nested-WAL collector uses a fresh canonical empty predecessor and
real source CAS updates. Fixed warmup plus three measured single-row/three-row
batch samples per variant capture each actual navigation UPSERT. It sums each
exact root WAL event once, including distinct invocations with identical SQL.
The result covers navigation heap plus all index maintenance, not isolated CAS
index bytes or the whole trigger tree, and does not measure overall throughput.
Nested profiling times remain diagnostic; the separate `cost` mode's source
execution time includes trigger execution. Logging is bounded and enabled only
around actual source updates. All schema, metadata and logical data roll back; physical pages
may remain, so the owner must reset before other qualification.

```bash
python3 scripts/collect_portal_flow_cas_writer_wal.py \
  --container supabase_db_portal-facets-864 --report <new-private-writer-wal-json>
```

The independent DDL-fence collector requires another fresh canonical empty
predecessor. It observes regular/CIC exact-index creation blocked by the
navigation fence before activation preflight, with ordinary reads available,
then checks the B-created witness and complete responses. It retains the
committed fixture/native schema for the owner's reset and leaves the migration
ledger unchanged.

```bash
python3 supabase/tests/upgrade/collect_portal_flow_cas_ddl_fence.py \
  --container supabase_db_portal-facets-864 \
  --base-ref 6a880838efbf4d453103a1141e9282db130171e8 \
  --report <new-private-ddl-fence-json>
```

The separate fixed-volume collector starts from that same canonical empty
predecessor, commits its dense synthetic fixture and both actual migrations,
and records phase timestamps, held locks, index/table bytes and full control
responses. Its durations include instrumentation overhead. It writes no
migration ledger and retains rows/native schema for the owner's exact reset;
it does not measure concurrent load or real-writer throughput.

```bash
python3 scripts/collect_portal_flow_cas_volume_upgrade.py \
  --container supabase_db_portal-facets-864 --report <new-private-volume-json>
```

Before native read benchmarks, apply both actual migrations to the empty owned
project through the local migration CLI. The collector admits the installed
column, index, existing writer, forced RLS and ACLs; it creates no product DDL.
It compares predecessor/candidate readers on that same physical schema/writer.

```bash
python3 scripts/benchmark_portal_facets_navigation.py \
  --container supabase_db_portal-facets-864 \
  --base-ref 6a880838efbf4d453103a1141e9282db130171e8 \
  --candidate supabase/migrations/20261025103800_activate_portal_flow_cas_fact.sql \
  --fixture-profile cas-dense --native-cas-fact \
  --process-datasets 10000 --flow-datasets 69000 --card-padding 3072 \
  --samples 10 --plan-min-ms 1 --report <new-private-native-serial-json>
python3 scripts/benchmark_portal_facets_navigation_concurrent.py \
  --container supabase_db_portal-facets-864 \
  --base-ref 6a880838efbf4d453103a1141e9282db130171e8 \
  --reference-report <successful-native-serial-json> --native-cas-fact \
  --candidate supabase/migrations/20261025103800_activate_portal_flow_cas_fact.sql \
  --rounds 3 --report <new-private-native-concurrent-json>
```

Rebuild the owned project to the same native migration state before concurrency;
its exact source/fixture/schema hashes must match the successful serial receipt.
Omitting `--case` includes all required native volume cases and controls. Native
concurrent custom selections must retain all eighteen default CAS/control cases;
additional cases are allowed, and omissions fail before database admission. Use
`--smoke` only for correctness diagnostics. Dense fixture distributions, native
rare-key natural plans, relative CAS performance and the two-second local target
are enforced by the collectors. Their read comparison does not measure migration
or writer cost and does not establish hosted p95.

### Calculation export upgrade qualification

`render_calculation_export_upgrade.py <output.sql>` renders the exact canonical-base populated fixture without connecting to a database. `test_calculation_export_upgrade.sh` runs that fixture only in the matching ephemeral GitHub-hosted workspace, with explicit isolated-reset admission. It verifies historical jobs/results/packages/snapshots, native export leases and immutable admission; see the validation guide for the pinned base and restore sequence.

### Study source replay regression

Run the owned PG17 same-lease first-read check after the canonical rebuild:
```sh
python3 -B supabase/tests/regression/20261103_study_source_concurrency.py --report <new-source-concurrency-json>
```
It observes two sessions on real Study/job locks, expects one immutable packet,
restores the prior source-enabled flag and retains its distinct synthetic
namespace for the explicit owned reset. The input-parity SQL suite separately
covers numeric source IDs, canonical Scenario generations and normalized generic
job-kind routing. Neither test grants hosted or business-data authority.

## Review metadata schema check

`python3 scripts/check_review_metadata_contract.py` verifies local-only schema
references and exact migration embedding. Optional `--sdk-assets <directory>`
reprojects the installed SDK0.5.0 assets and verifies source hashes. It performs
no network, database operation, package installation or file mutation.

### `benchmark_portal_read_demand.py`

Runs the #935 rollback-only complete-versus-demand read comparison on the
explicitly owned local #925 PG17.11 stack. It accepts no remote DSN and refuses
nonempty fixtures or existing output paths. `--report <new-json>` records exact
branch/totals parity, timings and bounded nested plans over 157,000 versions.
Use a blank reset before and after the volume profile; local timings do not
prove hosted recovery. See the validation guide for acceptance limits.


### `benchmark_portal_branch_visibility.py`

Compares complete predecessor/candidate branch responses on the explicitly owned
local #925 PG17.11 stack. Pass an exact `--base-ref`, new `--report` JSON path and
optional `--samples` (2–5, default 3). It alternates variant order over 300 shapes
at 157000 versions, records source hashes, complete parity, cost bounds and
separate natural plans, then proves rollback cleanup. It never accepts a hosted
DSN. Run serially with the other owned fixture collectors; hosted performance and
traffic attribution remain separate.

For the lexical visibility continuation, add `--compare-scope-bridge` to
`benchmark_portal_lexical_keys.py`. This requires the exact predecessor to contain
the bridge and compares it alongside the readers; it also adds branch-only RPC
coverage. Overloaded function definitions retain individual SQL terminators.
