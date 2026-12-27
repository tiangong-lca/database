---
title: database-engine Repo Validation Guide
docType: guide
scope: repo
status: active
authoritative: false
owner: database-engine
language: en
whenToUse:
  - when a database-engine change is ready for local validation
  - when deciding the minimum proof required for migration, config, workflow, script, or docs changes
  - when writing PR validation notes for database-engine work
  - when validating a Portal public DTO, RPC, capability, Hybrid search, Exchange, or LCIA projection
whenToUpdate:
  - when the repo gains a new canonical validation command or wrapper
  - when change categories require different minimum checks
  - when schema-workspace tooling or branch operations change
checkPaths:
  - docs/agents/repo-validation.md
  - .docpact/config.yaml
  - contracts/portal/**
  - supabase/config.toml
  - supabase/migrations/**
  - supabase/tests/**
  - supabase/templates/**
  - supabase/seed.sql
  - supabase/seeds/**
  - scripts/**
  - .github/workflows/supabase-dev.yml
  - .github/workflows/ai-doc-lint.yml
  - .githooks/pre-push
  - scripts/docpact
  - scripts/docpact-gate.sh
  - scripts/install-git-hooks.sh
lastReviewedAt: 2026-12-26
lastReviewedCommit: b0793e34a60814493b5edf3afe37572dc726b358
lastReviewedNote: "Database #1081 optimizes non-Open-Data catalog, UUID-mention, display-list, PGroonga lexical, and Hybrid RPC reads with 3 user_id latest-version covering indexes, exact executor privilege restoration, PGroonga score-boundary preservation, registered pgTAP suite, and refreshed schema workspace; existing RPC signatures, security modes, and branch policy remain unchanged."
related:
  - ../../AGENTS.md
  - ../../.docpact/config.yaml
  - ./repo-architecture.md
  - ./supabase-branching.md
---

## Validation Order

1. identify the change type
2. run the minimum proof for that change type
3. add stronger proof only when the risk actually increases
4. record exact commands, SQL files, and environments in the PR

## Review CLI Read Capabilities and Pending-Draft Guard (#1085)

Run `python scripts/check_review_metadata_contract.py`,
`python3 scripts/check_dataset_schema_reference.py`,
`python scripts/test_resolve_migration_head.py`,
`python3 -B -m unittest tests/test_db_workflow.py`, and
`python3 scripts/test_supabase_dev_workflow_contract.py` offline. On a blank
PG17 replay, run `supabase/tests/20261226_review_cli_read_and_draft_isolation.sql`
alongside `20261118_shared_review_opinions.sql`,
`20261118_oauth_cli_author_review.sql`,
`20260805_full_schema_cutover.sql`,
`20260806_api_contract_closure.sql`,
`20260528_function_search_path_governance.sql`, and
`scripts/check_review_content_guards.sql`, and verify zero drift on
`supabase/workspace/` and `supabase/workspace/database.types.ts`. Confirm that
`CLI-REVIEW-AUTHOR-01` remains isolated, `api.qry_review_get_member_workload_summary_v1`
redacts reviewer email, non-`NX-CMD-01` callers cannot overwrite submitted
comments (`409 REVIEW_COMMENT_ALREADY_SUBMITTED`) or stale revisions
(`409 REVIEW_REVISION_MISMATCH`), and all 11 privileged/state-transition and
assignment-draft commands (`cmd_review_save_assignment_draft`, finalization,
assignment, revocation, decision submit, quality diagnostic, contact activate,
and role changes) remain excluded from `CLI-REVIEW-READ-01` and
`CLI-REVIEW-DRAFT-01`.

## Phase-2 Cron Guard, DB URL Redaction, and CI Coverage (#1044)

Run `python3 -B -m unittest tests/test_db_workflow.py`,
`python3 -B -m unittest tests/data_migrations/test_tidas_schema_202606.py`,
`python3 scripts/check_auth_email_templates.py`,
`python3 -B scripts/test_check_auth_email_templates.py`, and
`python3 scripts/test_supabase_dev_workflow_contract.py` offline. On a blank
PG17 replay, run
`supabase/tests/20261207150000_guard_cron_and_embeddings_fallback.sql`
alongside `20260525_embedding_backpressure_and_deferred_queue.sql`,
`20260728_embedding_queue_selector_plan_governance.sql`,
`20260805_full_schema_cutover.sql`, `20260806_api_contract_closure.sql`, and
the six newly wired current-schema pgTAP suites in `.github/workflows/supabase-dev.yml`
(`20260528_embedding_cron_governance.sql`,
`20260528_function_search_path_governance.sql`,
`20260819_retire_review_submit_coordinator.sql`,
`20261021_review_one_current_approval.sql`,
`20261101_final_result_release_readback.sql`, and
`20261127_review_submit_scope_and_perf.sql`), and verify zero drift on
`supabase/workspace/`. Do not wire legacy pre-cutover `20260405_*` review
fixtures into CI: `20260405_core_raw_write_revoke.sql` inserts `private.reviews`
with null `review_kind`, which `private.review_v2_kind_guard()` rejects with
`LEGACY_REVIEW_INSERT_DISABLED` (current public core-table privilege revokes are
covered in CI by `20261207100000_tier1_security_and_pagination_hardening.sql`).

## Tier-1 Security and Pagination Hardening (#1040)

Run `python3 -B -m unittest tests/data_migrations/test_tidas_schema_202606.py`
and `python3 scripts/check_dataset_schema_reference.py` offline. On a blank PG17
replay, run
`supabase/tests/20261207100000_tier1_security_and_pagination_hardening.sql`
alongside `20260405_core_raw_write_revoke.sql`,
`20260405_notification_query_command_rpcs.sql`,
`20260805_full_schema_cutover.sql`, and `20260806_api_contract_closure.sql`,
and verify zero drift on `supabase/workspace/`.

## Guarded Batch Draft Save, PGMQ Backlog Summary, and Dataset Schema Reference (#1036)

Run `python3 scripts/check_dataset_schema_reference.py` and
`python3 -B -m unittest scripts/test_check_dataset_schema_reference.py` to
verify zero drift between `supabase/workspace/schemas/public/tables/*/table.sql`
and `docs/reference/dataset-table-schema-reference.md`. On a blank PG17 replay,
run `supabase/tests/20261206103000_dataset_save_draft_batch_and_pgmq_monitor.sql`
alongside `20260921_guarded_dataset_save_draft.sql`,
`20260805_full_schema_cutover.sql`, and `20260806_api_contract_closure.sql`,
and verify zero drift on `supabase/workspace/` and `supabase/workspace/database.types.ts`.

## Current Model result collection (#728)

Run `supabase/tests/20261107_review_current_model_results.sql` after the ordinary
isolated PG17 rebuild, alongside `20260811_review_json_tg_decoupling.sql` and
`20260902_process_model_version.sql`. The new rollback-only fixture compares Model
and independent-ID result roots, exact differing result versions, allocated
providers, standalone inputs, ignored `json_tg` members, excluded historical
results and singleton standard references. A minimal-table function harness is
useful local regression evidence but does not replace full-schema, RLS, review
command or migration qualification.

For #955, also run `supabase/tests/20261108_review_submit_published_readonly.sql`
on that full-schema database. Seed setup alone suppresses triggers; submission
runs with every production trigger enabled under the authenticated owner. The
fixture observes actual row writes on all seven dataset tables, including
approved 100 and commercial 200 where supported, and requires no published-row
or timestamp change. Draft/reference freezing, independent result identity and
version, in-review root links, denied/repeated submissions and an injected
SQLSTATE 57014 rollback remain covered. Compare the predecessor as a negative
control. Local timing is not production performance proof; repeat the real
authenticated model submission after exact Dev/Main deployment.

## Concurrent review rejections

Run `supabase/tests/regression/20261127_review_reject_concurrency.sql` on a freshly reset local PostgreSQL database using `psql -X -h 127.0.0.1 -p <port> -U postgres -d postgres -v fixture_port=<port> -f <file>`. The test uses two connections to check that the second rejection waits on the first, the last rejection releases the dataset, and a different version can proceed during that wait. It also checks permissions, retry behavior, audit entries and owner notifications.

## Flow identity owner locks

On an empty disposable local PG17 replay, run
`psql -X -h 127.0.0.1 -p <port> -U postgres -d postgres -v fixture_port=<port> -f supabase/tests/regression/20261123_flow_identity_owner_locks.sql`.
The two backends commit synthetic rows. Reset the project after the run.
Check both ordinary commits, a stale seal waking after an edit, scope and
permit enforcement across transactions, and the Result publisher's same-request retry.
CI runs this between the clean candidate reset and the calculation export upgrade reset.

## Flow identity worker writebacks

On an isolated PG17 reset, run `20261123_flow_identity_writebacks.sql` for
both orders of an ordinary write and migration startup, followed by the
one-shot Process rewrite. Flow checks the value written by its timestamp trigger.
Process checks the permit before JSON/version synchronization. The fixture checks which later BEFORE triggers can
fire when workers set Markdown, search text or embeddings. Run
`supabase/tests/benchmarks/20261123_flow_identity_derivative_writes.sql` with
psql on the predecessor and candidate to compare 100-row search-only and
combined Markdown/search writes. Report the full-trigger median total time.
Flow's predecessor WHEN cost is included in the statement total even when its
trigger function is never entered.

## Default Baseline

Unless the change is doc-only repo-maintenance work, the offline Study contract category below, or the offline workflow/monitoring contract category below, the baseline local commands are:

```bash
supabase start
supabase db reset
supabase migration list
```

## Portal sitemap shard v3 `availableLocales` (#1034)

Run `python3 scripts/check_portal_json_schemas.py` and
`python3 scripts/build_portal_contract_types.py --check` to verify Draft 2020-12
compilation and zero generated-type drift for
`contracts/portal/portal.public-sitemap-shard.v2.schema.json` while retaining
`portal.public-sitemap-shard.v1.schema.json` byte-identical. On a blank PG17
replay, run `supabase/tests/20261129_portal_sitemap_shard_v3_available_locales.sql`
alongside `20260805_full_schema_cutover.sql`,
`20260806_api_contract_closure.sql`, `20260825_portal_public_catalog_v1.sql`,
`20261010_portal_display_readers.sql`, `20261010_portal_display_brand_foundation.sql`,
and `20260827_portal_sitemap_shards_v1.sql`. Also verify an existing-row upgrade
from predecessor head `20261127120000` through `20261129080501` (backfill parity
plus live PostgREST HTTP responses for both untouched `portal_sitemap_shard_v2`
and new `portal_sitemap_shard_v3`), and regenerate `supabase/workspace/` twice
from a blank candidate reset with zero diff.

## Portal search notifications (#972)

On a blank PG17 replay, run `20261112_portal_index_notifications.sql`,
`20261010_portal_display_readers.sql`, `20261010_portal_display_brand_foundation.sql`,
`20260827_portal_sitemap_shards_v1.sql`, and `20260806_api_contract_closure.sql`
with `supabase test db`. Run
`python3 supabase/tests/regression/20261112_portal_index_outbox_concurrency.py`
alone against the owned `portal-index-972` project on database port 57422. Its committed fixtures
verify that a lower event that commits late can still be leased, a locked
peer does not stall a claim, and an expired lease cannot settle a reclaimed
event. They also verify held withdrawals and suppression of a never-public
version across independently committed maintenance writes. Regenerate the five
schema views and exposed API types twice from the candidate migration head.

The migration installs no scheduler and both Database switches start off.
Before enabling capture, confirm the active scoped Portal display, the exact
production origin, and the deployment's normalized brand set. Bind that
identity through `private.portal_index_configure_v1(origin, brands, capture_enabled,
dispatch_enabled)`. The owner enables the fixed one-minute job through
`private.portal_index_set_scheduler_v1(true)` after provisioning Vault's
`project_url`, `portal_index_dispatch_publishable_key`, and
`portal_index_dispatch_secret` for that environment. The last value matches
the Edge scheduler credential. The job only wakes Edge when work is due.
Hosted provider delivery requires a separate canary.

To pause dispatch, call the configuration function with capture enabled and
dispatch disabled, then use `private.portal_index_set_scheduler_v1(false)`.
Capture stays enabled after the first opt-in. Read the service status and
the exact named Cron job when checking deployment.
If the status reports `maintenanceGap`, restore the active display through
the existing display transition procedure and commit that transaction. Then run
`private.portal_index_reconcile_maintenance_v1(1000)` as owner in separate
bounded transactions until the receipt reports `complete=true`. The last
batch clears the hold. Pause dispatch first if the operator needs to review
the backlog before resuming the worker. A suspended feed returns an error
until reconciliation completes.

The owner can requeue a bounded set of blocked rows by provider and recorded
reason using `private.portal_index_requeue_v1(provider, reason, limit)` after
resolving the cause. Verify receipt, manual dead-link registration, and provider
recrawl as separate outcomes.

## Offline LCA Study durable contract (P0)

For Database #885, run `python3 -B supabase/tests/lca_study_durable_contract.py`
from this repository. The checker executes sequential transition traces from
`supabase/tests/fixtures/lca-study-durable.v1.json` against the Database-owned
[durable contract](lca-study-durable-contract.md), including rejection rollback,
CAS/freeze, idempotency, live authorization, Run evidence and review/export/share
bindings. No dependency installation, database, container or credential is needed.

Keep all five deployable input groups unchanged: `supabase/config.toml`,
`supabase/migrations/`, `supabase/seed.sql`, `supabase/seeds/` and
`supabase/functions/`. Run Docpact and `git diff --check`; retain the normal
required PR CI. This category proves only the offline examples. It does not
qualify SQL/RLS, actual concurrent transactions, lease fencing, team membership,
real disclosure/exports/shares or deployment. P1 migration work must use the
ordinary database baseline and independent runtime proof.

## Study durable runtime (Database #894)

W03 schema work uses the ordinary database baseline; the P0 offline exemption
does not apply. After a blank PG17 rebuild, run
`supabase test db supabase/tests/20261103_study_durable_runtime.sql` alongside
full-schema/API closure, OAuth client foundation, actor command capability,
`supabase/tests/20260531_worker_jobs_foundation.sql`, and calculation-contract
identity suites. W03 itself adds current job/lease/terminal-receipt probes.
Do not use `20260602_worker_jobs_canonical_task_contract.sql` as current
qualification: it calls the coordinator helper explicitly retired by
`20260819090000_retire_review_submit_coordinator.sql` and expects retired
coordinator links. Retain such a historical failed invocation as nonqualification
rather than restoring the obsolete API. The current workflow selects the
foundation suite. Preserve the
P0 offline checker as independent contract-example evidence.
The Study suite also creates forty legitimate frozen Scenario revisions with
shared direct-parent and captured-preparation-parent edges. It must complete
within the statement budget using deduplicated reachability, then reject a
genuine mixed cycle without leaving nodes or disabled immutability guards.

`scripts/prepare_study_runtime_project.py --destination <new-owned-directory>/study894`
materializes an independent project/config/migration copy on API56421/DB56422;
it does not start/reset anything and never changes tracked config. Use the
repository-pinned Supabase2.117.0 CLI. Keep exact container/volume/network ownership
and cleanup/retention receipts. Never target the shared database-engine project.

The two-session runner is
`python3 -B supabase/tests/regression/20261103_study_runtime_concurrency.py --report <new-json>`.
It requires the exact study894 container/project/port and empty reserved fixture
namespace, proves overlapping advisory and actual row-lock waits for save/save,
freeze/save, identical receipt retry and changed-key content, then independently
checks stored generations/content. It releases its sessions but retains committed
synthetic fixtures for the owner's exact isolated reset. A rollback-only pgTAP
run cannot substitute for that observation. Reset this owned project before a
repeat and before deterministic schema generation.

On that runner's committed synthetic actor fixture, run
`python3 -B supabase/tests/regression/20261103_study_runtime_transport.py --workdir <owned-study894> --report <new-json>`.
It exercises the real local PostgREST actor/OAuth-claim/ACL/pre-request boundaries
with signed local fixture JWTs and the owned verifier's key in memory, logging
only fixed codes/statuses. It does not prove GoTrue login or OAuth consent;
the owning Edge transport proof supplies real GoTrue session evidence separately.
The local signed fixture uses the verifier's database clock and records measured
host/verifier clock skew; it never changes a host or VM clock to make proof pass.
It removes its exact synthetic OAuth client and retains its synthetic Study for
the owner's reset. This does not prove the separately deployed Edge endpoint.

Qualify the exact populated predecessor and final blank migration-ledger rebuild
with `STUDY_RUNTIME_UPGRADE_ALLOW_RESET=isolated python3 -B scripts/test_study_runtime_upgrade.py --workdir <owned-study894> --report <new-json>`.
The runner verifies the project/port/PG17 boundary, legacy dataset/job rows,
existing routine definitions/owners/ACLs and prior capability-manifest entries,
then resets only that owned project to the full candidate migration ledger.
The dedicated isolated CI job runs both this proof and observed transaction
races, then deletes only its owned project containers/volumes/network.
Regenerate all five schema views and Data API types twice from the same
isolated candidate state and require no second-run drift. SQL fixtures simulate
trusted source/Worker evidence with real canonical jobs and lease tokens; they
do not qualify actual exports, licensing, artifact bytes, solver execution or
disclosure. W06 must add those real actor/queue/Worker/storage/transport proofs
before producer or artifact operations are advertised.

## Study P4 advanced profiles and V5 reporting (Database #909)

Retain every P1/P2/P3 SQL and transport boundary. The ordinary PG17 blank-ledger
baseline applies. `supabase/tests/20261104_study_advanced_analysis.sql` checks the
closed Worker configs/hashes, independent default-off configuration, exact
baseline/source/client/lease bindings, task cancellation and recovery, family
filtering before pagination, facts/content v2, V5 review and manifest/bundle v3.
Numerical/content/signature metadata is explicitly synthetic; actual Worker,
Edge, installed clients, renderer and cryptographic/Storage bytes require the
coordinated workspace #2181 qualification.

Use pinned Supabase 2.117.0 and materialize only the reserved owned environment:

```sh
python3 -B scripts/prepare_study_advanced_project.py --destination <new-owned-dir>/study909
```

The helper creates PG17 API56821/DB56822 configuration and ownership metadata;
it operates no database. Inventory ports/resources before starting, use explicit
`--workdir <owned-study909>` on every CLI operation, keep local startup/status
keys private, and retain an exact resource cleanup receipt. Never operate the
retained P2/P3 or shared project for this proof.

With the owned stack running and its fixture namespace empty, run
`supabase/tests/regression/20261104_study_advanced_concurrency.py --workdir
<owned-study909> --report <new-json>`. It commits synthetic rows and observes real
advisory/row-lock overlap for admission/receipt conflicts, both cancellation
orders, report consume/save/freeze/admission CAS, and completion/source withdrawal.
It never creates/resets a project. Then use `SUPABASE_CLI=<pinned-executable>` with
`supabase/tests/regression/20261104_study_advanced_transport.py --workdir
<owned-study909> --race-receipt <race-json> --report <new-json>` for actual
PostgREST, fixture JWT, role/client/pre-request and family checks. It restores only
the exact synthetic source row state after withdrawal, verifying unchanged
bytes/owner/version. Credentials and raw HTTP errors remain unlogged. These
signed fixture claims do not prove GoTrue login or OAuth consent.

After preserving receipts and explicitly disposing the owned synthetic namespace,
reset only study909 to an empty candidate. Then
`STUDY_ADVANCED_ALLOW_RESET=owned-study909` permits
`scripts/test_study_advanced_upgrade.py --workdir <owned-study909> --report
<new-json>` to reset the exact P3 predecessor `20261103151409`, seed retained P3
flows, apply the advanced migration and check all prior application table values,
Auth values, capability/job-kind rows and prior routine ACLs/owners/settings.
Only the fifteen declared family/rights/task/service wrapper definitions may
change. The two existing opaque intent tables gain default `family=legacy`;
all original fields must remain exact. A final blank ledger leaves every P1–P4
gate off with no accounts/client grants or advanced records.

Compare the immutable Worker serialization/config vectors in
`supabase/tests/fixtures/study909_worker_goldens.json`; retain independently
source-bound broader IEEE corpus receipts when the verifier changes. The committed
16,362 binary/decimal powers and immediate-neighbor vectors remain part of CI.
Refresh all
five generated schema views plus public/api Data API types twice from the final
blank owned state, require zero second-run drift, and run advisors/lint and Docpact.
P4 source delivery, hosted enablement and exact root integration are separate.

## Study P3 review/finalization/named sharing (Database #906)

Retain the ordinary blank PG17 migration-ledger baseline and every P1/P2 suite.
Add `supabase/tests/20261103_study_review_finalization_sharing.sql`:201 assertions
cover reviewer isolation, comments without approval, exact heads/replays,
self-approval exclusion, role/team/client changes, one-use grants and expiry,
immutable finalization, manifest v2, named recipient projection/download and
revocation during resolution. Synthetic facts/content/signatures prove only SQL
binding and authorization. Actual byte and UI/installed CLI proof belongs to the
coordinated P3 consumer qualification.
The suite includes personal reviewer-only admission, server-derived member-role
policy, owner bundle download and replaying immutable outcomes beside current
acceptance/share/delegation metadata. Current state may refer to a later
finalization than the original command outcome.
It rejects first withdrawal and withdrawal grants without a substantive head,
proves mixed owner/reviewer legacy lists before pagination/cursors while keeping
explicit reviewer reads denied, and compares share actions against current
original export client authority and fresh-export recovery.
Coarse Study core permissions exercise existing owner/editor/viewer authority,
reviewer/recipient isolation, read-only OAuth, archived write denial and live
team/member/client revocation. Non-Study targets are false/false; revoked clients
retain whole-request denial. These metadata checks do not replace any command or
source-specific authorization test.
Archived Study/report/share actions suppress fresh mutations and member-role
choices, preserve permitted reads/lists/views, and match actual unchanged-command
`FROZEN_REVISION` rejection. No write or revoke exception is introduced.
Twenty-four uppercase/hyphenless domain/member/recipient UUID cases reject before effects,
receipts or intents, including grant consumption/revocation and review-head
changes. Canonical issued references and case-sensitive opaque transport/key
recovery remain unchanged. The HTTP runner independently compares affected
member/review/grant/share state before and after the alias cases. A separate
consumed-codec negative receipt demonstrates the old canonicalized-success
response mismatch and acceptance of the pre-effect `INVALID_REQUEST` outcome.
Member/recipient direct-RPC probes use existing synthetic Auth targets; recipient
probes also bind a fresh otherwise eligible export. They create no member grant,
named share, receipt or intent. The unchanged codec already rejects these user
UUID aliases before Edge dispatch, so no client shape or pin change is needed.

Use `scripts/prepare_study_review_project.py --destination <new-owned-dir>/study906`
with pinned CLI 2.117.0. This creates a separate PG17 project on API56621/DB56622
and an ownership receipt. It never changes or operates the retained P2 study894
project. Start only that project and keep startup keys in private logs.
`STUDY_REVIEW_ALLOW_RESET=owned-study906` permits
`scripts/test_study_review_upgrade.py --workdir <owned-study906> --report <new-json>`
to prove populated predecessor `20261103110002`, unchanged prior rows/authority/
manifest/configuration and an exact blank candidate ledger with all
P1/P2/P3 gates off. Existing P2 upgrade qualification still examines its exact
pair, then rebuilds the complete current candidate including later migrations.
The only prior routine definition allowed to change is
`private.study_qry_core_v1(jsonb)`, with precisely the owner/editor/viewer
membership filter before its legacy list limit/cursor. The runner compares that
exact replacement and proves every prior routine's ACL, owner and settings
unchanged, with no other definition delta.

On that blank owned project run
`supabase/tests/regression/20261103_study_review_concurrency.py --workdir
<owned-study906> --report <new-json>`, followed by
`supabase/tests/regression/20261103_study_review_transport.py --workdir
<owned-study906> --race-receipt <race-json> --report <new-json>`.
Both are Python3 entrypoints; transport also requires `SUPABASE_CLI` to identify
the pinned underlying executable. Ten real independent-session races observe
advisory/domain waits and actual row contention for heads, receipt retry,
finalization/withdrawal, role demotion, grant consumption/revoke and share revoke;
the source-ownership withdrawal case observes the NOWAIT rejection instead of a
wait. The transport runner makes130 actual PostgREST assertions with signed local
fixture claims and no credential/raw-error logging. It proves neither GoTrue
login/consent nor deployed Edge/Storage byte behavior.
The archive/action race uses the unchanged V2 archive command and observes the
waiting V4 action query exclude fresh mutations after commit. Its synthetic
Study is restored only by explicit owned-fixture administration for the HTTP
suite; no product unarchive operation is claimed.

Runners retain synthetic fixtures for explicit owner reset. Reset only owned
study906 before deterministic generation and verify empty actors/clients and
default-off gates. Run local security/performance advisors and lint, distinguish
preexisting findings from the new review surface, and regenerate five-schema
workspace plus public/api types twice without drift. The dedicated CI job
retains bounded receipts and removes only its labelled study906 containers,
volumes and network. Record an exact local cleanup receipt too.

## Study P2 analysis/report/export (Database #904)

Use the ordinary PG17 blank migration-ledger baseline and retain all P1 suites.
Add `supabase/tests/20261103_study_analysis_reporting.sql` and
`supabase/tests/20261103_study_report_producer.sql`. They verify exact Worker
config hashing/order, private ACL/FORCE RLS, current source/actor/client checks,
canonical job subject/lease fencing, NOWAIT source-lock/withdrawal ordering,
cancellation, producer intents, CAS,
immutable content/export, detached manifest bindings, locator-free unknown-upload
reconciliation, and replay after revocation. Synthetic initial noncurrent Run
fixtures prove that scientific validity gates fresh production independently of
authorized historical reads, without disabling immutability or changing source
rights.
Numerical artifacts and signature strings in these SQL suites are synthetic;
passing SQL does not prove issued bytes or a cryptographic signer.

Use `scripts/test_study_runtime_reporting_upgrade.py --workdir <owned-study894>
--ownership-manifest <exact-owned-project-json> --report <new-json>` with
`STUDY_RUNTIME_UPGRADE_ALLOW_RESET=isolated` and the pinned Supabase2.117.0 CLI.
The runner refuses accounts/clients/active jobs before its first reset, checks
project/port/PG17/ownership, resets only that explicitly reserved project to
`20261103110000`, populates P1 evidence, verifies preserved data/authority and the
exact three extended service routines, then reconstructs candidate migrations
`20261103110001` and `20261103110002` from a blank ledger. All P1/P2 producer flags
must be off, with no users or client grants left after reconstruction.

For observed independent-session races, use
`supabase/tests/regression/20261103_study_analysis_concurrency.py` and
`supabase/tests/regression/20261103_study_report_concurrency.py`, each with
`--database <owned-study904_clone> --report <new-json>`. They never clone/reset/drop
a database, verify the exact retained container/port, and require an empty reserved
fixture namespace. Report races include a save consume holding the Study lock
while a new save/freeze admission has already started: after the wait, stale CAS
must reject without any intent/receipt, and exact committed retries still recover.
The explicit `--expect-stale-admission` mode preserves a pre-fix reproduction
receipt only; CI always requires rejection. These proofs retain synthetic rows in an explicitly owned
clone; preserve receipts and release those exact clones before the final blank
rebuild. CI may select `--database postgres --owned-ci-project <workdir>` only
with `CI=true` and the exact disposable project ownership receipt; the workflow
resets that dedicated project between suites and retains the bounded receipts. A restored scoped clone is not full Supabase bootstrap proof. Real
PostgREST/client grants, actual Worker facts, Edge validation/export signatures
and installed CLI evidence must be recorded separately. Regenerate all five
schema views and Data API types twice from the final blank candidate and require
zero drift. Never change Production/default client grants for local proof.

## Study task/source/disclosure adapter (Database #895)

After W03→W06 populated upgrade and a blank PG17 rebuild, run all four
Study SQL suites explicitly:

```sh
supabase test db supabase/tests/20261103_study_durable_runtime.sql
supabase test db supabase/tests/20261103_study_task_admission.sql
supabase test db supabase/tests/20261103_study_task_disclosure.sql
supabase test db supabase/tests/20261103_study_task_input_parity.sql
```

Keep the existing full-schema/API closure, OAuth, actor capability, canonical
Worker foundation and calculation-contract suites. W03 fixtures now derive
source authority from five actual RLS-governed rows and a leased capture;
numerical artifact metadata remains explicitly synthetic. Reusing those
fixtures does not qualify numerical execution or bytes.
The W06 suites cover default-off admission, exact source bytes/history rights,
scoped task cancellation/late-lease fencing, fixed diagnostics/reconciliation,
opaque artifact intents, current client/source revocation,64-intent actor
budgets and bounded expired-row cleanup. Oversized actual source rows must be
rejected before JSONB projection/parsing/hashing. Run lookup regressions include
the actual `run.submit` and `run.cancel` paths, not only helper-name assertions.

Direct actor parity also rejects non-string source identifiers and non-numeric,
fractional/out-of-range Scenario generations before persistence; integral JSON
numbers are stored canonically for typed consumers. Generic service job-kind
classification must use the same case/space normalization as the canonical
enqueuer, while ordinary non-Study kinds retain their behavior. The source-read
concurrency harness observes overlapping row locks and proves that both first
reads under the same lease return the identical captured packet after commit.
Its synthetic namespace is retained only for an owned reset; it restores the
prior source-enabled flag and never runs a Worker or touches Storage.

The guarded upgrade helper now starts from exact W03 predecessor20261102165824,
populates a legacy dataset/job and persistent Study, applies the W06 migration,
then rebuilds the full candidate ledger. It binds exactly13 reviewed existing
routine changes, preserves all other definitions and the changed queue
routines' OIDs/owners/ACLs/settings, closes the moved core delegates, retains
existing manifest and executor authority, and verifies default-off rollout.
A changed review inventory must be explained against actual source; never
replace these checks with lower bounds.

The production source adapter, native execution, Storage upload/readback,
current artifact delivery, cancellation/unknown-outcome recovery and numeric
oracle require an actual owned Auth→Edge→PostgREST→canonical queue→Worker→Storage
receipt across the owning repositories. Bind final migration/function hashes,
producer executable/dependency/profile/data identities and client code to those
observations. Preserve earlier failed/timed-out attempts and administrative
recovery separately; they do not become ordinary-client success evidence.

Before an owned reset, stop and verify every task listener/daemon/child, freeze
exact artifact registrations and byte identities, export/hash-check retained
private evidence, and obtain explicit task-object cleanup/retention receipts.
Do not use orphan reconciliation to delete referenced artifacts. Reset only
the owned project after its disposition is complete; verify test actor/source/
Study residue and default-off configuration before Auth fixture cleanup.
Regenerate the five schema views and exposed Data API types twice from the same
final clean candidate, requiring no second-run drift. These local receipts do
not enable hosted runtime flags or grant publication/scientific authority.

## Existing database baseline details

Open Data catalog or publication changes must additionally run the focused
`supabase/tests/20260923_open_data_catalog_publications.sql`,
`supabase/tests/20261009_dataset_display_settings.sql`,
`supabase/tests/20261009_dataset_display_list_page_hydration.sql`,
`supabase/tests/20261013_dataset_classification_catalog.sql`, and
`supabase/tests/20261224_open_data_catalog_late_materialization.sql` pgTAP suites and
record any pre-existing local migration-history drift separately from failures
in the new migration.

The full-schema cutover inventory includes Database #807 additions: 14 API functions, 186 private helpers, 15 application triggers, 12 RLS policies, 56 constraints and eight RLS-enabled private relations. The composite-name graph harness pins the exact 11 legacy and nine isolated display generation function identities separately, while preserving its 34 legacy body/owner/config comparisons. Keep the exact aggregate assertions and the display-specific role/manifest tests together; never relax the aggregate to a lower bound when adding a projection.

There is no checked-in monolithic database-contract runner. Run the relevant
pgTAP files explicitly after a clean reset, and run the change-specific shell
or Node upgrade/transport harnesses named in the proof matrix. Workflows that
need Git provenance still check out full history (`fetch-depth: 0`).

The local contract CI jobs (`local-contract`, `local-contract-upgrades`, and `local-contract-suites` in `supabase-dev.yml`) run in parallel before hosted steps and cover the complete package capability,
ownership, bulk-refresh, selected-root-refresh, review-queue full-text-search,
TIDAS partial-import, example-dataset-scope, guarded owner-draft
before-content save, result-process-state-120,
result-process-lifecycle-protection, result-process-product-read-isolation,
manager-attested-result-publication, and populated upgrade suites. A fail-closed `pr-scope` classifier skips Docker-backed jobs only for proven documentation-only PRs targeting `dev` (unless labeled `ci:full`), while always running the fast Python workflow/contract checks; `push` to `dev`, `main` PRs, and `workflow_dispatch` always run the full parallel matrix.

The local contract CI job includes Model bundle version allocation. For focused validation, run `20261009_model_bundle_process_references.sql` with `20260611_dataset_create_version_rpc.sql` and `20260902_process_model_version.sql`. Verify exact same-bundle reference rewriting, external version preservation, singleton/array shape and child ownership after a blank rebuild and a populated upgrade.

For workflow/Actions-monitoring changes that preserve every deployable input,
run the offline workflow contract and YAML/config validation before delivery;
no local or hosted database operation is needed for that scoped proof. The
unchanged required hosted PR jobs still rebuild and validate the full database
contract. Portal type generation records an initial input/tool/output snapshot
and later performs the full original `--check` once, comparing that snapshot
before and after generation. Run `python3 scripts/test_build_portal_contract_types.py`
for missing/foreign snapshots, source/output/tool drift and real-generation failure;
this input-only snapshot never qualifies validation or deployment by itself. Record those hosted results separately before merge; offline fixtures
do not replace them.

## Final Result identity validation

Run `supabase/tests/20261101_final_result_identity_registry.sql` after a blank
migration rebuild with the HDF5 binding, release-control-plane, manager Result
publication, API closure and full-schema inventory suites. The identity addition
contains two API functions, two private helpers, four triggers, eight constraints
and one private RLS relation. Pin exact enabled AFTER trigger identities on all
three legacy producer surfaces, including normalized Process versions.

The golden content digest is independently generated from canonical JSON, not
PostgreSQL JSONB serialization. Cover same-content retries across producers,
changed-content/domain conflicts, dependency ordering, immutable occupancy,
bounded version lookup and browser denial. No test may equate a legacy digest
with the new hash domain or manufacture a canonical state-120 Result.

Run `python3 supabase/tests/regression/20261101_final_result_identity_concurrency.py`
only against its exact disposable project `hdf5-final-879`. It refuses existing
fixture identities and proves two real clients block on one another before the
first commits. Read committed, repeatable read and serializable all cover equal
content, changed content, and both legacy/registered write orders. Higher
isolation may reject with serialization failure; no path can commit two meanings.
The harness leaves immutable synthetic claims for an owner-controlled database
reset; it never disables guards or deletes audit/identity rows. Use `supabase/tests/upgrade/20261101_final_result_identity_registry.sql` on
the exact prior migration head; expand its migration include in the same psql
session or execute it from the checked-in file path. It retains one synthetic
legacy Process for an owner reset and compares all three legacy surfaces before
and after the forward migration. Keep this proof separate from blank rebuilds
and regenerate the schema workspace/types twice before submission.

## Final Result query v2 validation

Run `supabase/tests/20261101_final_result_query_artifacts_v2.sql` after a blank
rebuild, alongside final identity, v1 HDF5 bindings, release-control-plane,
API closure and full-schema inventory. This addition owns two service API
functions, two private helpers, four triggers, 22 constraints and four RLS
relations. Keep exact aggregate inventories; v1-specific assertions name the
four original RPCs rather than matching the additive v2 names by prefix.

The rollback-only SQL suite covers raw manifest hashes, dimensions/file budgets,
registered content, direct/derived associations, incomplete axes, row/readback
hash mismatches, stale evidence, idempotent sealed retries and closed raw/browser
access. `fixtures/final-result-query-v2.json` contains independent Python SHA-256
goldens for the ASCII row and block contract, not PostgreSQL-derived expectations.

Run `python3 supabase/tests/regression/20261101_final_result_query_v2.py` only
against its exact disposable `hdf5-final-879` project. It checks 501 real identity
receipts across out-of-order batches and the 500-row hash-block boundary, plus
six observed two-client races across read committed, repeatable read and
serializable. It refuses reused fixture IDs and leaves immutable synthetic
records for an owner reset. A unique/serialization conflict is a safe abort,
not permission to overwrite a Result or silently change an artifact identity.

At prior migration `20261101063159`, run
`supabase/tests/upgrade/20261101_final_result_query_artifacts_v2.sql` in one psql
session (expand the migration include when streaming through container stdin).
It retains a synthetic current v1 publication for the owner reset and checks
its package, artifact, row membership, approval, current pointer and six v1
function bodies through the additive upgrade. Regenerate schema/types twice
after a subsequent blank rebuild. Storage bytes are synthetic in these database
tests: actual S3 GET verification, reader readiness, activation/rollback and
actor authorization remain separate cross-repository acceptance requirements.

## Final Result Candidate validation

Run `supabase/tests/20261101_final_result_candidate_catalog.sql` with the query
v2, identity, release, v1 reader, API closure and full-schema suites after a
blank rebuild. It covers exact producer schema, multiple query artifacts,
registered Result content, complete ZIP closure, missing/unreachable references,
target-specific receipts, partial replication rejection, independent target
reuse, shared Results/files, immutable retries and no publication side effect.
This migration adds three service APIs, four immutable triggers, 21 constraints
and four RLS relations; update exact inventories from the rebuilt schema.

Run `python3 supabase/tests/regression/20261101_final_result_candidate_v2.py`
only on its exact disposable `hdf5-final-879` project. Six observed two-client
races exercise same-receipt retry and conflicting receipts at all three
isolation levels, followed by a fresh-transaction recovery of the original.
Fixtures use real identity/query RPCs and synthetic file attestations; they
remain immutable until the task owner's reset.

For populated-upgrade proof, reset to `20261101063159`, run the query-v2 upgrade
suite (which retains a current v1 publication), then the query-v2 Python
regression to create sealed v2 evidence. Run
`supabase/tests/upgrade/20261101_final_result_candidate_catalog.sql` in one psql
session, expanding the relative migration include when streaming through stdin.
It checks retained rows, ten existing API bodies, current-v1 readability,
unpublished-version denial and exact recovery of pre-existing v2 seals.
Finish with an exact blank rebuild and two drift-free schema/type exports.
Actual S3 verification and actor activation/rollback remain separate acceptance.

## Final Result release selection validation

Run `20261101_final_result_release_selection.sql` with the preceding final
identity/query/Candidate, legacy release/reader, API closure and full inventory
suites after an exact blank rebuild. The Candidate and selection suites share
`fixtures/final-result-candidate-setup.sql`; each caller owns its transaction and
rollback. Cover live manager authorization/revocation, exact plan/idempotency,
expected-current conflict, multiple artifacts, derived selection without parent
membership, no raw ordinal input, late-batch rollback, bounded batches, incomplete
or wrong selection hashes, immutable retries and absence of publication effects.

`regression/20261101_final_result_release_selection.py` uses two actual connections
on its exact disposable `hdf5-final-879` project. It observes blocking before
committing, covers conflicting actor preparation and member/seal retries in all
three isolation levels, and recovers the original through a fresh transaction.
The harness retains its immutable synthetic records until the owner resets the
project. Fixture user/profile creation shares a transaction because Auth mirrors
profiles through a deferred trigger.

For upgrade proof, populate the prior `20261101103000` baseline with the retained
current-v1 fixture from the query-v2 upgrade and a registered Candidate, then run
`upgrade/20261101_final_result_release_selection.sql` in one psql session. It
compares existing rows (excluding only the new explicit format default), thirteen
API bodies, current-v1 readability, unpublished-version denial and original
Candidate receipts. End with an exact blank rebuild and two drift-free generated
schema/type exports. These tests do not prove reader readiness or public activation.

## Final Result runtime admission validation

Run `20261101_final_result_query_runtime.sql` with the preceding selection,
Candidate, query and identity suites, plus legacy release/reader and exact schema
inventories. Cover explicit empty admission, service/actor separation, bounded
reasons/pages, target mismatch, precise direct/derived membership, unselected
file-contained denial, first/last deduplication, revision-bound continuation,
disable/re-enable without history resurrection, live role revocation and changed
permission preconditions. Descriptor success is not proof of a working reader.

`regression/20261101_final_result_query_runtime.py` only accepts the owned local
`hdf5-final-879` project with empty runtime history. Six actual two-connection
races observe blocking and exercise same-revision retries versus conflicting
expected-head updates across all three isolation levels. Records remain until
the owner's reset. Runtime admission uses a transaction advisory lock plus a
row lock on the current pointer; later activation must hold a shared pointer lock
while checking its bound revision. PostgreSQL 17's row-lock contract is the
versioned authority: [PostgreSQL 17 explicit locking](https://www.postgresql.org/docs/17/explicit-locking.html).

For populated upgrade, start at `20261101120000` with current-v1 and a sealed final
selection whose expected-current ID matches that v1 publication. Run `upgrade/20261101_final_result_query_runtime.sql`. It
compares all retained data and seventeen API definitions, old v1 read/denial,
selected members and the absence of implicitly admitted runtime. End with a blank
rebuild and two generated schema/type exports before submission.

## Final Result readiness validation

Run `20261101_final_result_release_readiness.sql` with identity/query/Candidate/
selection/runtime and legacy publication/reader suites, exact API/ACL inventories
and generated types. Cover full Candidate and selected-artifact file/probe
coverage, exact registered content and runtime/actor bindings, pagination and
LCIA counts, invalid-later-batch rollback, actual freshness expiry, historical
idempotent receipt recovery and denial after runtime or manager revocation.
SQL fixtures are synthetic service attestations, not proof of remote bytes or
numerics; Release's separate actual HDF5/ZIP/Worker qualification owns that proof.

`regression/20261101_final_result_release_readiness.py` runs only against the
exact owner-reset `hdf5-final-879` database. Observe a real blocking relationship
for begin conflicts, proof retries and seal retries at all three isolation
levels; fresh-snapshot recovery must retain one receipt and exact complete
coverage. Immutable synthetic evidence remains for the owner-controlled reset.
`upgrade/20261101_final_result_release_readiness.sql` preserves populated v1
current publication, sealed final selection and admitted runtime plus all
21 prior API bodies. End with complete blank rebuild and two no-drift schema/type
exports. These local checks do not deploy, approve or activate a publication.

## Final Result activation validation

Run `20261101_final_result_release_activation.sql` and
`20261101_final_result_publication_packages.sql` with the preceding Final Result,
legacy release and exact API/schema contract suites. Prove service/ordinary-user
denial, exact approval replacement and historical retries, runtime/permission
revocation, fresh same-context verification, atomic activation before independent
post-activation observation, exact Result/version/publication resolution, direct
source-only mapping, withdrawal and historical execution retries without revival.
Complete ZIP tests must exercise both successful formats plus omitted Result,
missing/private support and future restrictive RLS denial after a cached read.
Synthetic fixture rows alone may suppress unrelated extraction/network triggers;
publication guards, identity arbitration and RLS stay enabled.

`regression/20261101_final_result_release_activation.py` requires the exact clean
owner-controlled `hdf5-final-879` database. Two actual clients must demonstrate
observed blocking for approval retries, activation retries and competing current
switches at READ COMMITTED, REPEATABLE READ and SERIALIZABLE. Recheck an approval
that expires while waiting on the publication lock. Exact historical rollback
must create a new record and preserve the old terminal record. Immutable synthetic
evidence remains for the owner reset, without bypassing guards or deleting audit.

Run `upgrade/20261101_final_result_release_activation.sql` on populated head
`20261101160000` with current v1 publication, sealed final selection, runtime and
readiness. Verify all existing rows and ACL/owner/configuration facts, exactly six
legacy dispatch changes, restored role/schema authority and continued v1 reads.
Finish with a blank rebuild and two identical schema/type exports. These local
synthetic tests do not authorize hosted activation or prove Edge/Platform adoption.

## Artifact-scoped final Result validation

Database #916 changes the query-row binding to the canonical Result digest in
the Candidate catalog. New paired publications require no global Result claim.
The migration preserves old identity records and stops if any earlier paired
query rows exist. Validate on a dedicated local PostgreSQL 17 instance with a
blank migration rebuild and regenerated schema snapshots. Run the full-schema
and API closure checks and the final Result query, Candidate, selection,
readiness, activation, ZIP and readback SQL suites.
Release #120 provides the actual HDF5/ZIP qualification with a synthetic Edge
actor and Worker reader. A semantic change bumps the Materialization dataset
version before the paired build. Verify that activation rejects different content
under an already-published UUID/version, including a superseded batch, and that
rollback restores the exact original artifact and downloads.

## Final Result recovery view validation

Run `20261101_final_result_release_recovery_views.sql` with the preceding release
suites. Prove exact null absence, manager-only admission, revocation after a cached
read, original/replaced/consumed approval recovery, exact activation identity and
withdrawn current behavior with no read-side mutation. The populated predecessor
fixture for `upgrade/20261101_final_result_release_recovery_views.sql` starts at
`20261101180000` with an existing legacy current and an approved v2 run. Preserve
all authority rows and old routine owners/ACL/configuration; only the existing
run DTO body changes. Legacy head format and null final Candidate remain explicit.
Finish with blank rebuild and identical twice-generated schema/types.

## Final Result public observation validation

Run `20261101_final_result_release_readback.sql` and
`20261101_final_result_publication_packages.sql` with the existing release, API
capability and full-schema suites. Cover partial numerical counts, runtime and
publication drift, expiry, malformed evidence, complete readable ZIP digests,
explicit inaccessible ZIPs, lost-ACK recovery, conflict, manager revocation and
withdrawal without resurrection. The storage trigger must prevent receipt and
verification timestamp replacement. SQL uses synthetic attestations; Release's
actual CLI/Edge/Worker fixture separately proves public numeric comparison,
corruption rejection and complete ZIP transport hashing. Neither proves hosted
JWT or production/browser qualification. Regenerate schema and API types from
the owned blank rebuild; additive inventory is one API routine, one private
guard and one trigger with no new numerical table. Run the populated
`upgrade/20261101_final_result_release_readback.sql` fixture from exact
`20261101200000` with an activated v2 run; preserve every existing run/publication
and predecessor function body/owner/ACL/configuration before restoring the latest blank head.

## HDF5 result binding validation

Also run `supabase/tests/20260805_full_schema_cutover.sql`: the additive query
contract includes four API functions, one private helper, three triggers, fifteen
constraints and three private RLS relations. Keep its exact inventory assertions
aligned with reviewed migration objects; retain the dedicated permission and
immutability behavior tests.

After a clean reset, run `supabase test db
supabase/tests/20261030_hdf5_result_query_bindings.sql` and the API closure plus
existing release-control-plane suites. The new suite exercises the real
service-role functions with rollback-only synthetic data: wrong Bundle,
incomplete axis, duplicate retry/conflict, two exact versions, immutable sealed
records, same-Bundle release binding, readback readiness, publication subset,
explicit wrong publication, revocation and browser denial. The local-contract CI
job includes this suite. Preserve populated package/release rows through the
additive upgrade and record that evidence separately from clean-reset proof.

Database tests prove registration and fresh descriptor scope, not file content
verification, caller RLS in Edge, HMAC transport, ZIP full-range authorization,
production performance or hosted deployment. Those need paired Worker, Edge,
Release and Platform qualification before rollout.

## Proof Matrix

For Database #958, run `20261108_calculation_certificate_admission.sql` on a
blank full-schema PG17 rebuild. Its 5741-process/25-method fixture uses the
normal Closure/evidence/admission RPCs and replaces the global manifest reader
with an exception oracle. V2 must succeed without that reader; both legacy
selection modes must retain their original behavior. Cover live manager/owner,
scope/policy/freshness, evidence expiry, snapshot and selected-row eligibility
rejections, plus an injected SQLSTATE 57014 with no partial job/event/audit.

On exact predecessor migration `20261108065201`, run
`upgrade/20261108_calculation_certificate_admission.sql`. It applies the actual
migration twice inside a rollback-only populated fixture, preserves existing
jobs/certificates/artifacts and unchanged façade/guard definitions/ACLs, and
retries an already admitted pre-upgrade job. After upgrading to HEAD, run
`regression/20261108_calculation_admission_transactions.sql` on the same owned
disposable project: it commits synthetic fixtures and submits/retries in real
separate transactions under a 16-second statement budget. Reset that project
afterwards. For Supabase's container runner, first expand sibling includes with
`python3 scripts/render_calculation_admission_proof.py upgrade --output <new-sql>`
or the `transactions` proof, then pass the rendered file to `supabase test db`.
Run the four Closure suites below, artifact-retention, build-claim
revocation, calculation-contract identity, OAuth and API/full-schema suites;
regenerate schema workspace/types twice without drift. Local cardinality and
the structural oracle do not prove hosted latency or real Worker calculation.
Production retry remains a separately authorized operation after deployment.

For Database #842, the local-contract job runs `20261014_snapshot_build_terminal_guard.sql`: terminal failures survive repeated polling without additional jobs or draft snapshots, while explicit service retry and completed-request refresh remain available. The API closure assertion must track the exact new migration head.

For the Database #834 / Worker #318 scanner r5 admission migration, run
`supabase/tests/20260722_scope_closure_release_binding_e2e.sql` after the normal
reset. Its warm fixture completes and reuses r4 evidence through the native
lease-fenced service RPCs, then uses the normal request command to prove that
unchanged scope/policy/data snapshot selects a new r5 request fingerprint, scan
execution and numerical snapshot UUID. Exact r5 retries stay idempotent and
distinct r5 tokens share one scan. Verify r4 worker-input/claim compatibility,
rejection of r4 completed evidence for r5 work, and a fresh r5 claim. Complete
that r5 scan through the lease-fenced result RPC, then admit a new r5 token and
exercise completed-scan claim, reuse and target-report finalization. Reject
stale completion/finalization leases and verify exact source numerical/bundle
bindings plus a distinct usable target certificate. Whole-row comparison must
preserve old checks, jobs, scans, snapshots, artifacts and frozen source records
through admission, completion and reuse. Also qualify applying the additive migration to a populated canonical
base; a clean reset alone does not establish upgrade preservation. Database
pgTAP covers admission and durable binding, not Worker metadata production or
Chrome preview/download acceptance; those require the matching r5-capable
Worker and original consumer warm-history test. Record unexecuted gates
explicitly when no task-owned PostgreSQL environment is available. The existing
`local-contract` CI job now runs the four directly related Scope Closure suites
listed below and `scripts/test_scope_closure_scanner_upgrade.sh`. The helper
requires the matching GitHub-hosted workspace and local Unix Docker context, then
resets its explicitly admitted isolated local project to canonical commit
`03939b8880f983d494406f0e10b213081b9f900a` / migration `20261011151720`,
uses the shared populated R4 fixture, and executes the actual R5 migration SQL
twice inside its rollback transaction. It verifies R5 admission, preservation of
other config fields and the existing history/lease/reuse assertions before
restoring current HEAD with local migrations. Future migrations do not enter
the bounded R4-to-R5 assertions. This database-contract evidence does not
qualify original R1 inputs, a hosted Preview branch, or browser acceptance.

| Change type | Minimum local proof | Stronger proof when risk is higher | Notes |
| --- | --- | --- | --- |
| `supabase/migrations/**` | `supabase db reset` succeeds | run the relevant SQL assertions under `supabase/tests/**`; inspect affected workspace objects if the migration was authored from workspace files | Record which migration and which SQL test files were exercised. |
| Review Member Contact readiness, activation, or binding | `supabase db reset`; run `supabase/tests/20260924_reviewer_contact_profile_activation.sql` | exercise the matching Edge command against an exact disposable Preview after the migration is available | Prove member-only access, missing/invalid/ready status, validated initial create, self ownership, state-100 publication, idempotency, publish-only version creation, optional rebinding, and current-bound-source fencing. Generic Contact-list behavior remains unchanged. |
| OAuth client registry, capability grants, or PostgREST pre-request authorization | `supabase db reset --no-seed`; run `supabase/tests/20260830_oauth_client_capability_foundation.sql`, `20260831_oauth_actor_command_capabilities.sql`, `20260806_api_contract_closure.sql`, and `20260805_full_schema_cutover.sql`; for an environment grant repair also run its populated upgrade harness, including `bash supabase/tests/upgrade/test_issue_638_oauth_cli_bundle_grant_upgrade.sh`; restart local Supabase before transport proof so the configured `public,api,graphql_public` schema list is active | with a locally signed test JWT containing `client_id`, prove an admitted relation read and representative create/save/delete command RPCs, reject raw table DML, an ungranted RPC, and a read-only-client mutation with SQLSTATE `42501`, then prove disabling the client invalidates prior access; repeat against exact Preview before persistent Dev | Supabase Auth owns OAuth client secrets and refresh tokens. Database state stores only public `client_id`, kind, enabled/revoked state, capability grants, and audit history. First-party sessions without `client_id` preserve existing `auth.uid()` behavior. Nine public relations require the read capability; raw table DML remains ACL-closed. Only the three actor-bound CRUD command RPCs use `DB-CORE-WRITE-01`; other first-party CLI commands use `CLI-RPC-01`. Both exact LifecycleModel bundle signatures must use `EDGE-BUNDLE-01`, and tests must reject any `CLI-RPC-01` fallback before the MCP client is admitted. The official Production CLI grant must be exactly `CLI-ALIAS-02`, `CLI-REVIEW-AUTHOR-01`, `CLI-RPC-01`, `DB-CORE-READ-01`, `DB-CORE-WRITE-01`, `NX-CORE-02`, and `EDGE-BUNDLE-01`; provision or repair it only through `api.svc_oauth_client_configure` after a serialization lock and exact before-state and route-manifest checks. A one-time automatic repair may select one client by the unique exact pre-change capability class, but must no-op on zero matches, fail closed on ambiguity, and never hardcode an environment client ID. Verify the exact after-state and one append-only audit event, then use the official CLI OAuth flow to create/read/update/read/delete one disposable LifecycleModel bundle without retaining identifiers or payloads in public evidence. The drift-repair migration must make every authenticated API ACL manifest-complete without changing ACLs or creating ambiguous overloads. Unknown routes fail closed, and the service-only configuration facade atomically replaces grants. Do not grant custom database access from OAuth scopes. |
| Auth identity/profile mirror Trigger or registered-user lookup | `supabase db reset --no-seed`; run the dedicated Auth profile synchronization pgTAP file plus the affected API contract and nearby identity-field regressions | rehearse a populated upgrade from the previous migration head with both an Auth-only identity and an existing private profile; prove backfill, metadata reconciliation, contact preservation, helper rename, and exactly one governed Trigger | `auth.users` remains authoritative. Prove insert/update/delete mirroring, an Auth-only lookup by normalized email, review-admin-only authorization, fixed empty helper `search_path`, no direct helper execution by application roles, and preserved RPC ACLs. The deferred Trigger must still synchronize before commit while remaining compatible with explicit same-transaction profile writes. |
| full application Schema cutover | `supabase db reset --no-seed`; run the `20260805`/`20260806` contract pgTAP files plus `20260807_data_product_consumer_facades.sql`; `scripts/test_full_schema_cutover_upgrade.sh` | restart local Supabase after config changes; prove explicit `public` core-table REST access, explicit `api` RPC access, rejection of `private`, and absence of the old `public` RPC route; on hosted Preview/persistent `dev`, also prove profile-less core access resolves to `public` after exact ordered Management API readback; repeat the populated upgrade against a production-shaped disposable copy before hosted deployment | Require the exact nine-table public allowlist, zero public routines/views/sequences, complete target placement, OID and exact-row preservation, trigger/policy/constraint parity, denial of internal Data API exposure, exact equality between external API grants and `private.api_capability_grants`, the exact authenticated `private.roles`/`private.reviews` read-only exception required by core-table RLS, bounded Data Product projections, stable TIDAS DTO/error behavior, a service-only boolean lifecycle review-admin predicate, and real traversal through each constrained façade family. When production has already recorded a later main hotfix, the populated upgrade must reproduce that ledger order, prove any older-version bridge is independently service-valid, and prove the same bridge is a strict no-op after cutover. Local Supabase may normalize custom schemas ahead of `public`, so local profile-less behavior is not hosted default-profile proof. Do not add compatibility views, duplicate tables, or dual-write paths. |
| Root/Reference Review schema, commands, or queue projections | `supabase db reset --no-seed`; run `supabase/tests/20260731_root_reference_review_v2.sql`, `20260802_root_grouped_review_queue.sql`, `20260809_rejected_reference_resubmission.sql`, `20260809_review_metadata_scope_basis.sql`, `20260812_reference_approval_scope_isolation.sql`, `20260926_review_workspace_stages.sql`, `20261021_review_one_current_approval.sql`, and `20260806_api_contract_closure.sql` | compare all six Admin/Member tabs on a production-shaped disposable copy; capture a bounded `EXPLAIN (ANALYZE, BUFFERS)` for representative queue cardinalities before hosted cutover | Review submission has no numerical-stability or upstream-completeness Gate. Prove seven-table state transitions, parallel active versions for the same table/id with exact version/checksum isolation, active/approved checksum reuse, unchanged rejected-revision re-entry, current JSON/approving-submission and finalized-Comment derivation, stale candidate rejection, Reviewer metadata draft/submission addition and revocation, isolated impacted-root lookup and Reference approval when unrelated Roots are incomplete, one-row-per-Root-or-Reference flat pagination/counts, and exact external grants. V5 must expose Admin `unassigned`/`in-progress`/`completed` and Member `pending`/`submitted`/`completed` stages while preserving V4 search, filter, sort, count, and authorization semantics. Batch eligibility is read-only and actor-scoped; execution commands independently revalidate. Final approval needs one currently assigned approving Comment even if others are pending/rejected; drafts, revoked/unassigned approvals and absence of approvals must fail in both preflight and execution. Admin rejection remains independent of opinion completion. Saving an active submitted Process/Lifecycle Model Root opinion resets its Comment to `0`, while terminal Reviews remain immutable. `private.reviews` must not contain scope snapshots or Root/Reference ID arrays; business `reviews[].id` contains Root candidates only; no rebind or history replay contract remains. Comment draft saves (`state_code = 0`) must persist only the editable draft and must not create Reference Reviews or append candidate Root hints; Approving Comment submission must create or reuse Reference Reviews and append candidate Root hints for unpublished targets; rejection opinions preserve evidence without acquiring dependencies. The retained grouped v2 compatibility queues and child relationship query continue deriving only direct or candidate-hinted Roots; the v3 main queues never derive parent membership. |
| Review queue lexical search | Run the Root/Reference baseline above plus `supabase/tests/20260909_review_queue_full_text_search.sql` and `20260811_search_text_source_switch.sql` after reset | Run rollback-only `supabase/tests/benchmarks/20260909_review_queue_search.sql` on an isolated local database; repeat against a production-shaped disposable copy before hosted cutover | V4 preserves empty-query V3 behavior and exact table/id/version identity. Prove all seven types, six tabs, Root/Reference independence, ACL/manifest closure, UUID, multilingual and per-family lexical parity, missing projection, combined filters and count-before-page. Record natural PGroonga plans and distinguish synthetic warm timings from hosted performance. |
| process/flow hybrid-search query shape, HNSW settings, executor role, or vector indexes | `supabase db reset`; run `supabase/tests/20260727_hybrid_search_staging_plan_governance.sql`, `supabase/tests/20260528_semantic_hybrid_candidate_helpers.sql`, `supabase/tests/20260528_hybrid_semantic_candidate_limit_hotfix.sql`, `supabase/tests/20260903_portal_flow_adaptive_semantic_v2.sql`, `supabase/tests/20260904_portal_flow_semantic_executor_alignment.sql`, `supabase/tests/20260905_portal_process_adaptive_semantic_v2.sql`, `supabase/tests/20260905_portal_process_semantic_executor_alignment.sql`, and `supabase/tests/20260905_next_hybrid_filter_adaptive_v2.sql`; for version-aware Portal changes also run `supabase/tests/20260902_portal_version_search_v2.sql` | Run the rollback-only Next profile with `node scripts/benchmark_next_hybrid_v2.mjs --local-container <isolated-database-624-container>`. After the migration reaches persistent `dev`, run the exact read-only `supabase/tests/benchmarks/20260727_hybrid_search_staging_explain.sql` profile against ref `submidrhbtknjxfympna`; compare process, broad-flow, Product-flow, and full-RPC timings/buffers with Issue #292; for adaptive Process or Flow V2, compare cold and warm buffers/timings for zero, small, cutoff, cutoff-plus-one, and broad candidate sets without changing the session's production-equivalent HNSW settings; rerun performance and security advisors | Use the benchmark's checked-in Edge route lexical parameter profile with its redacted real staging vectors; never synthesize lexical terms from the first Markdown tokens because shared headings create an artificial near-whole-table match. Do not use a seed-only Preview as production-cardinality proof, expose raw text/UUID/vector values, or run production `EXPLAIN ANALYZE`. Empty JSON filters must fold away under a custom plan. General and broad Process/Flow paths retain strict-order iterative HNSW with one 10x semantic bound and a 200-row floor. Version-aware Portal geography/access-level and authenticated Next canonical filters may route to exact distance evaluation only after a bounded 2,001-key probe proves at most 2,000 exact-version candidates; prove zero-match behavior, both sides of the cutoff, complete source-table filter/RLS recheck before output, exact-version identity, deterministic ordering, stable result digests, and no duplicate vector index. A Next public candidate projection may contain only public-state search keys, must have no external grant or embedding, and is never an authorization or hydration source. Executor changes must prove the applicable public executor remains NOLOGIN/NOINHERIT/NOBYPASSRLS under exact public-state policies, the internal caller remains admitted, and external roles remain denied. `my` and `te` stay JWT/team-bound on authenticated RLS. |
| Legacy latest-Flow lexical payload working set | `supabase db reset --no-seed`; run `supabase/tests/20261004_flow_lexical_payloads.sql`, `20260811_search_text_source_switch.sql` and the Process/Flow Hybrid proof row above | On an isolated Database #774 project reset to `20261002154951`, run `python3 scripts/benchmark_flow_lexical_payloads.py --local-container supabase_db_database-engine-774 --output /tmp/flow-774-benchmark.json`; then reset to head | Preserve complete ordered payload/rank/version/total digests for broad, deep-page, narrow, zero, type and contributed cases. Prove history/latest mismatch, residual JSON, classification object/array, emission exclusion, UUID, owner/state/team isolation and exact count before page. Require natural page-bounded exact-key hydration and fewer temporary blocks. Synthetic warm latency is not hosted latency proof; semantic/fallback kernels remain unchanged. |
| Contact, FlowProperty, Source, or UnitGroup Semantic/Hybrid pipeline, RPC, or HNSW index | `supabase db reset`; run `supabase/tests/20260727_foundation_dataset_semantic_hybrid_search.sql`, `supabase/tests/20260514_embedding_derivative_trigger_scope.sql`, `supabase/tests/20260727_hybrid_search_staging_plan_governance.sql`, `supabase/tests/20260528_semantic_hybrid_candidate_helpers.sql`, and `supabase/tests/20260528_hybrid_semantic_candidate_limit_hotfix.sql` | on the exact Preview branch, run bounded cursor backfill pages and drain both extraction and embedding queues; prove zero terminal failures and full eligible-row derivative counts; smoke `tg`/`co` explicit-team scope, `my` explicit-state scope, `te` explicit-readable-team plus state scope, and missing/foreign-team fail-closed behavior; after merge to persistent `dev`, capture redacted real-parameter `EXPLAIN (ANALYZE, BUFFERS)` for Semantic and Hybrid queries across all four datasets, compare timings/buffers, then rerun performance and security advisors | Never do a synchronous whole-table migration rewrite. Backfill is service-only, capped at 500 rows, idempotent, and uses compact queue payloads. A blank-version row is ineligible because it has no stable worker identity: count it as a data-quality exception and never guess a version or enqueue it. Helpers require exact table/RPC allowlists, `tg`/`co`/`my`/`te` visibility, PGroonga escaping, custom plans, and strict-order HNSW scans; derivative writes must not change authored `modified_at`. Team Data requires an explicit team readable by the authenticated actor. A small table may correctly choose a sequential scan. Do not run production `EXPLAIN ANALYZE` or retain raw vectors, search text, IDs, or private row values in evidence. |
| Database A `search_text` expand, canonical Search RPCs, or bounded replay enqueue | `supabase db reset --no-seed`; run `scripts/test_search_text_array_upgrade.sh`, `supabase/tests/20260810_search_text_expand_and_canonical_search_rpcs.sql`, `supabase/tests/20260810_search_text_array_and_review_guard.sql`, `supabase/tests/20260731_flow_identity_derivative_fence.sql`, `supabase/tests/20260729_extracted_md_lexical_search_contract_v2.sql`, `supabase/tests/20260613_hybrid_search_query_terms_escape.sql`, and `supabase/tests/20260806_api_contract_closure.sql`; run `python scripts/build_schema_workspace.py --environment local --schemas public api private util archive` and `python scripts/build_database_types.py --environment local`, then require `git diff --exit-code -- supabase/workspace` | on the exact Preview branch, confirm the migration applies and the generated-workspace/type-drift CI gate is green; record any service-role ACL change in the Issue and PR | Database A keeps all seven `search_text` columns nullable `text[]` values with no default. The production upgrade requires the additive scalar columns to remain empty and dependency-free, then replaces them without rewriting the seven table heaps; it fails before changing any column when that contract has drifted. The later backfill writes the complete projection. State 20/100 rows permit only `extracted_md`, `search_text`, `embedding_ft`, and `embedding_ft_at` outside the review-controlled command context, while derived updates do not advance authored `modified_at`; existing anon/authenticated table-write revocations remain the boundary. Flow treats the same four fields as guard-neutral, and the canonical RPCs have exact no-overload signatures with manifest-matched ACLs. Formal hybrid filters are `jsonb`; formal `page_size` and `page_current` are `integer`; text/bigint conversion stays at the existing private boundary. Database A provides only bounded enqueue: historical backfill is the workspace#565-coordinated Release 1 operational gate after Edge double-write deployment and is never run by this migration. Database B owns the index/source switch, Database C old-index cleanup, and Database D old-RPC cleanup. |
| Transactional extraction for Flow, Process and LifecycleModel | Run the dataset extraction, webhook governance and JSON derivative trigger pgTAP suites. | Verify unread reuse and claim overlap in separate transactions, a stale conditional PATCH through PostgREST, and both orders of old/new completion with the Edge consumer. | Compare identical batch DML, request/queue bytes and commit-to-drain time under the configured cron. |
| Database B `search_text` lexical source switch or PGroonga cutover gate | `supabase db reset`; run `supabase/tests/20260811_search_text_source_switch.sql` plus the adjacent Search/Hybrid regressions; verify all seven new indexes are valid, ready, live, single-column, explicitly opclassed, and configured for TokenBigram/NormalizerAuto; prove the array-boundary and newline counterexamples, multilingual and UUID terms, grant-free gate behavior, and a selective 20,000-row `EXPLAIN (ANALYZE, BUFFERS)` that names the new index; regenerate `supabase/workspace` and `database.types.ts` from the exact local state and prove deterministic no-drift | before any persistent-Dev migration application, deploy Edge array writes, prove 100% eligible-row non-NULL coverage and zero terminal derivative failures, and run remote catalog plus read-only smoke checks; only then may the source switch be considered for cutover | The migration changes only the lexical source from `extracted_md` to `search_text` and preserves permissions, visibility, filters, ordering, pagination, ranking, UUID fast paths, wrappers, and old extracted_md indexes/RPCs. The gate distinguishes an empty fresh database (allowed) from an existing database with any missing projection (SQLSTATE `55006`, blocked). Do not claim performance from `enable_seqscan = off` or a tiny table, and do not use array position as ranking weight. |
| Process Search actor-draft or Hybrid/Search lexical contract | `supabase db reset`; run `supabase/tests/20260730_extracted_text_and_embedding_flag_retirement.sql`, `supabase/tests/20260613_hybrid_search_query_terms_escape.sql`, `supabase/tests/20260727_foundation_dataset_semantic_hybrid_search.sql`, and `supabase/tests/20260729_extracted_md_lexical_search_contract_v2.sql` plus the nearby semantic/HNSW and guarded-rebuild regressions | on the exact Preview branch, smoke all seven v2 Hybrid RPCs and `search_processes_latest_v2`; for `owner_draft_only`, cover actor-owned state-zero rows with null and non-null team/review workflow metadata and prove non-owner/non-zero rows remain excluded | `owner_draft_only` is an actor-plus-state calculation filter: `team_id` and `review_id` are workflow metadata, not ownership gates. Search uses the current `search_text` PGroonga source. A PGroonga index may still appear as `unused_index` with `idx_scan = 0` after use; require a direct `EXPLAIN (ANALYZE, BUFFERS)` naming the index before classifying or dropping it. |
| embedding queue selector or per-scope backpressure | `supabase db reset`; run `supabase/tests/20260728_embedding_queue_selector_plan_governance.sql` and `supabase/tests/20260525_embedding_backpressure_and_deferred_queue.sql` | on persistent `dev`, capture a redacted real-queue `EXPLAIN (ANALYZE, BUFFERS)` before and after the append-only migration; prove the visible queue is scanned once, policy is resolved once per distinct scope, active counts are aggregated once per scope, terminal failures stay zero, and the queue drains under the checked-in policy defaults | Never correlate a full active-queue count with every visible job. Preserve retry ordering, stale-job cleanup, per-scope admission, and the default `max_in_flight` values. Any temporary staging-only policy ramp must be bounded, monitored for HTTP/queue failures, and restored before handoff; do not use higher concurrency to hide selector cost. |
| Performance Advisor index or table-bloat governance | `supabase db reset`; run `supabase/tests/20260608_missing_fk_support_indexes.sql` and any affected domain regression | run `supabase db lint --level warning`; compare the relevant Performance Advisor notices on Preview and persistent `dev`; for physical compaction, follow the hooks maintenance-window procedure below | An unused-index notice alone is not permission to drop HNSW, GIN, PGroonga, FK-supporting, or other workload-sensitive indexes. `VACUUM FULL` is never part of the automatic migration path. |
| guarded atomic owner-draft FP/UG alias primitive | `supabase db reset`; run `supabase/tests/20260711_guarded_dataset_alias_batch.sql` and the legacy `supabase/tests/20260404_dataset_command_rpcs.sql` | prove both the replay-capable whole-plan function and per-dimension executor have no API grants; exercise them only through postgres-owned test wrappers; retain the exact `dataset-alias-plan.v1` envelope, ordered time plus length-time batches, 25-row/20-exchange and 27-row/39-exchange scopes, public/foreign rejection, exact factors, live closure, hashes, and all-or-nothing audit proof | This is an internal mutation primitive after protected cutover. It never publishes or changes `state_code`; direct authenticated and service-role execution remains revoked. |
| protected one-shot owner-draft FP/UG execution | `supabase db reset`; run `supabase/tests/20260715_protected_dataset_alias_execution.sql`, `supabase/tests/20260711_guarded_dataset_alias_batch.sql`, both derivative rebuild suites, and the rollback-only statement-timeout fault assertion under `supabase/tests/preview/**` | on the exact hosted Preview ref, run `node supabase/tests/preview/protected_alias_rest_e2e.mjs --expected-preview-ref <ref>` and prove real authenticated success, atomic business rollback, concurrent duplicate admission, lost response, HTTP timeout, status-only recovery, exact 52 rows/59 exchanges/55 audits plus 23-flow + 27-process child admission, 309 unrelated-exchange preservation, and zero actor-scoped fixture residue; also retain the exact authenticated preflight/gate/admit/read ACLs and service-only executor, trusted server context, canonical plan/freeze/approval binding, immutable live-gate hashes, 180-second window, owner/state fences, zero legacy RPC grants, six unchanged support snapshots, and all-terminal causal aggregate proof | Hosted fixtures must hard-fail outside the exact disposable Preview, use separate Auth actors/UUID namespaces, emit redacted evidence, and clean up only their own rows, ledgers, queue items, failures, audits, and users. If a disposable Preview lacks `project_url` and `project_secret_key`, the fixture may create only two exact scenario-scoped Vault values after ref/URL binding, must refuse every pre-existing same-name value, and must delete them by exact name, description, and decrypted value; cleanup failure revokes but retains the actor identity for recovery. Pure BAFU owner-draft data may use the released tool directly on production only after a fresh production freeze and exact human approval; Preview/Dev validate shared capability and never replay BAFU data. No retry, approval reuse, publication, `state_code` change, raw SQL fallback, broad queue cleanup, or client-supplied desired PostgreSQL hash is allowed. |
| Time-alias v2 protected lifecycle, fresh closure, or terminal read | `supabase db reset --no-seed`; run `supabase/tests/20260922_foundry60_time_alias_v2_protected.sql`, `supabase/tests/20260923_foundry60_time_alias_v2_rollback.sql`, `supabase/tests/20260924_foundry60_time_alias_v2_terminal.sql`, and the focused `supabase/tests/20260926_foundry60_time_alias_v2_current_closure.sql` | prove that the batch executor and the fresh closure bind the target support by exact identity (the locked target flow property must reference the declared unit group by id, exact version and reference kind, with an absent kind as the canonical default) and that the fresh closure re-verifies the plan's bound support (canonical target property and unit group, the source alias flow property and its declared source unit group) and the exact global incoming occurrence set of the changed Flows across all owners and states on every read, so a support or consumer change after the run yields `live_closure_proof = false` and the public read cannot report `passed`/`applied`; a restored snapshot reads back passed, unrelated canonical-Time consumers stay outside the plan, and the diagnostics never carry a foreign row payload | Time's exact math, write set, request/receipt shapes, nullable-FU semantics and historical v1 behavior are unchanged; the executor path re-uses these rules under its own locks, so a legitimately applied wire run keeps passing |
| guarded owner-draft flow/process derivative rebuild | `supabase db reset`; run `supabase/tests/20260714_guarded_dataset_derivative_rebuild.sql` and `supabase/tests/20260715_guarded_dataset_derivative_rebuild_batch.sql` plus nearby webhook, embedding queue, and dataset-command regressions | retain the single-process v1 ACL/envelope/error contract; prove flow/process snapshot, fence, staging, quarantine, dispatch, proposal, commit, and terminal parity; prove the internal admission/read helpers have empty search paths and no anon/authenticated/service-role grants; reject 0, 51, duplicate, foreign, public, non-draft, incomplete, or desired-hash-drift targets before any child/audit/quarantine effect; atomically bind 1..50 children to supplied frozen baselines and actual post-write primary snapshots; and require exact 50/50, 23-flow + 27-process live primary, committed proposal, fresh vector, terminal audit, queue/failure drain, and completed-snapshot proof before aggregate completion | The compatible public v1 admission remains one process. Protected alias execution alone may invoke the private batch primitive in its mutation transaction. The primitive has a five-second lock wait, takes stable table/id/version row locks rather than a broad table write lock, validates every target before effects, never reports replay, and never retries. Nonterminal drain/failure phases retain each target fence. `completed`, `stale`, or `failed` may release it only after request-specific work and pre-existing worker windows are drained. |
| protected derivative scheduler or cron activation | Run the two guarded derivative suites above, `20260525_embedding_backpressure_and_deferred_queue.sql`, `20260728_embedding_queue_selector_plan_governance.sql`, and `20260923_derivative_scheduler_budget.sql` on x64 after a clean rebuild; run the complete `20260923_derivative_scheduler_{benchmark,history_profile}.sql` cohorts in a parallel ARM64 local job with a clean build and `supabase db reset --no-seed` between them to isolate rollback-created physical pages; run `python3 scripts/test_configure_derivative_scheduler.py` | In a dedicated disposable stack, run the `20260923_derivative_scheduler_{concurrency,upgrade,activation}.py` regressions; qualify exact-head Preview enable/rollback/enable with the versioned operation, then a fresh native test-account request after production activation | Preserve default five visits, max 25 actual row locks/visits, five combined external transitions and at most five waiting audits. Prove actor/batch fairness, readiness behind waiters, locked-peer progress, advisory overlap, provider pause/ACK/failure paths, historical row/heap preservation, and unchanged public envelopes. The two synthetic profiles explicitly use transaction-local `jit=off`, matching the qualified production setting, with a ten-minute statement ceiling; receipts include JIT settings. Record synthetic tick counts and single-call p95 separately from hosted worker latency. Cron activation must bind full before/job/project/function/head state in REPEATABLE READ through the supported `cron.alter_job` API; concurrent admin command changes must raise 40001 without overwrite. No automatic apply retry; unknown responses require read-only reconciliation. |
| guarded Step 3 owner-draft public-flow identity rewrite | `supabase db reset`; run `supabase/tests/20260716_guarded_dataset_flow_identity_mapping.sql`, `supabase/tests/20260716_guarded_dataset_flow_identity_mapping_v2_contract.sql`, and the two guarded derivative rebuild suites; run both `protected_flow_identity_actor_lifecycle_contract.mjs` and `protected_flow_identity_residue_readback_contract.mjs` with `node --test`, then run the transport contract; before requesting Hosted execution approval, run the exact read-only transport path with `node supabase/tests/preview/protected_flow_identity_rest_e2e.mjs --transport-preflight-only --expected-preview-ref <ref>`; only after that proof passes may an outer-frozen one-shot Hosted E2E run with `node supabase/tests/preview/protected_flow_identity_rest_e2e.mjs --expected-preview-ref <ref> --scenario-namespace <fie2e-hosted-24hex> --request-id <uuid> --private-temp-dir <absolute-0700-empty-dir> --recovery-ipc` | prove authenticated-only preflight/process/read/finalize/recovery/lookup plus zero-write-cancel ACLs; exact actor/environment/policy/artifact and actor-wide request/text/identity hash-domain non-reuse; prove each disposable actor uses outer-frozen deterministic selectors, is registered before create, verifies an acknowledged create by GET-by-ID plus exact metadata, durably checkpoints its exact ID/selectors through outer-owned IPC before sign-in or fixture mutation, recovers a lost/malformed create only by one exact filtered email/fixture/request/namespace/role match, is globally logged out and hard admin-deleted, and is absent only after GET-404 plus a fresh empty exact filtered census; require cleanup to hold the derivative coordinator lock and accept only pre-external-dispatch exact children; require a transaction-external, read-only 39-surface zero-residue census covering Auth, capture children, scope/ledger/permit/invocation rows, derivative request/proposal/permit rows, live and archived queues, failure tables, pg_net, audits, primary/support fixtures, global exact-name Vault rows, fault hooks, and fixture DB sessions; one active wrapper invocation, memory-only raw permit custody, persisted token hash/generation only, atomic success rotation, old-permit rejection, and no permit consumption on malformed/authorization failure; prove the public process/finalize surface is three-argument only, exact replay/read/lookup never returns a permit, lost-preflight-response lookup is exact and read-only, and continuation uses a fresh human-approved recovery bound to observed scope state/whole proof that supersedes the old permit; retain 1-based scope/process/rewrite ordinals with 0-based exchange indexes; source owner-draft and exact non-owner public Elementary target/support guards; quantitative reference FP/UG/reference-unit identity; server-side reconstruction that changes only five reference fields; exact collision and pending/blocker occurrence ledgers; process-atomic audit plus one-target derivative admission; cancel success only for an untouched sealed scope with exact receipt/operation/plan/scope proof and zero ledger/audit/derivative/permit progress; read-only cancel replay plus foreign/anonymous/post-primary rejection; zero approved-source residue; dynamic 1..50 causal derivative proof; failed/stale child output with exact current primary/snapshot hashes; distinct derivative-only compensation-plan lineage; and terminal finalization only after every primary/audit/protected/derivative closure and completed wrapper invocation/generation proof passes. The hosted proof additionally binds the exact non-production ref, runs an authenticated read-only database transport proof through the same selected URL, exact native Supabase CLI, exact regular nested Docker executable, and exact cached `pg_prove` image ID/RepoDigest/platform; missing or mismatched images fail before database transport and are never pulled automatically. Every DB file sets and asserts its exact application name in-connection. The proof binds the child environment and network path before any disposable actor is created, then uses real owner/foreign authenticated JWTs across capture/read/process/finalize fences, proves live-drift fail-closed, full post-primary rollback, a true two-process same-permit race with exactly one winning first mutation, immediately captures recovery selectors after each committed process, rejects a stale permit, completes the second process, and performs one guarded finalize with two exact audits/derivative children before zero-residue cleanup | Do not copy the Step 2 180-second token, three live gates, pg_net one-shot dispatch, or fixed 50/23/27 reader. Credential/ref/hash checks and a connector-side SQL query are not substitutes for the exact runner transport proof; direct and pooler URL evidence are not interchangeable. The offline actor-lifecycle and residue contracts exercise failure/recovery and readback rendering/parsing without Hosted authority; they do not replace or authorize the full Hosted run or its independent Auth/SQL zero-residue execution, which remain deferred until the exact head, outer recovery envelope, and Preview authority are frozen. The read-only transport mode creates zero actors and writes zero primary rows. The full runner repeats the same proof before actor creation, so an operator-network failure cannot leave disposable identities. The outer wrapper creates and owns the exact private temp directory, durably fsyncs every secret-free checkpoint before returning the exact IPC ACK, owns recovery after signal, crash, ambiguous create, or derivative fast-path refusal, independently proves descendant quiescence plus temp removal, and must independently repeat Auth and SQL residue readback without ever relaunching the mutation runner. If inner cleanup cannot globally log out an actor, it retains that actor and performs no hard DELETE. Outer recovery may issue exactly one service-role password reset to a fresh memory-only value, sign in only the exact actor ID, require acknowledged global logout, then hard-delete and prove GET-404 plus a fresh empty census; an ambiguous reset, failed/wrong-ID sign-in, or ambiguous/failed logout retains the actor, performs no DELETE, and cannot be retried under the same authority. The original actor password, JWTs, service key, database URL, and raw permit may never enter checkpoint, journal, evidence, or durable environment files. The Step 3 scope is durable and process-atomic. A scope read resumes from durable evidence; the exact scope lookup resolves a lost preflight response, while exact replay is proof-only and no read/replay mints or discloses a permit. Wrapper loss, ambiguous responses, deterministic domain rejection, and derivative readiness after exit require a separate fresh exact recovery approval; there is no automatic retry or approval reuse. Cancellation is an abandon path only before any primary evidence and never rolls back or releases a partially written scope. A terminal derivative failure remains `derivatives_pending`, never auto-retries or replays primary, and requires a new single-target plan/freeze/exact approval before its request-ID causal proof is eligible. Source/public/support rows, `state_code`, publication, deduplication, merging, and summing are outside this capability. The hosted fixture is one disposable 305-source/two-process universe, creates the two exact branch-local Vault values only when absent, never invokes a revoked RPC as `anon`, keeps raw permits in memory/stdin only, stores rendered credential-bearing SQL only in mode-0600 files inside the outer-owned private temporary directory whose inner and outer removal proofs are terminal, and removes only namespace-bound rows/users. Live BAFU plans/freezes remain post-Step-2/post-dependency artifacts and are never generated by database tests. |
| guarded atomic owner-draft before-content save | `supabase db reset`; run `supabase/tests/20260921_guarded_dataset_save_draft.sql` and the legacy `supabase/tests/20260404_dataset_command_rpcs.sql` | run `bash supabase/tests/regression/20260921_guarded_dataset_save_draft_concurrency.sh` against the task-owned disposable database only; the runner refuses any other container or URL and refuses to start when its exact fixture identities already exist, so cleanup owns only rows it created | `api.cmd_dataset_save_draft_guarded(p_table, p_id, p_version, p_json_ordered, p_expected_json_ordered, p_model_id, p_rule_verification, p_audit, p_model_version)` locks the exact table/id/version row, re-derives the fresh actor, requires owner state-0, compares the complete stored before image with the caller's expected JSON object by JSON value equality, and only then calls the unchanged `api.cmd_dataset_save_draft` writer in the same transaction. It copies no write, trigger, derivative or audit logic, adds no default overload, keeps the legacy signature, ACLs, audit and behavior, and adds one exact-signature manifest row using only the existing `DB-CORE-WRITE-01` capability. The required before argument has no default, so omission cannot resolve the guarded RPC; explicit null/non-object before images are refused with `DATASET_BEFORE_CONTENT_REQUIRED`/400, stale or altered before images with `DATASET_BEFORE_CONTENT_CHANGED`/409 and no payload disclosure, and non-draft owner states with `DATASET_STATE_NOT_DRAFT`/403 after the existing `DATA_ALREADY_PUBLISHED`/`DATA_UNDER_REVIEW` codes; foreign, anon, reviewed, published, example, nonexistent and invalid-table inputs stay closed with no primary change and no write audit. JSON value equality follows PostgreSQL semantics: object key order, whitespace and numeric scale are equal, JSON array order and added or missing keys are not. The concurrency runner must observe the competing writer blocked with `wait_event_type='Lock'` while the first writer's transaction provably holds the row lock behind the task-owned advisory barrier, and it must keep proving that the legacy unguarded command still accepts the stale writer. Cross-language hash equivalence is never invented here; Foundry and CLI bind their own contract hashes to the same complete payloads. |
| approve or direct-publish lifecycle closure | `supabase db reset`; run `supabase/tests/20260728_review_publication_path_roles.sql`, `supabase/tests/20260405_review_workflow_rpcs.sql`, `supabase/tests/20260404_dataset_command_rpcs.sql`, and `supabase/tests/20260902_process_model_version.sql` | inspect the affected function ACLs and fixed search paths; retain lock-order evidence for Process/LifecycleModel composition changes; run `supabase db lint --level warning` and distinguish existing extension/dynamic-temp-table findings from new warnings | Prove Lineage is read-only; RequiredSupport approve/publish linkage remains active; ILCD `processInstance` is authoritative for source Process dependencies; `public.processes.model_id` plus `coalesce(model_version, version)` is authoritative for generated model-result membership; new writers preserve the exact LifecycleModel version even when the Process version differs; null `model_version` retains only the legacy same-version fallback and never resolves to the latest Model; stale, missing, or malformed `json_tg` does not change review closure; private and missing composition dependencies share one safe public error shape; unknown Process/Flow paths fail closed; and approve/direct-publish operations write no dataset, review, comment, or audit state after a failed assertion. These whole-graph assertions do not run during `cmd_review_submit`. A same-id/version paired row is a dependency only when it exists. |
| review submission or Review Admin quality-diagnostic schema/RPCs | `supabase db reset --no-seed`; run `supabase/tests/20260404_review_submit_rpc.sql`, `20260813_review_quality_diagnostic.sql`, `20260819_retire_review_submit_coordinator.sql`, and `20260806_api_contract_closure.sql` | include owner/state/transaction admission, exact role partition, diagnostic active-run reuse, fresh post-terminal execution, service-role claim/result recording, report readback, review-state isolation, and retired coordinator surface assertions | `api.cmd_review_submit(text, uuid, text, jsonb)` is the only review-submission command and never enqueues or waits for a Worker quality result. Only Review Admin may manually start and read the combined completeness/numerical diagnostic. `clear`, `findings`, `not_evaluable`, and execution failure are informational and must not block assignment, approval, or rejection. Legacy request, Gate, and Worker rows remain audit history only; their RPCs, triggers, cron, and production runners are retired. Worker diagnostics and Edge orchestration require separate repository proof. |
| `worker_jobs` lifecycle schema or RPCs | `supabase db reset`; run `supabase/tests/20260531_worker_jobs_foundation.sql` and `supabase/tests/20260829_private_schema_p0_controls.sql` | add any job-family-specific coordinator SQL tests affected by the change | Prove claim/reclaim, lease-token fencing, active and terminal-maintenance idempotency, exact-request negative admission, concurrency keys, status transitions, coalesced heartbeat events, and RLS/direct-access boundaries. Lease-only renewal must report `eventEmitted=false`, must not change business `updated_at`, and must not append events; progress regression updates current state without creating bucket history, and current diagnostics must not be copied into event history. A recorded `completed` result must atomically normalize both the job and terminal event to progress `1`; blocked and failed jobs retain their actual progress. |
| AI worker queue or suggestion service facade | `supabase db reset`; run `supabase/tests/20260825_ai_worker_contract.sql` and `supabase/tests/20260531_worker_jobs_foundation.sql`, `supabase/tests/20260829_private_schema_p0_controls.sql`, and `supabase/tests/20261011_ai_queue_deadline_recovery.sql` and `supabase/tests/20261011_ai_deadline_fresh_clock.sql`; run `supabase db lint --level warning` | on disposable Preview/Dev, call enqueue/read through Edge with two real authenticated actors, then run the matching Worker against `worker_queue=ai` and prove claim/heartbeat/complete-partial-failed readback without Process/Flow row mutation | Preserve service-only ACLs, exact requester scoping, v1 payload/result schemas, active-request idempotency, the absolute 16 MiB DB cap, lease fencing, hidden payload/internal diagnostics, and the generic `ai` queue identity. Deadline proof must cover exact/elapsed/future/null boundaries, the 50-row cap and a larger backlog, lost-lease recovery at max attempts, locked-row peer progress, concurrent cancellation and renewed leases, unchanged live heartbeat/result/replay, expired retry rejection, fresh re-enqueue and canonical history preservation. Cross-deadline long-transaction and real row-lock-wait retries must use fresh post-lock time; cancellation/claim/retry audit clocks must match their actual transitions. Run the exact owned-local `supabase/tests/regression/20261011_ai_deadline_concurrency.py`, no-consumer `supabase/tests/regression/20261011_ai_deadline_scheduler.py`, and rollback-only `supabase/tests/upgrade/test_ai_deadline_upgrade.py` plus fresh lock-wait `supabase/tests/regression/20261011_ai_deadline_clock_wait.py` and already-applied forward-upgrade `supabase/tests/upgrade/test_ai_deadline_clock_upgrade.py` with new receipt paths; these harnesses permit only the exact owned local target. Provider calls and AI result quality belong to Worker/Edge proof, not SQL tests. |
| legacy lifecycle cleanup after `worker_jobs` cutover | `supabase db reset`; run `supabase/tests/20260531_worker_jobs_foundation.sql`, `supabase/tests/20260531_worker_jobs_legacy_lifecycle_cleanup.sql`, and `supabase/tests/20260602_worker_legacy_table_retirement_audit.sql` | verify production queue drain/cutover and archive availability separately before applying the cleanup migration to `main` | The cleanup disables legacy pgmq delivery surfaces, archives `public.lca_jobs`, `public.lca_package_jobs`, and `public.dataset_review_submit_jobs` into `archive.worker_legacy_job_table_rows`, and physically retires those legacy tables with `DROP TABLE ... RESTRICT`. |
| Ordinary LCA result corrections | Run `supabase/tests/20261214_lca_result_corrections.sql`, `20260603_lca_worker_job_projection.sql`, the retention, calculation identity, full-schema and API closure suites after a blank rebuild. | Apply the migration after inserting synthetic prior jobs, compare pre/post-upgrade responses before binding, exercise competing registrations from two sessions and regenerate schema and types twice. | Verify actor and demand isolation, package rejection, cache and index drift, both solve types and exact withdrawal. Live artifact verification and hosted rollout remain separate. |
| worker-produced domain artifact/state contracts after legacy table retirement | `supabase db reset`; run `supabase/tests/20260603_worker_domain_artifact_contracts.sql` and `supabase/tests/20260829_private_schema_p0_controls.sql`; run `python scripts/check_generated_workspace_legacy_tables.py` after refreshing generated workspace output | inspect `util.worker_domain_traceability_violations` on the target remote after deployment | Prove retained `lca_package_*`, LCA result/cache, and legacy review-submit diagnostic rows are documented as domain or audit history rather than lifecycle authority, new post-cutover rows remain traceable to `private.worker_jobs`, package-domain FKs restrict canonical job deletion, package retention preview remains non-mutating, and database-only apply fails closed in favor of Worker object-first GC. |
| TIDAS package export request-cache or artifact read lifecycle | `supabase db reset`; run `supabase/tests/20260806_lca_package_capability_facades.sql`, `supabase/tests/20260810_issue_448_package_ownership_and_attempt_diagnostics.sql`, `supabase/tests/20260810_issue_455_mutable_export_terminal_refresh.sql`, and `supabase/tests/20260910_selected_export_refresh.sql` | on the exact Preview/Dev revision, create a `current_user` package, mutate the actor-owned dataset, submit again, and verify fresh package/Worker identities plus current ZIP contents | Preserve advisory-lock and active-job idempotency for every scope while refusing completed artifact reuse, including one or multiple `selected_roots`. Prove both ready-cache and completed-Worker fallback paths, old-job artifact readback, and absence of old artifacts on a refreshed pending job. Qualify unchanged-version root edits and dependency-only edits through a non-production Worker/ZIP round trip; SQL completion fixtures alone do not prove ZIP contents. Owner authorization stays canonical-job/cache based, and current diagnostics remain distinct from event history. |
| canonical LCI/LCIA release control plane | `supabase db reset`; run `supabase/tests/20260716_lci_lcia_release_control_plane.sql` and `supabase/tests/20260623_data_product_publication_mvp.sql` | also run `supabase/tests/20260603_worker_domain_artifact_contracts.sql`, `supabase/tests/20260608_missing_fk_support_indexes.sql`, and local `supabase db lint --level warning`; use a disposable Preview for authenticated Edge/REST transport proof | Prove API/publishable key without user session is 401; ordinary session is 403; manager prepare/approve/publish/readback succeeds only for exact hashes; service can finalize four artifacts but cannot write tables, approve, or publish; retries are idempotent; Calculation Bundle projection accepts legacy zero-download packages but requires new semantic sets to contain exactly five unique role/group/filename/media-type bindings with valid hash/size/count refs and returns them separately as `productDownloads`; every source Process has one self-mapped Unit Process plus one LifecycleModel and Result Process; generated datasets stay out of authoring tables; public Process projections expose identities but no object locator; published artifacts are pinned and immutable; unpublish removes current projection without deleting artifacts. |
| Portal public catalog, capability, Hybrid search, Exchange, or LCIA numeric projection | on a uniquely named isolated local project, complete a blank `supabase db reset`; run every `supabase/tests/*portal_*.sql` file plus `20260806_api_contract_closure.sql`, `20260623_data_product_publication_mvp.sql`, and `20260716_lci_lcia_release_control_plane.sql`; compile every `contracts/portal/*.schema.json` in strict Draft 2020-12 mode; run `python3 scripts/build_portal_contract_types.py` twice and `python3 scripts/build_portal_contract_types.py --check`; run the immutable projection-manifest static check and `scripts/test_portal_projection_upgrade_recovery.sh`; filter `supabase db lint --level warning` to the Portal surface and require zero findings; regenerate the five-schema workspace and public/api TypeScript types twice with no drift | run the exact clean local `release`, `sparse-zero`, and `sparse-199` benchmark profiles, including Process/Flow empty and filtered Facets plans, zero spill on the narrow empty path, 12-term Hybrid, broad/selective filters, `name_asc`, cursor page two, raw-ANN branch evidence, parseable shared buffers below 750,000 total/250,000 read blocks, and schema-valid completion under the 20-second Hybrid statement budget; record Hybrid latency and plans for later optimization without a p95 or sub-8-second release gate; on exact Preview, probe the explicit `api` profile with a publishable key and no user JWT, including the exact Portal Hybrid PostgREST body and strict response schema; run a real matching Worker V3 job through begin/batch/status/seal/package-ready, simulate reclaim with a new job lease and job-level package readback, then run the Release package-publish/finalize/visibility-readback workflow; after persistent Dev merge, capture bounded read-only plan evidence plus security/performance advisors for representative production-cardinality catalog, Facets, Hybrid Process/Flow, exchange, and LCIA modes before adding indexes | Prove fixed 100/200 scope, 0/20 opacity, forged actor/team/state/data_source rejection, exact-version identity, one stable keyset order/cursor, recursive internal/locator/credential absence, fail-closed license capabilities, canonical decimal strings, exact Exchange support chains, 500-record/1-MiB lease-fenced projection batches, positional Process/Method axes, and dense grid/hash reconciliation. Portal JSON Schemas remain the only authored TypeScript DTO source; generated modules are exact-pinned, committed output and CI must reject missing, changed, or unexpected files. Portal Search/Facets/Hybrid must bind every row to the immutable v1 projection registry and live transitive manifest. Empty/unfiltered Facets additionally bind the literal narrow-facet manifest, preserve exact JSON equality with the retained card implementation, and use the narrow path only for normalized `query=''` plus `filters={}`; every query or filter remains on the unchanged card fallback. Any current v1 helper drift fails closed, and future card semantics require a shadow v2 expand/backfill/reconcile/index/cutover rather than in-place rebuild. The supported safety model excludes out-of-band privileged/dynamic DDL: if change/write/restore may have occurred, current digest parity is not historical row provenance and v1 must remain operationally disabled until shadow-v2 recovery. Hybrid must additionally prove one to twelve normalized bounded unique terms, one exact finite 1024-dimensional embedding, strict normalized filters, fixed 1..20 limit, exact latest-visible identity with zero false positives, filled-pool ANN recall@20/@200 at least 0.95, exact underfill parity, deterministic `portal-hybrid-rank-v1` threshold/RRF/tie-breaks over the retrieved pool, actual-only lexical/semantic evidence including the zero-query-vector lexical-only case, a normalized 0..1 score, a 512-KiB response cap, authoritative LCIA decoration, and byte/owner/config/ACL-stable legacy raw Hybrid routines without calling them. Exact helpers must remain API-internal, single-worker, JIT-off, hash-join-on, nested/merge-join-off, and bounded by a 32-MB per-node workspace; caller settings restore through function proconfig. Package readiness must validate authoritative job/result/latest refs, packageResultHash, projection hashes, and deterministic default Impact before mutation. A deliberately late post-insert validation failure must roll back the package, trigger side effects, Worker resultRef, and temporary request-v2 schema switch before returning stable `projection_package_binding_invalid`; exact committed replay alone returns the strict locator-free receipt with `reused=true`, creates no duplicate, and conflicting replay stays `package_conflict`. A reclaimed Worker must recover the same receipt through the current V3 job lease while resolving the manifest-bound old prepared projection without requiring its old lease; no package returns stable `projection_package_not_found`, and package/result/projection drift remains conflict with zero package/projection mutation. Package publish prepare and command plus projection prepare and finalize must invoke the same authoritative binding validator, keep their retained implementations private/owner-only, and create no publication, pin, or projection binding when authoritative result evidence drifts. Also prove exact `publishPlanHash` confirmation and response-loss retry, immutable package/projection/publication binding, and manager readback parity with anonymous `isPubliclyVisible`. Search, Detail, Versions, and Hybrid must reuse that same current finalized non-revoked predicate: exact open projected Processes expose `lciaVisible=true`, Detail adds locator-free publication/Method context, while Flow, state 200, unrelated, unfinalized, unpublished, or revoked evidence remains false/null. Preserve item order/cursor, prove revocation synchronously and within 60 seconds, and measure the bounded 50-item decorator path before any index decision. Also prove supersede/unpublish/revoke fences, unavailable-not-zero semantics, exact manifest/ACL parity, NOLOGIN/NOBYPASSRLS executor, and byte/owner/config/ACL-stable legacy functions. Raw tables gain no anon policy and private artifacts remain private. Never reset or stop the shared `project_id=database-engine` stack for isolated proof. |
| Portal catalog-summary and literal-Search executability | blank reset plus `supabase/tests/20260825_portal_public_catalog_v1.sql` and `20260826_portal_candidate_first_search.sql`; run summary and full release benchmarks with 20 samples | after Dev/Main deployment, resolve examples dynamically through the anonymous summary, execute each declared Search RPC, and probe one-code-point Process/Flow literals; capture sanitized forced-RLS/CAS and narrow-character plans and log only kind/status/latency/count | Classification examples require a trimmed public code of at least four characters and prefer Process. CAS selection keeps at most 64 history-unique values and rechecks latest identity. The row-neutral Portal policy is valid only with forced RLS, the exact validated state-100/200 CHECK, and the live assertion; CAS equality must be an exact `Index Cond`. Multi-code-point and escaped literal Search retains PGroonga. The common one-code-point empty-filter relevance path must pre-limit on the RLS-forced, exact-FK synchronized narrow character child before joining at most `limit+1` parent cards; other one-code-point shapes retain the correctness fallback. Summary p95 stays <=250 ms under 10,000 duplicate CAS rows; CAS/classification and one-code-point Process/Flow p95 stay <2 seconds. Hybrid latency is recorded separately and is not a release gate; its bounded correctness timeout must never become unbounded. Do not log queries, infer substitutes, or add a text index without writer/storage evidence. |
| manager-attested Result publication | `supabase db reset`; run `supabase/tests/20260915_result_process_publication.sql` | run `supabase/tests/regression/20260915_result_process_publication_concurrency.sh` against the task-owned disposable database only, alone; the runner refuses any other container or URL, refuses to start when any exact fixture identity already exists, and requires the Result lifecycle guard already enabled before arming teardown | Prove the manager publishes directly at 120 from an absent row with no intermediate state; retries resolve the receipt before any recomputation so a lost response is reusable; a different key against an existing identity conflicts; the same key against a different identity is a replay mismatch **before any insert**; revocation blocks prepare, execute and readback while leaving recorded receipts intact; raw 120 without a receipt is never adopted; legacy 100 is never auto-upgraded; the content hash is the stored-byte hash and unknown, mistyped or duplicated-key requests are refused; the receipt is append-only with no browser read and no service write; and a late failure raises so the row, receipt and audit roll back together. Two-client proof must show exactly one publication from two simultaneous first writers, an observed in-flight invisibility window, a non-cooperating duplicate insert rejected by the primary key, and a generic reader still unable to see the Result. This row does not prove cross-repository delivery, and the broader export and cache dependency remains Worker-owned. |
| Process numeric eligibility or candidate cache maintenance | `supabase db reset`; run `supabase/tests/20260915_result_process_state_120.sql` plus `supabase/tests/20260623_data_product_publication_mvp.sql`, `20260722_data_product_scope_closure_and_task_feed.sql`, `20260722_scope_closure_release_binding_e2e.sql`, `20260724_initial_candidate_scope_closure_e2e.sql`, and `20260801_scope_closure_cutoff_main_hotfix.sql` | run `supabase/tests/regression/20260915_result_process_state_120_concurrency.sh` against the task-owned disposable database only; the runner refuses any other container or URL, refuses to start when any of its exact fixture identities already exists so cleanup owns only rows it created, and refuses any egress-trigger state other than the plain enabled `O` before mutating. The pgTAP suite alone is not concurrent proof. Overlap must be evidenced: cases that require maintenance to wait poll `pg_stat_activity.wait_event_type='Lock'` on the maintenance session, and cases that require contention use a lock timeout shorter than the writer's hold so only the fail-closed result is possible. A writer is eligible to race only after it holds a granted `RowExclusiveLock` on `public.processes`. Run it alone; do not run other database tests concurrently. | Prove `public.processes` accepts exactly `-1, 0, 20, 100, 120, 200`; no-current-release global/subset Process eligibility is exactly `state_code=100` with predicate `candidate-public-state-code-100:v2`; the eligible input manifest is `published-state-code-100:latest-per-id:v2` with `{"state_code":{"eq":100}}` and a hash reproducible from the emitted list and its literal; the processes branch of the candidate document-hash cache is exact 100 while every other dataset type keeps its prior support predicate, `100 -> 120` removes the exact candidate, and a `120` insert never enters; a current release keeps its exact `unit_process` axis and refuses Result and LifecycleModel roles as subset members; and the guarded `api.cmd_lcia_result_package_publish` rejects a package whose recorded binding belongs to the retired 100..199 predicate while accepting an equivalent current-bound package. The fail-closed manifest gate must block serving while an invalid cache row exists. The concurrency runner must prove an orphan cache row whose source is concurrently inserted is retained, an ineligible to 100 update is not evicted, a legitimate 100 to 120 eviction still removes the exact candidate, a bounded drain preserves unrelated eligible and support entries, a contended fence reports `lock_timeout` with zero deletions and a clean retry, and the caller `lock_timeout` is preserved on the success, lock-timeout, and error paths. Process numeric eligibility is deliberately narrower than public read permission, and this row does not prove Worker, Edge, provider, or Portal exclusion. |
| data-product scope-closure snapshot source or preflight RPC | `supabase db reset`; run `supabase/tests/20260801_scope_closure_cutoff_main_hotfix.sql`, `supabase/tests/20260724_initial_candidate_scope_closure_e2e.sql`, `supabase/tests/20260722_scope_closure_release_binding_e2e.sql`, and `supabase/tests/20260722_data_product_scope_closure_and_task_feed.sql` | run `supabase migration list` and `supabase db lint --level warning`; when a migration hashes or rewrites the candidate universe, prove its production-volume statement fits the platform timeout or declares a bounded session override and restores the default immediately afterward; for an interactive timeout exception, assert the exact RPC `pg_proc.proconfig`, confirm role-level query budgets are unchanged, and run a rollback-only production-volume request; after production deployment, submit one real zero-release completeness check and inspect Worker completion plus the downloadable report | Prove Final Result-current and zero-release subset/global requests, publication-independent candidate snapshot/scan reuse, ResultSet binding, explicit membership rejection, derived Result exclusion and the admission publication lock, alongside legacy release binding and empty-manifest rejection. Prove exact versions, canonical LCIA locator mapping, Worker-compatible canonical hashes, deterministic snapshot/scan reuse, explicit current-membership rejection, unchanged formal-release binding, ACLs, and task-center projection. A complete blocked source must reuse and finalize without a source snapshot even though its execution owns a preallocated snapshot UUID; passed reuse must retain exact snapshot equality. A scanner revision change must produce a distinct request fingerprint and scan execution. Boundary normalization must prove omitted, `closed`, `open`, and `cutoff` inputs all freeze canonical `cutoff` and produce one canonical requested-scope hash/fingerprint input, while unknown values fail. Preview data volume alone is not production-scale backfill evidence. |
| scope-closure artifact publication, certificate expiry, download, or GC lifecycle | `scripts/test_scope_closure_base_to_head_upgrade.sh`; `supabase db reset`; run `scripts/test_scope_closure_staged_write_set_v2_fixture.sh`, `node supabase/tests/20260730_scope_closure_staged_write_set_v2_sql_contract.mjs`, `supabase/tests/20260730_scope_closure_staged_write_set_v2.sql`, `supabase/tests/20260729_scope_closure_publication_staging_and_gc_control.sql`, `supabase/tests/20260729_scope_closure_owner_artifact_projection.sql`, `supabase/tests/20260729_scope_closure_artifact_retention.sql`, `supabase/tests/20260722_scope_closure_release_binding_e2e.sql`, `supabase/tests/20260722_data_product_scope_closure_and_task_feed.sql`, `supabase/tests/20260531_worker_jobs_foundation.sql`, and `supabase/tests/20260608_missing_fk_support_indexes.sql` | run `supabase migration list` and `supabase db lint --level warning`; on the exact Preview branch, confirm the additive migration appears in remote history, prove both public selectors and the temporary one-argument XLSX overload through actor RPC transport, then exercise DB-first staging and Worker GC RPC transport when the matching Worker consumer is available | Prove the shared Worker/database fixture has one exact canonical digest and request/response shape. Exercise 0/1/500/501/596/1500+ descriptors, multiple batch sizes, duplicate/reordered/missing/out-of-range ordinals, wrong count/digest, role/locator conflict, stale/foreign fences, exact and conflicting replay, ambiguous-response status, concurrent register/seal, rollback, post-seal mutation, and one-shot compatibility. For 596 and at least 1500 descriptors, record request count, batch size, wall time, maximum registration statement time, row count, and seal time; no request may contain more than 500 descriptors. Also prove a populated canonical-base fixture upgrades atomically; fresh publication resolves bundle clientKey to manifest UUID in one finalize; reused publication uploads only the current XLSX and preserves source manifest/bundle lineage; crash recovery sees every locator and no partial ready set. A passed reused certificate must complete Calculation Bundle request admission, after-lease Worker binding, and package-ready publication with a target-owned report and exact direct-source Bundle/Snapshot; foreign, forged, recursive, stale, revoked, expired, or mismatched evidence remains fail-closed. Prove the owner check returns exactly two fixed-order locator-free summaries and exact selector DTO/opacity semantics, plus certificate deadlines, non-mutating preview, renewable `SKIP LOCKED` leases with old-token rejection, fresh detail-cleanup reclaim without object re-delete, repeated completion, and compact audit residue. SQL coordinates object I/O but never performs it. |
| Flow identity actor-fence trigger boundary | `supabase db reset`; run `supabase/tests/20260731_flow_identity_derivative_fence.sql`, `20261123_flow_identity_writebacks.sql`, both `20260716_guarded_dataset_flow_identity_mapping*.sql` suites, and the two guarded derivative rebuild suites | also run the nearby JSON/webhook regression and local security/performance advisors | Prove a separately held owner advisory lock does not block updates limited to `extracted_md`, `search_text`, `embedding_ft`, or `embedding_ft_at`; every other current or future Flow-column change plus every INSERT/DELETE remains fail-closed behind the existing v2 fence. |
| `supabase/tests/**` only | run the relevant SQL assertion files against a reset local DB | add a nearby migration or policy smoke check if the new assertions expose a gap | This repo stores PGTAP-style SQL assertions, not a single canonical runner wrapper. |
| `supabase/seed.sql` or `supabase/seeds/dev.sql` | `supabase db reset` succeeds with expected seed behavior | rerun targeted SQL assertions that depend on the seeded rows; for shared-seed changes, confirm the hosted Preview seed stage completes | Keep shared seed and dev-only seed expectations separate. A shared seed with no data must still contain an executable no-op statement; a comments-only batch is not deployment-safe. |
| `supabase/config.toml` or `supabase/templates/**` | `supabase start` and `supabase db reset` still work locally; for Auth recovery template changes, run `python3 scripts/check_auth_email_templates.py` and `python3 scripts/test_check_auth_email_templates.py` | verify the changed branch-binding or auth assumption against `docs/agents/supabase-branching.md`; for exposed-schema changes, prove the Supabase GitHub integration applies the configuration or record the explicit operator gate, then read back exact ordered hosted PostgREST schema/search-path lists; for hosted Auth templates, require the documented authorized Dashboard apply and end-to-end email validation | Config changes affect preview, persistent dev, and local behavior together; neither local CLI order nor a checked-in email template proves the hosted project state. |
| `.github/workflows/supabase-dev.yml` | inspect and parse YAML; run `python3 scripts/test_resolve_migration_head.py` and `python3 scripts/test_supabase_dev_workflow_contract.py`; execute the shipped push/Preview/fresh-Dev classifiers against disposable Git fixtures; prove A-deployable/B-docs does not lose A, non-replacing deployment queueing, C-first/out-of-order completion cannot let late A overwrite newer inputs, and failed fetch/unknown current history stops; compare complete folded/plain gate expressions and reject same-line or continued logical-OR bypass mutations; prove persistent Dev validates the exact nonzero push before/head, checkout and ancestor history before credentials, and that zero diff skips its entire job while unknown bases, stale checkouts, unrelated history and diff errors fail closed; prove the Preview classifier validates exact base/head commits and compares exactly `supabase/config.toml`, `supabase/migrations/`, `supabase/seed.sql`, `supabase/seeds/`, and `supabase/functions/`; prove repository-only workspace/tests/templates/docs are excluded; require both the x64 local contract and isolated ARM64 profiles before persistent-Dev deployment; retain the persistent-Dev one-push/one-PATCH and Preview one-PATCH/no-deployment contracts | prove routine Dev PRs and forks skip the Preview job before authority; on an eligible Main PR changing only repository-owned nondeployable files, prove the official Supabase App `skipped` result does not fail the job and no authority or hosted mutation step runs. On an eligible Main PR with a deployable-input change, require all authority, exact successful official check, disposable BranchResponse, PostgREST readback, public-key selection, and anonymous Hybrid/sitemap probes | Missing commits or diff errors fail. The explicit allowlist mirrors the Supabase GitHub integration's configuration, migration, seeding, and Function inputs; Auth templates remain separately manual. Every eligible Main deployable change retains fail-closed App identity, branch equality, main/Dev exclusion, credential isolation, and no Functions/config/schema deployment from the verifier. |
| `.github/dependabot.yml` | parse YAML and validate the current Dependabot schema; retain Actions-only `dev` targeting, weekly cooldown/limit and existing PR jobs; run the workflow contract above without starting a database | after separate Main promotion, require a successful hosted Actions scan before claiming activation | This configuration is not SQL, CLI or hosted-runtime qualification; security settings are independent. |
| `scripts/**` | run the touched script with `--help` when possible, or execute the narrowest safe non-destructive path | if a script changes generated workspace behavior, refresh the workspace in a safe environment and inspect git diff | Avoid remote-destructive script runs unless the task explicitly requires them. |
| `supabase/workspace/**` | prove whether the touched file is generated or stable | if stable manual overlay files changed, explain how they feed migration generation | Generated files alone are not sufficient evidence of a durable schema change. |
| repo docs only | `scripts/docpact lint --root . --files "<csv>" --mode enforce` | `scripts/docpact validate-config --root . --strict` when `.docpact/config.yaml` changes | Refresh review metadata even when prose stays unchanged. |

The Issue #532 Search/Hybrid card context is not a stored v1 card/document
semantic replacement. It must run only after the existing ordering and 50/20
limit, use exact source keys, share one independently manifest-guarded
decorator, and preserve the #531 projection/index/Facet/writer graph
byte-for-byte. Run `supabase/tests/20260827_portal_card_context_v1.sql`, require
Search and Hybrid schemas/types to share the exact exhaustive context, and add
Process/Flow Search-50 plus Hybrid-20 context latency/buffer samples to each named
Portal performance profile. Search remains <= 2 seconds; Hybrid must return a
schema-valid page within its bounded 20-second statement budget, while latency
is recorded for optimization and is not a release gate. Preview must validate the strict response
schemas with a publishable key. Any later change to the stored v1 card/document
still requires the shadow-v2 rollout described above.

The Issue #563 Process keyword acceleration is a query-only consumer of the
immutable v1 card/document projection, not a stored-card replacement. It may
route only multi-code-point, non-UUID, empty-filter `relevance` Process Search.
The PGroonga pattern helper and exact latest-visible key set remain
authoritative; one partial expression GIN supplies exact name/classification
rank probes, then the kernel orders and limits keys before hydrating at most
`limit+1` wide cards. Flow, UUID, empty-query, one-code-point, filtered, and
alternate-sort requests must stay byte-identical on their predecessor paths.
Run `supabase/tests/20260826_portal_candidate_first_search.sql` after a blank
reset and the representative candidate benchmark. Require exact/general/no-hit
and page-2 byte equality, a natural `portal_catalog_search_process_exact_rank_v1_gin`
plan at 17,299 Process rows, recorded index bytes, successful Process writer
and `ANALYZE` maintenance through only `api_internal_executor` and `postgres`,
and the existing 2-second Search p95 / 8-second hard timeout. Hosted promotion
must repeat the common-term Search p95 and buffer profile before the Portal
performance task closes.

The named benchmark fixture must exercise the complete expensive path rather
than context shape alone: every Process card carries a real quantitative
reference Exchange to an exact public Flow, complete FlowProperty/UnitGroup
support, technology, source/database identity, and dataset-authored review
status; every Flow card resolves the same public FlowProperty and source
identity while retaining explicit Process-only nulls. Require exactly 50/20
items for the four dedicated wrapper labels, capture full
`EXPLAIN (ANALYZE, BUFFERS)` for each wrapper, record any temp-buffer evidence,
keep each plan below 750,000 total and 250,000 read shared blocks. Apply the
2-second Search budget normally; record Hybrid plan and 20-sample timing while
gating only schema-valid completion under the bounded 20-second statement budget.
The Flow empty-query `geography=cn` Search-50 path must have its own full plan
artifact because it is the representative filtered worst case.
Its timing label must return exactly 50 complete cards, and its repair must
prove latest-version and relevance-cursor equality against the synchronized
facet child, fail closed on live Facet-manifest drift, preserve the general path
for every other filter, and add no index or writer work.

When the anonymous PR Preview probe fails, CI may log only the HTTP status and
a response-shape-validated PostgREST or SQLSTATE code. It must not print the
raw response body, `message`, `details`, `hint`, request payload, or public key.
An `unclassified` code preserves that boundary when the response is malformed
or carries unexpected fields.

For the narrow Portal facet projection, run both
`scripts/test_portal_projection_upgrade_recovery.sh` and
`scripts/test_portal_facet_projection_populated_upgrade.sh`. The latter must
exercise 126,246 pre-existing parent cards, retain 2x per-statement timeout
headroom with each shard file below 120 seconds, and prove a sub-five-second
successful reconcile plus exact key coverage, sampled facts, and DTO counts.

For the Portal Flow embedding-eligibility hotfix, sparse-zero and sparse-199
profiles must naturally name `flows_portal_embedding_eligible_v1_idx` for the
exact `state_code IN (100,200) AND embedding_ft IS NOT NULL LIMIT 200` universe
probe, expose parseable buffers/execution, and show no Flow heap Seq Scan or
temp/disk spill. The release profile records the natural full-vector plan and
keeps existing writer/ANN/exact budgets. After persistent Dev deploy, a
zero-embedding Flow probe plus at least five anonymous Hybrid samples must show
p95 <= 6 seconds, every call < 8 seconds, and no `portal hybrid unavailable`;
record index validity/size, database size before/after when available, and both
advisor classes. Process remains index-free unless separate hosted evidence
justifies shared write amplification.

For the Portal catalog summary, run
`supabase/tests/benchmarks/20260827_portal_catalog_summary_cardinality.sql`
only against a uniquely named isolated local project with
`benchmark_target=local`, exactly 17,299 Process rows, 108,947 Flow rows, and
20 samples per profile. `normal`, `tail-evidence`, and
`no-cas-classification-evidence` must each keep p95 at or below 250 ms and the
response below 16 KiB. The CAS and classification plans must naturally name
`portal_catalog_summary_eligibility_v1_idx`, with no sequential card scan or
temp spill under the façade's 32-MB workspace; the exact-CAS index must not be
eligible for that unconstrained selector. Record the index bytes and build
time. Dynamically execute both emitted classification and CAS examples for 20
samples: each must return at least one item, keep p95 below two seconds, and
keep every sample below eight seconds. The exact CAS candidate plan must name
`portal_catalog_search_flow_cas_v1_idx` and the retained latest-version index;
under forced RLS its CAS equality must be an `Index Cond`, with no CAS JSON
filter or parent-wide index scan, and it must not enter the PGroonga pattern
path. The table's forced-RLS flags, `postgres` owner, validated state-100/200
CHECK, unique row-neutral Portal SELECT policy, and live assertion are one
indivisible security/performance contract. The benchmark's temporary writer
probe compares 50 four-update samples with no added index, the combined summary
eligibility index, and both eligibility plus Flow CAS indexes. Record both
build times and bytes, and do not drop, rebuild, truncate, or rewrite the real
Portal projection while collecting incremental writer evidence.

The complete release benchmark must also record `process_single_character`
and `flow_single_character` for 20 samples. The fixed pattern helpers retain
their PGroonga-backed literal-LIKE template for every multi-code-point or
escaped pattern; only the exact `%` + one unescaped code point + `%` shape may
use the synchronized narrow character pre-limit for empty-filter relevance.
The child must retain exact parent key/state/time parity, deterministic sampled
character facts, one INSERT/UPDATE upsert Trigger, and FK-cascade DELETE. Both
labels keep p95 below two seconds,
and the candidate pgTAP suite must prove Process and Flow exact identities plus
the existing percent, underscore, backslash, punctuation, CJK, and cross-field
cases. Do not change the public minimum query length to hide an index false
negative.

For the bounded Portal sitemap shards, run
`supabase/tests/20260827_portal_sitemap_shards_v1.sql` and the existing
`20260825_portal_public_catalog_v1.sql` after a blank reset. The manifest must
return exactly 64 byte-stable, unique opaque cursors with a fixed 4,096-item
limit. Calling every descriptor must produce a globally disjoint union equal
to the retained latest-visible sitemap set; the legacy façade remains
byte-identical. A 4,097th latest identity must still commit to the synchronized
exact-version child while only that shard read fails closed, and removing it
must restore the page immediately. Prove the child has one row per public facet
version, primary key `(dataset_kind,id,version)`, an exact-key FK with
`ON UPDATE RESTRICT`/`ON DELETE CASCADE`, one `AFTER INSERT OR UPDATE` exact-key
upsert trigger, and no DELETE-side sitemap helper.

Run `supabase/tests/benchmarks/20260827_portal_sitemap_shards_cardinality.sql`
only on a uniquely named isolated local project with exactly 17,299 Process
rows, 108,947 Flow rows, and 20 samples. Require all 126,246 identities exactly
once, every shard at or below 4,096, manifest p95 at or below 250 ms, largest
shard p95 at or below 2 seconds, each call below the function's four-second
timeout, response JSON below 2 MiB, and a conservative rendered-XML estimate
below 6 MiB. The base 126,246-row single-version fixture must retain a largest
shard of 2,066 identities; the recorded shard-read p95 is approximately 11 ms.
The production-shape plan must naturally name
`portal_sitemap_rows_shard_v1_idx`, avoid a full child-table sequential scan,
and spill no temp data. Record index build time/bytes plus 20-sample writer p95
before/after the physical index and sole exact-version upsert trigger.

Add the history-density proof with exactly 2,048 identities and 64 versions per
identity (131,072 rows). Its natural `DISTINCT ON (dataset_kind,id)` plan must
use the exact history-order index as an index-only path, contain no `Sort` or
`Incremental Sort`, spill no temp data, and finish below four seconds. The
reader's output and timeout remain bounded, but the plan evidence must state
that scanned rows grow with retained version history.

The `20260827134103` recovery proof must show one atomic facet-writer fence,
shadow creation, full backfill, assertion/reader replacement, and retirement of
the obsolete winner table/helpers. The checked-in SHA-pinned old-Preview fixture
must prove an already-recorded populated `134101`/`134102` shape advances by
applying only `134103`. Real same-identity exact-version concurrency
must leave exact facet/child parity with every writer committed and no writer
retry. Preview then uses only the enabled publishable or legacy anon `apikey`,
polls no longer than 300 seconds, strictly validates both new JSON Schemas, and
passes one manifest cursor back byte-for-byte; Portal #12 owns final Next/CDN
XML and five-minute visibility proof. Canonical-cursor tests must also reject
JSONB-equivalent alternate numeric
scales (`1.0`, `64.0`) by comparing input with the freshly encoded expected
object, not JSONB equality alone.

### CLI release OAuth admission proof

After a clean reset, run `supabase/tests/20261002_oauth_release_cli_capabilities.sql`
with the OAuth foundation/actor, API/full-schema, release-control-plane and semantic-download suites.
Run `python3 scripts/test_oauth_release_migration_guard.py --local-container <isolated-container>`
against the explicit task-owned local Database fixture. It loads the actual migration DO block
client-side and rolls back every case: canonical/idempotent replay, missing target, duplicate
semantic OID, and balanced missing-plus-duplicate rows. Require both exact row cardinality and
distinct routine cardinality; textual identity uniqueness alone is insufficient.
Use the official six-capability CLI class at the actual pre-request gate for all ten
exact release RPCs. Prove a manager receives the five-role Calculation Bundle
projection, while an ordinary actor still receives `not_data_product_manager`
for the bundle, manager assertion and release prepare. MCP, unregistered and disabled
clients stay denied; raw table writes, the separate current-Process result route and
internal service finalization remain closed. Check the same allow flags and ACLs,
not only manifest membership. Repeat with a locally signed OAuth test JWT through
PostgREST and on an exact disposable Preview before persistent Dev qualification.
No environment-specific client UUID or grant change belongs in this migration.

For release-family manifest drift, additionally run
`python3 scripts/test_release_manifest_drift.py --local-container <isolated-container>`.
The rollback-only harness loads the actual forward migration and immutable predecessors.
Prove canonical and Main-before-through-767 no-op paths, the frozen fallback's eleven-row
legacy vector repaired through exactly four changed rows, unchanged other manifest tuples,
client registrations/grants and actual ACLs, and refusal on unknown/mixed state, missing or
duplicate/balanced identities, missing routines, external ACL drift and `PUBLIC` exposure.
Hosted readback must compare the exact eleven manifest classes and flags with actual ACLs;
a migration-head or generic PostgREST success alone does not establish catalogue parity.

### Direct MCP OAuth operational proof

For each Dev or Production direct MCP client class, record:

1. Supabase Dynamic Client Registration remains disabled and the client is a separate public manual registration with an exact loopback callback.
2. Authorization Code uses S256 PKCE, the exact MCP resource, and only standard identity/offline scopes; OAuth scopes never grant database capabilities.
3. The service-only configuration façade stores the environment `client_id` as `mcp_client` with exactly `DB-CORE-READ-01`, `DB-CORE-WRITE-01`, and `EDGE-BUNDLE-01`; no migration contains that UUID and no MCP client receives `CLI-RPC-01`.
4. A fresh host session completes one actor-bound relation read and representative command/Edge paths while an unknown or disabled client fails with SQLSTATE `42501`.
5. Disabling the same client's registry row denies an already-issued session, and restoring the exact capability set returns the row to enabled state without broadening grants.
6. User grant revocation leaves the consent revoked and zero active Auth sessions/refresh tokens for that client. A JWT already accepted by local signature verification may remain usable until `exp`; do not claim immediate access-token revocation without a separate live session check or denylist.

Keep client UUIDs in the environment-specific Issue/deployment evidence and
service configuration only. Checked-in docs and migrations describe client
classes and capability sets, never environment IDs.

### Author Review OAuth qualification

Run `supabase/tests/20261118_oauth_cli_author_review.sql` with the OAuth
and Review suites above. Run `scripts/test_oauth_cli_author_review_upgrade.py`
with an exact task-owned local Database container. Exercise the populated
canonical Production and historical Dev route vectors, unknown mappings,
ambiguous clients, and the migration's exact grant readback and audit. Compare
the prior and repaired capabilities over real PostgREST on an isolated
stack. Verify exact draft state and content readback, exact review IDs,
count-before-pagination, own-only result projection, and continued refusal
of reviewer-only commands. Keep separate evidence for first-party or
previously granted reviewer behavior and expired, disabled or unknown
OAuth clients. Hosted qualification uses the installed public CLI and a
real author OAuth session on an explicitly authorized draft after deployment.

For submission receipt recovery, verify the author can read the exact review ID by operation key and target. Test wrong keys, target versions or tables, a different author, reviewer denial, and ambiguity. The receipt query returns a single UUID only when the audit and visible review identify the same submission.

## SQL And Offline Node Contract Notes

### Advisor invokers and policy equivalence

Run `python3 scripts/check_advisor_dispositions.py` for the exact-object source
contract, including the complete retained/fixed mapping, overlap and review
conditions. Private CLI snapshot correspondence uses its optional `--snapshot`
argument; live rows, sizes, counters and request identifiers remain private
operating evidence. Source dispositions are reviewed release decisions, while
Issue/PR receipts own actual deployment, hosted qualification and integration.

For Database #785, run `20261006_advisor_hardening.sql` alongside Alias
math/vector/batch/protected/current-closure, length-time, example-scope,
OAuth, API/full-schema, Process120 and Sources suites. Prove hostile caller
namespaces cannot subvert the fixed helpers, metadata/OIDs and external ACLs
are unchanged, role applicability is exact and restrictive policies remain
effective. The Sources predecessor comparison reconstructs its original
separate example policy only during predecessor reads, then restores the current
merged layout; it must keep comparing real authorization results and SQLSTATEs.

Use `scripts/benchmark_advisor_invoker_paths.py` and
`supabase/tests/upgrade/test_issue_785_advisor_upgrade.py` only with the explicitly
reused `supabase_db_database-engine-777-pg1711` container and
`--reuse-campaign workspace-1701`. Both require empty local17.11 fixtures and new
evidence paths. The benchmark alternates real Alias applications and retains
natural verbose plans for scalar inlining and each SQL helper; the upgrade
harness replays actual migration bodies inside rollback transactions, including
absent/SET=false/SET=true membership, canonical and known-production bodies,
and refusal of unknown definitions or browser grants. Verify no fixture or
catalog/privilege residue. Local17.11.0.002 is not identical-image qualification
for reported production17.11.0.003.

Namespace tests must create an ordinary transaction-owned hostile schema and
assert an unqualified canary actually resolves there. PostgreSQL does not look
up functions/operators in `pg_temp`; temporary-schema tests cover relations and
types instead. Compare an actual original configuration without altering its
body, and report defensive governance honestly when an original call is already
safe. Closed scalar exceptions require real fixed-path entrypoint behavior and
exact external ACL/caller-path evidence, rather than arbitrary administrator-path
safety claims.

For Navigation indexes, `scripts/benchmark_advisor_navigation_indexes.py`
requires the same explicit campaign/container admission and empty fixtures. Keep
full JSON and each variant's real continuation cursor, direct node-only and
parent-only natural plans, nested buffers/temp I/O, index bytes and measured
membership maintenance cost. Synthetic direct projections are reader/index
evidence; real writer/RLS suites remain independent. Each deployment build is a
sole top-level concurrent-index statement. Verify exact leading key, predicate,
opclass, owner and valid/ready/live state. After a failed build or COMMIT/history
gap, inspect only that exact object's definition/flags and migration ledger;
unknown drift or recorded objects require a reviewed forward recovery, never
unbounded cleanup or manual history repair.

`supabase/tests/upgrade/test_issue_785_lciamethod_index.py` exercises the actual
single typo-index removal inside rollback fixtures, including canonical JSON/
typed-version references, authenticated reads, sync maintenance and all remaining
index/table metadata. A corrected same-name definition, dependent object or
wrong-root row must refuse removal. Canonical absent-index replay is a no-op.

The all-25 SET candidate is not accepted: scalar helper inlining and hot-loop
cost must be preserved through exact-object exceptions. Query-statistics reset
time does not establish each index counter's observation window. Retain the
upgrade/recreation provenance and representative workload evidence; zero scans
alone never authorize an index drop.

### Dataset search request identity

After a blank rebuild, run `supabase/tests/20261006_search_request_identity.sql`,
the existing `20260528_dataset_search_rls_private_helpers.sql` and
`20260529_dataset_json_uuid_deep_search.sql`, plus the applicable canonical
Search, API-closure and OAuth regressions. Prove actual anon/authenticated roles
with JSON-only claims, conflicting legacy role claims, missing/malformed actor
identity, current/revoked/non-member team access, unknown roles, explicit
service-role compatibility and the narrowly admitted context-free postgres SQL
path. Exercise nested definers and public RPCs, not only helper-source text.

Run `python3 scripts/test_search_request_identity_http.py --workdir
<absolute-isolated-workdir> --task-owned-local-stack` against an explicitly owned
local project admitted by that harness. It uses real Auth password-grant JWTs
and the explicit `api` profile, refuses shared/hosted targets, emits no credentials
or raw responses, and must verify fixture and identity cleanup even after a failed
assertion. Keep baseline failure and candidate success evidence separate. These
local fixtures never authorize production test-user creation or hosted writes.

### Persistent PGroonga qualification and TEMP limitation

Hosted upgrade/restore qualification must check PGroonga content separately
from catalog `valid`/`ready` flags and a zero-error Health result. Compare Sources
counts and representative queries with controlled heap counts for the exact
same observer-visible rows; retain the reproducible read-only SQL and observer
identity in the operations record. In [operations #778](https://github.com/tiangong-lca/database/issues/778),
all eighteen Sources were empty while heap rows existed, with PGroonga WAL off
at zero. Individual reviewed concurrent rebuilds restored eighteen exact
Sources-to-heap counts and left zero invalid indexes or temporary artifacts.
That is content evidence for the bounded repaired objects, not authority to
rebuild every index or use extension CASCADE. This hosted content proof is
separate from the local TEMP compatibility limitation below. A known
`pg_stat_statements` reset does not establish the provenance or start time of
each `idx_scan` counter.

`20260811_search_text_source_switch.sql` models production's ordinary logged
relations for its two PGroonga-indexed fixtures. The original `BEGIN/ROLLBACK`
isolates their DDL and data; its remaining TEMP helper tables are not indexed by
PGroonga. Preserve all 25 assertions, data, opclass, tokenizer/normalizer,
`ANALYZE`, natural index-plan and result checks. Verify zero fixture relations
and indexes remain after the test; never delete a pre-existing name to admit it.

PGroonga 3.2.5 / Groonga 14.0.5 has a confirmed TEMP-index cleanup incompatibility
on the exact PostgreSQL 17.11.0.002 image. PostgreSQL 17.7 changed the filenumber
resolver to exclude temporary relations; TEMP PGroonga Sources objects disappear
after `ANALYZE` or `pgroonga_vacuum()`. The persistent-fixture qualification does
not repair this extension defect or admit TEMP PGroonga indexes. See the
[PostgreSQL 17.7 release note](https://www.postgresql.org/docs/release/17.7/) and
[PGroonga 3.2.5 resolver](https://github.com/pgroonga/pgroonga/blob/3.2.5/src/pgrn-pg.c#L148).

Retain both negative paths with the manual, non-pgTAP diagnostic
`supabase/tests/diagnostics/20261006_pgroonga_temp_index_compatibility.sql`:

```bash
# Select exactly an already-owned disposable local stack, never a shared or hosted DB.
docker exec -i <task-owned-db-container> psql -X -U postgres -d postgres \
  < supabase/tests/diagnostics/20261006_pgroonga_temp_index_compatibility.sql
docker exec -i <task-owned-db-container> psql -X -U postgres -d postgres \
  -v run_vacuum=true \
  < supabase/tests/diagnostics/20261006_pgroonga_temp_index_compatibility.sql
```

Use a fresh backend for each path. Preserve actual exit status, versions,
Sources before/after, natural plans and hits/errors; the 17.11 error is unresolved
negative evidence and must not be converted to an expected-pass CI check.
Before upgrade qualification, also verify committed logged indexes across
sessions through cleanup, `ANALYZE`, DML, natural plan and result readback, then
drop only owned fixtures and prove zero catalog residue. Record the exact
consumer repositories/revisions and entry points scanned for TEMP+PGroonga use;
bounded source inspection does not establish absence of external ad-hoc SQL.
The candidate runtime must not depend on TEMP PGroonga indexes until the original
negative reproduction passes on a separately qualified extension/runtime.

### Version-aware search proof

For the additive Portal V2/Next matched-version APIs, use a uniquely named
isolated local stack, a clean migration reset, all Portal suites plus the
nearby Hybrid/ACL/OAuth suites, and `20260902_next_hybrid_versions_v1.sql` plus
`20260902_portal_version_search_v2.sql`. When changing either adaptive V2
semantic path, also run `20260903_portal_flow_adaptive_semantic_v2.sql`,
`20260904_portal_flow_semantic_executor_alignment.sql`,
`20260905_portal_process_adaptive_semantic_v2.sql`,
`20260905_portal_process_semantic_executor_alignment.sql`, and the three
adjacent semantic/HNSW governance suites from the proof matrix. Prove
positive 100/200 scope and exclusion of other synthetic states, 0/6/199/200
cardinalities, pre-limit filters, independent historical matches, best-member
group ranking, complete bounded member expansion and keyset continuation.
Geography-only, access-level-only, and combined filters must exercise the exact
route at or below 2,000 projected exact-version keys; a 2,001st key must retain
the predecessor HNSW route. The exact branch must reapply the complete canonical
filter, preserve both versions of one ID, rank by exact cosine distance with
deterministic ID/version ties, and return no row for an empty candidate set.
### Navigation and V3 proof

For the Database #783 empty-read optimization, run
`supabase/tests/20261006_portal_empty_reads.sql` alongside the original Navigation,
China-administrative, bounded V2/V3, schema/API and Portal writer suites after a
blank reset. Preserve exact full JSON and cursor behavior, both-kind historical
version totals, virtual zero-match nodes, forced RLS, owners, ACLs and function
budgets. Use `scripts/benchmark_portal_empty_reads.py --container
supabase_db_database-engine-777-pg1711 --reuse-campaign workspace-1701 --base-ref
<exact-predecessor-commit> --samples 20 --report <new-report.json>` only for the
explicitly retained campaign stack. It refuses other containers, non-Unix Docker,
wrong server versions and nonempty projection fixtures. Compare alternating
baseline/candidate samples, require non-null Navigation continuation cursors,
and retain nested natural plans, buffers and temp I/O;
its synthetic direct-projection fixture is reader evidence, not writer or hosted
p95 proof. All fixture/function changes roll back and require zero residual rows.
Regenerate the five-schema workspace and exposed types twice without drift.
Run `supabase/tests/upgrade/test_issue_783_portal_empty_reads_upgrade.py` with the
same explicit container/reuse arguments to prove absent and pre-existing DDL
membership/schema privileges restore exactly, including an existing SET=false
grant. The migration's transaction never persists temporary DDL authority.

For administrative parent revisions, first run `python3 scripts/test_portal_china_navigation_upgrade.py --local-container supabase_db_database-engine-662-isolated` against an empty disposable project at the pre-revision base. Then replay the complete migrations and run `supabase/tests/20260920_portal_china_administrative_navigation.sql` alongside the original navigation suite. Prove existing historical versions gain exactly one ancestor, direct placements and raw codes remain unchanged, TW/HK/MO and Tibet remain reachable at zero matches, anonymous V3 counts agree, withdrawals remove ancestors, and the seed guard and private ACLs remain intact. Regenerated five-schema workspace and Data API types must have no diff for this data-only revision.

For the versioned navigation RPC, the Chinese-administrative alias layer and the
V3 node filters, use the same isolated local stack, a clean reset, and
`supabase/tests/20260919_portal_navigation_v1.sql`. Prove:

- the closure projection materialises one row per authored placement and every
  ancestor of it, that only the authored placement of a branch is `direct`, and
  that a version with no usable classification still lands in a bucket;
- an authored archive code (`SD-CN`, `AQ-AH-CN`) resolves through its alias to
  the canonical `CN-*` node instead of creating a second tree, and that the
  canonical tree's own parent links are asserted by each row's name;
- the page carries `countBasis`, per-kind `totals` that keep measuring the other
  kind, a complete `parent` node with its own `count`/`directCount`, identity-only
  `ancestors`, subtree and direct child counts, and a keyset cursor that pages a
  branch instead of truncating it;
- V3 `classificationNodeId`/`geographyNodeId` with `subtree` (default) and
  `direct` scopes reach the pre-filter, and a scope without its node, a node from
  the other dimension, or a node outside the vocabulary is refused with
  `22023`;
- the v1 and v2 facades keep their exact signatures, grants and behaviour, the
  navigation internals stay closed to browser roles, and every new `api.*`
  routine is registered in `private.api_capability_grants`.

The generated vocabulary is not hand-edited: change it by re-running
`scripts/generate_portal_navigation_vocabulary.py` against the pinned platform
commit and the receipted `tiangong-lca/data` snapshot, then confirm the committed
`contracts/portal/navigation-vocabulary.json` and its receipt are byte-identical.

### Bounded catalog summary

The anonymous summary facade keeps a 2-second statement budget and must never
raise it to hide cost. Proof for a change to it is a synthetic
production-volume projection fixture on the isolated stack plus an assertion that
`api.portal_catalog_summary_v1()` returns its published shape and that its body
reads the narrow projection tables rather than the
`portal_catalog_search_current_v2` union view. A performance fix must return
byte-identical JSON: record `md5()` of the response before and after, and record
representative timings. Do not run `EXPLAIN ANALYZE` against production.

Existing V1 derivation definitions and immutable projection/context/facet
manifests must remain unchanged. The separately qualified #793 retirement of
four obsolete closed Process rank routines follows the exact DROP-only scanner
exception and does not alter any retained derivation or current cn1 contract. Compile all Portal JSON Schemas in strict
Draft 2020-12 mode and regenerate contracts and the five-schema workspace twice
without drift.

`node scripts/benchmark_hybrid_versions.mjs --local-container
supabase_db_database-engine-600-<isolated-suffix>` compares V1/V2 top-10/20
identities, historical-version coverage, 20-sample timings and the natural
V2 semantic plan over synthetic fixtures. Reset only that isolated stack
before and after. The report is labelled `isolated-synthetic`: it is query
shape/identity evidence, not real-world relevance or promotion-scale proof.
Record eligible HNSW or small-universe plans and buffers without globally
forcing planner indexes. For adaptive Process and Flow V2 paths, record cold and warm
timings plus shared reads/hits at zero, small, 2,000, 2,001, and broad candidate
cardinalities. The exact branch may use ordinary B-tree facet/source indexes but
must not be satisfied by the global HNSW ordering; the broad branch must retain
strict-order HNSW and the existing `ef_search=200`, `max_scan_tuples=20000`, and
`scan_mem_multiplier=2` settings. Capture both broad plans as
`portal_public_executor`, verify each naturally names its source HNSW index,
and retain the exact public-state RLS policies; do not use BYPASSRLS or a
globally forced planner setting as proof. Real public-data relevance and deployed
readback remain separate evidence; production `EXPLAIN ANALYZE` and fixture
writes are forbidden.
The historical 299-file projection-rollout runners attest their frozen V1
rollout, not this additive query-only V2 contract.

The repo stores SQL assertions and narrow offline Node contracts under `supabase/tests/**`.

Facts that matter:

- database semantics use PGTAP-style SQL assertions
- offline Node contracts may mock transport to prove runner control flow such as deterministic selector binding, exact filtered actor recovery, global logout, hard DELETE acknowledgement, GET-404 plus empty-census absence confirmation, and fail-closed 39-surface residue rendering/parsing
- offline contracts do not replace exact-head Hosted execution or independent post-run Auth/SQL readback
- no single checked-in wrapper defines the only valid invocation
- PR validation notes should therefore record the exact command or SQL runner used

If you add or change SQL assertions:

1. reset the local DB first
2. run the relevant assertion files against that reset state
3. record the exact invocation in the PR

If you add or change an offline Node contract, run its exact file with `node --test` and record that command separately from any deferred Hosted proof.

The current scope-closure transport fixture is run with `node supabase/tests/20260730_scope_closure_staged_write_set_v2_sql_contract.mjs` against the reset local stack. It invokes the current private helpers through independent asynchronous SQL sessions with the Worker service-role claim, preserving exact DTOs, replay, stale fences and concurrent final-register/seal outcomes. Status is compared with independently queried stored rows and fixture counts/hash, not another invocation of the same status helper. A bounded row-lock barrier observes both named contenders active and waiting before release. The suite proves all six helpers remain private with closed anon/authenticated ACLs, verifies complete-argument public/api PostgREST requests are missing and private is not exposed, and detects a transaction-rolled-back exposure mutation. Setup commits Auth/profile/job/check fixtures in one transaction under the governed deferred Auth profile trigger; an invalid late lease UUID proves zero partial fixture residue. The owner adapter parses actual SQL proof assertions instead of assigning a fixed transport count. No schema, grants, façade or runtime RPC changes are part of this fixture correction.

## Supabase Functions Hooks Compaction

`util.purge_supabase_functions_hooks` enforces logical retention, but ordinary
deletes and autovacuum do not return the table files to the operating system.
Treat physical compaction as an explicit production maintenance action.

Before the maintenance window:

1. confirm a current backup or point-in-time recovery window
2. run the retention preview and bounded purge until `eligible_rows` is zero
3. capture row count and heap, index, and total bytes with the query below
4. confirm no long-running session or queued lock is using the hooks relation
5. stop if the application cannot tolerate an `ACCESS EXCLUSIVE` lock

```sql
select *
from util.preview_supabase_functions_hooks_retention(
  interval '14 days',
  pg_catalog.now()
);

select
  count(*) as row_count,
  pg_catalog.pg_relation_size('supabase_functions.hooks') as heap_bytes,
  pg_catalog.pg_indexes_size('supabase_functions.hooks') as index_bytes,
  pg_catalog.pg_total_relation_size('supabase_functions.hooks') as total_bytes
from supabase_functions.hooks;

select
  activity.pid,
  activity.usename,
  activity.state,
  activity.wait_event_type,
  activity.wait_event,
  lock.mode,
  lock.granted,
  activity.query_start
from pg_catalog.pg_locks as lock
join pg_catalog.pg_stat_activity as activity
  on activity.pid = lock.pid
where lock.relation = 'supabase_functions.hooks'::regclass
order by lock.granted, activity.query_start;
```

Run compaction from a direct database session during the approved window. The
timeouts make lock contention fail closed instead of queueing indefinitely:

```sql
set lock_timeout = '5s';
set statement_timeout = '15min';
vacuum (full, analyze) supabase_functions.hooks;
reset statement_timeout;
reset lock_timeout;
```

If the lock timeout fires, reschedule; do not increase it while traffic is
active. After success, rerun the storage query and the retention SQL test,
record before/after bytes in the delivery Issue, and verify webhook execution.
`VACUUM FULL` cannot be rolled back, so do not repeat it merely because the
remaining live rows still require disk space.

## Schema Workspace Tooling Checks

If the task touches `scripts/**` or `supabase/workspace/**`, first decide whether you changed:

- stable documentation or overlay paths
- generated inspection output
- helper scripts that transform one into the other

Useful low-risk checks:

```bash
python scripts/build_schema_workspace.py --help
python scripts/copy_workspace_file_to_changes.py --help
python scripts/new_migration.py --help
python scripts/export_remote_schema.py --help
python scripts/check_generated_workspace_legacy_tables.py --help
```

If you actually refresh the workspace, make the validation note explicit about which generated paths changed and whether the change is intended to be committed.

The canonical refresh target remains remote `dev`. For an exact local migration-state reconstruction, omit `--db-url` so the helper uses the Supabase CLI local connection path:

```bash
python scripts/build_schema_workspace.py --environment local
```

For a schema-changing PR, an exact-local reconstruction may be committed as a review snapshot after a blank migration rebuild, targeted contract tests, and a second deterministic regeneration show no drift. Record those proofs in the PR. After merge, require the database-only Dev deployment to reach the exact head, hosted catalog checks, and a remote-Dev refresh comparison; commit any resulting drift as a follow-up.

## Preview, Persistent Dev, and Root Integration

For branch-oriented changes:

- routine PRs targeting `dev` require full local contract/upgrades and ARM64 proof; the Preview job skips before authority and no disposable cloud branch is required
- same-repository Main hotfix PRs retain the existing exact Preview identity/runtime checks for deployable changes
- persistent remote `dev` proof happens after merge into Git `dev`: first record the database workflow result, then the Edge-owned Function deployment and runtime validation
- an exact same-repository `dev -> main` promotion reruns the local contract but reuses the exact persistent-Dev proof; it must stop before Preview authority or hosted mutation because the `dev` head resolves to the persistent project
- production `main` proof happens after `dev -> main` promote and should confirm the Supabase GitHub integration applied migrations automatically
- root workspace proof happens later in `lca-workspace`

Do not collapse those phases into one validation note.

## Composite Process names

For #1004, start an empty local `database-engine-1004` on port 59422 through
predecessor `20261120030000`. Run
`psql -X -h 127.0.0.1 -p 59422 -U postgres -d postgres -f supabase/tests/upgrade/20261123_portal_process_single_projection.sql`.
The local-contract CI job runs the same file on its isolated port 55322 after
resetting its own database to that predecessor. A wrong or populated starting
state fails before the fixture writes data.
The fixture commits synthetic Process and Flow versions with overlapping keys,
compares full RPC pages and old cursor continuations across the actual migration,
then publishes, modifies and withdraws a Process with all Portal writers active.
Use the display reader/brand suites for the independent settings-based mode.
Reset the owned stack to the candidate before running the ordinary SQL suites.

For the composite-name projection, run a blank reset, all `*portal*.sql` suites,
`20260805_full_schema_cutover.sql`, `20260806_api_contract_closure.sql`, adjacent
OAuth/Hybrid contracts, and the isolated concurrency runner documented in
`portal-projection-migration-recovery.md`. Keep the Process V2 trigger and the Flow V1 trigger enabled in current
fixtures that disable unrelated authoring triggers. The #628 prefix still uses both Process triggers. Prove no Flow
shadow rows or second writer and exact invoker-view routing/security. Preserve
V1 latest-only and V2 matched-version expectations. Record populated shard timing,
replay/concurrency results, long multilingual page/cursor bounds, strict consumer
DTO validation, and the exact local regeneration comparison. Production source
readback and deployed cache-expiry verification remain separate evidence.

## Database-to-Edge credential transport

Run `supabase/tests/20260928_edge_dispatch_modern_secret_headers.sql` and the
adjacent embedding queue suites after a blank migration rebuild. The regression
uses synthetic credentials and a synthetic `.invalid` URL, inspects real pg_net
requests before commit, and rolls the transaction back before any HTTP dispatch.
Prove modern apikey-only and legacy JWT headers, body, URL, POST method, default
and explicit timeout, and the unchanged owner/security/search-path/ACL boundary.
Compare authority metadata with the previous migration head on upgrade. Hosted
proof must include automatic migration application and a bounded observation of
existing scheduled invocations; HTTP 200 alone does not prove every batch job.

## Rejected Comment dependency scope

After a blank reset, run `supabase/tests/20261001_rejected_comment_reference_scope.sql`
and the Root/Reference suites in the matrix, plus
`supabase/tests/20260929_rejected_review_report_download.sql`. The regression must
use real assigned-member rejection and later approval commands: rejection keeps
an unpublished report without a Reference Review and its progress RPC succeeds;
actual Root JSON, approving submissions (`1`) and retained finalized-Comment
compatibility (`2`) still retain the exact-reference guard; a later approving
submission provisions that exact reference. State `2` must not be interpreted as
proof of an original approval: final approval also finalizes earlier rejections.
Draft, revoked and terminal rejected Comments remain excluded. Compare resolver
owner, security mode, search path and ACL with migration prestate; no Source RLS,
report download or opinion lifecycle behavior changes. Preview, Dev deployment,
Main promotion and workspace integration remain separate qualification phases.

## Source Review read-policy performance

After a blank local migration reset, run
`supabase test db supabase/tests/20261002_sources_rls_performance.sql` plus the
nearby rejected-report, RLS governance, API and OAuth capability suites. The
differential assertions compare the exact retained predecessor policy with the
deployed policy under authenticated actor reads. Preserve JSON target authority,
exact versions, owner/team/admin/member boundaries, Review RLS, hint membership,
duplicate/NULL hints, absent actors and the fixed malformed-input SQLSTATE cases.

Run this only on an empty, explicitly owned local fixture:

```bash
python3 supabase/tests/benchmarks/20261002_sources_rls_performance.py \
  --container supabase_db_database-engine-766-<isolated-suffix> \
  --report <new-json-file>
```

It wraps
synthetic writes and policy changes in one rollback-only transaction and
refuses remote Docker endpoints. The representative cohort has 14,420 Sources,
2,789 Reviews and 161 state-20 Sources; its separate stress cohort has 3,048
state-20 Sources. Capture predecessor timeout and replacement plans/timings,
including exactly one scan of each actor-visible Review set. These are local
synthetic receipts; hosted latency, Preview, Dev and Main readback remain
separate release proof. Never replay the expensive business query with
`EXPLAIN ANALYZE` in production.

## Minimum PR Validation Note

Every PR note for this repo should state:

1. exact commands run
2. exact SQL assertion files or migration paths exercised
3. whether any proof is deferred to preview branch, persistent `dev`, production `main`, or root integration

## Local Docpact Push Gate

Install the versioned local hook once per checkout:

```bash
./scripts/install-git-hooks.sh
```

The `pre-push` hook runs `scripts/docpact-gate.sh`, which delegates CLI lookup to `scripts/docpact` and performs strict config validation plus enforced lint before the push leaves the machine. The wrapper checks `DOCPACT_BIN`, Cargo install locations, Homebrew install locations, and then `PATH`, so local agent shells should not fail only because bare `docpact` is unavailable. The default comparison base is `origin/dev` for routine branches and `origin/main` for promote or hotfix branches. Override it for unusual stacks with `DOCPACT_BASE_REF=<ref>` or `scripts/docpact-gate.sh --base <ref>`. The gate writes its detailed report to a temporary file so normal pushes do not create `.docpact/runs/` artifacts.

TIDAS partial import requires `supabase/tests/20260909_tidas_partial_import.sql`, including insert/skip, rollback isolation, replay counts, caller ownership, lease rejection and v2 admission. Preserve actual database triggers; tests may record calls at the external webhook boundary. Also qualify concurrent identity collisions and failure-after-commit recovery. Generated schema/ACL snapshots must follow the existing generation workflow after migration replay.

For authenticated example scope changes, run `supabase/tests/20260910_example_dataset_scope.sql` after a blank reset. It covers seven-table cross-owner reads, state/version/page isolation, lexical and semantic search, UUID references, matched Process/Flow versions, original-write denial, selected-root export admission, and anonymous exclusion. Keep `20260805_full_schema_cutover.sql` object counts and the `20260806_api_contract_closure.sql` migration-head expectation aligned with the actual migration.

The trigger inventory in `20260805_full_schema_cutover.sql` is asserted over the schemas this repository owns, never as a database-global `not tgisinternal` total. A global total also counts the triggers created by whichever platform services are enabled for the environment — `realtime.subscription.tr_check_filters` exists only where the Realtime service runs, and `storage`, `cron`, and `pgsodium` add their own — so a global total is a property of the deployed service set, not of this repository. The discriminator is the schema, not extension ownership: those platform triggers are not `pg_depend` extension members, so `deptype='e'` cannot separate them. The suite pins one aggregate non-internal count across `api`, `private`, `public`, and `util`, plus the exact identity and semantics of every authored trigger in the remaining schemas except the platform-service-owned `realtime`, `storage`, `cron`, and `pgsodium`. It does not pin per-schema counts for the four application schemas, so a redistribution of the same total would pass; extending the inventory means adding an explicit assertion, not raising the aggregate. The two Result guards are pinned by exact trigger name, enabled state, non-deferred state, empty column list, and exact `tgtype` 27 (`ROW|BEFORE|DELETE|UPDATE`), so a trigger with different timing or events fails, and their firing functions are bound to `private.zzz_guard_process_result_lifecycle()` and `private.result_process_publications_immutable_v1()`.

The example-scope migration intentionally changes four private raw Hybrid/semantic definitions. Update only their definition fingerprints in the two `20260826` Portal Hybrid/candidate suites and run both (64 and 83 assertions respectively); all eight routine owners, security modes, configs and ACLs remain pinned. This baseline refresh does not modify the immutable Portal projection helper closure or authorize Portal visibility changes.

For Database #654, run `supabase/tests/20260918_tidas_full_package_import.sql` and existing partial-import/API/full-schema suites after clean migration replay. Prove orphan/rootless and all-existing packages, per-record skips, cross-type identity, cross-chunk rollback, exact replay, missing chunks, expiry and lease loss during inserts, and receipt ACLs. Regenerate the five-schema workspace and Data API types from the qualified migration state.

## Portal hierarchical navigation and summary

`20260927_portal_read_failure_diagnostics.sql` verifies anonymous public error
code/message/details/hint stability, bounded closed diagnostic labels and
hostile-text non-disclosure while rolling back injected helpers and grants.
Qualify actual statement-timeout and cancel-request signals on the owned local
stack, then compare function signatures/config/ACL, API schema ACL and all role
membership options with migration prestate. Server diagnostic DETAIL must contain
only its four documented fields; unrecognized messages/frames remain unknown.
Require live Preview/Main log ingestion before treating the categories as hosted
evidence, and keep erased historical inputs explicitly unavailable.

After a blank local migration reset, run all `*portal*.sql` suites plus full-schema, API closure, adjacent matched-version Hybrid/OAuth and FK-index tests. `20260919_portal_navigation_v1.sql` retains both Process projection writers and the Flow writer in rollback-only source fixtures; it checks historical versions, duplicate paths, type disambiguation, aliases, direct/subtree and combined filtering, byte bounds, more than 100 regions, cursor scope, source updates, withdrawals and derivation drift. `20260919_portal_catalog_summary_bounded.sql` checks dataset totals, executable examples and unchanged public capabilities/timeouts.

Use `python3 scripts/benchmark_portal_summary_bounded.py --container <explicit-local-container> --direct-projection-fixture --process-datasets 20000 --flow-datasets 30000 --samples 5 --report <new-json-file>` only on an empty local Docker fixture. This is a rollback-only 100,000-version read-scale benchmark, not production p95 or bulk-write qualification. It compares the exact September predecessor with the replacement on identical data, restores selected raw support rows for context decorators and leaves every change rolled back. The separate source-writer SQL suite proves transactional maintenance.

Run the offline vocabulary generator with `--check`, generate Portal types twice without drift, compile all schemas in strict Draft 2020-12 mode with `python3 scripts/check_portal_json_schemas.py` (the checker preloads sibling references rather than relying on filename order), and regenerate the five-schema workspace plus Data API types from the same clean local state. The pinned Supabase CLI in the workflow owns the generation version. Hosted Preview, persistent Dev, production promote and root integration remain distinct proofs.

Run `python3 scripts/test_portal_navigation_backfill.py --container supabase_db_database-engine --report /tmp/portal-navigation-backfill.json` on the empty local stack before other committed fixtures. It replays all four populated shards twice and uses a two-connection advisory barrier to prove that concurrent withdrawal and update win after the cursor snapshot. It touches only fixture projection parents, cleans them up, and never accepts hosted URLs. The backfill makes only its two parent FKs immediate so per-version savepoints catch withdrawal before commit.

The local qualification at `e6c536f63a4afcc167c70bb95767b79f210f4f03` passed all 16 Portal suites and three adjacent schema/API/Hybrid suites, including 48 navigation and ten summary assertions. The exact four-shard replay and withdrawal/update barrier tests passed. Two regenerated five-schema snapshots matched across 1,705 SQL files. The 100,000-version synthetic benchmark returned identical old/new summary JSON, with new reads 43.6–58.3 ms versus 2,136–2,197 ms; a world navigation page was 40,014 bytes and 1,483–1,552 ms. These are local receipts only. Full `db lint` still reports 12 untouched historical/temp-table routines; none belong to this navigation, V3 or summary increment. Hosted Preview and subsequent Dev/Main checks remain release gates.

## Bounded Portal catalog qualification

For changes to the query-free Search/Facets/navigation readers, include
`supabase/tests/20260926_portal_catalog_bounded_v3.sql` after a blank migration
rebuild, all Portal suites and the schema/API capability closure. The real-writer
regression covers public history, alias versus exact geography, intersecting node
scopes, year filters, authored timestamps and withdrawal, all sort/cursor forms,
unnamed records, and the unchanged anonymous/private boundary.

Use the two catalog qualification entrypoints documented in `scripts/README.md`
on an explicitly owned, isolated Database #723 project. The serial benchmark
compares actual retained migration definitions and the candidate on the same
synthetic data, includes continuation from a predecessor-issued cursor, injects
missing/drifted narrow facts into the real cutover guard, and records EXPLAIN
ANALYZE/BUFFERS. Guard probes use the actual Portal execution role and 4 MB
work memory, independently of the reader profile's 12 MB session setting.
Candidate calls must succeed within two seconds in this controlled
fixture. The 8-second statement budget and public timeout configuration remain
unchanged. Record the migration/SQL hashes, fixture size/width, platform, CPU and
memory limits and sample counts; these observations are not hosted latency claims.

Rebuild the owned isolated database between serial and concurrent profiles;
rollback removes logical rows but leaves physical pages and planner statistics.
The concurrent profile commits its synthetic fixture for independent sessions,
runs the two reader versions sequentially at bounded concurrency, compares every
successful response with the serial reference and restores candidate readers.
Its local p95 wall budget is two seconds and includes Docker/psql overhead. It
retains synthetic rows explicitly; reset only that owned isolated project before
other suites and generated-schema export, then release the task resources through
the workspace resource lifecycle after preserving receipts. Never point either
entrypoint at the shared development stack or a hosted database.

Qualification includes a populated cutover on the selected release baseline. A
clean install, a development-branch run and an empty hosted Preview are separate
proofs; none substitutes for the populated cutover or exact production readback.

## Legacy V2 catalog qualification

After a blank candidate rebuild, run `supabase/tests/20260927_portal_catalog_bounded_v2.sql`, all Portal suites and the adjacent full-schema/API/OAuth closure. Include both previous execution principals, nonpublic source exclusion and the storage rejection of nonpublic orphan projections, retained exact/name/classification/display-reason precedence, nullable Flow reference years, all sort/cursor boundaries and real writer update/withdrawal. Preserve the separately tracked empty-query CAS metadata until its own reviewed fix.

Compare the exact Main predecessor and candidate on one owned synthetic fixture, including predecessor-issued cursors. Materialize one RPC result before reading its digest, cursor, rows or payload: referencing a STABLE function through an inlined subquery can execute it repeatedly and is not a valid one-call timing collector. Record the collector hash, exact baseline/candidate source, roles, effective work_mem, fixture cardinality/card width and EXPLAIN ANALYZE/BUFFERS. The legacy qualification uses 4 MB work_mem and an unchanged eight-second request budget; its four-client profile must compare successful responses to the serial reference and report p95 wall time against the two-second controlled-fixture target. These are local measurements, not production p95 or an attribution of the original failed query arguments.

The populated cutover must reject missing/drifted facts before replacing readers. Assert that temporary DDL membership/schema rights return to their prestate, that the retained internal execution principal still works and external private access stays denied. Rebuild the owned fixture before writer probes and export. Qualify real committed withdrawal with an independent reader session, regenerate all five schemas and Data API types twice without drift, then require official Preview/CI, exact Main deployment/source/functional readback, required Dev synchronization and eligible Root integration.

Allocation-v4 qualification additionally runs `supabase/tests/20260929_allocation_v4_scope_closure.sql` with the scope-closure suites above in an isolated local project. Verify omitted/explicit identity parity, v3 hash separation, stale-version rejection, cutoff and unchanged internal ACLs. This local proof does not authorize production migration or certificate reuse.

## Filtered Flow latest-version reads

After an isolated blank reset, run
`supabase/tests/20261001_filtered_latest_flow_payloads.sql`,
`20260910_example_dataset_scope.sql`, `20260806_api_contract_closure.sql`, and
the adjacent OAuth capability and full-schema suites. Prove old-version matches
return the latest visible payload, invisible history cannot admit an identity,
classification object/array and both namespaces remain equivalent, legacy
Emissions containment is unchanged, counts precede pagination, nullable sorts
and empty pages retain their behavior, and actor/OAuth RLS remains enforced.

Compare the predecessor and candidate on the same production-sized, structured
local fixture with realistic TOAST payloads and multiple versions, using ordered
full-result parity and at least 20 alternating samples for sparse type, sparse
classification and broad type filters. Record actual table/TOAST bytes, the
fixture and source identities, natural plans, buffers and temporary I/O.
A `pg_stats.avg_width` of 18 for an externally stored value is a TOAST pointer,
not its payload size. Preserve invoker security and the 60-second setting;
do not add an index or relax RLS to improve the measured plan. Local timing
does not replace exact-head CI and disposable Preview proof.

## Raw search follow-up qualification (Database #793)

After a clean local reset, run `20261007_raw_search_request_bounds.sql`,
`20261007_raw_flow_hybrid_payloads.sql` and `20261007_search_index_retirement.sql`
with the existing Search identity, lexical, semantic/Hybrid, API/OAuth, Portal
candidate-first/current cn1 and scope-closure GC/reuse suites. The raw Flow test
uses an independently frozen Main predecessor under the same API executor,
compares complete ordered payloads/counts across source/filter/page/weight
cases, and includes invisible latest history, duplicate semantic identities,
distance ties, NULL dates, actor changes and revoked team membership.

`scripts/test_raw_search_request_bounds_http.py` runs only against the explicitly
owned `database-engine-793` loopback stack. It creates one real Auth actor,
checks anonymous/authenticated rejection and retained normal edges across all
29 facades, and independently verifies Auth/profile/session cleanup. Oversized
Hybrid inputs must fail with HTTP 400/SQLSTATE 22023 before invalid vector
parsing. Existing API roles, capability manifests and the retired public RPC
boundary must remain unchanged. Rehearse temporary DDL role admission with the
actual non-superuser migration role and absent/SET-false/SET-true own grant;
compare all membership rows including grantors and schema ACLs before and after.

The task-bound `scripts/benchmark_raw_flow_hybrid.py` compares full serialized
raw API results and lexical, semantic and frozen-candidate fusion stages on an
isolated populated local 17.11 database. Keep real 1024-dimensional nonzero
vectors, natural plans, realistic JSON/search-text width and version density,
production-equivalent planner settings, repeated baseline stability and
alternating before/after trials. For #793, reset the owned stack to baseline `20261006094513` and supply
`--lexical-candidate-file` with the reviewed lexical definition; leaving the
Hybrid candidate unset preserves its original kernel. Candidate and fixture SQL
are private inputs;
verify exact baseline function, index definitions/validity, trigger states and
zero fixture residue after cleanup. Derive parameter 15 from the actual candidate PL/pgSQL prelude, compare
complete ordered lexical payloads and full-corpus score/rank identities, and
verify narrow-plus-type, combined-type and missing-statistics fallback. The
20% strategy cutoff is a heuristic, not an independently established universal
optimum. Separate cold/first samples from warmed measurements. Stage timings are not additive and synthetic gains are not hosted
p95 claims. Production EXPLAIN ANALYZE and load tests remain excluded.

`scripts/benchmark_search_index_retirement.py` requires the same explicitly
owned local stack and refuses an existing fixture namespace. It compares
natural PK-prefix lookup/copy/GC/delete/cascade plans over unrelated roots and
large nested LCIA JSON reads/writes with and without GIN. It rolls back all
fixture objects. Synthetic trigger-neutral index write cost is separate from
real domain trigger/RPC correctness; run the actual retention and reused-scan
suites with the secondary index absent. Freeze complete root/read digests and
record both first and repeated latency plus buffers/WAL limitations.

The 299-migration `run_portal_projection_benchmark.sh` and historical projection
recovery harness remain prefix-bound historical evidence. They do not qualify
terminal-head V2 routing after V1 rank-family retirement. Current tests must use
the cn1/V2 guard/index and independently assert retired V1 objects are absent;
never weaken the live V2 guard or rewrite historical migration source hashes.
Before release, compare all affected function metadata, index definitions and
external capability grants; qualify refusal of unexpected prestate plus known
poststate replay. Hosted schema/Advisor and bounded normal-request readback,
reviewed Main hotfix, Dev backmerge and root integration remain separate gates.

For dataset-display changes, qualify a blank migration rebuild and populated legacy-selection upgrade, all seven source types, foreign draft/review/state-120 candidates, exact versions, default-hidden/no inheritance, set/cancel/no-op timestamps, atomic invalid batches, source cleanup and unchanged source immutability. Run API closure, OAuth capability and Result Process read-isolation suites alongside the two catalog/display suites. Compare generated five-schema workspace and Data API types from the same owned local database. No hosted deployment is implied by local proof.

## Dataset display pagination performance proof

Run the display-settings and page-hydration pgTAP suites after a clean rebuild.
The hydration suite compares complete JSONB responses, totals and ordering against
the predecessor over seven kinds, visibility/search filters, multiple versions and
deep/empty pages; a rollback-only name guard must reject any off-page hydration.
For query-shape changes, run `python3 scripts/benchmark_dataset_display_list.py --local-container supabase_db_codex-display-801 --output <new-private-json>` on the
empty, exact task-owned local database. It uses 200,000 synthetic large-JSON rows,
records old/current complete-response digests and natural plans, enforces the
unchanged 15-second query budget and ten-row hydration, and verifies rollback.
Synthetic local timings are not hosted performance evidence. A populated
canonical-base-to-head upgrade must preserve source/settings hashes, response
parity and function OID/owner/ACL/security/config/result identity. Do not increase
role/RPC timeouts or add indexes/caches without separate measured justification.


## Portal display qualification (Database #807)

Run `20261010_portal_display_brand_foundation.sql` and
`20261010_portal_display_readers.sql` after blank replay, alongside all existing
Portal, display-manager, API/OAuth and Result Process suites. The publication suite
also verifies scoped LCIA for visible review-state rows, immediate hiding and
publication revocation. Existing historical lexical planner instability must be
reported with predecessor evidence, not hidden by weakening expectations.

The display suite covers scope-before-latest/rank/count, version brand, facets,
summary/navigation, cross-brand/null exact support, license-independent display and hiding,
scoped Flow links, sitemap scope cursors, legacy-shape adapters and unavailable
cutover. Run strict schema compilation, generated-type checks and the immutable
legacy projection-manifest checker. Add every new external API to the capability
manifest and bind API closure to the exact migration head.

`supabase/tests/upgrade/test_portal_display_upgrade.py` refuses any stack without
Database #807 ownership at its fixed disposable workdir. It resets only that stack
to the foundation predecessor, inserts synthetic source/settings, applies the
atomic display migration, and verifies unchanged source/settings, old function
OID/metadata/ACLs and retained legacy bodies, original owner memberships, default
legacy mode and empty display projection. Only the two new foundation helpers
admit the new constrained reader. It then exercises explicit bounded derivative
repair and operator transition. Restore a blank final head before generating the
five-schema workspace and Data API types twice for deterministic comparison.

Local correctness does not qualify hosted latency, near-production capacity,
actual account backfill, traffic draining, cache purge or deployment activation.
Those receipts, Dev/Main promotion and root integration remain explicit release
gates in the approved workspace Plan and Database #808.


For the display read-scope hotfix, run the expanded display reader suite, all
Portal suites and adjacent API/OAuth/display-manager/publication isolation suites.
The new assertions cover the private key bridge ACLs, exact scoped/global/filter
parity, stale projection hiding and security-barrier option drift. Rebuild blank
history and compare the predecessor upgrade without source/settings mutation.
Run `python3 scripts/benchmark_portal_display_scope.py --container supabase_db_portal-display-807-1010 --samples 3 --report <new-private-json>` only on the explicitly
owned empty local #807 stack. It uses 140,000 synthetic versions, alternates
baseline/candidate order, compares complete response digests across all four
single-brand scopes and their union, enforces the candidate's original two-second
summary budget, and verifies rollback cleanup. This is local read-scale evidence;
production activation still requires actual scoped runtime qualification.

For display sitemap page changes, run the display reader suite's scoped latest,
mixed-kind pagination, cursor-scope/kind rejection, empty-scope and global legacy
facade assertions. Run `python3 scripts/benchmark_portal_display_sitemap.py
--container supabase_db_portal-display-807-1010 --report <new-private-json>` on the empty task-owned local stack. It compares full predecessor/candidate page
responses on 140,000 matching synthetic source/projection rows for Process, Flow
and mixed pages over four brands, their union and global legacy scope. Candidate
statements retain the original eight-second budget. This single-sample per-shape
comparison is local read-scale evidence, not hosted p95 or production activation.


### Display license-independent regression (Database #818)

Run the display reader and published LCIA suites with missing, restricted,
exclusive and malformed license metadata. Technical fixtures omit Process-style
license fields as in their real schemas. Prove positive Exchange/functional-unit,
Search/Versions/Detail and published LCIA parity, unchanged descriptive license
metadata, negative hidden/out-of-brand/missing-exact-support cases and publication
revocation. Legacy suites continue testing their frozen license behavior.

Qualify a populated predecessor upgrade with restricted stored cards, compare all
non-policy card fields and source/settings, and verify no stale capability or
access-level fact survives in either card generation, Facets or Navigation. Repeat
migration against the candidate to prove exact idempotence; exercise an injected mid-migration failure
rollback. Run blank history, all Portal and adjacent contract suites, strict schemas,
manifest checks, filtered Portal db lint, and deterministic five-schema/type export.
The rollback-only `supabase/tests/upgrade/test_portal_display_license_upgrade.py`
requires its explicitly owned disposable local stack. Its default 1,000 added rows
exercise real source/settings writers; optional 140,000-row synthetic capacity
fixtures clone a consistent projection template with triggers restored and navigation
closure checked before migration. The measured qualification block includes the
injected-failure proof and first upgrade; it is not source-writer throughput or p95.
Record duration and fixture size; local proof does not activate or
qualify production-volume migration time or actual Portal browser rendering.


### Display exchange paging regression (Database #821)

Run `20261011_portal_display_exchange_paging.sql` after a blank rebuild with the
existing display readers/foundation, Portal, publication and adjacent API/OAuth
contracts. The CI local-contract job includes it. Reversed 2,540/2,556-exchange
fixtures verify the anonymous scoped API, decimal precision, exact cross-brand and
null support, malformed/duplicate IDs, unsupported rows, kind filters, normalized
ID aliases, continuation and final-page behavior. A transaction-only instrumented
support helper proves the all-supported 20-row first page hydrates 22 times,
including functional-unit validation and one lookahead; restore its definition
and manifest before rolling back.

Run `python3 supabase/tests/upgrade/test_portal_display_exchange_upgrade.py
--container supabase_db_portal-exchanges-821 --report <new-private-json>` on the
explicitly owned empty local stack, with task ownership recorded in
`/private/tmp/lca-portal-821-20261011/OWNER.md`. The collector admits only that local
Docker project. It compares complete response text digests against the canonical
predecessor for first/second/final large pages, all kinds, adversarial support,
invalid cursors and hidden/out-of-scope rows. It alternates three baseline/candidate
large-case samples, records EXPLAIN ANALYZE/BUFFERS, and proves populated upgrade,
failure rollback, repeat apply and unchanged source/settings/projections,
non-target functions (including legacy/LCIA), ownership, ACLs and timeout configs.
Local initial/repeat timings do not establish cold-cache, concurrency or hosted
latency. Preserve the eight-second budget; actual production measurements require
the later Dev/promote/production and workspace-integration gates in #821.

### Sparse display exchange kind regression (Database #824)

Run `20261011_portal_display_exchange_kind_filter.sql` with the existing paging,
display, Portal and adjacent API/publication/OAuth suites after a blank rebuild.
The CI local-contract job registers both exchange suites. Synthetic reversed
2,540/2,556-exchange fixtures reference 2,556 distinct visible cross-brand Flows;
product/waste matches are sparse among elementary flows. Assert page filling,
continuation, final and zero-match pages, full-array duplicates across kinds,
whitespace aliases, malformed references, decimal precision and hidden support.
Transaction-only instrumentation must prove a supported sparse first page hydrates
only the functional unit, 20 results and one lookahead, restoring the helper and
manifest afterward.

Run `python3 supabase/tests/upgrade/test_portal_display_exchange_kind_upgrade.py
--container supabase_db_portal-exchanges-824 --report <new-private-json>` only on
the owned empty local project, with `tiangong-lca/database#824` recorded in
`/private/tmp/lca-portal-824-20261011/OWNER.md`. The harness compares the #821
predecessor with the new migration: three alternating first/second/final samples
for every kind and both sizes, zero matches, malformed/duplicate IDs and references,
invalid cursors, outside-brand roots, hidden dependencies and invalid functional
units. Complete response text digests must agree. Preserve the public eight-second
budget, source/settings/projection digests, other routines and owner/ACL/config
identities through populated upgrade, injected failure rollback and repeat apply.
Keep timing/plan receipts private and record sanitized summaries on the Issue/PR.
Local sequential initial/repeat timings have uncontrolled caches and do not prove
hosted latency or concurrency. CI/Preview, persistent Dev, promote, production
sparse-kind probes and workspace integration remain separate later gates.

Database #824 fixture construction and bulk Flow-kind changes use a transaction-local
60-second setup budget because real projection triggers run for every synthetic
source write. Restore and assert the eight-second statement budget before public
read probes; fixture setup time must not be reported as exchange-query latency.


### Scoped Portal settings reader (Database #829)

Run `supabase/tests/20261011_portal_scoped_settings_reads.sql` with the existing
display-reader, brand-foundation, settings, navigation, API-closure and schema
cutover suites. Keep the same prepared statement across Tiangong, BAFU, combined
and empty scopes; test multiple RPC scopes in one SQL statement and restoration
of pre-existing request GUCs after rejected inputs. A security-barrier drift must
remain unavailable. Do not weaken the eight-second public budgets or manifest.

The guarded `supabase/tests/upgrade/test_portal_scoped_settings_upgrade.py`
proves unchanged routine/ACL/config/view metadata and source/settings/mode state,
repeat application, and positive overlap of two prepared-statement sessions.
Its synthetic clone is removed before the receipt is written. The guarded
`scripts/benchmark_portal_scoped_tail.py` compares complete scoped RPCs and real
continuation cursors on one rollback-only fixture, alternates variant order,
retains nested natural plans, and covers empty/filtered/lexical/UUID/escaped/
one-character/zero-result shapes in single- and multi-brand deployments. These
are local synthetic warm samples, not hosted p95 or concurrent-load acceptance.

### Scoped lexical key selection (Database #925)

Run `20261106_portal_scoped_lexical_keys.sql`, all Portal suites and adjacent
schema/API/OAuth/display/publication suites after blank replay. The focused
suite proves exact version scope, successive prepared scopes, narrowing filters,
global compatibility, stale-projection withdrawal, literal escaping, closed
EXECUTE and manifest refusal after ACL drift. Existing projection RLS stays
forced and no function gains `LEAKPROOF`.

`scripts/test_portal_lexical_upgrade.py --base-ref <exact-predecessor> --log
<new-log>` exercises the complete migration on real source-writer fixtures and
compares public responses (including empty searches), routine OIDs/configs/ACLs, projections/settings,
roles, RLS and triggers, followed by repeat application. All effects roll back.
`scripts/benchmark_portal_lexical_keys.py --base-ref <exact-predecessor> --report
<new-json>` admits only the explicitly owned `portal-query-925-pg1711` local
PostgreSQL 17.11 stack. It compares complete public Search/Facets/Navigation
responses with alternating variant order over 19,000 Process and 138,000 Flow
versions, retaining three samples per case and separate natural nested lexical
and exact candidate-key plans for both protected projection relations and
Process/Flow navigation membership. Empty default paging must naturally use
`d807_portal_catalog_facet_rows_latest_v1_idx` for both kinds and emit at most
`limit + 1` rows before materialization. Compare all three sort orders and
predecessor-issued cursors on populated writer fixtures; include broad and empty
reads in overlapping multi-client qualification. Include
rare, broad, absent and empty queries. The candidate must reach the primary key
with both id and version; selecting lexical keys followed by a full partition
scan is insufficient. Exercise populated source and predecessor cursor parity
for the complete lexical and candidate-join migration sequence. Navigation
qualification covers geography plus classification roots and branches, including
both selective and near-complete matches: a point-read
plan that times out for broad matches is a failed candidate, not a valid speedup. Candidate warm local p95 must be at most two seconds; reject cost over 1.5 times
the predecessor outside a 50-ms noise floor. Retain the original
eight-second statement budget. Small fixtures are smoke evidence only.

Run these collectors serially and reset the owned stack between volume and
writer/upgrade profiles: rolled-back synthetic rows still leave physical index
pages. Preserve failed/invalid receipts, including interference, instead of
counting them as passing samples. Rebuild blank state before deterministic
five-schema/type export. Local latency, source CI, exact Dev/Main deployment
and actual hosted Portal search/navigation/refine remain separate proofs.

### Consumer-specific Portal reads (Database #935)

The existing real-writer `20261025_portal_facets_navigation.sql` suite additionally
compares branch-only responses against complete navigation across kinds, scopes,
queries, filters and predecessor-issued cursors. Totals-only responses must equal
the exact public-version totals, retain historical versions and observe immediate
visibility withdrawal. Keep public/private ACL and capability checks, exact schema
inventories, legacy response compatibility and repeat migration proof.

`scripts/benchmark_portal_read_demand.py --report <new-json>` runs only on the
explicitly owned local PG17.11 stack used by #925. It compares the complete and
demand-specific reads at 157,000 versions, with alternating order, three samples,
all kinds, single/multiple brands, empty/absent/selective/broad queries, filtered
reads, classification roots/branches and geography. Preserve complete branch
payload parity, no errors, the two-second local p95 and 1.5x/50-ms regression
limits. Separate nested natural plans must show totals never aggregate branch
memberships and empty branch-only reads skip the whole-catalog version aggregate.
Reset between volume and writer profiles and before deterministic schema/type
export. Actual hosted latency and Portal adoption remain separate acceptance.

### Parameterized branch visibility reads (Database #935 continuation)

`20261106175555_bound_portal_branch_visibility_reads.sql` keeps complete branch
membership counting under the existing forced RLS. Its lateral subquery retains
per-node index qualification; `OFFSET 0` is an optimization boundary, never a row
limit. Null-parent lookup uses an explicit null/equality disjunction so a known
parent can use the existing parent index. No policy, grant, writer, DTO, cursor,
function owner/configuration or public timeout changes.

Run the complete Portal SQL and adjacent schema/ACL suites, populated predecessor
upgrade/reapply, deterministic schema export and the source CI. The legacy
summary edge-case fixture must prepare and restore classification evidence through
source writers (Process V2 and Flow V1), assert the prepared evidence, and clear
both kinds for the no-classification case. Direct edits to one projection do not
represent a complete source change. The owned local
`benchmark_portal_branch_visibility.py --base-ref <exact-predecessor> --report
<new-json>` alternates three baseline/candidate samples across 300 shapes and
157000 versions. It covers kinds, one/multiple brands, rare/broad/empty/absent text,
filters, roots, deep/skewed classification and China geography. Require complete
JSON parity, no errors, two-second local p95 and the existing 1.5x/50-ms regression
limit. Preserve natural plans separately; do not force a planner mode in the
collector. Reset between reader-scale, concurrency and real-writer proofs.

`20261106183000_bound_portal_lexical_scope_intersection.sql` also selects current
scope work using the complete raw PGroonga match cardinality: indexed correlated
visibility at <=2048 keys, existing broad semijoin above that threshold. Every
returned key still intersects the same security-barrier scope view. No key cap,
new index, grant, owner/configuration or writer change is permitted. Run
`benchmark_portal_lexical_keys.py --compare-scope-bridge --base-ref
<exact-predecessor> --report <new-json>` so both bridge definitions participate
in full Search/Facet/legacy-navigation/branch response parity. Cover selective,
wide and broad matches, multiple brands, empty and absent terms and natural
indexed visibility probes. The upgrade collector must restore the predecessor
bridge before capturing baseline responses and include its owner/ACL/configs.

The production narrow-branch count experiment and subsequent complete query are
single read-only samples under varying concurrent traffic. They are not an SLA or
same-load percentile. Actual Search/navigation failures remain a separate hosted
acceptance criterion; a successful SQL optimization does not identify original
visitors or qualify EdgeOne traffic/security controls.

### Search validation cost and private diagnostics (Database #943)

V3 Search retains the complete navigation/projection guard, which includes the
catalog contract; it does not execute the same catalog guard twice. Run
`20261106_portal_validation_cost.sql` to inject real catalog-writer,
navigation-writer and FORCE-RLS drift and prove both public Search facades still
fail closed and recover only after exact restoration. Keep the existing public
error code/message and empty detail/hint.

Run `20260927_portal_read_failure_diagnostics.sql`, capture its actual LOG DETAIL
output, then run `scripts/check_portal_read_failure_diagnostics.py --log <file>`.
Both Search readers emit only closed query/filter/sort/limit classes and cursor
presence alongside the existing diagnostic category/reason. Test default, empty,
single-code-point, multiple, oversized, invalid, filtered and cursor-bearing
inputs. Raw input, SQL/context, identifiers and arbitrary values stay absent.
The local-contract CI job executes both suites and the real-output checker.

Use the owned `benchmark_portal_lexical_keys.py --compare-scope-bridge
--compare-validation --base-ref <exact-predecessor> --report <new-json>` profile.
Its transaction-local PG17 function statistics must observe two catalog guard
calls in the predecessor and exactly one in every candidate Search response,
including small/broad/empty/filtered/sorted and predecessor-cursor shapes.
Only the local benchmark session enables function tracking. Keep the same full
response parity, scale, latency/regression, populated upgrade, blank rebuild and
deterministic export requirements above; hosted recovery remains separate.

### Broad filtered Search qualification (Database #946)

The `--compare-filtered-search` mode of `benchmark_portal_lexical_keys.py`
extends the complete public API matrix with broad geography, no-match,
hierarchy and combined-year filters under each sort and brand scope. Retain the
same production-scale fixture, alternating variants, full payload/cursor parity,
2-second candidate warm goal and no-regression checks. Its local transaction
function statistics must show full card-facts calls bounded by returned page
size plus one; the predecessor broad geography path must actually evaluate
more facts than that bound. A failed expanded latency profile stays a failure,
even when earlier less-demanding cases passed.

Run `test_portal_lexical_upgrade.py --compare-filtered-search --base-ref
<exact-predecessor> --log <new-log>` for accepted scalar and hierarchy filters,
normalization, combinations, all sorts, exact/CAS/literal/one-character/absent
queries, historical versions, brands and actual predecessor cursors. Preserve
routine OIDs/ACLs/settings, source-derived projections, roles, RLS and triggers
through upgrade and reapplication. `20261025_portal_facets_navigation.sql` also
checks filtered Search against immediate real source-text/geography updates,
withdrawal, historical versions and null Flow years. Run the adjacent full SQL,
blank rebuild, deterministic schema/type export and required CI checks. Hosted
metadata/readback, actual Portal interaction and bounded error logs remain
separate recovery acceptance.

### Native filter scope qualification (Database #949)

Run `benchmark_portal_lexical_keys.py --compare-scope-bridge
--compare-filter-scope --base-ref <exact-predecessor> --samples 5 --report
<new-json>` on the same owned, empty PG17.11 stack. The synthetic reader fixture
adds 100 rare-source datasets per kind before deriving native filter facts.
Compare selective, broad and absent filters for empty and nonempty Search,
Facets, both navigation readers, all sorts and predecessor cursors. Both
variants retain page-bound hydration; do not require the predecessor's already
fixed full-card cost to recur. Preserve the unchanged 2-second and 1.5x/50-ms
limits. Capture natural exact settings index probes from the new helper's own
nested query, including the version index component, not unrelated lexical probes.
Keep the requested kind explicit in bulk scope reads and preserve exact text
equality beside the typed version condition. The first profile
failed nine relative timing gates and full-version index proof; retain that
failure and qualify the corrected complete profile without relaxing thresholds.
Restore the predecessor matched-key
reader and remove the new bridge for baseline samples; recreate its exact
owner/grants and refresh the full manifest before candidate samples.

The real-writer upgrade harness also compares all/process/flow exact key sets
across scalar, combined, direct/subtree, global, allowed and narrowed scopes,
including no-scope and contradictory-brand cases. Existing routine identities,
source projections, RLS and writers survive upgrade/reapply. The SQL suites
exercise current brand switching, hidden versions, source/visibility updates,
direct-call denial and actual definition/grant drift of the new closed helper.
Require full SQL, blank rebuild, deterministic exports, required source CI and
Dev/Main deployment. Actual Search/navigation/Smart recovery and bounded hosted
logs remain separate from local functional or latency success.

### Facets and Navigation reader qualification (Database #864)

Run `20261025_portal_facets_navigation.sql` after a blank rebuild, all Portal
suites and adjacent full-schema/API/OAuth/display/publication contracts. The
focused real-writer suite covers exact historical versions, nullable Flow years,
CAS-shaped Process text, UUID/literal matching, brand isolation and immediate
source update/withdrawal. Keep the API closure migration head exact.

The guarded serial collector compares complete baseline/candidate JSON and
predecessor-issued cursors on the same rollback-only synthetic projections.
Its full smoke matrix is distinct from representative-volume qualification.
Include empty, filtered, broad lexical, single-character, CAS and populated
classification/geography nodes. Record exact source/collector hashes, image,
card width, versions, sample counts, routine configurations and nested natural
plans. Normal latency samples run without `auto_explain`; plan collection uses
a duration threshold and bounded streamed artifacts. A partial or oversized
plan collection is failed evidence, even if completed timing rows can be
recovered for diagnosis. Candidate local p95 must not exceed two seconds;
the public eight-second timeout and existing function work-memory overrides
remain unchanged.

`test_portal_facets_navigation_upgrade.py` executes the entire migration on real
source-writer fixtures. It compares full responses, source/settings/projections,
unmodified routines, existing function metadata, roles, ACLs, RLS, triggers and
indexes; it also rejects missing/drifted projection facts, proves rollback after
an injected intermediate failure and verifies repeat application. The guard must
run with RLS bypass, compare V1/current/navigation/facet key coverage and preserve
facet year text independently of navigation's integer year. Its optional volume
guard measurement is separately classified and uses the bounded migration budget,
not an increased request timeout.

Its `--committed-visibility` mode uses a real settings writer and an observed
advisory-lock barrier: an independent anonymous reader must see the old complete
response while the writer is uncommitted, then the new response immediately
after its COMMIT marker. Replaying the predecessor on that same committed data
must agree. The fixture's external webhook stub is restored before commit;
normal projection writers remain enabled. This mode retains its real fixture
for an owned reset and verifies that its connections and locks are released.

Rebuild only the owned isolated project between serial and concurrent profiles.
The four-client collector requires the exact successful serial receipt and
fixture, compares every successful response to that reference, proves overlapping
database execution and applies a two-second candidate wall-p95 target including
client overhead. It restores candidate readers but deliberately retains synthetic
rows; reset that owned project before writer suites and deterministic exports.
Preserve receipts and release task-owned resources through the workspace cleanup
workflow. Local qualification does not establish hosted p95 or identify the
arguments of historical production failures. Official Preview/CI, exact Main
deployment and readback, Dev synchronization and Root integration remain required.

### Native Flow CAS qualification (Database #869)

Run `20261025_portal_flow_cas.sql` with the preceding Facets/Navigation and Portal
suites after a blank rebuild. Prove exact historical/current CAS versions,
rare/absent/common CAS, malformed and non-string CAS, superstrings, whitespace
normalization, missing document CAS, Process lexical positives, filters, brand
isolation, and immediate source CAS update/withdrawal through real writers.
The nullable native fact must equal the original V1 predicate for every Flow;
Process facts remain NULL. Existing relation RLS, role/ACL/configuration, all
unrelated routines, source/settings rows, public DTOs and eight-second budgets
must retain their contracts. Only the new column/index and two existing private
routine bodies are allowed metadata changes.

Use `test_portal_facets_navigation_upgrade.py --profile 869` from its pinned
Main predecessor to execute both complete migrations in order. Retain Phase A
old-reader compatibility, Phase B rollback to that prepared state, successful
repeat activation, complete response equality and post-upgrade writer replay.
Negative cases must reject missing coverage, native fact drift, wrong index
shape, an index created before first activation, active fact drift after index
loss, non-bypassing roles and manifest drift. Injected failures must leave no
partial activation. Raw SQL rehearsal does not prove migration-ledger transition;
record the actual initial head separately and complete a native CLI rebuild.

`collect_portal_flow_cas_cutover.py` requires a fresh canonical empty owned
predecessor for each mode. `reader-cutover` pauses one actual anonymous Facets
RPC between its ordinary facet and brand stages across the activation commit;
pre-cutover, in-flight and fresh full responses must agree under the unchanged
eight-second budget. `fence` observes an old real writer, migration source-lock
wait and a queued writer, then checks the resulting CAS and full DTOs after
each commit. `cost` records root-statement `EXPLAIN (ANALYZE, BUFFERS, WAL)` for
real CAS-only updates, batches and withdrawals before/after activation, including
index/table bytes. Execution time includes AFTER-trigger work, but the root
ModifyTable WAL counters exclude the navigation writes performed by those
triggers and cannot establish native-index write amplification. Global WAL
positions cannot attribute this cost. Preserve
phase epochs and distinguish actual committed lock duration from a synthetic
outer rollback that retains Phase A locks. Committed modes retain fixtures for
the owner's reset; every mode must release nonce sessions/locks and restore
temporary helpers and the manifest.

`scripts/collect_portal_flow_cas_writer_wal.py` separately captures nested plans
for actual navigation UPSERTs caused by real source CAS updates. It requires the
same fresh canonical empty owned predecessor. Fixed warmup plus three measured
single-row and three-row batch updates in each variant produce sixteen source
windows and thirty-two distinct navigation invocations. Logging at zero
milliseconds is confined to the actual source-update windows; fixture snapshots,
migration statements and rollback remain unlogged. Preserve bounded artifacts
and verify one exact navigation `INSERT ... ON CONFLICT UPDATE` invocation per
affected source row, baseline conflict-filter no-ops and candidate native-fact
updates. Sum each invocation's root WAL once, retaining repeated batch SQL as
distinct events; summing children or wrapper plans would double-count.

These counters measure the navigation UPSERT's direct heap and all index
maintenance, not isolated CAS-index bytes, the entire trigger tree, commit or
rollback WAL. Profiling time is diagnostic; use the separate `cost` mode's
source execution time for writer latency. This is write-amplification evidence,
not overall throughput. The collector executes A/B statements within one outer
rollback, writes no ledger and claims no phase commits. Require restored schema,
metadata and logical data, zero owned sessions and released fixture lock;
physical pages may remain, so reset the owned project before other proof.

Use the separate `collect_portal_flow_cas_ddl_fence.py` on a fresh canonical
empty predecessor to observe regular and concurrent exact-index creation waiting
behind Phase B's granted navigation fence before preflight. An ordinary reader
must remain usable. After activation, require the B-created index's OID and
definition, native facts, complete responses and predecessor data to remain
intact; bounded competing-DDL timeout is distinct from unexpected failure.
This collector commits raw A/B SQL, keeps migration history unchanged and
retains its fixture/native schema for the owner's reset. It releases only its
nonce sessions/locks and removes an exact owned competing index if activation
aborted before native state was established.

`scripts/collect_portal_flow_cas_volume_upgrade.py` supplies a separate committed
synthetic-volume rehearsal: 20,000 Process and 138,000 Flow versions, dense CAS
and 3,072-byte summary padding, then actual separate Phase A/Phase B commits.
Record per-phase timestamps and held relation-lock modes, prove the ADD COLUMN
`ACCESS EXCLUSIVE` lock has ended before Phase B, and require Phase B's observed
modes to admit ordinary `ACCESS SHARE`. Compare complete non-CAS and rare/common
CAS control responses before, after A and after B; record native fact/index
sizes and equality. Instrumentation overhead belongs in reported durations.
This sequential rehearsal proves neither concurrent load nor real-writer
throughput and writes no migration ledger. It retains committed synthetic rows
and the native schema for the owner's exact reset; it never resets or removes
development resources itself.

For read-scale and four-client proof, use `--native-cas-fact` and the serial
`--fixture-profile cas-dense`. Install the actual two-phase schema and writer
before admission; the collector must not create them. Baseline and candidate
reader comparisons share that final physical schema and writer, so they do not
replace complete-upgrade or write-amplification proof. Dense fixtures must carry
literal CAS in their documents, sparse rare/absent CAS within a majority of
CAS-shaped Flow rows, a common CAS cohort, realistic document widths and
TOAST-backed cards. Require full JSON equality for Flow/all-kind
rare/absent/common Facets and Navigation in both scopes, plus Process and non-CAS
controls. Rare/absent p95 must be at most half the baseline; common p95 must be
at most `max(baseline * 1.1, baseline + 10ms)`; the two-second absolute candidate
target also applies. Process controls are observational relative comparisons.

Retain natural native-index equality conditions and at most two examined rare
Flow keys for both APIs/scopes. Zero-millisecond nested-plan capture is allowed
only for those candidate rare-case plan groups; timing samples keep it disabled
and all other plan groups retain a duration threshold. Preserve bounded logs,
plan receipts, exact physical-schema/collector/candidate hashes and the serial
receipt consumed by the four-client run. Run the benchmark, upgrade-profile and
cutover-collector offline boundary tests registered in CI. Native concurrent
custom selections must include all eighteen default CAS/control cases; extra
cases may be added, but incomplete selections fail before database admission.
A local result is not
production p95 or proof of the unknown historical failing arguments; retain the
preceding hosted, synchronization, integration and cleanup gates.

## Seven-kind classification catalog qualification (Database #838)

After rebuilding an explicitly owned isolated database, run
`supabase/tests/20261013_dataset_classification_catalog.sql`, full-schema/API and
OAuth closure, adjacent Open Data/display suites,
`20260902_next_hybrid_versions_v1.sql`,
`20260905_next_hybrid_filter_adaptive_v2.sql`,
`20260910_example_dataset_scope.sql`, and
`20261006_search_request_identity.sql`. Retain raw request-bound and
no-classification Flow regressions. Record exact migration, image/runtime,
commands and pgTAP results; standalone GoTrue bootstrap differences are separate
from SQL failures. Local proof does not activate hosted APIs or prove
production-volume latency.

The local-contract CI job runs the classification catalog suite on every candidate.
The task suite checks complete third pages/totals in schema-admissible scopes,
lexical and semantic-only recalls, mixed UUID pages beyond 50 results, both
repeated shapes, named/unnamed systems, ancestor paths, same-exchange exact
references, all-version/public-plus-owner reads, display admission/DTO metadata,
and owner/team/anonymous isolation. With a newer nonmatching classification,
historical matches return matching JSON/version; omission retains latest-visible
hydration. Existing commercial-state CHECK constraints remain unchanged.
Explicit classification plus type/asInput/other containment must hydrate the
latest version satisfying their full conjunction; independent Process type
arguments and extracted Flow fields belong to that conjunction. Identity keys
must be bound by a supported route or reject rather than broadening a request.
Malformed asInput/flowType shapes must return `22023`. Generic raw catalog/UUID
reads must still deny actor-owned state-120 Processes
and OAuth clients without core-read capability; grant/owner/RLS checks are part
of the same task suite.

Preflight freezes exact predecessor bodies and replacement counts. SET/CREATE
authority is borrowed only inside the transaction and full role memberships and
schema ACLs restore before commit. Verify owners, ACLs, RLS principals, settings
and candidate budgets remain. Model alone uses two invoker kernels beneath its
NOBYPASSRLS facade; compare old/new lexical and semantic-only output under missing
and granted OAuth core-read capability, first-party actors and an additional
restrictive-policy canary, plus selected-team member/nonmember probes. Five additive API identities must enter the exact
capability manifest; eight new private helpers remain externally closed. Update
exact cutover inventory and migration-head assertions together. Deployment order
is Database, reviewed model Hybrid Edge route, then frontend. Eligible promote
and root integration remain required after ordinary child merge.

The #838 local representative profile used 12,000 Process identities / 16,000
versions, two classification systems and a two-level selected path. Synthetic
JSON ranged from 2,840 to 6,940 bytes (mean 4,379), with 4 MB work_mem and 128 MB
shared_buffers. Authenticated RPC EXPLAIN ANALYZE/BUFFERS plus nested natural
plans measured catalog first/deep pages around 478–480 ms, UUID pages 344–361 ms,
and display first/deep pages 935–957 ms; the catalog used its existing public
latest-key index and no temporary spill was observed. Fixture, Auth actor and
display rows rolled back to zero. These are one-client warm synthetic observations
on an unconstrained shared host, not hosted/cold-cache/concurrency certification
or a production SLA; deep/wide selector worst cases remain separate proof. No
index was added from the unconfirmed performance hypothesis.

For Database #846 run `20261016_all_unit_terminal_guard.sql` and `20261016_calculation_exports.sql` with API closure, full-schema inventory, prior snapshot terminal guard and semantic-download regressions. The candidate adds exactly one API function and no domain tables. Prove repeated poll/explicit duplicate admission preserves terminal identity, read-only status creates no job, live manager revocation is honored, and export failure preserves the completed package.

At the current migration head, run `supabase test db supabase/tests/20261227_calculation_export_matrix_report_xlsx.sql` after `20261016_calculation_exports.sql`. Verify that repeated matrix report requests reuse one job with the original manifest hash and that Parquet and LCIA XLSX each get a separate job. Keep these assertions in the new suite because the populated upgrade fixture replays the October suite before matrix reports are available.

`scripts/test_calculation_export_upgrade.sh` runs only in the matching isolated GitHub-hosted workspace with `CALCULATION_EXPORT_UPGRADE_ALLOW_RESET=isolated`. It resets the verified migration prefix to canonical `f7c0b829` / `20261014081710`, seeds completed jobs/results/packages, applies the two exact phase-one migration files, compares every historical row, runs export admission/lease/revocation tests and restores the candidate migration head. The rendering helper is read-only and can supply the same fixture to an explicitly owned local baseline.

The terminal-cache replay compatibility fix is a separate forward migration (`20261016035632`) because an already-created Supabase Preview applies only new migrations. Preserve the original pending migration bytes; qualify both the canonical populated-base upgrade and the final Preview head.

## National carbon organization drafts v6

After a fresh migration rebuild, run `supabase test db supabase/tests/20260805_full_schema_cutover.sql supabase/tests/20260806_api_contract_closure.sql supabase/tests/20260901_national_carbon_organization_contributions.sql`. The exact API inventory adds only the v6 dashboard facade (339 total); schema readback must report the highest checked-in migration returned by `python3 scripts/resolve_migration_head.py` (`20261025103800` for the Database #869 Main-to-Dev backmerge). In addition to v5 compatibility, verify v6 admission/ACL/capability, latest-version state-0 counting, current-profile unit merging and reviewer-role exclusions, draft-only/zero units, all four numeric ranking priorities, deterministic name ties and continuous ranks. Keep chart membership/limits and summary/region/activity scopes covered.


## Calculation identity qualification (Database #873)

Run `supabase/tests/20261025_calculation_contract_identity.sql` after a blank migration rebuild, alongside scope-closure, snapshot-build terminal guards, API closure and exact schema inventory. Verify service-only descriptor activation, stale compare-and-set rejection, old-token pinning, distinct scan/build identities after activation, unchanged scanner/data identity, compatible-candidate ordering and immutable historical reads. Before activation the additive Worker input field is omitted for legacy decoders. Queue identity is derived from server state, never a caller-supplied fingerprint.

Also apply the migration to a populated canonical-base fixture with an existing request, and run the actual Worker activation CLI against the isolated database. Verify the exact descriptor digest and an activation conflict, then feed actual candidate RPC projections to the Edge admission helper. Regenerate all five schema views and Data API types twice. These local receipts do not replace the original public-100 Manager BuildV2/Storage/download qualification or hosted Preview, deployment and integration proof. No migration selects an algorithm identity automatically.


## Result-only Process dependencies

Before the owned Study P2 upgrade reset, the existing no-active-session guard
polls for up to 30 seconds so preceding rebuild activity may finish. Persistent
activity still fails with backend-type/wait-type counts, without query text or
credentials. Ownership, no-live-user/job checks and reset authority are unchanged.
Run `python3 scripts/test_study_reporting_quiescence.py` for transient, persistent,
already-idle and SQL-error cases; the real isolated PG17 CI job remains required.

Run `supabase/tests/20261106_final_result_process_dependency_catalog.sql` and
`supabase/tests/20261106_final_result_process_dependencies.sql` after a blank
PG17 migration rebuild, alongside the existing final Result artifact, Candidate,
selection, readiness, activation, query, recovery and package suites. The new
fixtures cover typed Process support, exact root/query coverage, rejected graph
fields and old schema, atomic rejection, private/state-120 support denial, current
RLS changes, complete ZIP descriptors and withdrawal. File attestations in SQL
are synthetic. Release owns actual HDF5/ZIP and Worker/Edge byte/readback and
rollback qualification. Rebuild all five schema views and Data API types twice.
The compact-membership migration preserves the existing service-only facade,
permissions and table layout. Verify exact index/raw-file bindings, duplicate
members, incomplete Result coverage, old/unknown shape rejection and successful
idempotent target replication. Full missing/unreachable dependency tests belong
to Release, which must additionally prove a graph exceeding 128 MiB produces
compact membership and complete ZIP listings exceed diagnostic-tail limits.
No hosted operation or formal dataset modification is implied.

## Final Result ZIP role retirement

Run `supabase/tests/20261102_final_result_zip_retirement.sql` after a blank rebuild and an upgrade from the generation-role migration. Verify both custom roles and all five policies are absent, existing service Storage access and RLS remain, and the global RLS inventory returns to 121. Run schema/API closure as usual. Hosted readback must verify both environments after normal Dev/Main delivery. Edge separately verifies the actual two signed ZIP downloads with disposable objects; no business Result registration or publication is needed.

## Review metadata guard (Database #900)

Run `python3 scripts/check_review_metadata_contract.py` and, when SDK0.5.0 is
installed, add `--sdk-assets <package>/dist/runtime-assets/tidas/schemas` to
verify the exact source hashes and bounded projection. The offline check binds
the versioned schemas to their migration embedding and rejects external refs.
After the ordinary blank PG17 rebuild and populated predecessor upgrade, run
`supabase/tests/20261103_review_metadata_guard.sql`, the adjacent
`20261001_rejected_comment_reference_scope.sql`, full-schema/API closure and
actor/OAuth contracts. The review fixture uses rollback-only synthetic actors,
real draft/submit commands and the real writeback helper; only external webhook
dispatch is disabled, while review immutability remains enabled. Prove invalid
submission rollback, valid singleton/list metadata, incomplete rejection,
legacy empty-selector cleanup, JSON/json_ordered synchronization and closed
helper ACLs. Regenerate the five schema views twice without drift. No fixture
qualifies hosted deployment or repairs historical datasets.

## Study method/evidence source qualification (#912)

The V6 method/evidence/report family uses the exact owned study912/PG17 project
and CLI 2.117.0. Run `supabase/tests/20261104_study_method_assessment.sql` with
retained Study suites, full schema/API/OAuth closure and worker-job isolation. The
rollback-only action matrix compares exact actions/core permissions with actual
cancellation across owner/editor/viewer, active/admission-off/source-withdrawn/
archived states, and first-party/read-only OAuth clients. Preserve a red result
against the original void-authorizer assignment and the corrected green result.
The [method script entrypoint](../../scripts/README.md#study-methodevidence-qualification-database-912)
defines populated V5 preservation and blank-ledger reconstruction through the
exact Study migration prefix. The full database job checks the checkout head.
The Study job also covers observed actual
transaction races, contained Worker/config/schema/Unicode parity and real
PostgREST signed-fixture-JWT privilege checks. Source, native/Storage/signature,
actual installed consumers, professional validity and deployment are separately
qualified. All new gates start off; no migration grants an environment client.

Preserve all prior table/Auth values, routine ACL/owner/settings and existing
capability/job definitions. The only old report data extension is an empty
method-selection field, projected separately in preservation comparisons. The
four reviewed routine changes are generic task failure/reconciliation, generic
artifact intent resolution and exact-template report disclosure dispatch; old
branches remain unchanged. Regenerate the five-schema workspace and public/api
types from a blank exact candidate twice and compare bytes. Keep unrelated
historical lint findings explicit; new-surface errors or missing FK indexes must
be resolved. CI owns and releases only its exact study912 resources.

## Final Result 7z distribution

After a blank migration rebuild, run all `*final_result*.sql` suites plus the full-schema and API-closure suites sequentially on the same disposable database. Final package descriptors use exact `pair/packages/TiangongLCA-<releaseVersion>-ResultDatabase.<tidas|ilcd>.7z` paths and `result.<format>.7z` storage names; old ZIP paths, mismatched format/version and incomplete readback reject. The stable download RPC requires an authenticated actor, current publication, sealed full Candidate selection and exact registered file. Verify both formats, absence of the retired alias and capability entry, subset and withdrawal denial, and correct readback evidence without inserting authoring support rows. Run Release's real Candidate/Worker/download/rollback integration separately from the transactional SQL suites: its committed synthetic fixtures invalidate empty-database assumptions. Rebuild after that fixture, then export the five schema views twice with no drift. This migration does not rewrite existing evidence or authorize hosted operations.


## Final Result draft reservation and replacement

After a blank PG17 rebuild, run
`supabase test db supabase/tests/20261110_final_result_draft_replacement.sql`
and the adjacent Final Result selection/readiness/activation/recovery suites,
release-control-plane, full-schema/API closure and OAuth release-capability tests.
The test covers definite occupancy errors, explicit predecessor/hash CAS,
selection/history retention, wrong Candidate rejection, injected late-insert
rollback and denial of approved history. It invokes no business approval or
activation; approved state is an explicitly synthetic fixture.

The committed concurrency proof is
`python3 supabase/tests/regression/20261110_final_result_draft_replacement.py --container supabase_db_draft961 --project draft961 --report <new-private-json>`.
It refuses pre-existing fixture identities and unreviewed projects. Only the
workflow's disposable `database-engine` project is additionally admitted under
`GITHUB_ACTIONS=true`; CI resets its own project after this proof. Eighteen
actual two-session cases observe blocking before release across READ COMMITTED,
REPEATABLE READ and SERIALIZABLE: competing prepares, replacements, normal
prepare versus replacement, first-writer rollback, approved-state and manager
revocation races. Fresh-snapshot recovery uses only the exact synthetic request;
independent tables verify one reserved version and retained historical runs.
No real release is approved/activated and no publication is created. Sessions
are closed; committed synthetic rows remain only until the exact owner's reset.

Also prove populated upgrade preservation of an existing prepared/sealed run,
its exact frozen row bytes, members and seal, followed by a blank full-head
rebuild. Export public/api/private/util/archive plus Data API types twice and
require zero second-generation drift. The Release consumer separately qualifies
real small Candidate/HDF5/7z files, actor HTTP preflight/replacement, lost-ACK
readback and history navigation on the owned local database. Local receipts do
not authorize hosted migration, production draft retirement or publication.


### Current Result library summary

Run `supabase test db supabase/tests/20261112_current_final_result_publication.sql` after the full local migration rebuild. The rollback-only synthetic fixture verifies ordinary-actor access, denied anonymous/service grants, no-actor rejection, draft/absent and withdrawn states, the exact three-field publication projection and independence from Process visibility. No hosted publication or business data is needed.

### Result library history and default downloads

Run `supabase/tests/20261112_final_result_publication_history.sql` after applying the history migration. The rollback-only synthetic fixture verifies omitted-current resolution, exact historical downloads, no-current/no-fallback behavior, keyset ordering and cursor bounds, withdrawn exclusion before pagination and denied downloads, manager-only historical withdrawal and immutable terminal state. Retain publication-package, activation/readback and exact API-closure regressions. CI includes this suite; local proof does not authorize hosted publication or withdrawal.

## Console maintenance audit identity

Run `supabase test db supabase/tests/20261214_console_maintenance_audit.sql` against the task-owned local test database. The [maintenance contract](console-maintenance-audit-contract.md) defines the three command names and their typed principal attribution. The rollback suite uses temporary reference routines and synthetic values to verify UUID generation, actual session/effective role binding, explicit null Auth, registration collision and drift refusal, human-command query isolation, exact replay, compensation and atomic zero-write failure. Cross-check the external Console producer separately before adoption. No persistent function, role, permission or migration is installed by this proof.

For `complete_bilingual_flow_qualifiers_v1`, require before-and-after validation reports for the entire Process. Cross-check selected paths, exact public Flow versions, preserved prefixes in both languages and every unchanged exchange. Exercise the refusal cases in the [rule contract](console-maintenance-audit-contract.md#process-metadata-rules), including a separate invalid field outside the selected exchanges. The audit SQL tests cover attribution and transaction behavior. The external Console producer must independently prove the rule, derivative checks and exact recovery before use.

For [BAFU owner-draft length corrections](console-maintenance-audit-contract.md#bafu-owner-draft-length-correction), run the same rollback suite. Verify native attribution, the unit transition, source and record digests, the permitted fields and unchanged owner and state. Distinguish an idempotent retry from applying the scale twice. Require compensation to name and reverse one prior apply. Review the actual Console producer and independent Dev readback separately. Temporary database fixtures cannot establish a source archive’s authenticity or a deployment’s operating authority.

## Search projection catalog compatibility

The scanner and export upgrade jobs use their original canonical SQL in private
temporary project directories. `scripts/verify_upgrade_prefix.py` compares the
complete migration inventories and blob identities. It permits only the
byte-pinned search guard revision in the checkout, and writes the original
Git blob to each test prefix. Ordinary resets and hosted migrations use the
checkout. Run `python3 -B scripts/test_verify_upgrade_prefix.py` to check both
prefixes, the original bytes and rejection of other revisions.


Run `scripts/test_search_text_array_upgrade.sh` on an isolated local stack.
The user-option fixture on the last table must stop conversion before any
scalar changes. After resetting only that option, prove all seven heaps are
preserved. Verify a populated scalar still prevents conversion. On a fresh
PostgreSQL 17.12 Preview, confirm replay passes `20260810210000` and the
expected migration head is reached. Existing databases must retain their
original history and never reapply the conversion.

## Historical object isolation

Run `supabase test db supabase/tests/20261215_historical_result_isolation.sql`.
It verifies the exact namespace digests, restrictive policy roles, ordinary
candidate selection and explicit service access. The full-schema inventory
includes the additional restrictive Storage policy.

Before transfer, independently compare every planned object path with the
reserved digests in the target catalog. On a disposable database with the
same migration chain and a permissive bucket policy, verify application denial,
service readback, unrelated paths, and both candidate scopes at limits 1 and
100. Keep actual keys, byte manifests and owner identities out of Git and CI.
Verify the unchanged Portal display identity and the existing reader checks.
No migration or isolated test authorizes a transfer or a result binding.

## Correction reader verification

Use the [read-only probe](../../scripts/README.md#check_correction_readerssql) for the closed correction
relation before promoting `20261214070500`. Bind the creator, actual target, reviewed revision, role inventory,
phase and observation time to the protected receipt. Repeat if any binding or catalog fact changes.
A refusal, unresolved consumer or unverified deployment identity blocks qualification. Review the actual role
paths independently. Do not automatically grant or revoke privileges or refresh the Portal manifest.

Run `python3 -B scripts/test_correction_readers.py --local-container "$CONTAINER_ID"` only on an owned,
empty PostgreSQL 17 predecessor in display mode. Use the full ID of a disposable-test container with tmpfs data
and an exclusive internal network. The regression runs the actual catalog block, synthetic NOLOGIN roles and
the pinned table creation prefix inside a rolled-back transaction. Verify the fresh-session wrapper against the
predecessor and after the full migration separately. Include a negative control with an unavailable rollout,
compare Portal identity and ACLs before and after, and release the disposable resources.

## Dataset review guard verification

The local database CI job runs `scripts/check_review_content_guards.sql` after migration replay. Use the [same read-only probe](../../scripts/README.md#check_review_content_guardssql) to assess an existing installation. The operator check verifies the definer and function-local settings and pins the reviewed function body from `20260810210000_search_text_array_and_review_guard.sql`. Review its digest alongside any intentional change to that body.

On an isolated database, run `supabase test db supabase/tests/20260810_search_text_array_and_review_guard.sql` to exercise protected states and derivative updates. Verify refusal with an unchanged trigger count in replica-only mode and after a condition, a column restriction, an extra function-local setting, or a different function is substituted. Restore the fixture and verify the original Portal assertion and all seven bindings. Keep fixture mutations out of hosted diagnosis.

## Ordered projection event verification

Run `supabase test db supabase/tests/20261214_ordered_projection_events.sql` on a disposable migrated database. The tests keep the actual source and review triggers active. Exercise ordered-only and dual-column updates, public and hidden versions, missing vectors, genuine type filtering, lookup by the previous type, same-time writes, exact-version cleanup and transaction-coalesced notifications. The isolated reader permission and synthetic capture settings roll back. Do not run this test on a hosted database.

For populated upgrades, compare ordinary and display modes and retain the actual trigger definitions, migration-role memberships and routine privileges. Prove that a mismatched predecessor or an unexpected Portal identity aborts the transaction. Compare stored card and document content with each writer's own generation. A stale timestamp alone cannot establish incorrect search results.
