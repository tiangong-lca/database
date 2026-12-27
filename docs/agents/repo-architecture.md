---
title: database-engine Repo Architecture Notes
docType: guide
scope: repo
status: active
authoritative: false
owner: database-engine
language: en
whenToUse:
  - when you need a compact mental model before editing SQL, config, or schema-workspace tooling
  - when deciding whether a path is stable source of truth or generated inspection output
  - when the task mentions workspace-based migration authoring, remote schema export, or branch-specific database behavior
  - when adding or consuming the anonymous Portal public DTO boundary
whenToUpdate:
  - when major repo paths or authoring workflows change
  - when the generated schema workspace contract changes
  - when new hotspot areas make the current map misleading
checkPaths:
  - docs/agents/repo-architecture.md
  - .docpact/config.yaml
  - contracts/portal/**
  - supabase/config.toml
  - supabase/migrations/**
  - supabase/tests/**
  - supabase/templates/**
  - supabase/workspace/**
  - scripts/**
  - .github/workflows/supabase-dev.yml
  - .githooks/pre-push
  - scripts/docpact
  - scripts/docpact-gate.sh
  - scripts/install-git-hooks.sh
lastReviewedAt: 2026-12-27
lastReviewedCommit: e8a100385c77cf2b0f251ebb83eec3fa431e98ce
lastReviewedNote: "Database #1081 optimizes non-Open-Data catalog, UUID-mention, display-list, PGroonga lexical, and Hybrid RPC reads with 3 user_id latest-version covering indexes, exact executor privilege restoration, PGroonga score-boundary preservation, registered pgTAP suite, and refreshed schema workspace; existing RPC signatures, security modes, and branch policy remain unchanged."
related:
  - ../../AGENTS.md
  - ../../.docpact/config.yaml
  - ./repo-validation.md
  - ./supabase-branching.md
---

Allocation contract update (Database #789): `private.lcia_scope_closure_normalize_request` freezes omitted/explicit v5 allocation intent as `tidas-reference-allocation-v5`, rejects explicit stale/unknown versions, and preserves cutoff, numerical eligibility and ACLs. Historical manifests/certificates are not rewritten. Coordinate with Worker #311 and Edge #454; drain v4 work before switching admission to v5-capable Workers, and obtain new v5 closure checks instead of reusing v4 evidence. The version identifies Product/Waste allocation targets in either exchange direction; numerical interpretation remains Worker-owned.

## Study method boundary

The default-off V6 method-assessment/evidence family uses separate private
records and exact job/lease/byte bindings. It consumes pinned Worker schemas,
keeps declared evidence unverified, and preserves old Study/report families.
The [runtime contract](lca-study-runtime-contract.md) owns its fields and proof
limits; method report adoption and actual runtime qualification remain distinct.

## Repo Shape

This repo is organized around one checked-in Supabase project plus a generated schema-inspection workspace.

Review CLI OAuth capability routing (#1085) uses the forced-RLS table `private.api_route_capability_aliases` inside `api.oauth_client_pre_request()` (with alias awareness in `api.svc_oauth_client_configure()`) so narrow read (`CLI-REVIEW-READ-01`) and pending-draft (`CLI-REVIEW-DRAFT-01`) grants coexist cleanly with first-party/Web `NX-REV-01` / `NX-CMD-01` without widening `CLI-REVIEW-AUTHOR-01`. `api.qry_review_get_capabilities_v1`, `api.qry_review_get_admin_queue_items_strict_v1`, `api.qry_review_get_member_queue_items_strict_v1`, and PII-redacted `api.qry_review_get_member_workload_summary_v1` fail closed with `42501 REVIEW_ROLE_REQUIRED` / `42501 AUTH_REQUIRED`. `api.cmd_review_save_comment_draft` accepts optional `p_expected_revision_checksum` (`400 INVALID_REVISION_CHECKSUM` / `409 REVIEW_REVISION_MISMATCH`) and locks non-`NX-CMD-01` callers to pending comments (`state_code = 0`, otherwise `409 REVIEW_COMMENT_ALREADY_SUBMITTED`), while `cmd_review_save_assignment_draft` and all review state-transition RPCs remain excluded from CLI grants.

`docs/reference/dataset-table-schema-reference.md` documents the exact columns, PostgreSQL types, nullability, defaults, primary keys, and common query pitfalls (`search_text text[]`, `json jsonb` vs `json_ordered json`, and non-existent columns) for all nine `public` core tables and is kept synchronized against `supabase/workspace/schemas/public/tables/*/table.sql` by `scripts/check_dataset_schema_reference.py`.

`api.cmd_dataset_save_draft_batch` wraps `api.cmd_dataset_save_draft_guarded` for 1–25 non-model owner drafts in deterministic `(table, id, version)` order under `DB-CORE-WRITE-01`, rolling back the entire batch via an internal subtransaction savepoint whenever any item returns `ok = false`. `api.svc_pgmq_queue_backlog_summary` provides a read-only `service_role`-only (`DB-VERIFY-01`) backlog and failure summary across `dataset_extraction_jobs`, `embedding_jobs`, and `webhook_jobs`.

Review submission collects published dependencies for access checks and its
reference inventory, but keeps those rows read-only. `api.cmd_review_submit`
updates only targets below state 100; approved/commercial references must not
receive timestamp-only writes that fan out through catalog/search triggers.
Collection, exact ownership/version checks, draft freezing and Root/Reference
Review semantics remain unchanged.

Process and Flow use BEFORE triggers to derive JSON mirrors and modification times. The statement target list determines which column-specific AFTER triggers run. Migration `20261214122616_synchronize_ordered_projection_events.sql` adds `json_ordered` to the two tables’ existing display cleanup, display synchronization, same-time notification and Next Hybrid candidate triggers. A dual-column update still runs each trigger once. The [ordered update recovery procedure](portal-projection-migration-recovery.md#ordered-only-source-updates) separates writer changes from evidence for existing projection rows.

The seven dataset tables rely on `private.review_dataset_content_guard_v1()` for ordinary updates to records under review or already approved. A trigger can retain its name and body while its firing mode changes. Use the [read-only installation check](../../scripts/README.md#check_review_content_guardssql) to verify the live binding independently of migration history.

When a Review Admin rejects a Root or Reference Review,
`api.cmd_review_finalize_reject` locks the open reviews for that dataset table,
ID and version in review-ID order before checking for another open review.
The first rejection keeps the dataset under review while a peer is open.
The last rejection returns a dataset in state 20 to draft (state 0).

Certificate-bound calculation admission uses the Closure's frozen effective
scope for eligibility metadata and counts. The owner-only envelope helper keeps
exact selected-row checks shared with legacy admission; legacy manual/global
calls retain their live global manifest. V2 retains certificate ownership,
expiry, policy freshness and numerical artifact bindings before enqueue. New
payload timestamps use certificate completion; exact existing jobs retain their
original descriptive metadata so retries do not rewrite queued work.

## Study durable domain

[LCA Study durable invariants v1](lca-study-durable-contract.md) owns the P0
identity, revision, authorization, concurrency and report review/export/share
contract with offline transition examples. The P0 examples introduce no runtime
capability. The additive [Study runtime contract](lca-study-runtime-contract.md)
owns private persistent Study/grant/source/preparation/revision/scenario/Run
identities, actor façades, atomic validation intents and fenced service seams.
W06 adds canonical queue admission, immutable actual-row JSON capture, scoped
task control and opaque artifact-disclosure intents behind default-off service
qualification flags. Installation alone activates no source or numerical profile;
real actor/queue/Worker/storage qualification remains environment-specific.
Edge owns public Study wire schemas; Worker owns numerical contracts.
Study/Run/Report remain distinct from LifecycleModel, worker_jobs and formal
Final Result publication. P2 adds private ordered Analysis/Run links, canonical
analysis jobs, opaque report producer intents, immutable ReportRevision content
and exact signed-export bindings through an independently negotiated v3 façade.
P3 adds separate reviewer authority, append-only comments/decision heads,
one-use actor-issued OAuth delegations, immutable finalizations and named summary
shares through independently negotiated V4 façades. Personal grants admit only
report reviewers; the server returns allowed member roles. Explicit owner bundle
downloads remain separate from named-recipient sharing. Command recovery keeps
original identities beside freshly projected current state. Frozen P2 records and signed
V1 exports retain their historical meaning. Recipient projection authority grants
no Study/source membership. All producer and review gates default off; exact local
SQL/HTTP/race proof remains separate from real renderer, UI, CLI and hosted
qualification. No Study phase publishes datasets or formal Results.
P4 adds separately stored advanced analyses and explicit V5 analysis/catalog/report
and collaboration façades. Their closed Worker config/facts v2 and exact baseline
Run/SourceSnapshot bindings retain deterministic Run history. Advanced reports use
template/content v2 with separate advanced-analysis links; renderer 2.0.0/view v2
and manifest/bundle v3 require separate default-off qualification. Old V3/V4 lists,
reads, tasks, artifacts and indirect share/export references keep their own family
before pagination or capability resolution. Source/client/lease checks remain live;
unknown callback rejection never establishes absence of an earlier committed
artifact. See the runtime contract for the owned RPC and recovery boundaries.
V4 Study actions expose coarse core read/write from the existing authorizer for
UI affordances. Those flags add no source/target authorization or producer
qualification and are always false on non-Study targets.
Archived action metadata preserves permitted reads while suppressing every
fresh mutation that the existing active-Study command guard rejects.
The V4 envelope rejects UUID reference aliases before domain casts/effects,
preserving exact issued identities without rewriting opaque transport keys or
changing legacy V2/V3 behavior.
The sole legacy helper delta filters V2 Study-list membership by its existing
readable roles before pagination. Its resource read guard and authority remain
unchanged; mixed owner/reviewer actors can still list their owned Studies.

## Final Result content identity

`private.final_result_identities` is the global Process UUID/version occupancy
ledger. The service-only `api.svc_result_identity_register` independently checks
the `tiangong.final-result-content.jcs.v1` envelope of the canonical Result hash
and sorted exact semantic-dependency hashes. The trusted Release producer must
verify those file hashes before registering; the database stores no numerics or
source/background snapshots. Equal content reuses one immutable receipt;
changed content requires a different version. Registration grants no visibility.

Legacy `public.processes`, formal release dataset membership and manager Result
publication writes claim the same unique key through AFTER triggers, after JSON
version normalization. Legacy occupancy asserts no content equivalence, survives
row deletion, and blocks automatic adoption. Existing rows are checked on
registration; no large backfill or hash-domain reinterpretation is performed.
All isolation levels arbitrate on the unique ledger; serialization failures are
retryable only by repeating the exact request against fresh authoritative state.

The two service RPCs return bounded identity metadata only. Browser/raw-table
access remains closed. The later v2 Candidate/activation path must recheck the
registered receipt; this registry alone does not implement publication.

## Final Result query artifacts v2

`final_result_query_artifacts`, `final_result_query_rows`,
`final_result_query_sources` and `final_result_query_seals` are private,
append-only metadata. The explicit `svc_result_query_stage_v2` and
`svc_result_query_seal_v2` RPCs are service-only under `EDGE-DATA-PRODUCT-01`.
They do not create calculation packages, public Process rows or publications.

Stage accepts the exact UTF-8 manifest text and independently checks its byte
size/SHA-256 before decoding. Duplicate JSON keys, unknown fields, dimensions,
file roles, decompressed-index and total-file budgets fail closed. Batches are
limited to 500 rows / 1 MiB, with at most 4,096 exact source identities per row.
Each row binds the authoritative Result registration ID and content hash to one
ordinal; direct Results require one source, while derived associations remain
separate. Normalized source ordering does not alter the immutable content hash.
An artifact advisory lock serializes stage/seal and exact retries. Stale
repeatable-read/serializable snapshots may abort with a unique or serialization
conflict; recover in a fresh transaction using the same artifact and metadata.

Seal requires the complete contiguous axis and a trusted verifier's full-GET
readback receipt for a target fingerprint, exact manifest, every file and the
registered row mapping. The verifier must compare actual index bytes and
identity receipts; ETag/upload success is insufficient. SQL cannot fetch S3.
First admission requires a finite verification timestamp within 15 minutes and
at most 30 seconds in the future. Exact receipt retries preserve the original
seal, including after that admission window. Target-bound seal evidence does
not grant visibility, current availability, reader compatibility or approval;
activation must obtain independent fresh readiness evidence.

The mapping hash is `tiangong.final-result-row-bindings.v1`: SHA-256 of a UTF-8
domain line followed by lowercase block hashes, each ending LF. A block hashes
up to 500 consecutive ordinal row hashes, each ending LF. Each row hashes the
`tiangong.final-result-row.v1` domain line, ordinal, UUID, version, registration
UUID, content hash, relation kind, then ASCII-sorted `source UUID@version` lines;
every line ends LF. This is an ASCII metadata wire hash, not a new Result
content hash domain or PostgreSQL JSONB canonicalization. Aggregates are bounded
to 32,500 bytes per block and 260,000 bytes for the root's block list.

This storage foundation has no actor resolver or activation path yet. The
versioned publication adapter must bind Candidate/selection, multiple sealed
artifacts, archive closure scope and fresh readiness into the existing
`lca_release_publications` authority before exposing v2 results. It must not
reuse the following v1 Bundle-only resolver as a v2 fallback.

## Final Result Candidate storage evidence

`final_result_candidates`, `final_result_candidate_artifacts`,
`final_result_candidate_members` and `final_result_candidate_storage` are
immutable private metadata. `svc_result_candidate_register_v2` binds the exact
UTF-8 Candidate v3 and publication-catalog v1 byte hashes to complete registered
Result rows across one or more sealed v2 artifacts. Each artifact must have the
same final input hash and an independent seal on the specified storage target.
The combined metadata budget is 128 MiB; receipts are bounded to 16 KiB.

Only the Result-only two-7z profile is accepted. Catalog references use exact
key strings, as emitted by Release. Exact roots, unique identities, registered
canonical hashes, all reference targets and forward reachability are checked;
unrelated documents cannot enlarge archive scope. Complete archive membership remains
separate from the selected Result membership of a future publication.

The trusted service verifier attests full GET hashes and actual package closure
for `release-candidate.json`, `publication-catalog.json`, `result.ilcd.7z` and
`result.tidas.7z`. SQL verifies their hashes/sizes against the bound metadata;
it does not fetch 7z bytes, rerun Toolkit or trust ETags as content proof.
First admission uses the same 15-minute / 30-second timestamp window as query
seals. A Candidate-hash transaction lock serializes registration. Exact retries
recover the original receipt; another receipt cannot replace it. Independent
storage targets can reuse one immutable Candidate after qualifying every query
artifact on that target. Different Candidates may reuse identical registered
Results and query files without copying or changing existing evidence.

`svc_result_query_describe_v2` and `svc_result_candidate_describe_v2` return
bounded metadata and the original target receipt for lost-ACK reconciliation.
All three APIs are service-only under `EDGE-DATA-PRODUCT-01`; raw tables remain
ACL-closed with RLS. Neither storage receipts nor reconciliation grants actor
access or creates a release/current pointer. The versioned publication adapter,
reader readiness, selection activation and full-archive authorization remain required.

## Calculation inputs after Final Result publication

Scope-closure admission uses the current publication as a calculation source only
when its run has `publication_format = legacy-four-zip.v1`. A current
`final-result-pair.v2` publication uses the existing candidate public-state source,
with exact state-100 Process eligibility, reviewed Methods and frozen dependency
hashes. No-current-publication requests use the same candidate contract. Empty
legacy manifests remain errors, and candidate checks still reject explicit
`current-membership-required-v1` freshness. Published Final Result membership does
not confer calculation-input eligibility.

Admission holds a shared lock on the publication table from normalization through
snapshot freezing and nested queue admission. Concurrent checks share the lock;
publication activation/unpublication waits until admission completes. This also
covers an initially empty publication table. Idempotent retries return the original
check before acquiring this lock. Existing snapshots, certificates and build
bindings retain their original identities.

## Final Result publication selection

Final Result runs reuse `lca_release_runs` and the existing publication authority.
`publication_format` explicitly separates `legacy-four-zip.v1` from
`final-result-pair.v2`. Existing runs retain the legacy format and its non-null
Bundle, global scope and two-digit version contract. Final Result runs require
null Bundle fields, `selected_final_results` scope and `YYYY.MM.N` release
versions of at most 64 characters; their manifest and package-set hashes come
from the qualified Candidate.
The existing immutable-content and state-transition guards still apply.

The authenticated-only `cmd_final_result_release_prepare_v2`,
`cmd_final_result_release_members_v2`, `cmd_final_result_release_seal_v2` and
`qry_final_result_release_v2` use `EDGE-REL-01` and recheck the live global manager
role on every call, including retries. Service-role storage admission cannot
approve or prepare an actor release. Prepare binds exact raw UTF-8 plan bytes,
Candidate, storage target, selected count/hash, expected current publication and
optional terminal rollback history. Actor/idempotency and run locks arbitrate
concurrent requests; the same key cannot bind another run or changed plan bytes.

`final_result_release_plans`, `final_result_release_members` and
`final_result_release_selection_seals` are immutable, private and RLS-enabled.
Member batches contain only exact Result UUID/version pairs (1–500, 1 MiB); SQL
derives each artifact and ordinal from the Candidate's registered rows. Source
Units, unselected parents and other file-contained Results acquire no membership.
The selected count must be complete before sealing. Sort exact UUID@version keys
as ASCII, hash LF-terminated groups of 500, then hash the LF-terminated domain
`tiangong.final-result-selection.v1` followed by each block hash and LF. Seal
recomputes this hash; duplicate retries preserve the original binding.

Selection seal leaves the run `prepared` and creates no current publication.
Fresh reader/permission readiness, exact actor approval, transactional
expected-current activation, new-record rollback and actor-safe query/download
remain required in the subsequent adapter. Stored files and sealed membership
alone are not readiness or authorization. Rollback preparation only admits a
terminal v2 publication referencing the exact retained Candidate; it never
reactivates a historical row.

## Final Result unpublished draft replacement

A Final Result release version is reserved by one unreplaced run. Existing runs
receive a null `replaced_by_run_id` without rewriting their content; an ordinary
failed or abandoned run still reserves its version. Legacy runs and published
version uniqueness remain unchanged. Only an explicit same-version replacement
can set the predecessor's immutable-once successor pointer and retire it as
`abandoned`. The deferred self-reference and private target guard require a real
same-version Final Result successor; frozen plans, members, seals and audit remain.

Authenticated manager-only `qry_final_result_release_version_v2` exposes bounded
occupancy and replaceability; `qry_final_result_release_draft_v2` exposes exact
predecessor/hash and successor links for one run. Both are read-only, use
`EDGE-REL-01`, and expose no contents, credentials or unrestricted table reads.
`cmd_final_result_release_replace_v2` requires new plan bytes/idempotency plus
exact predecessor run/hash. Version, actor/idempotency and run locks serialize
contenders; the manager row is rechecked and share-locked before mutation.
Only `prepared`, `ready_for_approval` or `failed` Final Result runs without any
approval or publication history qualify. Role revocation, stale identity,
invalid new Candidate/current precondition or a later insert failure cannot
leave a retired predecessor without its new run. Exact replay preserves the
same predecessor/successor and original result rather than replacing again.

Ordinary prepare returns `final_result_release_version_conflict`; stale CAS and
nonreplaceable history return their own safe codes and bounded version state.
PostgreSQL exceptions remain transaction failures, not a publication approval.
The deferred target guard is a closed private SECURITY DEFINER trigger because
commit runs after the manager RPC restores caller privileges; it grants no
callable actor or service-role capability. Replaced drafts remain readable but
cannot be resumed into approval/publication. This changes no Result content
version, numeric artifact, storage binding, readiness, approval or activation rule.

## Final Result query runtime and private probes

The service-only runtime configure/read APIs admit an explicit storage target
fingerprint and reader executable SHA-256. `final_result_query_runtime_revisions`
is immutable history; `final_result_query_runtime_head` is its single current
pointer. Configuration uses a caller-supplied new revision UUID and expected
previous revision. Exact retries recover their original revision and report
whether it remains current. Reverting settings requires another new revision;
replaying historical admission never revives stale readiness. No target is seeded
by the migration. These two private RLS relations have closed raw ACLs; immutable
revision history records service admission and reason without fabricating an
actor in the human command audit log. The separate [Console maintenance audit contract](console-maintenance-audit-contract.md) defines three explicitly typed database-principal commands. That narrow namespace leaves these Final Result service records and all original actor command meanings intact. The bound `rule_id` and the evidence for that rule distinguish ordinary metadata changes from the narrowly scoped BAFU draft length correction. Neither the registration nor the audit table grants execution rights.

`qry_final_result_release_probe_page_v2` and `qry_final_result_release_probe_v2`
are manager-only `EDGE-REL-01` APIs. They require an exact unpublished v2 plan,
sealed selection, enabled matching target, unchanged expected current and live
manager role. Their context binds runtime revision, binary hash and an opaque
manager-role precondition hash; deleting/recreating the grant changes that hash.
Service storage credentials have no execute grant on these actor endpoints.

Pages enumerate at most 100 selected artifacts with the first/last exact selected
Result per artifact (deduplicated for a single selected row). The covering
run/artifact/Result index supports keyset pagination. Continuations bind runtime
revision; a runtime change requires restarting verification. Exact Result probes
resolve only sealed membership and recheck registered content/receipt identity.
They return Worker readiness scope and a bounded locator-free descriptor, never
a source alias, arbitrary ordinal or whole index. Ordinary users cannot use this
path to inspect staging. Public query/download authorization remains separate.

Admission and descriptor enumeration do not query the Worker, attest numerical
correctness, write a readiness receipt or advance a run. The run remains prepared
until a later trusted verifier supplies complete file verification and successful
runtime probe evidence. First/last probes are runtime qualification samples; they
do not replace Release's complete independent final Result/HDF5/ZIP parity check.
Fresh readiness, exact approval and atomic current activation are still required.

## Final Result readiness evidence

The four service-only `svc_final_result_readiness_*_v2` APIs register a bounded
attempt, append artifact proofs, seal complete coverage and describe the original
immutable evidence. All three new private relations have RLS and closed raw ACLs.
An authenticated manager cannot self-attest file availability or reader success.
The trusted verifier must actually perform full GET/hash checks and independent
reader comparisons; SQL verifies their scope, identity, counts, timing and live
preconditions, not the external computation itself.

An attempt binds the same exact Candidate/target/selection/runtime/binary/actor/
permission context returned by the manager probe API. It attests all four
Candidate files. Each artifact proof must contain its complete sealed file set
and exactly the first/last selected Result probes (deduplicated for one row),
including registered content identity and the explicit v1 reader-probe evidence.
LCI count determines the required first-one-then-1000 pagination count; LCIA
capability/count and overview/query counts must agree. Batches allow 1–100
artifacts within 1 MiB, each proof at most 64 KiB; invalid later members roll back
the complete batch. One verification UUID cannot bind different evidence.

The verifier starts the attempt clock before any file read. File qualification
must complete within one hour of that start; reader evidence expires fifteen
minutes after the oldest probe start. Both are explicit current policy bounds,
not renewed by seal, retries or response recovery. Timestamps permit at most
thirty seconds of future clock skew and reject non-finite values. Seal compares
all selected-artifact coverage and returns the earlier expiration. Its coverage
hash uses database JSONB proof hashes in sorted 500-artifact blocks under
`tiangong.final-result-readiness-coverage.jsonb.v1`; this is not JCS or content
identity and must not replace either domain.

Same-identity retries may recover historical evidence after runtime drift; they
do not make it fresh or current. New work rechecks live manager membership,
permission precondition, enabled runtime revision/target and expected current.
Readiness storage leaves the run `prepared` and `publicationAuthorized=false`.
Actor approval and activation must independently check the exact bindings,
current authority and receipt expiry while holding their transaction locks;
the v2 approval/activation commands below implement these checks.
No migration admits a runtime, certifies files or activates a publication.

## Final Result approval, activation and read authorization

`cmd_final_result_release_approve_v2` and `cmd_final_result_release_activate_v2`
are authenticated manager operations under `EDGE-REL-01`; the service verifier
cannot call them. They reuse the existing release run, approval and publication
records. Approval binds exact plan/Candidate/selection/target/runtime/binary and
approver permission identity, requires fresh sealed readiness and an expiration
within 24 hours, and needs an explicit expected approval ID to replace an active
approval. Its JSONB hash domain is `tiangong.final-result-approval.jsonb.v2`.
A repeated approval UUID may recover only the original exact record; it never
reactivates revoked, expired or consumed authority.

Activation locks the run, approval, runtime head, approver/executor manager grants
and global publication authority. It rechecks approval/readiness expiry after lock
waits and requires the plan's exact current-publication precondition. Fresh
readiness may replace the original verification only under the same approved
context. Under the same publication lock, activation rejects a selected Result
UUID/version with a different canonical digest in any published batch, including
superseded or withdrawn batches. It compares existing memberships and artifact
rows. The transaction supersedes the previous current, creates a new immutable
publication binding, consumes approval and moves the run to `published` atomically.
An exact execution retry returns the existing record, including its terminal
status. Rollback creates a new publication with the same historical Candidate and
selected Result set; it never revives the old row. The shared withdrawal command
continues to remove a current v2 publication. Independent post-activation
observation is separate; activation does not claim `readback_verified`.

`qry_final_result_query_v2` accepts an exact selected Result identity and optional
exact current publication ID. It exposes a narrow Worker descriptor with
publication scope and current admitted reader identity. Numeric queries become
available at activation commit, without waiting for post-activation observation.
Unavailable runtime fails closed. A public Derived Result is independently
readable, without granting access to its ancestors or unselected file rows.
`qry_source_final_results_v2` first enforces source Process RLS, exact version and
non-120 state, then returns only direct selected Results with bounded keyset
pagination tied to the same current publication. The DTO explicitly identifies
legacy/v2 format; callers must select the matching contract rather than falling
back from a failed v2 request to a legacy reader.

`qry_final_result_download` returns the exact registered TIDAS or ILCD 7z
file for the current complete publication to an authenticated caller. The
immutable selection seal and Candidate Result count prove complete selection;
Candidate registration validates unique Result identities and exact artifacts.
The published archive is the distribution unit, including LCIA Methods. Its
lookup uses the current publication and registered file without reading live
authoring dataset state or RLS. Partial selections cannot distribute the
whole archive. Edge verifies the configured target, signs the exact file and
rechecks the current descriptor before returning the short-lived URL.
The source Process reader continues to enforce live RLS.

Six legacy commands/readers reject v2 explicitly at verified dispatch boundaries.
Legacy bodies, owners/configuration/ACLs otherwise retain their predecessor
contracts. A migration never grants an actor permission, enables runtime, attests
file bytes or activates a publication. Release aggregate verification/actor
adapters, independent post-activation observation and Edge/Platform adoption remain
separate implementation work.

## Final Result manager recovery reads

`qry_final_result_publication_head_v2` returns the one current publication or
explicit null, with an explicit legacy/v2 format. Legacy rows have no final
Candidate/target identity. `qry_final_result_release_v2` describes a single run,
including its active approval pointer, exact execution/publication binding and
post-observation receipt when one exists. `qry_final_result_release_approval_v2`
requires both run and approval UUID and independently recovers the original
approval, including revoked/consumed history. These bounded manager-only reads
have `EDGE-REL-01` capability and no service/anonymous execution grant.

An active approval row may already be expired or context-stale; recovery reads
do not renew it or claim execution eligibility. They return existing timestamps
and hashes, never credentials, whole selection indexes or readiness proof lists.
`publicationAuthorized=false` on the run DTO means that the read itself grants
no authority; actual approval/activation commands revalidate all live conditions.
No recovery read recreates missing records or changes a terminal publication.

## Final Result post-activation observation

`cmd_final_result_release_readback_v2` records a bounded immutable manager
attestation after public Edge numerical/ZIP readback. The text digest binds
actor, exact run/plan, publication, Candidate/selection/target, enabled current
reader revision/binary, complete selected Result count, observation digest and
both ZIP outcomes. The actor must have a current manager role. End time must be
within five minutes; start cannot precede activation. Complete authorized ZIPs
require exact file descriptors; partial/private packages must be explicitly
unavailable under the current caller's RLS.

Recording locks and rechecks authority, advances only the existing run's audit
status to `readback_verified`, and preserves the current publication. Visibility
already begins atomically at qualified activation. The database verifies binding
and admission, not external bytes: Release owns actual public queries, complete
ZIP GETs and numerical comparisons. The immutable raw-text hash supports exact
lost-ACK recovery after withdrawal without resurrection. Conflicting observations
cannot replace history; service/anonymous roles cannot record them. A failed
observation does not implicitly withdraw or roll back a publication.

## Published HDF5 query bindings v1

`private.result_query_artifacts`, `result_query_sources` and
`result_query_release_bindings` contain immutable encoding receipts and exact
source UUID/version ordinals; numerical values remain in Worker-owned S3 files.
`svc_result_query_stage` accepts at most 500 rows / 1 MiB per request after a
trusted publisher verifies all file hashes and the frozen index. It independently
matches the existing package's canonical Calculation Bundle v2 identity. Exact
retries are idempotent; identity drift aborts the entire request. `seal` requires
the full declared axis and coverage of package input processes.

`svc_result_query_bind_release` binds one ready artifact to a finalized formal
release from that same Bundle, requiring every released Unit Process root to be
in the index. This binding is immutable. `lca_release_publications` remains the
only current pointer for this path; `lcia_result_publications` and anonymous
Portal projections are unchanged. A bound artifact can contain more processes
than a release exposes.

`svc_result_query_resolve` returns an internal descriptor only for the exact
current public release after readback verification, ready package/artifact and
exact released Unit Process membership. It rechecks those facts on every call,
including a supplied publication ID. It never falls back to another version or
legacy format. Edge must first authenticate the user and read the exact source
under actor RLS; this service-only RPC does not accept a client identity as an
authorization substitute. All four RPCs are admitted only to `service_role` under
`EDGE-DATA-PRODUCT-01`; no application role can read/write the three raw tables.
Release remains responsible for verified ZIP scope, storage and publication.

## Database-to-Edge authentication

`util.invoke_edge_function` obtains the project service credential from Vault.
Modern `sb_secret_` keys travel only in `apikey`; they are not JWTs and must not
enter the Edge Bearer-token parser. Legacy JWT service keys retain both `apikey`
and `Authorization: Bearer`. Dispatch preserves its fixed empty search path,
SECURITY DEFINER ownership and existing ACLs, body, regional header and timeout.

## Schema Boundaries

Open Data catalog publication is represented independently in
`private.open_data_process_publications`, keyed by the exact Process `id` and
`version`. Publication is append-only, does not mutate the Process
`state_code`, and deliberately does not depend on the temporary
`private.sample_library_process_publications` relation.

For LifecycleModel review and bundle operations, authoritative composition comes from ILCD `processInstance` references and the Process ownership pair `public.processes.model_id` plus `coalesce(public.processes.model_version, public.processes.version)`. The nullable `model_version` is an additive correction to the original same-version bundle assumption: new writers persist the exact owning LifecycleModel version, while historical rows with `model_version is null` retain the legacy Process-version fallback. Readers must never substitute the latest LifecycleModel version. Review target collection follows the owner pair from a result root; Model expansion intersects that pair with exact current standard `referenceToResultingProcess` and `processInstance.referenceToProcess` references, so historical result versions are not included merely because they share an owner. `lifecyclemodels.json_tg` is persisted for frontend reconstruction only and must not define review closure, approval targets, publication admission, or deletion membership.

The `single-primary-v1` save policy is stored in `json_tg.resultPolicy`. The bundle writer validates the standard result and allocated-instance references against the exact Process membership after applying all mutations and version rewrites. An in-place save must preserve its stored policy. An unmarked multi-result revision can be used as a source for a new single-result version.

When a Model bundle creates a new version, the save transaction assigns that version to its created Processes and rewrites exact same-bundle references in Model process instances and Process `referenceToIncludedProcesses`. Matching uses both Process UUID and the submitted Process version. Source inventories and references to other versions retain their pinned versions. Singleton, array, empty and absent reference shapes retain their structure and order; Process ownership continues to use the exact parent Model version.


The application database uses five durable schemas with deliberately different
responsibilities:

- `public` contains only the nine stable domain entity tables: `processes`,
  `flows`, `contacts`, `sources`, `unitgroups`, `flowproperties`,
  `lciamethods`, `lifecyclemodels`, and `ilcd`
- `api` contains Data API RPCs and API-facing projections
- `private` contains internal application state and implementation routines
- `util` contains operational queues, controls, diagnostics, and maintenance helpers
- `archive` contains retained historical or retired data

PostgREST exposes `public` and `api`. The hosted deployment contract enforces
the ordered list `public,api,graphql_public`, so a profile-less request remains
on the core-entity surface. Data API consumers must still select their schema
explicitly: `public` for entity tables and `api` for RPCs. This avoids relying
on local CLI normalization, which may place a custom schema before `public`.
`private`, `util`, and `archive` are not exposed. `authenticated` has only the
`private.roles` and `private.reviews` reads needed to evaluate the preserved
public core-table RLS policies. `authenticated` additionally receives execute
only on `private.oauth_client_has_capability(text)`, an ACL-closed helper in an
unexposed schema used by restrictive policies; browser roles receive no other
internal relation, routine, or write capability.

Every external `EXECUTE` grant on an `api` routine is an exact-signature entry
in `private.api_capability_grants`. That table records the owning capability ID
and admitted caller roles; migrations first remove inherited grants and then
rebuild the external ACL from this closed manifest. New or overloaded RPCs are
therefore denied until their exact signature is deliberately classified.

Database #785 fixes the search path of thirteen private invokers without changing
their bodies or ACLs. Twelve scalar SQL helpers retain deliberate closed-ACL
exceptions because a function `SET` clause prevents their scalar inlining; their
qualified dependencies are reached through fixed-path internal callers. The
Navigation matcher already has `EXISTS` and retains a function call in both
natural plans. Six core entity SELECT policy pairs with the exact same
`authenticated` role set are one existing predicate OR example predicate;
Contacts keeps its original PUBLIC-scoped policy and authenticated example
companion. Restrictive OAuth and Process120 policies are independent guards.

The hooks-retention absence guards reconcile a recorded May migration later
edited for Preview. The closure-binding helper's existing production
service/internal execution grants support the SECURITY INVOKER package trigger
and are reproduced in source while browser execution remains denied.

Navigation's supplementary indexes lead on membership `node_id` and nonnull
node `parent_node_id`, serving existing node-only membership/hasChildren reads
and complete nonnull FK lookups. They add no projection, writer or authorization
path. The single obsolete LCIA Method JSON-version expression uses the erroneous
`LCIAMethodDataSetDataSet` root; guarded removal retains the canonical
`LCIAMethodDataSet` producer, typed `version`, primary key and sync trigger.
No replacement expression index is implied by that correction.

Dataset search derives its caller class from PostgreSQL's standard `role`
setting, which retains the external request role across nested SECURITY DEFINER
calls. `authenticated` visibility is bound to `auth.uid()` and current team
membership; `anon`, unknown roles and missing or malformed actor identities
cannot acquire owner/team visibility from caller-supplied IDs. Legacy JWT role
settings never establish trusted-service authority. Explicit `service_role`
requests retain their actor-first parameter fallback. Direct SQL compatibility
is limited to `session_user = postgres`, role NONE, and no JWT/header/path/method
request context. Function owners, signatures and private-helper ACLs remain
unchanged; a definer's `current_user` is not evidence of the caller's identity.

## Review opinion dependency scope

Final approval requires at least one currently assigned Comment in state `1`; other reviewers may still be pending or rejected. Single finalization and batch eligibility apply the same rule. No assigned reviewers, revoked/unassigned approvals, and missing approval remain blocked. Admin rejection remains available for active state `0`/`1` tasks without waiting for opinions. The exact target/revision, authority, metadata and final-state guards remain unchanged.

Current Root/Reference derivation reads actual Root JSON, approving submissions
(`1`), and retained finalized-Comment compatibility (`2`). A current reviewer
rejection (`-3`) is an opinion awaiting final administrator action: submission
preserves its report and reason without provisioning Reference Reviews or
applying metadata to the Root. Draft (`0`), revoked (`-2`) and terminal rejected
(`-1`) Comments likewise add no dependency.

Final approval marks every non-revoked Comment as `2`, including an earlier
rejection. State `2` therefore records finalization and does not prove an
original approving decision. This fix preserves that finalized-comment
compatibility and does not reinterpret historical opinions. Active Root JSON
and eligible Comment dependencies retain their exact current Reference Review
guard. Report Sources in approving submissions retain existing review admission.
Rejected report download uses its separate actor-bound descriptor RPC and
retains Source RLS; it does not publish the Source or add a business dependency.

## Flow identity migration fences

Ordinary Process, Flow and guarded support writes take non-blocking shared
transaction locks on the affected owner keys. Ownership transfers lock both
owners in UUID order. Capture, preflight, rewrite, finalize, cancel and recovery
take exclusive transaction locks on the same actor key. Between those
transactions the active scope protects its captured process versions and flow
and support references. The rewrite trigger consumes one transaction-bound
permit for the expected before and after payloads.

## Protected Derivative Scheduling

The coordinator keeps its public signature and default five request visits.
The internal picker separates ready transitions from at most five waiting or
overflow audits, while the coordinator caps all visits at 25 and dispatch-capable
Markdown/embedding transitions at five combined. The one-minute cron cadence
and downstream embedding policies are independent bounds and stay unchanged.
`util.dataset_derivative_rebuild_requests.scheduler_selected_at` is a nullable
internal service clock for actor/batch fairness; admission, public read JSON,
plan hashes and historical completed rows do not acquire it. The owner-only
picker uses narrow metadata, the existing advisory mutex and one actual
`FOR UPDATE SKIP LOCKED` row per pick. It does not materialize all primary JSON.

Migration installation leaves cron configuration unchanged. The separate
versioned activation in `scripts/configure_derivative_scheduler.py` binds the
qualified source and complete current job before switching to 25 visits. Its
rollback restores the default five-visit command before any code rollback.
The existing primary/ownership/hash checks, 420-second worker drain, staging,
one-dispatch, paired proposal commit and causal terminal proofs remain intact.
History contributes to the fairness aggregation; measured local timings are
not a constant-time guarantee or hosted throughput promise.

## Review Queue Full-Text Search

The v4 Admin/Member queue RPCs add `p_query` while preserving the v3 DTO,
actor authorization, tab/display/type filters and task-level pagination. Empty
queries retain v3 behavior. The ACL-closed, invoker-security
`private.review_search_dataset_versions_v1` reads the seven existing
`search_text text[]` projections with their ordinary data-list predicates and
UUID fast path. It returns exact table/id/version identities without a latest
version collapse; the authenticated queue facade applies review visibility and
filters before totals/order/limit. Root and Reference rows remain independent.
No new projection, index, extraction job or AI call is introduced. These are
current stored projections of the reviewed version, not submission snapshots;
missing asynchronous projections do not match lexical queries, but UUID lookup
still works. Review/submitter/team metadata is outside this lexical scope.

## OAuth Client Authorization Boundary

Supabase Auth owns OAuth client registration metadata, client secrets, access
tokens, and refresh tokens. Database state stores only the public `client_id`,
client kind, enabled/revoked state, capability grants, and append-only change
audit under `private`. Environment-specific client IDs are provisioned through
the service-only configuration façade after Supabase Auth registration; they
are never hardcoded in a generic migration.

The official Production CLI is an environment-specific registered client. Its
exact capability class is `CLI-ALIAS-02`, `CLI-REVIEW-AUTHOR-01`, `CLI-RPC-01`,
`DB-CORE-READ-01`, `DB-CORE-WRITE-01`, `EDGE-BUNDLE-01`, and `NX-CORE-02`. The grant must change
through `api.svc_oauth_client_configure`, after locking and verifying the exact
current client and route-manifest state, with verification of both the result
and append-only audit. A bounded one-time drift-repair migration may select one
client by its unique exact pre-change capability class and invoke that façade;
it must no-op on zero matches, fail on ambiguity, and never embed an
environment client ID. A consumer repository may own the public client
identifier and live use case, but it does not own this database grant.

`CLI-REVIEW-AUTHOR-01` admits the exact owner submission and review-item RPCs.
Submission keeps the same ownership, exact version and lifecycle admission.
Review-item reads under the author grant scope the rows to the authenticated
submitter before filters and pagination. Reference records require the owner's
actual submission audit. The author projection exposes target identity, state
and the final rejection reason when present. Reviewer IDs, deadlines and
internal logs stay in the existing participant projection. The prior
`NX-CMD-01` and `NX-REV-01` grants retain access to their respective original
routes. The opinion reader also admits the author capability for the returned Process feedback projection. Assignment, decision and queue routes retain their existing grants.

The author Review migration accepts the canonical `NX-REV-01` predecessor
and the historical authenticated-only `CLI-RPC-01` review-read mapping in
persistent Dev. Each route vector selects its own exact pre-change CLI grant
class. With the Dev vector, the registered CLI has only `CLI-RPC-01`,
`DB-CORE-READ-01`, and `DB-CORE-WRITE-01` before the author grant is added.
The generic `CLI-RPC-01` capability grants no participant access after cutover.

The five protected Time-alias v2 routes are gated by `CLI-ALIAS-02`. The four
actor-facing routes are authenticated-only, and the service-only executor
callback keeps no anon/authenticated reach, so adding the capability can never
widen the callback to OAuth actors. The one-shot admission queues its executor
callback with an explicit `Content-Profile: api` header, because PostgREST
resolves the request content profile and otherwise defaults to the first
deployed schema (`public`), where the callback would die as 404/`PGRST202`
after the single attempt had already been consumed.

The v2 batch executor and the fresh closure both bind the target support by exact identity — the locked
target flow property must reference the declared unit group by id, exact version and reference kind — and
the fresh closure re-verifies the plan's bound support and the exact global occurrence set of the
changed Flows on every read: the canonical target property and unit group, the source alias flow
property and the unit group it declares today, no remaining source-alias Flow outside the plan, and
the live occurrences of the changed Flows across all owners and states. A support or consumer change
after the run makes `live_closure_proof` false and the public read reports the failure instead of
`passed`/`applied`; unrelated canonical consumers stay outside the plan.

Direct MCP hosts use one public manual OAuth client per host and environment,
with exact loopback callbacks and Dynamic Client Registration disabled. Each
MCP client receives only `DB-CORE-READ-01`, `DB-CORE-WRITE-01`, and
`EDGE-BUNDLE-01`; it never receives `CLI-RPC-01`. Disabling a client through
the configuration façade atomically removes its effective access and causes
the same otherwise valid OAuth session to fail the PostgREST pre-request gate
with SQLSTATE `42501`. Supabase grant revocation deletes the client's Auth
sessions and refresh tokens. A separately verified, already-issued JWT can
remain valid until `exp`; immediate access-token revocation is not a database
capability-registry guarantee.

First-party Next sessions contain no `client_id` claim and preserve the
existing `auth.uid()` policies. OAuth access tokens must name an enabled client
with an explicit capability. Direct reads of the nine public entity tables add
one `RESTRICTIVE` authenticated policy over the existing row policies. Raw
table insert/update/delete remains ACL-closed after command cutover. The three
actor-bound `cmd_dataset_create`, `cmd_dataset_save_draft`, and
`cmd_dataset_delete` routes instead use `DB-CORE-WRITE-01`, and the additive
`cmd_dataset_save_draft_guarded` facade reuses that same owner-draft write
capability to reject concurrent before-content drift atomically before it calls
the unchanged save-draft writer; other first-party
CLI commands retain `CLI-RPC-01`. The exact
`cmd_lifecycle_model_bundle_save(jsonb)` and
`cmd_lifecycle_model_bundle_delete(uuid,text)` signatures use
`EDGE-BUNDLE-01`; a forward repair and exact-signature regression prevent
either from falling back to `CLI-RPC-01`.

The ten exact actor RPCs consumed by the public CLI `release` commands use
`CLI-RPC-01`: manager assertion, prepare/approve/publish/readback/unpublish,
current/run lookup, artifact-download lookup, and Calculation Bundle projection.
Their existing role flags, function ACLs and live manager checks remain authoritative.
The authenticated current-Process result route retains `EDGE-REL-01`; it is not
part of that CLI command family. Internal artifact finalization remains service-only.
No CLI registration gains the broader `EDGE-ACTOR-01` class.

The release-family manifest admits only its canonical eleven-signature vector or
the exact authenticated-only `CLI-RPC-01` fallback vector for guarded reconciliation.
The fallback is reproducible from the frozen authenticated-routine repair after
missing rows, but a matching live shape does not prove its historical writer.
Reconciliation requires unique exact OIDs and canonical live function ACLs, including
closed `PUBLIC` execution. It restores metadata only; registrations, grants, manager
checks and function bodies do not change. Canonical state performs zero row updates.

Every PostgREST relation or RPC request is
checked before execution by
`api.oauth_client_pre_request()`, which resolves `/rpc/<name>` through the
exact-signature API capability manifest and rejects unknown, ambiguous,
ungranted, or revoked routes with SQLSTATE `42501`. OAuth scopes remain OIDC
identity scopes and never grant database capabilities.

## Portal Public Read Boundary

Process display names use the four ILCD name fields in source order: `baseName`,
`treatmentStandardsRoutes`, `mixAndLocationTypes`, and
`functionalUnitFlowProperties`. `private.portal_process_names_v1` joins nonempty
parts with `; ` within each case-insensitive complete language tag, using the
first nonempty value per part and the base-name language order/labels. Missing
base names remain missing; region tags stay distinct, and language fallback
remains consumer-owned. The public `names` DTO shape and schema versions remain
unchanged. Flow, reference-product, provider and exchange names retain their
existing semantics.

Composite-name Search stores only Process rows in `portal_catalog_search_rows_v2`
and its character child. Flow retains its V1 rows, indexes and sole source writer.
Two private invoker-security `UNION ALL` views route mixed-kind reads to Process
V2 and Flow V1 without copying Flow data. Mutable readers update in place at
cutover; only immutable derivation/rank controls and their required helpers have
separate `cn1` identities. V1 latest-only and V2 matched-version RPC behavior
remain distinct. The literal manifests leave the frozen V1 closure and registry
intact. For the legacy state-100/200 catalog, the Process source trigger writes V2 only.
V1 accepts Flow only. Both projection tables run the existing facet derivation
on their own changes. Facets reference their kind's parent through a stored
conditional version key, and sitemap rows continue to reference exact facets.
Navigation retains its deferred Process V2 FK and a conditional Flow V1 FK.
The other kind's parent cannot cascade across an identical UUID/version.
Old Process V1 characters disappear with the retired parent. The owner-only
legacy exact semantic fallback delegates to the current Process helper.
Display-mode RPCs use a separate brand-scoped graph. A visible Process still
writes both display card generations there, including when its state is a draft. Search and Hybrid V2 cursor
fingerprints use a new name epoch. Rollout and recovery are owned by
`portal-projection-migration-recovery.md`.

`contracts/portal/**` owns the exhaustive versioned JSON Schemas for the anonymous Portal DTOs. `contracts/portal/generated/*.d.ts` is committed, deterministic output from those schemas; it is never a parallel handwritten contract. The matching `api.portal_*_v1` functions are additive façades: they fix visibility to public states 100/200, use stable keyset cursors, return canonical decimal strings, and recursively exclude actor/team/review fields, embeddings, credentials, private artifact locators, and database error detail. They do not replace or change legacy Search, raw-table RLS, Data Product, or Release consumers.

Portal capability policy is fail closed. State 200 and unknown, missing, exclusive, or conflicting license evidence remain metadata-only. Exchange values require an exact public Process/Flow/FlowProperty/UnitGroup support chain plus an explicitly open capability. LCIA values come only from typed Process/Impact/Value rows staged by an exact V3 Worker job under its active lease. Database independently binds the ordered certificate Process/Method axes, dense Cartesian grid, canonical decimals, int32be UTF-8 record/relation/content hashes, source artifact hashes, and the package's exact `portalProjectionId`/`portalProjectionContentHash`. Batches are capped at 500 records and 1 MiB serialized UTF-8 JSON; terminal rows are immutable and raw tables remain private.

Process Search, exact Detail, and Versions do not infer LCIA availability from state or metadata alone. A constrained decorator resolves the exact Process against the same current, finalized, non-revoked projection predicate used by the anonymous numeric reader. Search and Versions change only `capabilities.lciaVisible` while preserving strict item order and cursor; Detail also returns the locator-free publication/package/version/time and distinct sorted Method identities already allowed by `portal.public-dataset.v1`. Flow, state 200, unrelated, unprepared, unpublished, or revoked evidence remains `false`/`null`. One narrow executor-owned boolean definer reuses the existing license capability dependency graph without granting those helpers or raw tables to browser roles or postgres.

Package readiness remains a service-only V3 wrapper over the frozen V1/V2 insert helper. It parses the job contract and verifies authoritative result/latest ownership, strict artifact refs, packageResultHash/result/projection SHA equality, and deterministic default Impact before the compatibility schema switch or insert. The legacy call plus all post-insert checks execute inside a PL/pgSQL subtransaction: an invalid returned identity or any unexpected binding failure raises an internal condition that rolls back the new package, Worker resultRef, trigger effects, and temporary request-v2 schema mutation before the wrapper converts it to stable `projection_package_binding_invalid`. If the legacy insert instead reports `package_conflict` after an ambiguous response, the wrapper reads only the same build-job/package-version row and exact equality returns the same locator-free receipt with `reused=true`; any difference remains conflict, and the legacy helper bytes are unchanged. A process-restart readback uses the reclaimed job's current lease and the existing V3 job/closure predicate, then resolves the committed manifest's projection ID/content hash back to the same prepared projection. It reuses the same full binding validator, including authoritative result/latest rows and deterministic default Impact selection, but deliberately never requires the prior projection lease; missing packages return one stable 404 and drift returns conflict without package/projection mutation. Package publication is a separate authenticated-manager plan/command pair. Its prepare and command wrappers, plus projection prepare and finalize, invoke the same authoritative package binding validator before advancement; their retained V3 implementations are private owner-only functions, so an authoritative result drift cannot create a publication, pin the result, or finalize a projection binding. The read-only prepare result freezes the V3 package, projection axes/counts/hashes, current eligible Process-set hash, selected display default, and current-publication predecessor into `publishPlanHash`; the command locks publication state, recomputes and requires that exact hash, then records it for response-loss reconciliation. Projection finalization independently recomputes typed evidence and binds the exact current package publication. Anonymous visibility uses the same full predicate returned by manager readback as `isPubliclyVisible`; supersede, unpublish, or projection revoke makes the public RPC return unavailable rather than a synthetic zero. The public RPC is bounded and locator-free, while Calculation Bundle/result artifact storage remains private.

For Exchange support types whose TIDAS schemas do not carry a Process-style license field, `portal-capability-policy.v1` treats exact state-100 Flow, FlowProperty, and UnitGroup rows as the explicit support capability only after the containing Process passes the full-free license policy. State 200 never supplies numeric support. Public search matches only the projected allowlist, never `search_text`, `extracted_md`, URI, or stripped raw fields. Facet values use the same bounded normalization as filters and return at most 100 values per group with `hasMore` evidence.

`contracts/portal/navigation-vocabulary.json` and its receipt bind the four-language hierarchy to exact platform/data inputs vendored under `data/portal-navigation-sources/`. The generator verifies pinned live inputs or rebuilds offline without rewriting files in `--check` mode. Canonical `CN` province/city nodes follow the reviewed location vocabulary; evidenced archive spellings are aliases, and unknown codes remain distinct. Empty navigation queries read `private.portal_navigation_versions_v1`, not wide cards. Projection-child triggers maintain these narrow facts and a deduplicated ancestor membership closure; foreign keys to both authoritative projection families withdraw rows and memberships transactionally. There is no additional raw-table writer.

Reviewed parent corrections are separate data revisions. `data/portal-navigation-china-administrative.json` binds existing `TW`, `HK` and `MO` nodes to `CN` using the pinned GeoAtlas feature parent, level and adcode; codes, labels, aliases and authored data stay unchanged. `data/portal-navigation-revisions.json` pins the immutable bootstrap seed and the prior contract digests. The revision fences the narrow projection writers, updates exactly three parents, adds deduplicated country-ancestor memberships through the branch index, and restores the seed guard in one bounded transaction.

`api.portal_navigation_v1` returns one byte-bounded, paginated branch with public-version counts, direct counts and full parent counts. Empty-query, empty-filter totals aggregate the same forced-RLS version relation directly; filtered and lexical totals retain the matched-version helper. Empty Facets allow their first two single-consumer CTEs to fold into the existing aggregation. Static taxonomy nodes may show zero; data-derived unknown nodes are only disclosed while public members remain. Search/Facets V3 admit node/subtree/direct filters before ordering and limits, retain V2 DTOs, and use separate cursor fingerprints. V2/Hybrid remain unchanged. The independent literal derivation manifest checks source functions, constrained execution, RLS, foreign keys and exact projection triggers; seeded meanings cannot be changed by runtime writers. Reader grants name individual columns. The summary facade retains its dataset-count semantics and two-second setting while reading the correct kind-specific projection with semi-join existence checks against latest identities.

The Portal executor is NOLOGIN/NOBYPASSRLS and receives only the minimum object privileges required by the façades. External wrapper ACLs are revoked from `PUBLIC` and classified by exact signature in `private.api_capability_grants`; raw core tables receive no new anon policy.

Database #972 captures search notification work from the synchronized Portal
display projection for one exact HTTPS origin and its configured brand set.
Capture and dispatch start disabled. The destination is immutable after
binding. Once capture is enabled, the owner pauses dispatch to preserve
withdrawal history. The writer coalesces each Process or Flow version within the source
transaction, keeping the first scoped brand and final scoped brand. A draft
that enters and leaves scope before commit creates no work. Capture preserves
the existing publication transaction.

After activation, a display outage holds work in Database. The outage records
the first and last scoped brand for each changed exact version across its
transactions. This retains a pre-outage public withdrawal and discards a
version that only appeared during the outage and disappeared before display
resumed. Claims, Cron wakeups, and the feed remain closed until the owner
reconciles the held rows. The transaction that restores display stays in
the outage group through commit. Later writes use ordinary transaction
grouping, even while dispatch remains paused.

The service worker claims due rows without a sequence watermark and completes
work under a time-bounded lease. Before dispatch it rechecks current scoped
sitemap membership. A changed older version keeps its own public URL.
Withdrawing the latest version can yield both the withdrawn URL and a newly
exposed fallback. An unchanged settings write creates no notification.
IndexNow, ordinary Baidu submissions, and
Baidu dead-link verification use independent work queues. Provider pauses
persist in Database, and retries retain exact locale receipts from the active
lease. Provider HTTP calls run in Edge.

Only the service role can read the withdrawal feed. Its exact locale entries
require HTTP 404 proof from the newest recorded withdrawal and a current
absence from the destination's scoped display. Reactivation removes the URL
from feed results. A confirmed dead link stays pending Baidu registration.
Portal retrieves this projection through the Edge feed credential.

Summary, navigation, dataset and V3 facets exceptions retain their generic public
code/message with null details/hints. Their server-only failure LOG records use
closed category/reason labels, never original messages, stacks or request values
in diagnostic DETAIL. This adds no read-path writer or public diagnostic RPC;
see `portal-projection-migration-recovery.md#closed-read-failure-diagnostics`.

Flow semantic sparse-cardinality detection uses one narrow source-side partial
B-tree on `state_code` for state-100/200 rows whose `embedding_ft` is non-null.
It exists only to prove an exact 0..199 embedding universe without scanning the
wide Flow heap. Its low-selectivity key avoids a covering id/version exact-join
path. It contains no vector payload, does not replace the source HNSW ranking
index, does not change projection semantics, and has no speculative Process
counterpart because hosted Process evidence already meets budget.

Empty-query, empty-filter Portal Facets aggregate from an independent narrow
`private.portal_catalog_facet_rows_v1` projection keyed to the immutable
public-safe card row. Its own literal two-function manifest binds the exact five
emitted facet facts, while a parent trigger and `ON DELETE CASCADE` maintain the
child transactionally. Four UUID-quarter inserts and a short parent-first
reconcile fence populate existing rows without updating the wide card heap or
its PGroonga indexes. Only normalized `query = ''` and `filters = {}` dispatch
to the 32-MB bounded `GROUPING SETS` helper; every query or filter, including
classification and year ranges, retains the established card implementation.
The API signature, DTO, value ordering, 100-value cap, `hasMore`, owner, ACL,
and error contract are unchanged.

The anonymous homepage summary is a separate bounded read façade over those
same synchronized projections. Exact latest-visible counts and
`latestModifiedAt` come from the narrow facet rows. UUID, CAS, and
classification examples join one materialized latest-identity set back to the
exact public-safe card; their ordered scans use one combined partial B-tree
whose keys contain only dataset kind, identity, version, timestamp, and state.
The index predicate observes whether a card has regex-shaped Flow CAS or a
nonempty classification array, but neither the card nor any example value is
stored or included in the index. The façade revalidates CAS check digits,
classification bounds, labels, and exact latest identity before returning a
value. It adds no source-table scan, new projection table, existing-index
change, or trigger/writer branch.

The projection relation is owned by `postgres`, has forced RLS, and has a
validated table CHECK that permits only state 100/200 rows. Its Portal SELECT
policy is deliberately row-neutral because every stored row is already a
public-safe projection; the live projection assertion pins the relation owner,
forced-RLS flags, exact CHECK, unique Portal policy, and `qual=true` together.
This removes the RLS security barrier that otherwise keeps non-leakproof JSON
CAS extraction as a full-index filter. The representative natural plan must
place the exact CAS equality in `portal_catalog_search_flow_cas_v1_idx`'s
`Index Cond`, leave no CAS filter, and preserve all ordinary lexical, UUID,
invalid-CAS, visibility, ACL, and writer behavior. It adds no relation, index,
Trigger, source write, timeout, or public DTO change.

PGroonga translates ordinary indexed `LIKE` literal fragments into token
matches and relies on PostgreSQL heap recheck to remove false positives. With
the current TokenBigram projection indexes, one unescaped code point inside
`%...%` can produce no index candidate, so recheck cannot recover the true SQL
match. The two private Process/Flow pattern helpers therefore retain their
fixed `%L` multi-code-point LIKE templates and a correctness-only `strpos`
fallback for nonstandard one-code-point filtered/sorted shapes. The common
validated one-code-point, empty-filter, relevance path instead reads
`private.portal_catalog_character_rows_v1`: a narrow exact-version child that
stores only unique document/name/classification character sets and exact
one-code-point name/classification sets. One parent `AFTER INSERT OR UPDATE`
upsert Trigger plus an exact-key `ON DELETE CASCADE` FK keeps the child current;
four UUID-quarter backfills and a short reconcile fence avoid rewriting the
wide card/document heap. Its latest-key B-tree pre-limits score/id/version on
narrow rows, then joins at most `limit+1` exact parent cards. Escaped `%`, `_`,
and backslash stay on the existing literal-LIKE path. The child is RLS forced,
ACL closed, carries no raw source, and adds no public wrapper, text/vector
index, timeout, or DTO change. Representative Process and Flow one-code-point
p95 remain under the existing Search budget, and writer/storage amplification
is measured with the other synchronized projections.

The bounded sitemap surface stores one locator-free row for every public facet
version in `private.portal_sitemap_rows_v1`. Its primary key is
`(dataset_kind,id,version)`, and the same exact key references
`private.portal_catalog_facet_rows_v1` with `ON UPDATE RESTRICT` and
`ON DELETE CASCADE`. One `AFTER INSERT OR UPDATE` facet trigger performs an
exact-key upsert; DELETE maintenance belongs only to the FK cascade. Each
identity version receives the same stable six-bit bucket derived from
`MD5(dataset_kind || ':' || id)`; MD5 is only a distribution primitive, never
an authorization or integrity decision.

The history-covering B-tree is ordered by
`(shard_no,contract_version,dataset_kind,id,version DESC,modified_at DESC)`.
The shard reader filters one bucket and contract version, then uses
`DISTINCT ON (dataset_kind,id)` in that index order to select the current
version of each identity. Output remains fail-closed at 4,096 identities,
2 MiB, and the four-second function timeout, but physical scan work grows with
the number of retained public versions. The representative single-version
fixture contains 126,246 rows, has a largest shard of 2,066 identities, and
measured about 11 ms p95. The history-density probe expands 2,048 identities
to 64 versions each, or 131,072 exact rows; its natural plan must use the
history index as an index-only path, contain no `Sort` or `Incremental Sort`,
spill no temporary data, and finish below four seconds.

The manifest still emits exactly 64 ordered opaque shard cursors without
scanning or counting catalog rows. A shard cursor is accepted only when its
input bytes equal a fresh encoding of the exact expected four-field object, so
JSONB-equivalent numeric scales such as `1.0` or `64.0` fail with `22023`.
Capacity never constrains facet or sitemap-child writes: an overfull shard alone
becomes unavailable until a separately versioned reshard. No counter row,
source-table index, existing card/facet semantics, or retained
`portal_sitemap_entries_v1` façade changes.

Migration `20260827134103_portal_sitemap_concurrency_repair.sql` is the atomic
forward path for an earlier PR Preview winner-table shape. It locks the sole
facet writer, creates and fully backfills the exact-version shadow child,
rebinds the assertion and shard reader, and drops the obsolete winner table and
helpers in one transaction. Fresh databases already create the final child and
take the repair's no-drift path.

Edge consumers must obtain Data Product publication, package, and worker
metadata through bounded `api.svc_data_product_*` projections rather than
reading private relations. TIDAS package reads and import admission likewise
remain service-only capability contracts; their DTO and terminal error codes
are part of the consumer-facing façade and must be regression-tested.
LifecycleModel bundle authorization uses a service-only boolean review-admin
predicate, preserving service orchestration without returning membership rows.

Schema cutovers must preserve object identity and database dependencies with
`ALTER ... SET SCHEMA`; they must not rebuild tables, triggers, policies,
constraints, or functions merely to change namespaces. Stored function source
and fixed search paths must be rewritten in the same migration whenever they
refer to moved objects. The small set of security-invoker API search facades
that needs private RLS helpers runs through the constrained
`api_internal_executor` role, which cannot log in or bypass RLS.

## Auth Identity And Profile Boundary

`auth.users` is the authoritative registry for Supabase Auth identities.
`private.users` is an internal application-profile mirror keyed by the same
user ID; it carries mirrored `raw_user_meta_data` plus application-owned fields
such as `contact`. API lookups for registered users must therefore drive from
`auth.users` and may left-join `private.users` for optional profile data. They
must not treat a missing profile mirror as proof that the Auth identity is
absent.

A governed, deferred constraint trigger on `auth.users` mirrors inserts and
metadata updates into `private.users` and removes the profile after an Auth
identity is deleted. Forward migrations must also reconcile historical Auth
rows while preserving application-owned profile fields. The trigger helper is
`SECURITY DEFINER`, uses an empty fixed `search_path`, and is not directly
executable by application roles.

The optional `raw_user_meta_data.organization` profile key stores the user's
organization as a trimmed string of at most 200 characters. The database
validates that representation on `private.users`; the existing Auth-to-private
mirror remains its only synchronization path. This descriptive profile value
must never be used as an authorization, role, team, or RLS input.

Review Member Contact readiness is projected through
`api.qry_review_get_my_contact_status()`. Initial creation and later version
updates use `api.cmd_review_contact_activate(...)`, which serializes each actor,
checks the current profile binding, forces a self-ownership reference, requires
open external references, publishes the created Contact as state `100`, and
updates the optional account binding in one transaction. Ordinary Contact
commands and Review Admin membership admission do not write this binding.

## National Carbon Process Statistics

`api.qry_national_carbon_organization_contributions_v6(integer)` returns the
administrator-only `national_carbon_organization_contribution_v6` snapshot.
The original `api.qry_national_carbon_organization_contributions(integer)` keeps
its v5 fields and ranking unchanged for older strict clients; deploy v6 before
publishing the frontend that consumes it. Both signatures use `NX-DASH-01`.
Only `public.processes` contributes dataset counts; LifecycleModels are not read.
The RPC has a function-level 30-second `statement_timeout` for browser calls.

- `rankings` contains up to `p_limit` units with published processes, ordered by
  published, assigned-reviewer, unassigned-reviewer and draft dataset counts
  descending, then display name and normalized key in `C` order. Draft counts
  break ties only after the three preceding counts. Ranks use `row_number`.
  `organizations` uses that same order and contains every eligible non-empty
  current profile organization, including pending-only, draft-only and zero-data units.
  The limit never truncates `organizations` or summary metrics.
- Unit attribution uses normalized `private.users.raw_user_meta_data.organization`.
  A user with `review-admin` or `review-member` in any team is excluded from
  the unit catalog and its published/pending/draft facts. This does not change the
  independent reviewer KPI, regional distribution, or daily activity.
  Published and pending-review summary counts retain the organization-attributed
  scope. Pending review uses the latest process version at state 20; its active
  root review state 1 means assigned, while state 0 or no active root means
  awaiting assignment. Counts represent datasets, not reviewer assignments.
- `draftDatasetCount` counts one process ID only when its latest-current version
  (version descending, then modification time descending) has `state_code = 0`.
  Older drafts below a newer reviewing/published version do not count; multiple
  draft versions count once. Use the same current-profile attribution and role
  exclusions as other unit facts. Units without drafts return zero. Drafts do
  not change the published/reviewing summary metrics, regions or daily activity
  definitions; `dataAsOf` also considers latest-current draft modification times.
- `summary.reviewerCount` counts distinct users whose role is `review-member` in
  the platform team (`00000000-0000-0000-0000-000000000000`); administrators and
  memberships in other teams are excluded.
- `regions` covers **all** open (`state_code=100`) process IDs, including owners
  without a unit. Select the latest open version before reading its
  `json_ordered.processDataSet.processInformation.geography.locationOfOperationSupplyOrProduction.@location`.
  Trim and uppercase codes without folding country/subdivision codes together.
  Preserve unknown codes; separate `GLO` and blank/non-string/missing geography.
  These disjoint buckets reconcile to `totalProcessCount`, which can exceed the
  organization-attributed published KPI.
- `dailyActivity` uses `dataset_version_activity_count`: count retained process
  versions on both their `created_at` and latest `modified_at` dates in
  Asia/Shanghai, independent of status/unit. Deduplicate by dataset type, ID,
  version and local date: same-day creation/modification counts once, different
  days count once each. NULL timestamps contribute no date. Two independently
  range-filtered, daily-aggregated scans reuse the timestamp B-trees; the
  modification branch excludes its creation date before `UNION ALL` and summing.
  The 53-week continuous zero-filled date series remains unchanged. Deletion
  removes both dates; a later modification replaces the earlier modification
  date. This is a current-row activity snapshot, not a full audit history.
  The yearly total sums version-days, not unique versions or edit operations.
  V5 deliberately replaces V4's `dailyCreation`; consumers must upgrade together.

The RPC aggregates narrow keys/scalars in PostgreSQL, reads geography only after
selecting winning open keys, and reuses existing latest-key, timestamp and active
root-review indexes. No wide-row client download, per-unit query, backend
pagination, new JSON GIN index, or synthetic 50,000-row benchmark is required.

## Stable Path Map

| Path group | Role |
| --- | --- |
| `supabase/config.toml` | shared local baseline plus branch-specific remote bindings |
| `supabase/templates/**` | canonical Auth email template sources; hosted application still requires an explicit authorized operator action and readback |
| `supabase/migrations/**` | authoritative migration history and durable schema changes |
| `supabase/seed.sql` | shared seed data; when no rows are needed, retain an executable no-op statement instead of a comments-only file so hosted Preview seeding has a valid SQL batch |
| `supabase/seeds/dev.sql` | persistent dev-only seed overlay |
| `supabase/tests/**` | PGTAP-style database assertions plus narrow offline Node contracts for test-runner control flow |
| `supabase/tests/benchmarks/**` | explicit operator-run performance profiles; read each profile's environment guard because some are local/Preview-only while hybrid-search evidence is pinned to persistent staging |
| `supabase/tests/preview/**` | exact-ref-bound disposable Hosted Preview mutation fixtures, cleanup, rollback-only fault assertions, and offline transport/lifecycle contracts; test-only and excluded from migrations, seeds, Dev data rehearsal, and production execution |
| `.env.supabase.dev.local.example`, `.env.supabase.main.local.example` | operator branch-binding templates |
| `scripts/**` | export, refresh, change-copy, migration-generation, and workflow-contract helpers; `resolve_migration_head.py` is the single parser used to derive the current checkout's exact migration head for persistent-Dev verification |
| `.github/workflows/supabase-dev.yml` | local-contract rebuild, exact-check-gated Main-PR Preview PostgREST/anonymous Hybrid verification (routine Dev PRs skip before authority), exact `dev -> main` promotion classification that reuses persistent-Dev proof without hosted mutation, database-only persistent-Dev migration deployment with `db push --include-all`, and exact hosted verification |
| `supabase/workspace/changes/**` | manual overlay area used when generating migrations from workspace files |
| `supabase/workspace/remote_schema.sql` | generated full raw dump from the remote database |
| `supabase/workspace/global/**` | generated split-out global objects rebuilt on workspace refresh |
| `supabase/workspace/schemas/**` | generated human-browsable split schema objects rebuilt on workspace refresh |
| `supabase/workspace/database.types.ts` | generated TypeScript contract for the exposed `public` and `api` Data API schemas; CI rejects drift from the full local migration state |
| `contracts/portal/generated/*.d.ts` | generated TypeScript DTO modules from every exhaustive Portal JSON Schema; CI regenerates with exact-pinned `json-schema-to-typescript` and rejects drift |

## Branch Model In Practice

`database-engine` is an M2 repo:

- Git `dev` is the daily integration trunk
- Git `main` is the promoted release line
- routine PRs targeting Git `dev` require full local-contract and ARM64 checks without a cloud Preview dependency; eligible Main hotfix PRs retain Preview verification
- the pull-request-only Preview job admits only same-repository PRs targeting `main`; routine Dev PRs and forks skip before authority. Eligible Main PRs verify exact event base/head commits, and classifies only deployable Preview inputs: `config.toml`, migrations, root/extra seed files, and Functions. Repository-only workspace, test, template, and documentation files are excluded. An exact zero diff over the deployable set succeeds without Preview authority or hosted mutation and accepts the official App's expected `skipped` result. The exact same-repository `dev -> main` promotion also stops before authority or hosted mutation because its long-lived head is the persistent Dev project and it reuses persistent-Dev proof. Every other eligible Main PR with a deployable change still fails closed when authority is absent and requires the exact official check, disposable BranchResponse identity, PostgREST PATCH/readback, enabled public key, and anonymous Hybrid/sitemap proof; the job has no migration, Function, persistent-Dev, or production mutation path
- `.github/workflows/supabase-dev.yml` is the sole migration deployer for Git `dev`; it gates the remote job on both mandatory local jobs and the secretless exact push classification over config/migrations/root and extra seeds/Functions; an empty deployable diff stops before credentials or mutation, while unknown commits, unexpected checkout/history or diff errors fail closed. Dev push runs do not cancel each other. Deployment jobs serialize with a bounded non-replacing queue and freshly fetch Dev under the lock; a candidate superseded by newer deployable inputs performs no hosted step, while a later repository-only push preserves its deployment proof. A verified current deployable push issues exactly one `db push --include-all`, applies one exact Management API PATCH limited to the three PostgREST runtime fields checked into `supabase/config.toml`, and verifies the exact hosted result without Functions deployment, broad config push, or any other Management API mutation
- after the database deployment succeeds, persistent-Dev Functions are deployed and validated through `tiangong-lca-edge-functions`; this repo contains no Function runtime source or Function deploy command
- the production Supabase project is migrated automatically by the Supabase GitHub integration when Git `main` advances

This means branch behavior is part of the repo architecture, not just delivery process.

## Source Review read policy

Authenticated Source reads retain the existing owner, team, publication and
state-20 Review visibility rules. The Source policy evaluates actor-visible
Review targets and Review IDs as statement-scoped sets before comparing each
Source's exact JSON target/version and Review hints. The Review sets still use
`private.reviews` invoker RLS; they are not privileged authorization caches.
The separate example-data and restrictive OAuth policies remain authoritative.

## Test Proof Layers

SQL assertions own database semantics and ACL regressions. Offline Node contracts
own runner control flow and cleanup behavior; they do not replace exact-head
Hosted proof or independent Auth/SQL readback. Hosted mutation fixtures must be
bound to the intended disposable Preview and clean up only their own actors and
effects. The exact proof required for each capability lives in
`docs/agents/repo-validation.md`.

Object inventories count only the schemas this repository owns. A database-global
`pg_trigger` or `pg_policy` total also counts objects created by whichever platform
services are enabled for the environment, and that set follows the deployed service
set rather than the migration ledger, so a global pin is not a repository-owned
quantity. `20260805_full_schema_cutover.sql` therefore pins one aggregate
non-internal count across `api`, `private`, `public`, and `util` (it does not pin
per-schema counts), pins the exact identities of the authored triggers outside
those schemas, and excludes only the platform-service-owned `realtime`, `storage`,
`cron`, and `pgsodium` schemas. Those platform triggers are not extension members,
so the exclusion is by schema and cannot be replaced with an extension-ownership
filter. `pg_policy` needs no such partition because platform services install none.

The PR Preview transport probe keeps failure evidence deliberately narrow: it
may report the HTTP status and a strict shape-validated PostgREST or SQLSTATE
code, but never the raw response body, error prose, request payload, or public
API key. This preserves enough evidence to distinguish schema-cache failures
from database exceptions without widening the credential or data boundary.

## Hybrid Search Plan Boundary

The process/flow hybrid RPCs deliberately separate text-fusion expansion from
semantic candidate expansion. Public hybrid functions pass the unexpanded
semantic match count; private semantic helpers apply one 10x scan bound with a
200-row floor. Empty residual JSON filters must be foldable under custom plans
so they do not suppress HNSW. Filtered pgvector 0.8 HNSW paths use strict-order
iterative scans because filtering happens after approximate index traversal.
The version-aware Portal Process and Flow semantic helpers are the narrow
exceptions described below: small indexed geography/access-level populations
are evaluated exactly instead of making HNSW traverse and then discard a large
cold working set.

The Process and Flow V2 semantic leaves are `SECURITY DEFINER` functions owned
by the isolated `portal_public_executor`, not by the authenticated-inheriting
internal role. That owner remains `NOLOGIN`, `NOINHERIT`, and `NOBYPASSRLS`;
it receives only the additional `processes.embedding_ft` and
`flows.embedding_ft` column reads needed by those leaves and remains subject to
the fixed Portal `state_code IN (100,200)` source policies. The outer fusion
chain stays owned by `api_internal_executor`, which has explicit execute
permission on both leaves. This removes authenticated actor/team policy
machinery from Portal ANN plans without disabling RLS or opening either private
function to a browser role.

Legacy latest-Flow lexical Search materializes PGroonga matches before content
filters to preserve scoring. With no effective JSON/type/classification/emission
filter, that working set carries no JSON. History matching, maximum score per ID,
latest-visible exact version, global rank and exact total are computed on narrow
keys; JSON and output team metadata hydration follow page selection. Content-filtered and UUID paths
retain their historical-match/latest-visible semantics. This changes no index,
projection, writer, ACL, executor or timeout. The Database #774 synthetic fixture/candidate comparison
profile compares full page digests, natural plans and temporary blocks on the
same synthetic inputs; it is not evidence that all hosted latency spikes are fixed.

The global process/flow HNSW indexes remain necessary for owner/team and broad
visibility paths. A smaller process partial HNSW index covers the measured
public `state_code = 100` path; large flow-specific duplicate indexes require
new staging evidence before they are added. Production-cardinality proof lives
in the read-only benchmark profile and Issues #292/#310. The benchmark combines
the checked-in Edge route lexical parameter profile with redacted real staging
vectors; it must not derive lexical terms from shared Markdown document-prefix
tokens or retain raw embeddings, UUIDs, or user query text.

All seven dataset families use deterministic `extracted_md` as the source for
backpressured 1024-dimensional `embedding_ft` jobs. Database A retains the
legacy scalar lexical document and its seven PGroonga indexes. Database B adds
one explicit `search_text text[]` PGroonga index per dataset table and switches
formal lexical candidates plus the hybrid lexical branch to `search_text`; the
legacy `extracted_md` indexes remain until the separately tracked Database C
cleanup. Hybrid v2 RPCs expose one `lexical_weight`; the old two-weight
signatures remain only as an historical Expand-phase compatibility surface and
do not represent two lexical branches. The Contract migration retires those
signatures after all consumers have moved to v2. On the hosted branch, standard
`idx_scan` statistics and the Performance Advisor may continue to report a
PGroonga index as unused after a query plan has used it; a direct
`EXPLAIN (ANALYZE, BUFFERS)` naming the index is the required cross-check before
any retention decision. After Edge and Next consumer cutover, the fail-closed
Contract migration removes the legacy RPC signatures, seven `extracted_text`
columns/triggers/indexes, the rule-based text projection/backfill helpers, three
`embedding_flag` columns, three legacy `embedding_at` columns, and the obsolete
embedding-input/generation routines. It refuses to run while a guarded
derivative rebuild or non-FT embedding job is active and uses `RESTRICT` for
dependency-sensitive drops. `extracted_md`, `search_text`, `embedding_ft`,
`embedding_ft_at`, the seven `extracted_md` indexes, the seven `search_text`
indexes, and the HNSW indexes remain supported derivative surfaces until their
separately gated cleanup.

The Release 1 `search_text` projection is nullable `text[]` on all seven
dataset tables. Production verification established that the additive scalar
columns were empty, so the forward migration replaces each empty column with a
`text[]` catalog entry instead of rewriting the seven table heaps. It fails
before changing any column if a value, dependency, or column contract has
drifted; the later service/Edge backfill writes the full normalized projection.
On a clean database, PostgreSQL can attach a single internal
[`pg_attver` option](https://www.postgresql.org/docs/17/catalog-pg-attribute.html)
to a new column. The scalar guard accepts only a lone decimal version marker
or an absent options array. User options, mixed arrays and malformed markers
still block conversion. This replay compatibility change requires no action on
databases that already recorded `20260810210000`.

Database B's source-switch migration is fail-closed for
existing rows with incomplete coverage and permits an empty new database; the
persistent-Dev and hosted cutover gate still requires Edge array deployment,
100% eligible-row backfill, and zero terminal failures. State 20/100 rows keep
authored content, review metadata, and `modified_at` immutable outside the
existing review-controlled command context; only `extracted_md`, `search_text`,
`embedding_ft`, and `embedding_ft_at` are derivative-write exceptions.

Flow, Process and LifecycleModel inserts and body edits register compact
`dataset_extraction_jobs` messages transactionally. An indexed lookup locks
one unread message for the same table, ID, version and Markdown extraction.
PGMQ skips that lock until commit. An already claimed or locked message gets
a separate successor, so an old message ID can only acknowledge its own work.
The service consumer reads the ordered body and PostgreSQL `xmin` together
and updates both derivatives with the exact primary key and that short-lived
row-version predicate. The existing Markdown-change trigger registers the
vector refresh. The scheduler claims five jobs every ten seconds.

Contacts, FlowProperties, Sources, and UnitGroups otherwise follow the same
durable search-derivative shape as the established Process, Flow, and
LifecycleModel surfaces: compact extraction jobs persist `extracted_md`, and
backpressured embedding jobs persist `embedding_ft`. Their obsolete
1536-dimensional `embedding` columns and empty legacy HNSW indexes are retired
instead of being treated as a usable pipeline.

Historical repair is an explicit service-role cursor operation with a maximum
500-row page. It resumes either missing Markdown or missing embeddings, is
idempotent against live extraction and embedding queues, and never performs a
synchronous whole-table rewrite inside a migration. Extraction and embedding
writes are derived state: their trigger paths must not advance the authored
`modified_at` timestamp. A historical row without a nonblank version has no
stable worker identity and is ineligible for backfill; retain it as an explicit
data-quality exception instead of guessing a version or enqueueing a terminally
invalid job.

Embedding queue dispatch must take one visible-job snapshot per invocation,
resolve policy once for each distinct table/column scope, and aggregate active
queue counts once per scope before ranking admissible work. A correlated active
count that rescans the queue for every visible job is prohibited: a large
backfill turns that shape into quadratic queue work before any external request
is dispatched. Selector optimization must preserve the existing per-scope
backpressure, retry, ordering, and stale-job contracts; it is not permission to
raise the checked-in policy defaults.

The four Data API Semantic and Hybrid RPC families share exact-regclass
allowlisted private helpers. Those helpers preserve owner/team/public
visibility (`tg`/`co`/`my`/`te`): `tg`/`co` may be narrowed to an explicit
team, `my` may be narrowed to an explicit state, and `te` requires one explicit
team that the authenticated actor can read and may also be narrowed by state.
They force custom plans so empty filters fold away, use strict-order iterative
HNSW scans, escape PGroonga terms, and fuse text and semantic ranks with RRF.
Local seed cardinality is not index-plan evidence;
after the migration reaches persistent `dev`, real redacted parameters must be
measured with read-only `EXPLAIN (ANALYZE, BUFFERS)` there before adding partial
or duplicate indexes.

The anonymous Portal Hybrid facade is a separate additive boundary, not a new
grant or parameter preset over those actor/team-aware raw Hybrid families.
`api.portal_hybrid_search_v1` accepts only Process or Flow, one to twelve
normalized model-generated terms, one exact finite 1024-dimensional embedding,
the fixed public-card filters, and a limit of 1..20. Search, Facets, and Hybrid
read one synchronized private card/document projection maintained from exact
Process/Flow content writes. Two projection PGroonga indexes serve lexical
candidates; semantic retrieval reuses the existing full source HNSW indexes and
never duplicates vectors or HNSW storage in the projection.

The `portal-hybrid-rank-v1` contract binds the latest visible state-100/200
identity exactly and excludes every false-positive identity. A filled semantic
pool uses bounded filtered source-HNSW with recall@20 and recall@200 of at least
0.95; raw ANN underfill takes an exact-distance fallback. Threshold, weights,
RRF constant, and score/id/version tie-breaks are deterministic for the actual
candidate pool. ACL-closed Process/Flow exact helpers own the full fallback:
they use one 32-MB-per-node workspace, hash the latest projection keys against
one source scan, force Hash Join while disabling nested/merge joins, JIT, and parallel workers, and
restore all caller GUCs through function configuration. The release benchmark invokes those exact
helpers directly at full vector cardinality, while raw ANN counts separately
record the naturally selected runtime branch. A second formal ANN plan mirrors
the production 5,000-candidate scan and 200-candidate rerank; its time and
buffers are added to the direct exact plan. Production-cardinality release,
zero-vector, and 199-vector profiles retain correctness, recall, zero-spill,
and reviewed shared-buffer ceilings. Their latency is recorded for subsequent
optimization but does not block release; the full read/decorate path remains
bounded by one 20-second statement budget, and the Edge admission gate bounds
concurrency before R2 is enabled.

Projection rows bind an immutable v1 derivation-contract version. Its registry
stores a committed SHA-256 over the exact transitive card/document helper
closure, and each Portal read checks the live manifest once before using the
projection. The v1 helpers and registry row are immutable: any semantic change
requires a new helper closure, shadow projection, bounded backfill, concurrent
indexes, short reconcile fence, and atomic read cutover. Updating a digest or
rebuilding v1 rows in place is not a valid migration path.

Search and Hybrid card context is a bounded composition layer rather than a
stored-card mutation. After the existing candidate path fixes ordering and
applies its 50-item Search or 20-item Hybrid limit, one shared helper resolves
each exact `kind/id/version` source row and reuses only the public-dataset
allowlist helpers for reference product/property, complete functional unit,
technology, source, and dataset-authored review status. An independent live
manifest protects that helper/decorator closure. It creates no second
full-cardinality projection, index, policy, source trigger, or writer work;
missing source identity or helper drift fails the wrapper closed. A future
change to stored v1 card/document semantics still requires shadow-v2 rollout.

The representative benchmark exercises this composition with complete
evidence, not placeholder nulls: exact Process→Flow and shared
Flow→FlowProperty→UnitGroup support, public source/database identity,
technology, and review status are all present. Dedicated Search-50 and
Hybrid-20 labels record 20-sample latency plus full wrapper
`EXPLAIN (ANALYZE, BUFFERS)` under the shared-buffer and recorded temp-buffer
evidence. Search retains its performance gate; Hybrid gates schema-valid
completion under the bounded 20-second statement budget and treats latency as
measurement. Existing zero-spill gates remain scoped to the
narrow empty/exact phases that own them. These fixtures remain rollback-only test data and add no
runtime relation, index, trigger, or writer path.

The retained V1 empty-query, geography-only Flow Search has one deliberately
narrow query fast path. It reads the already synchronized facet child through
the existing latest-key B-tree, applies exact geography/cursor/order/limit on
those narrow rows, and joins at most 51 exact parent cards. It first validates
the independent live Facet manifest on every matching request. It does not add a
geography index—the representative filter matches the full Flow universe, so
such an index would add writer/storage cost without selectivity—and other V1 Search filters continue through their retained kernels.
V2 and V3 query-free readers use the wider narrow-projection path described below.

V1 multi-code-point, non-UUID, empty-filter Process relevance Search has one
separate bounded hydration path. It preserves the existing PGroonga
pattern-version match and exact latest-visible recheck, probes normalized exact
name/classification keys through a partial expression GIN, merges those scores
with the general matched keys, applies the existing cursor/order/`limit+1`, and
only then reads wide cards and derives match facts. The immutable expression
functions are executable only by their owner, the internal projection writer,
and the `postgres` index/ANALYZE maintenance role. The path adds no projection
row, trigger, public wrapper, filter, timeout, or Flow behavior; empty, UUID,
one-code-point, filtered, and alternate-sort requests keep their prior kernels.

The catalog summary is a bounded consumer of the same synchronized projections,
not a separate search index. UUID and CAS examples keep their exact evidence
rules. A classification example is optional, requires a trimmed public code of
at least four characters, and prefers Process evidence before Flow evidence so
the homepage does not advertise a one-character near-universe query. The
representative benchmark resolves that emitted example dynamically and executes
it through the matching public Search wrapper for 20 samples under the existing
2-second p95 and 8-second hard timeout. The same benchmark captures the
forced-RLS exact-CAS natural plan and rejects a CAS equality left behind as an
index filter. Missing eligible evidence omits the example; it never authorizes
a placeholder, private fallback, timeout increase, new writer path, or
unmeasured index.

This contract assumes privileged DDL is delivered only through the governed
migration and CI path. The live digest proves current definitions, not the
historical derivation of a row after out-of-band change/write/restore. Direct or
dynamic privileged DDL is outside the supported safety model. If it may have
overlapped a source write or backfill, restoring old bytes does not make v1
trusted again; reads stay disabled operationally and recovery uses a shadow v2
rebuild/cutover.

The retained V1 Hybrid facade never invokes or relaxes the legacy raw Hybrid or semantic helpers
and exposes no actor, team, state, data-source, cursor, model, weight, threshold,
raw document, embedding, or locator control. Representative-cardinality plans,
advisors, and the complete one-to-twelve-term/filter/sort/cursor input matrix
remain promotion gates.

## Version-aware Portal and Next retrieval

Portal Search/Facets V2 retain every matching public version instead of
substituting the latest row. Scope is exclusively `state_code IN (100,200)`;
all other present or future values are excluded. Facet counts count matching
versions. Latest aliases and sitemaps retain their separate latest-only role.

`api.portal_hybrid_search_v2` filters each branch before a 200-exact-version
candidate bound and fuses only on `id/version` with the retained 0.5/0.5,
`k=60` RRF normalized by 61. Broad or unindexed Process and Flow semantic
retrieval retains strict-order source HNSW with `ef_search=200`,
`max_scan_tuples=20000` and `scan_mem_multiplier=2`.

Process and Flow V2 requests containing a normalized geography and/or
access-level filter first probe at most 2,001 exact-version keys from the
synchronized facet projection. Each kind has two partial covering B-tree
indexes holding only its geography or access-level value plus `(id, version)`
under facet contract v1; none stores an embedding. A population of at most
2,000 keys is materialized and evaluated with exact cosine distance, while zero
matches return directly. The exact path rejoins the corresponding source and
card projection, reapplies the complete canonical filter, preserves exact
versions, and orders distance ties by ID/version. A 2,001st key, an empty
filter, or a filter without either indexed dimension dispatches to that kind's
predecessor HNSW body unchanged. The cutoff is a conservative measured local
crossover, not a global planner estimate or a new public contract.

The HNSW branch's exact-key projection/filter existence probe retains an
`OFFSET 0` planner boundary so it cannot flatten into a projection-first full
join that displaces the bounded source index path. Underfill on that approximate
branch remains underfill; no pool-filling helper or duplicate vector index is
added. The adaptive dispatch changes neither facet derivation/writes nor public
function signatures, timeouts, thresholds, candidate caps, grouping, or cursor
semantics. The later executor alignments change only each private semantic leaf
owner and its corresponding source-column grant; their bodies, HNSW settings,
external execute ACLs, and public-state RLS remain unchanged.

Grouping happens before pagination. `items` contains at most 20 best-version
dataset representatives; `versionGroups` preserves every recalled exact
member with its own evidence. `candidateCount` counts the at-most-400 version
union and `datasetCount` counts distinct dataset IDs, not exhaustive corpus
recall. The opaque keyset cursor binds terms, embedding digest, filters,
kind, limit and the V2 algorithm namespace. Existing exact-key context and
LCIA decorators run through a private V1 envelope adapter before the public
page becomes V2; stored projection/writer/manifest semantics are unchanged.

Next opt-in `hybrid_search_process_versions_v1` and
`hybrid_search_flow_versions_v1` retain versions from lexical/semantic
candidate creation through fusion and hydration. Each branch is fixed at
200, independent of output pagination. Existing `tg`/`co`, actor-owned
`my` and membership-checked semantic `te` visibility remain unchanged;
the legacy team lexical path without an explicit team selector stays empty.
The new public grants remain anon/authenticated only. Edge negotiates this
mode with JWT-backed Next clients; legacy RPCs remain byte-stable.

Full-text reads all authored language fragments from its existing reviewed
source (the public-safe projection for Portal, `search_text` for Next).
English-query embedding, original-term reservation and bounded multilingual
aliases are owned by Edge, not by a source/vector backfill here.

## Worker Jobs And Domain State

`worker_jobs` is the canonical lifecycle and queue-control table for work that cannot be safely carried by Edge Function request/response execution.

The reusable AI runtime uses `worker_queue=ai`; `ai.tidas_suggestion` is only its first versioned job kind. `api.svc_ai_tidas_suggestion_enqueue` validates the exact Process/Flow v1 envelope, computes the canonical request hash, and reuses only identical active requests. `api.svc_ai_tidas_suggestion_read` requires the original requester and exposes the non-internal Worker projection. Both facades are service-only: Edge owns user authentication, while authenticated clients never enqueue or read `private.worker_jobs` directly. AI results remain advisory and create no Process/Flow domain mutation.

AI suggestion `timeout_at` is an admission and lease-recovery deadline. The internal `private.worker_expire_ai_suggestions` helper cancels elapsed queued/stale suggestions and elapsed running suggestions only after their lease expires, in batches of at most 50 locked rows with `SKIP LOCKED`. It preserves canonical rows, payloads, request attribution and prior events, appends one compact `cancelled` event with `worker_job_timeout`, and releases the active request identity so a new explicit request receives a fresh 30-minute deadline. The owner-only `worker-ai-deadline-expiry` minute cron settles pending work without an AI consumer; AI claim also performs a bounded expiry visit and independently excludes every elapsed suggestion from claim/reclaim, even beyond that visit's batch. Null deadlines retain prior behavior. Current unexpired leases keep the existing heartbeat/result and exact terminal replay contract after the admission deadline; this is not a hard execution deadline or a generic solver/package timeout policy. Explicit retry of an elapsed terminal AI suggestion returns `WORKER_JOB_DEADLINE_EXPIRED`; users submit fresh work rather than resurrect an old deadline. AI deadline checks use actual time rather than transaction-start time: expiry captures a fresh visit cutoff and timestamps each locked cancellation and its event together, claim captures admission time after candidate locks and binds eligibility, lease creation and claim audit to it, and retry captures time after its row lock. Long caller transactions and lock waits therefore cannot admit or resurrect elapsed AI work. Non-AI transaction clocks and current-lease heartbeat/result/replay are unchanged. The helper has no external grants or new API surface.

Claim must remain non-blocking under concurrent recovery: expired max-attempt rows are selected in bounded `FOR UPDATE SKIP LOCKED` batches before they are marked failed, while claimable queued/stale or expired-retry rows use their own skip-locked candidate set. Terminal result recording is lease-fenced; an exact repeat with the same lease token, status, and normalized result content is an idempotent acknowledgement, while any conflicting replay remains rejected. This permits a Worker to retry an ambiguous database/transport failure without leaving completed compute stranded in `running`.

Scope-closure package-build certificate admission runs on job insert or payload mutation, not on status-only claim or terminal transitions. If a certificate is revoked after enqueue, Worker must still claim the job, reject the stale binding, and record a terminal failure with no package publication; the queue must not retain an unclaimable head.

Queue growth controls preserve lease freshness without turning every renewal into event history. A lease-only heartbeat updates `heartbeat_at` and `lease_expires_at` without changing business `updated_at`; events are appended only for a phase change, first progress value, or a crossed higher 5% progress bucket, diagnostics remain on the current job row, and the RPC reports `eventEmitted` for observation. Exact deterministic request identity excludes transport idempotency/concurrency keys. If its latest terminal job is explicitly `failed` with `retryable=false`, enqueue and LCA cache/snapshot facades return `WORKER_REQUEST_NON_RETRYABLE_FAILURE` with the reused Worker identity without inserting another job/event or resetting cache state; the result-cache facade exposes `mode=failed_cache_hit`, generic direct admission retains its existing retry policy. Cached LCA result reads now preserve every terminal Worker outcome (including unknown `NULL` retryability, cancellation and blocked work); they cannot create a successor. Explicit Worker retry remains the separate recovery operation. Maintenance idempotency is stronger: a logical day-bucket key reuses terminal as well as active jobs under a transaction advisory lock.

Review submission itself never enqueues or waits for Worker computation. A Review Admin may manually start a global `review.quality_diagnostic` job that evaluates completeness and numerical quality together. The report is read-only and informational: findings, inability to evaluate, and execution failure do not mutate review state or block assignment, approval, or rejection. Review Members cannot start or read this administrative report, and the job does not enter the ordinary task-center feed.

Retained domain tables such as `lca_package_artifacts`, `lca_package_export_items`, `lca_package_request_cache`, `lca_results`, `lca_result_cache`, `lca_latest_all_unit_results`, and `lca_network_snapshots` are not replacement job tables. They store worker-produced artifacts, caches, projections, reports, or coordinator domain state. `dataset_review_submit_requests` and `dataset_review_submit_gate_runs` are legacy compatibility/audit history only; they no longer authorize or reject review submission. The package request cache deduplicates active work for every export scope (`selected_roots`, `current_user`, `open_data`, and `current_user_and_open_data`), but a new intent after completion must advance to a fresh Worker/package job. Exact root IDs and versions identify requested datasets, not immutable content: both root rows and their dependency closure can change without changing that request. Historical jobs keep their own artifacts; refreshed pending jobs must not expose an earlier ZIP. Package retention is Worker-owned because SQL cannot prove object deletion: the database helper is preview-only and mutating calls fail closed. Package-domain foreign keys use `ON DELETE RESTRICT`, so bounded artifact/cache/export-detail cleanup cannot erase canonical `worker_jobs` history. Post-cutover rows should be traceable back to `worker_jobs` through the appropriate worker job reference columns, except for explicitly documented exceptions such as snapshot identity rows that are traced through downstream worker-linked records.

Use `private.worker_domain_traceability_cutoffs` and
`util.worker_domain_traceability_violations` for DB-side audit checks when
validating that new worker-produced domain rows remain traceable.

## LCI/LCIA Release Control Plane

`lca_release_runs` is the durable release state machine; `lca_release_dataset_versions`, `lca_release_artifacts`, `lca_release_approvals`, and `lca_release_publications` are immutable/indexed release facts. The dataset index binds every generated identity to its exact source Process and requires exactly one Unit Process, LifecycleModel, and Result Process per source identity; the Unit Process mapping must point to itself. The formal release finalization path remains **artifact-only** and is unchanged: it references generated LifecycleModel and Result Process documents from canonical object artifacts and still never inserts them into editable `lifecyclemodels` or `processes` authoring rows, and formal release unit membership semantics are untouched. The separately authorized manager-attested Result Process publication RPC described under "Result Process Product Reads And Publication" is a different path: it may atomically insert one immutable `state_code=120` Process row together with its append-only receipt, and it does not participate in formal release unit membership.

Authenticated prepare, approve, publish, readback, and unpublish commands re-check `auth.uid()` against the live `data_product_manager` platform role. The separate service-only finalize command binds four uploaded package refs to the exact prepared plan and validated release manifest, but service identity has neither direct table writes nor approval/publication function grants. Public and private read/download projections remain RPC-owned so Edge can issue signed downloads without exposing database mutation capability.

The manager-authorized Calculation Bundle projection reads the immutable bundle reference already persisted in the result package. Legacy packages may have no semantic downloads. Legacy semantic download sets, when present, carry exactly five unique `tiangong.calculation-download.v1` roles: LCIA XLSX/CSV, LCI Parquet/CSV, and the whole-bundle audit ZIP. Database validates each fixed role/group/filename/media-type tuple plus hash, size, count, and object reference, removes those locators from the returned bundle object, and exposes them only as a separate `productDownloads` projection for Edge signing. Canonical manifest shards remain bundle evidence and are not duplicated into database rows.

## Scope-Closure Snapshot Sources

The data-product completeness check can run before the first formal `lca_release_publications` row exists. When a current release exists, normalization and the immutable `lcia.scope-closure-data-snapshot.v2` manifest remain bound to its exact `lca_release_dataset_versions`, and its Process axis remains the exact `dataset_role='unit_process'` membership. Before the first release, the database instead freezes every exact `state_code=100` Process plus every exact `state_code 100..199` Flow, FlowProperty, UnitGroup, Source, Contact, and LifecycleModel document readable by the deployed closure Worker, plus the exact reviewed 25-method LCIA allowlist (whose production authoring rows intentionally remain `state_code=0`). Global Process roots select the latest eligible version per UUID, while the frozen support universe retains all exact eligible versions so explicit transitive references remain resolvable.

Process numeric eligibility is exactly `state_code=100`; the 100..199 reserved range is not a calculation-input range. `state_code=120` marks a published derived Result Process. Although it is not a candidate root, provider, or numeric axis member, that numeric exclusion is not a read permission: the active product-read isolation below removes 120 from **all** generic and public Result reads and reference queries, for every role including owner, team, reviewer and manager. The exact `manager + receipt` Result readback of section "Result Process Product Reads And Publication" remains unchanged. Dataset display configuration adds one authenticated, explicitly selected name/version/type projection, including state 120; it never returns raw Result JSON or widens generic, Portal, reference, export or numerical reads. The no-current-release fallback therefore publishes the literal `candidate-public-state-code-100:v2`, and the `api.lcia_result_current_eligible_manifest` predicate is `published-state-code-100:latest-per-id:v2` with `{"state_code": {"eq": 100}}` and a `|published:100:latest-per-id:v2` hash salt. The processes row of the candidate document-hash cache shares the same exact-100 rule and keeps its existing `unit_process`/`support` role values; every other dataset type retains its prior support eligibility predicate. Narrowing only the Process branch is deliberate: candidate support semantics are unchanged.

Because a database that already recorded cache rows under the old 100..199 rule cannot be repaired by the narrowed trigger alone, the candidate manifest accessor `private.lcia_scope_closure_candidate_dataset_manifest()` is fail-closed: it raises `55000 candidate_cache_not_current` while any cached Process row lacks an exact eligible state-100 source row, and serves again once drained. `private.maintain_lcia_scope_closure_candidate_cache(p_max_rows, p_lock_timeout_ms)` is the separately named, bounded, idempotent maintenance operation that drains those rows (at most `p_max_rows` per call, ordered by cache primary key, `remainingCount` exact only when at most the batch limit, `moreRemaining` true whenever any invalid row remains). Removal is owned by migration hygiene, not by the Worker identity preflight.

Removal takes one consistent lock order instead of racing source writers. Repeating an eligibility subquery inside the delete would not be sufficient: under Read Committed a command may re-evaluate an updated target row while still observing the original statement snapshot of other tables, so a concurrent `public.processes` insert or state change need not be visible to that subquery. Maintenance therefore acquires a `SHARE ROW EXCLUSIVE` lock on `public.processes` before deciding, which is the database half of the source-before-cache order this repository's eligibility writers follow (a source write locks its row and its cache trigger writes the cache later in the same transaction). Maintenance takes locks only in that direction, so it introduces no cycle against those writers; this is not a general deadlock guarantee against callers that lock in another order. The decision and the delete are one statement: a nested `LIMIT p_max_rows` subquery selects the batch identities in `(dataset_id, dataset_version)` order, and the delete matches cache rows against that selection, so the batch size and the ordering are shared with the residual probe rather than maintained as a separate key list.

Caller contract, because a table lock is held until transaction end rather than until function return: call one batch per short autocommit transaction, never inside a long enclosing transaction, and bound total writer blocking with the caller's own `statement_timeout` set before the call. Setting `statement_timeout` inside the function would not bound that same statement. `p_lock_timeout_ms` bounds only acquisition of the fence: a conflict yields `status=lock_timeout`, `removedCount=0`, `moreRemaining=true` and no deletion. It does not bound writer blocking after the fence is granted, and the row limit does not bound the source scan. The caller's prior `lock_timeout` is restored on the success, lock-timeout, and error paths; the function never renames the caller's session.

Public read permission is a separate axis and is unchanged by the state-120 foundation: `state_code=120` grants no wider numeric access, and the anonymous Portal projections remain bounded to their own 100/200 contract until a separately reviewed projection change lands.

## Result Process Product Reads And Publication

State 120 is isolated from product reads on two layers, because one is not sufficient. A `RESTRICTIVE` SELECT policy on `public.processes`, `result_process_no_generic_read`, removes 120 for the browser roles and for the Portal and Next public executors; because restrictive policies AND with the permissive set it removes 120 without granting anything, and it covers direct relation reads plus every SECURITY INVOKER reader and every SECURITY DEFINER body owned by the NOBYPASSRLS internal executor. Bodies that execute as `postgres` bypass row security entirely, so `private.search_processes_latest_v2_impl` and the process block of `private.search_dataset_json_uuid_mentions_impl` carry explicit 120 exclusions on their owner and team branches, and `api.svc_tidas_package_export_enqueue` refuses a 120 root for every requester even though Edge calls it with a service identity. No owner, team, reviewer or manager exception exists on a generic read, and no caller-settable setting acts as a bypass. Support datasets keep their own states, reads and export admission unchanged.

Result publication is manager-attested and recorded in `private.result_process_publications`, an append-only receipt bound to the server-derived actor, exact identity, stored-byte content hash, role, target 120, all four attested hashes, the preparation hash, the idempotency key and a bounded reason. The command writes the row directly at 120 in the same transaction, so no draft or state-100 window exists, and a legacy 100 row is never auto-upgraded. The preparation digest covers only the phase-independent source projection, so prepare and execute always hash the same input; execute resolves an existing receipt before recomputing anything, which is what makes a lost-response retry return the identical receipt instead of a stale preparation. Authoritative truth here is the attestation, not machine-verified computational lineage, and the receipt itself is the only publication readback: `api.qry_result_process_publication_readback_v1` requires the exact actor/identity/key binding and returns the stored content so a consumer can verify canonical content independently of the generic reads above.

Candidate snapshots compute `canonicalContentHash` with the same recursively key-sorted, compact JSON algorithm used by the Worker and normalize the reviewed LCIA method/artifact-locator alias before freezing identities. Because the initial production universe exceeds 120,000 exact rows, migration backfill pays the canonical-hash cost once into a private cache; eight table triggers then refresh only changed identities, while interactive requests aggregate the cached manifest inside the authenticated role timeout. This one-time production-volume administrative statement must declare a bounded session `statement_timeout` above the platform's ordinary two-minute cap and restore the default immediately after the backfill; a small Preview dataset is not sufficient evidence for that bound. `candidateData.sourceKind=candidate-public-state` is the authoritative source discriminator. The zero-UUID `currentPublicRelease` object is only a deterministic compatibility projection required by the deployed Worker v2 schema and must never be treated as publication evidence. `current-membership-required-v1` continues to require a real current release; the default frozen-artifact policy may consume a candidate snapshot.

Certificate-grade Scope Closure normalization canonicalizes omitted and supported legacy `closed/open/cutoff` technosphere boundary inputs to `cutoff` before requested-scope, policy, snapshot, and request fingerprints are computed. Unknown values remain invalid. The production-main hotfix targets the pre-cutover `public` normalizer and is intentionally a no-op after that function has moved to `private`; the dev-line migration owns the equivalent post-cutover definition, and the matching Worker contract accepts only the canonical cutoff input. Historical frozen requests and artifacts are not rewritten.

A passed reused Scope Closure certificate owns a new target report while retaining the direct source check's immutable numerical snapshot and Closure Bundle. Calculation admission, Worker binding, and package publication validate that single-hop source through `reused_from_check_id`; they never relabel or copy the source Bundle. The target and source must retain exact scope, policy, data-snapshot, numerical-snapshot, Bundle identity, and checksum parity. Independently, `worker_jobs.status = completed` implies canonical `progress = 1`; blocked and failed terminal states retain their actual partial progress.

The current internal scanner cache identity is `scope-closure-validator-scanner.v1+cutoff-readiness-r5`; changing it creates a distinct request fingerprint and scan execution without changing any public V1 DTO or artifact schema. The r2 revision separates exact-identity Process lineage traversal from numerical provider-universe enforcement; r3 excludes Source `referenceToDigitalFile` attachment locators from dataset-reference scanning; r4 prevents reuse of an r3 completed blocked scan after Worker changes certificate-grade medium singular risk from blocker to warning. Database #834 / Worker #318's r5 revision prevents new requests from selecting a completed r4 scan's pre-fix frozen LCIA name/unit axis. Database owns the admission config migration; Worker owns metadata parsing and the explicit compatible scanner-revision allowlist. Qualify r5-capable Workers before advancing admission. Historical requests retain their recorded revision, and their checks, certificates, scans, snapshots, artifacts and frozen source documents are not rewritten. The normal new check command creates a fresh r5 scan for the same scope/policy/data snapshot, while distinct r5 request tokens still share their r5 execution. Existing r4 work remains readable and executable under its frozen revision; it does not gain corrected metadata by retrying its existing Worker job. Reverting admission to r4 can select the old r4 completed scan and its pre-fix metadata again; a configuration rollback does not repair or supersede that history.

The database does not interpret readiness severity or LCIA display fields. A completed `blocked` scan has complete reusable administrative evidence but deliberately no numerical snapshot, even though its scan-execution row retains a preallocated `numerical_snapshot_id`. Reuse therefore compares that ID with the source check snapshot only for `passed` certificate evidence; all immutable scope, policy, data-snapshot, completion, and source-status fences still apply to both terminal outcomes.

## Scope-Closure Evidence Retention

`worker_job_artifacts` is the authoritative lifecycle surface for the private scope-closure report, complete machine result, and closure bundle. A database trigger assigns their immutable artifact roles and a retention deadline no later than seven days after creation. Ready evidence must have a private object locator, media type, size, and checksum; lifecycle transitions are one-way from `ready` to `expired` to `deleted`.

Service-only publication write sets preallocate every artifact UUID and register every possible object locator before the first upload. The versioned v2 protocol first creates an upload-ineligible `registration_open` header bound to the closure check, Worker job and current lease generation, request UUID, expected descriptor count, canonical descriptor-set digest, required primary roles, expiry, and write-token fence. The Worker then submits strict 1-based descriptors in idempotent batches of at most 500. Locator-free status/readback exposes counts, batch ranges, and—only after seal—the authoritative `clientKey -> artifactId` map without returning owner identity, object locators, raw lease authority, or service credentials.

One atomic seal locks the header and verifies exact contiguous cardinality, canonical digest, primary roles, unique locators, metadata, and current fences before changing `registration_open` to upload-eligible `staging`; missing, reordered, conflicting, stale, or post-seal input cannot create a partial ready set. Current-lease finalize still publishes every artifact and the closure projection in one transaction. Fresh publication requires one report, one bundle, one manifest, and any partitions; bundle staging metadata names the manifest by `completeMachineResultClientKey`, and finalize atomically replaces that field with `completeMachineResultArtifactId`. Reused publication is explicitly bound to a completed source check, accepts exactly one new XLSX report, and finalize changes only the target report binding while preserving the source manifest and bundle. Abandoned `registration_open` and failed or expired `staging` rows enter the same fenced reconciliation path, so process death cannot leave DB-invisible uploaded objects or a partially ready set. The original at-most-500-item one-shot RPCs remain a compatibility adapter during expand/migrate; removal requires a separate explicit contraction audit after deployed consumers migrate.

Every new valid closure certificate links all three evidence roles. Its `valid_until` is the earliest evidence deadline, and both authenticated build admission and service-side build binding re-check current lifecycle state and expiry. The owner-scoped check read returns exactly two locator-free public artifact summaries in fixed order: `closure_report_xlsx`, then `closure_issue_manifest`. Each summary always has the public role and synthesized `pending`, `ready`, `expired`, `deleted`, or `failed` state, plus semantic filename/format/media and nullable size/checksum/expiry fields; it never exposes an artifact ID, bucket, object path, storage path, or service detail. A missing link is `pending` only while the check is queued or running and otherwise `failed`; a malformed or unready linked artifact is `failed`.

The actor-bound download projection requires one strict public selector: `closure_report_xlsx` maps only to the linked report artifact, while `closure_issue_manifest` maps only to the linked complete-machine-result artifact. It maps database-owned coarse roles at the boundary and returns the shared 11-field role/state/filename/format/media/integrity/expiry/locator descriptor. Cross-actor results remain opaque 404; an owner whose selected artifact expired receives the stable `410 closure_report_expired` contract. During the expand-migrate-contract rollout, the temporary one-argument overload forwards exactly to the two-argument XLSX selector; remove it only in a separate cleanup Issue after every Edge consumer has migrated.

Storage object deletion remains outside SQL. The service-only preview is stable and non-mutating. GC claims use `FOR UPDATE SKIP LOCKED`, return `leaseExpiresAt`, and may be renewed only by the current unexpired fenced token; expiry permits handoff and rejects the old token. Completion accepts retryable failure and treats repeated or missing-object completion idempotently. The first successful completion tombstones the locator and moves any remaining bounded detail cleanup into DB-owned `gc_cleanup_state=pending`. A later claim returns `gcPhase=detail_cleanup` and `objectDeleteRequired=false` with a fresh fenced token, so a new Worker process can finish without attempting Storage deletion again. Final completion retains artifact checksum/size plus a compact closure summary, counts, and content hash for audit.

## Generated Workspace Workflow

The generated schema workspace exists to inspect and transform remote schema objects without hand-maintaining the generated tree.

Use it like this:

1. refresh the generated workspace from the target remote database
2. inspect `remote_schema.sql`, `global/**`, or `schemas/**`
3. copy the object you want to modify into `supabase/workspace/changes/**`
4. generate a migration from the stable overlay file or write the migration directly

Do not leave durable manual edits only inside generated paths.

Remote `dev` is the canonical refresh target. Refresh all application schemas
with `--schemas public api private util archive`. `--environment local` is a
validation and recovery path that uses the Supabase CLI-native local
connection; locally reconstructed output must not be represented as hosted
truth without matching migration-version and targeted hosted catalog evidence.

## Script Responsibilities

| Script | Job |
| --- | --- |
| `scripts/export_remote_schema.py` | export the target remote schema into `supabase/workspace/remote_schema.sql` |
| `scripts/build_schema_workspace.py` | rebuild the generated workspace tree from the exported schema |
| `scripts/copy_workspace_file_to_changes.py` | copy generated workspace files into the stable `changes/**` overlay |
| `scripts/new_migration.py` | generate a migration file from a supported overlay object path |
| `scripts/_db_workflow.py` | shared internal module for the helpers above |

## Cross-Repo Boundaries

This repo owns database truth, but not every runtime consequence:

- `database-engine` owns persisted database state, API façades, authorization, transaction boundaries, queue/control-plane state, audit facts, and final database assertions
- protected mutation workflows are authoritative here only for database admission, fencing, atomic effects, and readback; semantic planning, approval-artifact construction, and client-side authority custody remain with their owning consumers
- durable release and scope-closure facts live here, while generated TIDAS/ILCD bytes and Storage object operations remain outside SQL
- `tiangong-lca-worker` owns the combined completeness/numerical diagnostic and its versioned report payload semantics
- `tiangong-lca-next` owns frontend env selection and app-side Supabase clients
- `tiangong-lca-edge-functions` owns Review Admin-only diagnostic orchestration, Worker invocation, API response shape, deterministic Markdown generation for the four foundation datasets, and the exact table/column embedding allowlist
- `lca-workspace` owns root delivery completion after a child PR merges

If a task changes both schema and app behavior, the SQL truth still starts here.

## Common Misreads

- generated workspace files are not the durable schema source of truth
- GitHub default branch does not define the daily trunk
- a merged child PR does not finish workspace delivery
- `public.lca_jobs`, `public.lca_package_jobs`, and `public.dataset_review_submit_jobs` are not active or retained task surfaces after the `worker_jobs` cutover; use `worker_jobs`, retained domain result/artifact tables, and the archive table instead
- `lca_package_*` and LCA result/cache tables are retained domain state; review-submit Gate/coordinator tables are legacy compatibility/audit history and have no submission authority

## Local Docpact Push Gate

This repository has a versioned local `pre-push` hook under `.githooks/pre-push` that delegates to `scripts/docpact-gate.sh`. The gate resolves the CLI through `scripts/docpact`, so local agent shells do not need bare `docpact` on `PATH`. The hook is a local developer guard for docpact config validation and enforced doc-governance linting; ordinary PRs and pushes rely on the local gate; `.github/workflows/ai-doc-lint.yml` is manual-dispatch fallback for remote reproduction.

TIDAS v2 import adds private immutable input/plan bindings and committed root-group receipts. The Worker supplies a completed ZIP-only validation plan; the service-only group function owns atomic insert-only writes and the final lease fence. `api.svc_tidas_package_read_v2` reuses the existing owner check before returning committed counts when reports are unavailable. Legacy v1 admission remains available.

## Authenticated example datasets

All seven public dataset tables accept `state_code=-1` for curated examples. The additive authenticated SELECT policies admit cross-owner reads only with a non-null actor. The `ex` list, lexical, UUID-reference, and hybrid branches fix that state before ranking, latest-version selection, counts, and pagination. Process/Flow matched-version V2 uses the existing actor candidate path with a fixed example state; public projection candidates retain their original scope. Ordinary actors cannot update or delete example originals, including through definer bundle commands; service curation with no user JWT remains available. Selected-root package export admits exact example roots for an authenticated requesting actor; global open-data package scope and Portal publication visibility remain unchanged.

Database #654 adds `private.tidas_import_packages_v2` and two ACL-closed service helpers for all-record-valid imports. Worker stages bounded chunks in a definer-owned ON COMMIT DROP temporary relation without domain writes, then finalizes all records and one exact-input receipt atomically. The final lease fence runs after inserts; existing type/id/version rows are skipped without updates. Root-group APIs remain unchanged, while owner-scoped readback includes both receipt sources. No new public relation or browser RPC is exposed.

## Query-free Portal catalog readers

V3 query-free Search filters exact public versions through the existing narrow
navigation projection, orders narrow keys and hydrates the final page. Facets
aggregate the existing facet projection for the same matched key set. Node
subtree/direct filters use set membership rather than one SQL helper invocation
per candidate; unfiltered navigation counts do not rejoin an equivalent complete
version set. Nonempty lexical selection, public façades, cursor fingerprints,
writer ownership and timeout settings are unchanged. The retained filtered-empty
match metadata also remains unchanged by this performance-only rewrite.

The cutover verifies complete parent/facet/navigation coverage and equal projected
state/timestamps before replacing readers. A full join compares both directions
in one aggregate, avoiding an EXISTS anti-join's low-startup-cost nested loop
over the materialized key set when proving that every row is valid.
After cutover, the existing immutable writers and transactional withdrawal/FK
contracts maintain those facts; no new projection or source writer is introduced.

Relevance and modified-date ordering fetch full card JSON only for the selected
page. Name ordering still reads each matched name key and therefore detoasts those
cards; it does not have a constant-work claim. The dedicated size/width benchmark
qualifies that remaining cost separately and checks exact response/cursor equality.

## Legacy Portal V2 bounded reads

V2 Search preserves the original public version universe, normalization, lexical score ladder and V2 fingerprint/cursor wrapper. Query-free classic filters use the existing synchronized navigation/facet keys, filter/order/page before card hydration, and retain the filtered-empty CAS metadata behavior tracked separately in Database #724. Name ordering still reads matched authored names; it does not invent display names.

For nonempty text, the same legacy pattern helpers, exact-id union semantics and valid Flow CAS branch select candidates. Only id/version/state/timestamp and the original exact ranking facts cross materialized stages. A record decoder reads the needed card fields once; name/classification exactness and CAS/id weights remain unchanged. Display-only contains/reason fields use the original facts helper after page selection, and exact parent cards are fetched for at most limit+1 rows. No candidate set is truncated before filtering/ranking.

V2 Facets intersects authoritative legacy candidate keys with the synchronized classic-filter universe, then groups the six existing scalar facet columns. Duplicate pattern hits do not double-count an exact dataset version. Both readers remain subject to explicit public states, facet-contract identity and the complete cutover coverage/state/timestamp guard. Their public DTOs, scientific values, runtime budgets, projection/writer graph and exposed ACLs remain unchanged.

The Search kernel owner aligns with the existing portal_public_executor reader; the previous api_internal_executor EXECUTE principal is explicitly retained. Temporary DDL role/schema permissions are restored before the migration commits, including after a failed transaction. These owner and grant changes require generated snapshots and role/visibility tests rather than a blanket assertion that all ownership metadata is identical.

## Filtered Flow latest-version reader

`api.get_latest_flow_versions` admits an identity when any version visible to
the invoker matches its filters, then returns that identity's latest visible
version. The filtered branch reads matching id/JSON facts separately from
visible keys, counts and pages those narrow keys, and hydrates only the selected
exact id/version through the primary key under the same RLS. It preserves
legacy object/array classification and Emissions containment, source scopes,
count and sort semantics, the existing type-expression indexes, and the
60-second function setting. No projection, index, writer or grant is added.

## Raw Search/Hybrid bounds and qualified index retirement

Raw Search remains distinct from Portal cursor readers, matched-version Hybrid
and Open Data search. The 14 raw Hybrid facades (canonical JSONB and retained
text-filter v2 aliases) reject original `page_size` or `match_count` above 100
with SQLSTATE `22023` before retrieval. The 15 raw lexical facades allow up to
1000 rows because the existing Hybrid call graph delegates ten times its normal
candidate count through those same facades. These are rejection boundaries,
never silent clipping. Existing defaults, NULL/nonpositive normalization,
weights, filters and candidate multiplication stay in their owning kernels.
Normalized offsets above 2147483647 are rejected by division before integer
multiplication; this is not the matched API's separate 400-page limit.

The consumer review for Database #793 includes Platform Analysis's 99-row merged
lexical page and Foundry's 80-row latest Flow identity preflight. Platform's
ordinary matched-version Hybrid uses its existing independent 200-candidate
contract, and Portal V2/V3 uses its own bounded public contract. CLI's generic
adapter can still send unsupported values; the database returns an explicit
parameter error rather than returning silently truncated search evidence.

Raw Flow Hybrid keeps its original fusion and semantic kernels. Its shared
latest-Flow lexical reader materializes compact match/filter facts instead of
full JSON. When the existing expression-index statistics estimate that the
requested types occupy at most 20% of rows, a separate exact `id/version` type
key set can use the existing type index; broad, absent-MCV or nonpositive-distinct
statistics retain direct JSON filtering. These global statistics are only a
performance heuristic and can be stale or differ from a caller's source scope.
Both paths preserve the complete PGroonga match/score boundary, matching history,
latest-visible payload/date ranking, counts and pagination. No match/candidate
set is truncated. Semantic duplicate identities, RRF contributions, zero-weight
branches and the existing source/filter contracts remain unchanged.

Qualified index retirement removes the four-column closure issue-roots secondary
B-tree while retaining the five-column primary key, whose first four keys are
identical. Worker issue lookup, reused-scan copies, GC and parent cascades retain
that primary access path. LCIA exact identity/version readers remain unchanged;
JSON containment and existence still execute with their existing SQL/RLS
semantics after the whole-JSON GIN is removed. A measured future containment
workload or substantial method-population growth requires renewed index design,
not an assumption that a small row count implies small documents.

Current Process search uses V2 physical projections. Its V1-only document
PGroonga and rank GIN, and four closed owner-only legacy rank/guard/manifest
routines, are retired together. Shared V1 name/classification key functions are
retained for the live V2 rank GIN. Flow V1, the Process V2 writer,
current cn1 guards and their manifests remain. LCIA's unused JSON PGroonga is
also retired; no registered LCIA full-text API is removed. The migration rejects
unknown definitions, external grants, unexpected callers/dependencies and mixed
partial state before dropping any object. Historical migrations and their
prefix-bound recovery/benchmark contracts remain immutable history.

## Dataset display configuration

`private.dataset_display_settings` stores only exact `dataset_kind/dataset_id/dataset_version`, `is_visible`, nullable `brand` and `updated_at`. Its seven-type allowlist excludes LCIA methods and ILCD. Missing settings are hidden; a new version does not inherit visibility. No operator identity or operation history is stored. Existing Open Data Process selections migrate as visible and the old append-only storage and command are removed.

`api.list_dataset_display_candidates` and `api.cmd_dataset_display_set_batch` recheck the live system `data_product_manager` role. Candidates include every exact business version regardless of state, owner or team. The command validates 1–100 identities, deduplicates, locks sources in stable kind/id/version order, and changes only configuration atomically; malformed or missing sources roll back the entire batch. Set and cancel are idempotent. Source deletion or an admitted identity replacement cleans its exact setting; business immutability guards remain authoritative.

`api.list_displayed_datasets` admits existing authenticated actors only and returns bounded selected names, exact versions and types. The private union projection and configuration table grant no application-role access. OAuth readers use `NX-CORE-02`, the command uses `CLI-RPC-01`, and all three facade grants are manifest-complete with no anonymous or service-role grant. Pages are bounded to 100 rows, filters/counts precede pagination, names are capped at 16 KiB and queries at 512 bytes. Display does not confer raw dataset, export, reference, Portal or calculation eligibility. Existing source-filtered state-100 Open Data readers keep their signatures and derive their legacy Process selection flag from the new true settings.

Display list pagination materializes only exact identity and visibility keys. Empty queries carry no name/JSON expression in the candidate scan; bound custom SQL plans prune unused type/filter branches. Totals and stable kind/id/version-desc ordering precede pagination, then a correlated exact lookup with an OFFSET-0 fence hydrates only the bounded page. Nonempty searches retain full name-or-UUID substring semantics before counting/paging; no search candidate cap, cache, new index or timeout increase is introduced.


## Portal display rollout contracts (Database #807)

The additive brand foundation does not activate anonymous display settings.
Existing Portal readers retain their legacy semantics until the separately
validated display projection/read cutover is installed and enabled. The new
schemas are opt-in consumer contracts; schema presence is not API readiness.

`brand` is null or one of `tiangong_lca`, `bafu`, `uslci`, `worldsteel`, with exact
public labels Tiangong LCA, BAFU, USLCI, World steel. Brand changes update
`updated_at`. Existing display commands keep their signatures and preserve the
brand; inserts remain unassigned. No account/state backfill is in migration.
The private global-visibility helper checks only the exact setting. The private
scope helper additionally intersects a required nonempty brand set, with no
state condition. Callers must still validate source existence, public shape,
rollout readiness, reference integrity and publication evidence. Display-mode license,
exclusive-access and access-restriction fields are descriptive metadata only (#818).

The common v2 schema owns BrandCode, AllowedBrandCodes and correlated code/name
pairs. Browser Search v4 and Facet v4 add only `filters.brand`; Navigation input
v2 reuses the same filter definition. Browser requests never own deployment
scope. Hybrid database input v3 additionally requires `p_allowed_brands`.
Search page v3, Dataset/Version page v2 and Hybrid candidate page v3 carry an
independent nullable brand; every Hybrid exact version match carries its brand.
Facet v3 includes a brand group using stable codes and fixed display labels.
All retained schemas keep their original bytes; new schemas reference retained
base-value types rather than redefining scientific values.

Implemented scoped consumer routing (all scope arrays are
required, canonical, nonempty and independent of the optional user filter):

| Function family | New API name | Scope and retained arguments | Response |
| --- | --- | --- | --- |
| Search | `portal_search_processes_v4`, `portal_search_flows_v4` | `p_allowed_brands` followed by existing query/filters/sort/cursor/limit | Search page v3 |
| Facets | `portal_facets_v4` | `p_allowed_brands`, kind/query/filters | Facets v3 |
| Navigation | `portal_navigation_v2` | `p_allowed_brands`, existing v1 arguments | Navigation v2 |
| Dataset | `portal_get_dataset_v2` | `p_allowed_brands`, kind/id/version | Dataset v2 |
| Versions | `portal_list_versions_v2` | `p_allowed_brands`, kind/id/cursor/limit | Version page v2 |
| Exchanges | `portal_list_process_exchanges_v2` | `p_allowed_brands`, existing v1 arguments | Exchange page v1 |
| Summary | `portal_catalog_summary_v2` | `p_allowed_brands` | Summary v1 |
| Hybrid | `portal_hybrid_search_v3` | `p_allowed_brands`, existing v2 arguments | Candidate page v3 |
| Sitemap | `portal_sitemap_entries_v2`, `portal_sitemap_manifest_v2`, `portal_sitemap_shard_v2`, `portal_sitemap_shard_v3` | `p_allowed_brands`, respective existing v1 arguments | Existing sitemap payloads (`v2` keeps `portal.public-sitemap-shard.v1`; `v3` returns `portal.public-sitemap-shard.v2`) |
| Flow links | `portal_flow_link_eligibility_v1` | `p_allowed_brands`, bounded exact `p_flow_refs` (maximum 50) | Exact id/version/linkable array |
| LCIA | `portal_get_published_lcia_values_v2` | `p_allowed_brands`, existing v1 arguments | Published LCIA page v1 |

Here “existing arguments” retains their exact names and types from the prior
API; scope is the first SQL argument, and JSON callers use its explicit name.
All supplied scope members must be valid codes. The database accepts at most
four entries and canonicalizes their order/duplicates; BFFs deduplicate before
calling it. The wire schema requires unique canonical members. An omitted user
brand means all deployment brands; a known out-of-scope user brand matches zero
roots. Null brands never match a deployment but may support a visible root.

The scope must precede candidate selection, version selection, ranking, counting
and pagination. Cross-brand technical dependencies use global visibility along
real exact references from a scoped root. They do not become catalog members or
independent details, and require no same-brand test. Existing raw-table and
non-Portal roles retain their policies. This is deployment presentation, not
site-bound authorization for the shared publishable database identity.

Server-to-Edge Hybrid request/page v3 and the new
`portal.published-lcia-request.v2` envelope bind `allowedBrandCodes` inside the
HMAC-signed bytes. LCIA retains browser mode/refs/impact/cursor/limit inputs and
numeric response shapes. Edge validates and passes scope to these new DB APIs;
no scoped consumer may fall back to an unscoped API. Query identities, all
result/eligibility caches, cursors and sitemap shards include normalized scope.
Migration `20261010110000` installs the complete isolated `display_*` projection and
reader closure atomically. Its narrow `portal_display_executor` has no inherited
legacy source policy. Source and setting triggers synchronize exact keys, preserve
actual state values, and serialize each key with a transaction advisory lock.
Reads recheck authoritative settings; source deletion clears exact settings.
Migration `20261010132915` uses a private security-barrier view of scoped visible
exact keys for projection RLS, allowing set-based checks and native key lookups.
Only `portal_display_executor` receives SELECT on that bridge; application roles
and raw-settings grants remain unchanged. The display identity also pins relation
options. Summary UUID examples sort latest narrow keys before bounded card
hydration, and CAS checksum validation runs after the unique-value count. Neither
response ordering nor the two-second summary budget changes.
Migration `20261010154811` pages sitemap entries from the same narrow, scoped
sitemap projection as shards. Latest versions are selected after RLS; kind/id
ordering, continuation identity and the eight-second page budget are unchanged.
The page reader no longer materializes full source JSON for every visible row.
Projection/version/facet/navigation/sitemap rows have an independent derivation
contract and a read-time identity guard over readers, relation definitions,
indexes, RLS and writer triggers. Original frozen extraction/rank contracts remain
unchanged; only the two new foundation predicates gain the new reader's EXECUTE.
Narrow definer row adapters retain publication RLS and original helper ACLs.

`private.portal_display_rollout` starts in `legacy`. New scoped APIs refuse reads
until `display`; legacy APIs preserve their original bodies, metadata and grants
in legacy mode, use globally visible display rows in display mode, and fail closed
in `unavailable`. This is deliberate global compatibility, not a deployment scope
for old anonymous clients. Operator-only `portal_display_repair_batch_v1` repairs
bounded derivatives without changing settings. `portal_display_transition_v1`
uses expected-mode comparison, locks the singleton, checks manifest and exact
projection readiness, and admits only display/unavailable destinations. It never
restores legacy after cutover. The migration neither repairs business rows nor
activates display. Account backfill belongs to separate Database #808 operations;
release, promote and workspace integration remain tracked in #807 / workspace #1794.


### Display capability policy without license gates (Database #818)

The display generation uses `portal-display-capability-policy.v2`. All admitted
rows carry `display_settings_enabled`; authored license type, exclusive-access
references and access restrictions do not restrict display. `accessLevel=open`
and `exchangesVisible=true` describe presentation eligibility, not a legal license
assertion or proof that a particular Process has a complete numeric support chain.
The original metadata remains available and no source license is synthesized.

Process/Flow roots still require exact visible settings and deployment brand scope.
Technical support still follows globally visible exact Flow/FlowProperty/UnitGroup
references, including cross-brand and null-brand support. Missing identities,
invalid units/decimals or incomplete support withhold numeric rows/functional units.
LCIA still requires the exact current finalized, non-revoked publication binding;
license removal cannot create published results. Raw/export and non-Portal grants
and the frozen pre-display generation remain unchanged.

Migration `20261010171202` fences Process/Flow/settings writers, replaces the display
capability builders, updates only stored card policy fields and the corresponding Facet/Navigation
access-level columns before updating the display manifest. Five redundant parent
row-derivation triggers are transactionally suspended and restored under the parent
write fence; unchanged character, sitemap and navigation-membership facts are
not rebuilt. Future source/setting writes continue using the original triggers.
Names, ranking text, source timestamps, settings and source rows are unchanged.
A five-second lock timeout and transaction-local fifteen-minute statement budget
bound this atomic derived-data upgrade; failure rolls back the whole migration.
No operator backfill or display mode transition is included.


### Display exchange pagination (Database #821)

Migration `20261011073000` replaces only the isolated display exchange reader and
refreshes its contract identity. It scans the whole exchange array for raw-ID
duplicates, then orders valid normalized IDs before dependency hydration. Same-ID
whitespace aliases are hydrated together and sorted by kind to preserve the
existing `(numeric ID, normalized ID, kind)` continuation. The reader stops after
finding a supported matching lookahead beyond the requested page. Invalid support
or selective kinds may require scanning further; this is not a fixed upper bound
on every request. The full identity pass is intentionally retained on every page.

The exact existing support helper still controls visibility and reference integrity.
Functional-unit validation, decimal text, cross-brand/null support, kind filters,
response/cursor formats and the eight-second public budget are unchanged. No
source, setting, projection, license rule, LCIA publication rule, legacy reader,
ACL, rollout mode or public API signature changes. PostgreSQL 17 loop termination
and materialization contracts are documented in [control structures](https://www.postgresql.org/docs/17/plpgsql-control-structures.html)
and [WITH queries](https://www.postgresql.org/docs/17/queries-with.html).

### Sparse display exchange kinds (Database #824)

Migration `20261011100000` adds a necessary Flow-kind filter to the display reader
before full support hydration. It deduplicates exact Flow UUID/version references
from valid normalized exchange IDs at or beyond the cursor, reads their kinds through bounded lateral exact-key lookups under
the existing display executor RLS, and hydrates only candidates of the requested
kind. The `all` path performs no additional Flow reads. Safe casts stay inside
CASE guards; kind extraction uses the same string-only and kind helpers as support.

Whole-array raw-ID duplicate rejection precedes filtering, including duplicates
of different kinds or behind the cursor. Matching rows still require the unchanged
full Flow/FlowProperty/UnitGroup and functional-unit checks. Same-ID whitespace
aliases, exact versions, cross-brand/null dependencies, decimals, cursors, rollout,
LCIA and legacy contracts retain their existing semantics. This avoids hydrating
nonmatching dependency chains; it does not bound the number of unsupported matching
rows. No new index, projection, grant or source rewrite is introduced. PostgreSQL17
[materialization](https://www.postgresql.org/docs/17/queries-with.html) and
[conditional expressions](https://www.postgresql.org/docs/17/functions-conditional.html)
define the relevant evaluation boundaries.


### Request-scope settings evaluation (Database #829)

Migration `20261011151720` changes only the private security-barrier scope view
and refreshes its existing manifest identity. Each SQL statement reads the three
request GUCs and parses the allowed-brand array through uncorrelated scalar
subqueries, instead of repeating those operations for each settings row. The
exact visible kind/id/version keys, global support mode and narrowing brand
filter retain their existing predicates. The view's columns, owner, grants,
security barrier and every reader/function configuration remain unchanged.

InitPlan values belong to the current statement execution; they are not a
session or prepared-statement authorization cache. The focused SQL and local
upgrade/concurrency harness verify successive scopes on one prepared statement,
multiple differently scoped RPCs in one statement, outer-GUC restoration after
success and failure, and simultaneous sessions. The ordinary contract assertion
still rejects a changed view definition or security barrier before serving.

### Scoped lexical key selection (Database #925)

The non-leakproof text `LIKE` condition cannot become a PGroonga index condition
behind the projections' correlated display-scope RLS. The closed
`display_catalog_scoped_pattern_keys_v1` owner helper runs the fixed literal
pattern query on the Process V2 or Flow V1 projection, intersecting matches with
the existing security-barrier visible-settings view by exact kind/id/version
before returning any keys. Only `portal_display_executor` receives EXECUTE;
browser, service and legacy executors cannot call it. The relation allowlist,
empty search path, bound pattern parameter and definition/ACL manifest guard
are part of this boundary. It returns neither documents nor cards.

Existing projection RLS, owners, policies, source/settings writers and request
budgets remain unchanged. No operator is marked leakproof. The helper creates
no cached authorization or candidate cap: brand scope, narrowing brand filters,
legacy global visibility and immediate withdrawal use the current statement's
settings. Single-character dispatch, exact CAS, latest selection, ranking,
counting and cursor semantics remain unchanged. Nonempty V3 Search delegates to
the existing V2 narrow ranking/page kernel: both use the same all-version
candidate universe. Validated filters use synchronized navigation facts with
the same normalized scalar predicates and direct/subtree memberships, before
ranking. This also covers broad filtered text instead of constructing full
card facts and reasons for every candidate. The V3 caller retains its validator,
fingerprint, cursor envelope and card-context decorator. Full card facts and
display reasons are computed only for `limit + 1` selected rows; empty-query
branches retain their existing behavior. No new projection, index or writer is
introduced.

The shared query-free filter-key branch of
`display_navigation_matched_versions_v1` delegates to the closed
`display_navigation_scoped_filter_keys_v1` owner helper. It evaluates the same
normalized scalar and exact-version hierarchy predicates against synchronized
native facts, then intersects every candidate with the unchanged current-scope
security-barrier view. At most 2048 candidates select correlated indexed scope
probes; larger sets use a bulk intersection. This threshold changes the plan,
never the result cardinality. Scope queries retain the requested kind explicitly.
An additional unbounded `bpchar` equality qualifies the existing settings version
index; the original text equality remains authoritative, preserving exact-version
and trailing-space semantics without truncation. Filtering before visibility avoids building the
entire allowed scope for a small native match set. It serves both filtered
keyword Search and query-free browse/Facet/navigation. The helper returns only
exact keys, has an empty search path, and grants execution only to the existing
display executor; its definition, owner, configuration and ACL join the complete
manifest. Native projection RLS remains intact for other readers. No public
privilege, source writer, relation, index or authorization cache is added.

V3 Search invokes the complete navigation/projection contract through its input
validator once; that guard already includes the catalog contract, so a preceding
identical catalog check is redundant. Every request still validates current
schema/derivation/RLS state; no trust cache or drift-check bypass is introduced.
Search failure logs add only closed coarse input-shape enums and cursor presence.
They never contain query text, filter values, cursors, dataset IDs or SQL/context;
public errors and request budgets are unchanged.

### Scoped Facets and Navigation readers (Database #864)

Lexical display matching carries exact kind/id/version keys through the existing
UUID and literal-pattern paths, then applies navigation facts when filters are
present. Pattern helpers return only exact current display-scope keys;
the empty-filter path avoids repeating that existence check. The selective CAS
path retains its established candidate query. No path selects a latest version.
Facets groups
the existing normalized facet facts for those keys; the output keeps the same
six groups, labels, ordering and bounds. The migration first checks symmetric
V1/current-card/navigation/facet coverage and null-safe fact agreement, including
Process V2 against V1-derived facets. It requires a migration role that bypasses
RLS so an empty request scope cannot hide drift. Missing or inconsistent facts reject the
cutover with `55000`; the migration does not repair source or projection data.

Empty, unfiltered all-kind and Flow brand counts group V1 brand values directly
after the same coverage proof; the selective Process path and other brand counts
retain the existing matcher. Navigation
collects its target node IDs into one statement-local array for membership
selection, avoiding a separate parameterized scan per node. Totals still include
both dataset kinds; `hasChildren`, admission and pagination retain their existing
rules. These are reader changes only:
writers, indexes, request-scope settings, RLS, owners, ACLs, API signatures,
eight-second budgets and cursor fingerprints remain unchanged.

### Native Flow CAS matching (Database #869)

Exact Flow CAS matching for display Facets and Navigation reads nullable
`cas_number text` on `private.display_navigation_versions_v1`. The existing
navigation writer derives it from the same original V1 string/type/shape/length
predicate; Process rows keep NULL and their CAS-shaped text continues through
the original lexical candidate helper. A partial B-tree over
`(dataset_kind, cas_number, id, version)` admits only Flow rows with a non-NULL
CAS. Equality on this native text fact can remain an index condition under the
existing forced RLS. Historical versions and every navigation filter retain
their exact keys; no new public field or RPC is introduced.

Migration `20261025103759` prepares the nullable column and existing writer in a
short transaction while the old reader remains active. It fences source
projection writers in their established V1-then-V2 order before replacing the
helper. This separate commit avoids holding ADD COLUMN's `ACCESS EXCLUSIVE`
lock through the volume backfill. Migration `20261025103800` takes the same
source fence, then `SHARE ROW EXCLUSIVE` on navigation before preflight, and
atomically backfills, creates the index, activates the reader and refreshes the
manifest. Ordinary SELECT readers remain admitted; concurrent writers and index
DDL serialize with activation under their own existing budgets. Migration lock
acquisition retains its five-second timeout. Both phases require an
RLS-bypassing migration role and retain the sixty-second migration
statement budget. A failed activation leaves the prepared phase compatible
with the original reader.

The first activation rejects an index that predates native activation. On
reapplication, the native matcher marker also identifies active state after
index loss, so fact drift is rejected before backfill rather than silently
repaired. Coverage, native-column shape, exact index definition and
valid/ready/live flags are checked before activation. These guards are scoped
to the governed migration/writer path; privileged body or manifest replacement
does not establish historical data provenance.

An in-flight STABLE RPC may execute the new matcher body with its original data
snapshot. The matcher therefore reads the activation index's `pg_class` and
`pg_index` rows through ordinary SQL using that same snapshot. A snapshot that
cannot see the index created with the complete backfill uses the original Main
CAS query. Fresh snapshots use native equality. This witness must not become a
syscache or `to_regclass` existence check. The existing eight-second request
budget, owners, ACLs, RLS, rollout state and source data remain unchanged.

## Shared dataset classification readers (Database #838)

`api.query_dataset_catalog` adds one actor-bound reader for all seven dataset
kinds. It accepts `tg/co/my/te/ex` visibility scopes and authenticated
`all_data` public-plus-owner selection. Default `latest` mode selects the latest
matching visible version; `all` retains exact versions for version drawers and
connectable-process selection. `datasetId` and `flowReference` are bound filters;
id, optional exact version and direction must match the same exchange. It does
not accept caller actor IDs. The raw catalog is authenticated-only; both new raw
readers run as the established `api_internal_executor` with `row_security=on`,
retaining restrictive result-state/OAuth policies as well as explicit scope
guards. `api.search_dataset_uuid_mentions_page` retains
latest-visible then UUID-mention/filter ordering and returns complete counts
before server pagination. Its `all` kind plus `sourceEntityKinds` supports mixed
reads; the old bounded discovery API remains available to unchanged consumers.
This is an intentional existing reference-search rule: if the current visible
version no longer references a UUID, an old referencing version does not cause
that dataset to appear. Likewise, an old classified version cannot replace a
newer nonmatching current version in this reference route. Ordinary catalog
`latest` instead means latest matching content; these two sets may differ.
`datasetId` is bound only by catalog/UUID SQL, and `sourceEntityKinds` only by
UUID SQL. Those keys are removed from content predicates only after binding;
unbound Search/Hybrid predicates and display lists reject them with `22023`.

Classification uses `classification:[{scope,code,system?,path?}]`. The private
pure matcher normalizes both repeated container layers. A path is an ordered
ancestor prefix from level zero inside one system. An ancestor includes deeper
records. Unspecified `system` accepts a path within any single named or unnamed
legacy system; labels and cross-system ancestor/leaf joins never participate.
Selectors allow 50 items, 200-character codes/system names and 20 path entries.
A nonempty path ends at `code`; `elementary` matches only the Flow namespace.

Open Data list, lexical, UUID and Hybrid keep their existing facades and apply
the shared matcher before count/page or recall. Raw lexical/semantic readers
also filter before bounded recall. A classification-filtered historical match
hydrates the latest version that satisfies the complete combined filter before
count/page, including separately supplied Process type or extracted Flow
type/asInput;
omitted or empty classification retains historical-match/latest-visible
behavior. Matched Flow classification stays in the source residual predicate
because flat code sidecars cannot express complete paths or repeated systems.
Existing budgets, type/team selective routing, principals, no-classification
paths and threshold fallback remain. No relation, index, trigger, writer or
backfill is added. The old invoker Flow list retains its original read/ACL/RLS behavior and gains
only inline invalid type/input guards;
frontend classification uses the additive catalog facade.

`api.hybrid_search_lifecyclemodels_filtered` adds state/team arguments with two
Model-only private invoker kernels. The facade runs as the existing NOBYPASSRLS
API executor with `row_security=on`; lexical, semantic and hydration reads all
retain the original Model OAuth and restrictive RLS gates. Foundation kernels
keep their existing principals and are not used as a bypass for Model. Edge
selects this facade
and forwards visibility context before selected-team model Hybrid adoption.
Legacy model wires keep their signatures. No service-role grant is added.

The two `*_filtered` display facades preserve manager-only candidates and
signed-in displayed-list admission. Classification runs before count/page. The
bounded selected page reads geographic code, actual reference year and subtype;
raw JSON, owner and team do not leave this DTO. Existing unfiltered facades and
bounded name hydration are unchanged. Mixed display classification requires a
selected kind.

Snapshot auto-enqueue terminal guard (Database #842): under the existing request advisory lock, the service facade reuses active work, returns `SNAPSHOT_BUILD_BLOCKED` for blockage, and returns `SNAPSHOT_BUILD_FAILED` for the latest same-actor/request failure or cancellation regardless of retryability. It never inserts a replacement draft for those outcomes. A partial snapshot-request history index bounds this lookup. Existing explicit service-only `private.worker_retry_job` recovery requeues the same canonical job; a changed build contract has a new request key. Live source edits do not implicitly clear a same-key failure. Successful previous jobs retain normal refresh behavior, since request keys do not bind mutable dataset content.

Database #846 adds `api.svc_lca_calculation_export(uuid,uuid,text,boolean)`: service-only, live manager authorization, completed package/result binding, server-resolved immutable Bundle, default Parquet and six allowed formats (extended with `matrix_report_xlsx` in Database #1089). The read mode never admits work. Explicit enqueue deduplicates all statuses under a request advisory lock; failures remain until explicit Worker retry. Worker job results provide lease-fenced export metadata independently of immutable package readiness. No numerical result or package is rewritten by export status transitions.

## Opaque calculation identities

`private.lca_calculation_contracts` stores exact Worker-authored descriptor bytes and SHA-256 identities. `private.lca_active_calculation_contract` holds the explicitly activated identity. The service-only private activation function uses a locked compare-and-set; application roles cannot mutate descriptors or activate identities. No algorithm version is selected by migrations or Worker startup. Worker owns descriptor semantics and the activation CLI; see its scope-closure contract for the rollout sequence.

New scope-closure execution fingerprints and ordinary snapshot-build queue keys include the active opaque identity independently of scanner and data-policy versions. Recorded actor/token retries return the original closure task even after activation; newly recorded tokens additionally reject a changed input payload. Existing immutable packages and historical task IDs stay readable. `api.svc_lca_snapshot_candidates` projects `calculationCurrent` and orders compatible candidates first so Edge can admit new compute without embedding algorithm knowledge. The unconfigured bootstrap preserves existing admission until explicit activation; after activation, a missing or different ready-snapshot identity is incompatible. Missing geography and factor coverage do not affect this contract.


## Ordinary LCA corrections by original identifier

For an authenticated lookup, `api.svc_lca_read_job_projection` and
`api.svc_lca_read_result_projection` first resolve the original request with the
existing owner and format checks. The two private readers use the same statement
snapshot as the correction check. Without a binding the response is unchanged.
A valid binding returns the complete replacement projection, including its own
job, snapshot, artifact and digest. Unscoped internal lookups retain the original
evidence. A denied lookup still conceals the result. A stale binding returns
`LCA_CORRECTION_STALE` without disclosing either artifact.

The historical correction cohort reserves 113 new snapshot namespaces and
40 new calculation bundle namespaces. A restrictive Storage policy denies
application roles access to those exact path segments, including when another
policy grants bucket-wide reads. It grants no privilege. The service verifies
the actor, original result, current replacement and object identity before
returning bytes. The two namespace families use snapshot and job identifiers,
respectively. Only SHA-256 digests of the reserved prefixes are stored in SQL.

The snapshot candidate reader omits those 113 snapshots from implicit lookup
before sorting and limiting. Explicit service lookup remains available.
Changing a calculation fingerprint or adding another result does not extend
the reserved set. The migration creates no object or binding.

The closed `private.lca_result_corrections` relation stores only the original
result and job identifiers, replacement result and reviewed pair digest. There
is no client or service registration RPC. A qualifying operation requires all
of the following evidence.

1. Independently reproduce the original and corrected calculation, verify the
   original source scope and ordered process and impact axes, and check both
   sets of artifact bytes. For all-unit results verify both calculation bundles,
   partitions and query indexes. SQL checks database bindings only. Retain the
   numerical proof, expected identities and recovery evidence locally.
2. Use distinct completed ordinary solves for the same user, scope, demand
   and solve settings. Require matching versioned evidence within each request,
   cache and result. A v1 job may acquire a v2 binding with identical demand.
   Both results must have explicit retention protection before registration.
   Certified snapshot builds, package results, publication and Study corrections
   remain on their own paths. Never copy new bytes onto an old artifact.
3. Freeze `private.lca_correction_pair_sha256(original_id, replacement_id)` as
   part of the independent verification. An authorized database owner may insert
   the exact reviewed pair, original canonical and legacy job IDs and expected
   digest in a read-committed transaction. Never derive approval from the live
   row during insertion. The guard serializes admissions, rejects overlap and
   checks the currently active replacement fingerprint. A conflict requires a
   fresh transaction and revalidation. The migration inserts no bindings.
4. Recheck the original authenticated job and result lookups, current query,
   downloads, cache and exports together. The binding changes neither cache
   keys nor the default snapshot selector. A later identity activation does
   not relabel old evidence. Loss of required pins, ready cache or query
   associations, or artifact drift blocks the redirected read.
5. Withdraw using an exact match on both result IDs, both original job IDs and
   the retained digest. Verify one removal and the original lookups before
   separately reviewing any retention changes. Keep both underlying artifacts
   and all job evidence. Replacements cannot be chained or retargeted in place.

## Final Result archive signing

Result-only Candidate membership distinguishes Process type from publication
role. `result_process` members alone define the Result roots and exact HDF5
coverage. Referenced `unit_process` members remain ordinary Process support in
the complete archive closure with exact version binding.
Release rejects unreferenced members during offline closure validation. Database
accepts only compact catalog v2 (schema, canonical index hash, count and members);
each member has kind, UUID, version, role and canonical content hash. It does not
receive or traverse dependency edges. Exact Result/query coverage, immutable
batch/file binding and current complete-publication checks govern download. The
full graph is neither uploaded nor persisted as a publication requirement. Old
unpublished graph payloads are rejected; no compatibility reader or data rewrite
is introduced. Support Process membership creates neither
a Result query row nor a canonical Process write.

Edge reuses existing server credentials for native single-object, 60-second Storage links after actor/current/complete-Candidate checks. Database continues to own the exact authorized descriptor; no custom signing role is needed. Migration `20261102091416` retires only the two #887 roles, their grants/memberships and five named Storage policies. Earlier migrations remain intact. There is no application data mutation or CASCADE; unexpected dependencies stop retirement.

## Review metadata admission

`contracts/review/metadata.v1.json` is the Database-owned review/compliance
projection of SDK0.5.0's TIDAS assets, with exact source hashes and only local
JSON Schema references. It is consumer admission policy, not a replacement
for the public specification. `private.review_guard_comment_metadata_v1` cleans
empty optional fields in Process/LifecycleModel Root comments and validates
approving opinions with pg_jsonschema0.3.3. Drafts/rejections stay incomplete
when necessary. `api.cmd_review_apply_mv_payload` validates normalized additions
before final writeback, including old submitted opinions. Existing business
rows are not backfilled, API/ACL identity and Root/Reference independence remain.

### Portal candidate hydration

Nonempty lexical reads with at most 2,048 matched version keys join each
forced-RLS Process or Flow projection directly before combining rows. Larger
match sets retain the existing bulk scan/semijoin. The switch selects a read
shape and never truncates the candidate set. Joining the protected UNION view can
leave candidate membership outside the relation scan, so the ranker and
filtered candidate reader use the existing relation primary keys directly.
Navigation counting reuses its complete materialized matched keys. For nonempty
or filtered reads, at most 2,048 keys drive exact membership primary-key reads;
broader matches retain the original branch semijoin. Query-free unfiltered
browsing retains the original branch counting and does not calculate unused
matched keys. No sorted key arrays, candidate/count cap, new projection or writer
is introduced. These reader changes preserve scope authorization, both-kind
totals, direct/subtree counts, ranking and public cursors.

Unfiltered empty-query relevance pages use the existing facet kind/id/version
index to select at most `limit + 1` visible keys before materialization. The scan
keeps RLS and the exact cursor predicate; common ordering, page rendering and
cursor encoding remain shared with the existing reader. Filtered browsing and
alternate sorts keep their prior kernels. No candidate cap applies to text
matching, navigation totals or facet counts.


### Portal reads by consumer demand

`api.portal_navigation_branches_v1` accepts the existing navigation V2 input and
returns `portal.public-navigation-branches.v1`: the same nodes, parent, ancestors,
kind, dimension and cursor without whole-request totals. Its shared private
navigation overload restricts matched keys to the requested kind and skips the
totals aggregate. Existing navigation V2 delegates with totals enabled and retains
its complete response and cursor binding.

`api.portal_catalog_totals_v1(p_allowed_brands text[])` returns
`portal.public-catalog-totals.v1`: exact public-version Process/Flow counts under
the existing forced-RLS deployment scope. It accepts no query, filter or navigation
arguments and never reads branch memberships. Counts include historical public
versions rather than latest datasets. Both additive APIs keep the existing
restricted executor, capability admission and eight-second timeout; no projection,
writer, persistent cache or index is added. Portal adoption belongs to its own
reviewed delivery and must follow deployed Database capability verification.

### Portal sitemap shard v3 `availableLocales` (Database #1034)

Migrations `20261129080500_prepare_portal_sitemap_locales.sql` (Phase A) and
`20261129080501_portal_sitemap_shard_v3_available_locales.sql` (Phase B) add
`available_locales text[] not null default '{}'::text[]` to
`private.display_sitemap_rows_v1`, validated by canonical CHECK constraint
`d1034_display_sitemap_rows_available_locales_chk`, and expose
`api.portal_sitemap_shard_v3(p_allowed_brands text[], p_shard_cursor text)`
returning `portal.public-sitemap-shard.v2`
(`contracts/portal/portal.public-sitemap-shard.v2.schema.json`).

`private.display_sitemap_locales_v1(p_card jsonb)` derives each row's
`availableLocales` synchronously inside `private.display_sync_sitemap_row_v1()`
from non-empty authored text in `card -> 'names'` and `card -> 'summary'` only
(excluding geography labels, classifications and contacts), normalizing primary
language subtags (`zh` -> `zh-CN`, `en` -> `en`, `de` -> `de`, `fr` -> `fr`)
into canonical order `["zh-CN", "en", "de", "fr"]` without fabricating
untranslated locales (datasets with no supported locale text store `[]`).
`api.portal_sitemap_shard_v3` (`statement_timeout=8s`) delegates to
`private.display_api_sitemap_shard_v2(p_shard_cursor text)`
(`statement_timeout=4s`, `work_mem=8MB`) under `portal_display_executor`
ownership, `PORTAL-CATALOG-01` capability admission, `anon`/`authenticated`
grants, forced-RLS deployment scope, and the 4,096-item / 2 MiB JSON budgets.
Retained `api.portal_sitemap_shard_v1`, `api.portal_sitemap_shard_v2`, and
`contracts/portal/portal.public-sitemap-shard.v1.schema.json` remain unchanged
so deployed `web-portal` strict Zod parsers continue operating cleanly during
rollout.


## Current Result library catalog

`api.qry_current_final_result_publication()` is an authenticated, stable read for ordinary users. It projects only `publicationId`, `releaseVersion` and `format` for the current public/global `final-result-pair.v2` publication with its final binding. Absence returns `{publication: null}`. It does not expose draft/control-plane state, hashes, storage locators or supporting datasets, and does not require the manager role or traverse dataset permissions. Download remains bound to the returned publication through `api.qry_final_result_download`; explicit publication identities are never silently substituted.

### Result library publication history

`api.qry_final_result_publication_history` returns public/global final-Result publications in `superseded` state, excluding the current head. Pages use descending `(published_at, id)` keysets, default 20 and maximum 50 rows. Each row exposes only publication identity, release version, publication date, status and available archive formats; withdrawn rows are excluded before pagination; their internal audit records remain intact. No dataset dependency or per-dataset permission scan runs.

`api.qry_final_result_download` accepts an omitted/null publication ID to resolve the current head once; an explicit ID resolves only that current or superseded publication. It returns the resolved identity for the caller to pin through signing. Missing or withdrawn versions never fall back to current. Complete sealed Candidate selection and registered archive requirements remain unchanged.

The existing manager unpublish command can also withdraw a superseded publication with a final-Result binding. It retains reason, audit and idempotency behavior, leaves the current head unchanged, and cannot resurrect withdrawn publications.
