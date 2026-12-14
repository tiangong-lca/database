---
title: Console Maintenance Audit Identity Contract
docType: contract
scope: repo
status: active
authoritative: true
owner: database-engine
language: en
whenToUse:
  - defining bounded Console metadata maintenance with a direct database connection
  - reviewing maintenance principal registration or an automated correction receipt
whenToUpdate:
  - when the three maintenance audit commands, identity fields or replay rules change
  - when an existing audit consumer changes command or actor interpretation
checkPaths:
  - docs/agents/console-maintenance-audit-contract.md
  - supabase/tests/20261214_console_maintenance_audit.sql
  - .github/workflows/supabase-dev.yml
  - supabase/workspace/schemas/private/tables/command_audit_log/**
lastReviewedAt: 2026-12-14
lastReviewedCommit: 8df2fd427f71c6b58bb558298c8f2605c798d8da
lastReviewedNote: "Database #1050 specifies a distinct prospective rule for append-only bilingual Flow qualifiers. Database #1048 defines three maintenance-only audit command meanings and a synthetic transaction proof. Existing commands, permissions, schema and deployment authority remain unchanged."
related:
  - ../../AGENTS.md
  - ./repo-validation.md
  - ./repo-architecture.md
---

The existing Console controlled SQL channel may record bounded metadata corrections using the actual database execution principal. This document defines its audit data format. It adds no installed function, schema object, login, role grant or operation permission. The executing Console workflow remains responsible for its supported transport, authorization, frozen inputs, validation and per-row acceptance.

## Command meanings

Only the following three command names interpret `private.command_audit_log.actor_user_id` as a registered database-principal key.

| Command | record_type | Target |
| --- | --- | --- |
| `console_maintenance_principal_v1` | `principal` | All three target columns are SQL NULL. |
| `console_maintenance_apply_v1` | `apply` | An exact ordinary `processes` identity and version. |
| `console_maintenance_compensate_v1` | `compensate` | The exact Process affected by an earlier apply. |

All original commands retain their Auth-user interpretation. Maintenance records cannot serve as review, alias, publication, derivative completion or other existing command receipts. Readers must match their complete command name before interpreting actor or payload fields. The Final Result service runtime continues to use its dedicated immutable revision history.

All three payloads use `schema = console-maintenance-audit.v1`, `actor_kind = database_principal`, an explicitly JSON-null `auth_user_id`, and `human_review_claimed = false`. The four flags are mandatory and immutable. They carry the same `identity` object.

| identity field | Source |
| --- | --- |
| `database_name` | Server-observed `current_database()` |
| `database_oid` | The current database's `pg_database.oid` |
| `session_role_name` | Server-observed `session_user` |
| `session_role_oid` | That name's current `pg_roles.oid` |
| `effective_role_name` | Server-observed `current_user` in the maintenance transaction |
| `effective_role_oid` | That name's current `pg_roles.oid` |
| `environment_sha256` | SHA-256 of canonical frozen `grant.target`, independently qualified by the connection transport |

Names and OIDs use their exact observed values. An OID is stored as a JSON integer. Database name and OID alone do not distinguish cloned or separate hosted projects. The verified environment binding must include the supported transport's exact target. The payload contains no password, token, DSN, signed URL or raw user result.

## Registration

The direct session must have no Auth user, no active role switch and no JWT or HTTP request context. Reject a nonempty `request.jwt.claims`, `request.jwt.claim.sub`, `request.jwt.claim.role`, `request.jwt.claims.sub`, `request.headers`, `request.method` or `request.path`. Reject non-NULL `auth.uid()` and a `role` setting other than its native `none` value. A malformed setting also refuses registration. Existing database privileges authenticate the actual session. A shared maintenance role is recorded as shared and cannot be described as a distinct Agent login.

The server generates a fresh registry key using `gen_random_uuid()`. A request cannot supply that key. The key must differ from every current Auth user and each protected target's owner or designated editor. Registration stores the observed identity and `registration_authorization_sha256`, the digest of the independently verified authority for the initial registration. It never creates an Auth account or a permission.

Serialize registration by the exact identity and environment. On an existing registration, require one complete, well-formed binding and return its unchanged audit row. Preserve the original registration authority. Conflicting, duplicate, malformed or colliding registrations refuse the operation. Return the real audit-row bigint as `principal_record_id` and compute `principal_sha256` as `encode(sha256(convert_to(registry.payload::text, 'UTF8')), 'hex')` inside PostgreSQL. It covers the stored JSONB representation. No cross-language JSON hash equivalence is assumed.

## Apply and compensate

An execution request references `principal_record_id` and `principal_sha256`. Resolve `actor_user_id` from that exact registration row. Do not accept a replacement actor UUID. Lock and revalidate the registration, command, NULL target, flags, complete identity, payload hash and collision checks in the actual write transaction. The environment, database, role or role-OID drift stops execution before a data change. A matching registry entry establishes attribution only. Each action still needs its own valid grant, machine decision, input and validation evidence.

Each action records `batch_id`, `decision_id`, `rule_id`, `before_sha256`, `after_sha256`, `evidence_sha256`, `authorization_sha256`, `grant_sha256`, `inputs_sha256`, `manifest_sha256` and `runtime_policy_sha256`. Digests use 64 lowercase hexadecimal characters. The payload also stores the principal reference, principal hash, identity and mandatory flags. Machine-rule acceptance leaves all human-verdict fields pending. The data author, decision authority and database executor remain separately attributable.

Console owns the executable predicates. Its current contract must exclude Worldsteel and affected references, models, frozen results, other owners' drafts and every state-20 record. It must preserve amounts, directions, units, references, versions, state and ownership. The existing controlled-write setting, triggers, per-row audit, locks, source closure and independent readback remain applicable. The complete transaction allows at most 25 target entities.

A replay key binds command, principal registration, batch and decision to the exact target, evidence and before/after digests. Lock that key and all source and target rows in a deterministic order. An exact completed replay returns the original receipt only after independent current-content verification. Different evidence or target data under the same key refuses the whole transaction. A missing response requires readback before any retry.

Compensation is a new audited action with its own current authority and `compensates_audit_id`. It may restore a preimage only when the same target still equals the original apply postimage. It retains the original apply record. Intervening content, identity or authority changes stop compensation. Never delete audit events to represent rollback. A database transaction that fails before commit leaves neither a target change nor an inserted audit row. Identity-sequence gaps can remain.

## Process metadata rules

The existing rules remove an exactly empty mathematicalRelations structure without variable use or add a missing Chinese reference name from an exact public Flow version while preserving the existing English. The missing-language rule requires the complete English name and a unique Chinese name. It cannot replace a populated label.

The separate prospective rule `complete_bilingual_flow_qualifiers_v1` permits only the addition of omitted suffixes to an existing bilingual pair on an independent, quality-verified public Process. It requires a new grant and decision for this rule under the registered database-principal path. Preserve every prior receipt, including any withdrawal. Reject a withdrawn or disputed source, any active review or release binding, and any uncertainty about the support graph or exclusions.

1. Bind the Process UUID and version, unique exchange internal ID and array position, reference UUID and version, original localized entries in order, and source and target document digests in the evidence covered by the action. Every selected exchange must have exactly one English and one Chinese entry. No other languages or missing entries are eligible.
2. Require one exact public Flow revision with complete, unambiguous bilingual evidence. Use the SDK `tidas.process-flow-reference-name.v1` profile on `flowInformation.dataSetInformation.name`. It composes `baseName`, `treatmentStandardsRoutes`, `mixAndLocationTypes` and the name's `flowProperties` in order. The dataset's separate property, quantity and unit records provide no name segments.
3. Each original text must already equal its own canonical basic name byte for byte. Both full names must extend these unchanged prefixes with a semicolon, a space and a nonempty suffix. Keep the stored prefixes, positions, language order, keys and all unrelated values intact. Reject a partial translation, duplicate, alternate wording, normalization-only match or length violation. No fallback across versions, synonyms or languages.
4. Replay the exact set of selected exchanges. Require a complete successful full-document validation, including every exchange against its exact Flow, both schema profiles and separate authoritative verification of any references omitted by the offline validator. An unresolved reference, truncated report without complete evidence or unrelated validation failure blocks the action. Verify derived data and reversal independently. Matching strings alone do not establish scientific correctness.

| Example | Disposition |
| --- | --- |
| Both entries equal the exact basic names. The verified full names append corresponding treatment qualifiers. All other checks pass. | Eligible for a new scoped qualifier decision. |
| Only English exists or one language already contains a qualifier. | Reject this rule. Do not substitute a missing-language grant. |
| A second reference is unresolved, the commissioner is missing or the source has a disputed translation. | Hold the Process even when the selected names would pass. |
| The original apply completed and a later edit changed one field. | Reject compensation against the stale postimage. Preserve both events. |

## Public catalog safety

This path uses an existing native session. Registration, execution and compensation must never provision a role, grant privileges, change role membership or adjust default privileges. Even an additional read grant on a protected relation can change the Portal display identity. Keep the original display manifest and its assertions intact.

Before applying or compensating changes in an environment with an active display rollout, verify that the live display identity matches the approved manifest. Recheck the assertion and the unchanged manifest before commit. A mismatch must abort the transaction. Independently verify catalog availability after commit. The temporary synthetic tests below do not authorize a privilege change or prove that the deployed catalog is healthy.

## Verification and adoption

`supabase/tests/20261214_console_maintenance_audit.sql` uses temporary reference routines, synthetic Process values and rollback-scoped entries in the existing audit table. It exercises real PostgreSQL UUID generation, JSON nulls, identity and payload binding, replay, command isolation, drift, compensation and atomic rollback. The temporary routines install no production entrypoint and do not prove that a Console implementation follows the contract.

Operational adoption also needs the exact external Console producer tests, actual transport/role and source-schema readback, Dev forward and compensation evidence, frozen scope, semantic validation and an independently checked pilot. Registration does not waive those checks. Production data authority and production program deployment remain separate facts. The authorizations for the current task are recorded in its coordination Issue.
