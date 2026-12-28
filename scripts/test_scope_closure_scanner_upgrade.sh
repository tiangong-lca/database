#!/usr/bin/env bash
# Database #834: a bounded, real canonical-base R4 -> R5 migration regression.
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$repo_root"

if [[ "${1:-}" == "--help" ]]; then
  echo "CI-only: requires the matching GitHub-hosted workspace, local Docker and SCOPE_CLOSURE_UPGRADE_ALLOW_RESET=isolated."
  exit 0
fi
if [[ "${SCOPE_CLOSURE_UPGRADE_ALLOW_RESET:-}" != "isolated" ]]; then
  echo "Refusing local reset without SCOPE_CLOSURE_UPGRADE_ALLOW_RESET=isolated." >&2
  exit 2
fi
if [[ "${GITHUB_ACTIONS:-}" != "true" || "${GITHUB_WORKSPACE:-}" != "$repo_root" || ( "${RUNNER_ENVIRONMENT:-}" != "github-hosted" && ! ( "${RUNNER_ENVIRONMENT:-}" == "self-hosted" && "${RUNNER_NAME:-}" == tglkvm-* ) ) ]]; then
  echo "Refusing reset outside a matching ephemeral CI workspace." >&2
  exit 2
fi
if [[ -n "${DOCKER_HOST:-}" || -n "${DOCKER_CONTEXT:-}" ]]; then
  echo "Refusing overridden Docker target." >&2
  exit 2
fi
docker_endpoint="$(docker context inspect --format '{{.Endpoints.docker.Host}}')"
if [[ "$docker_endpoint" != unix://* ]]; then
  echo "Refusing non-local Docker context." >&2
  exit 2
fi

fixture="$(mktemp "$repo_root/supabase/tests/upgrade/scanner-r5-upgrade-XXXXXX.sql")"
canonical="$(mktemp -d)"
trap 'rm -f "$fixture"; rm -rf -- "$canonical"' EXIT

python3 -B scripts/test_verify_upgrade_prefix.py
python3 -B - "$fixture" "$canonical" <<'PY'
import hashlib
from pathlib import Path
from scripts.verify_upgrade_prefix import verify_prefix
import sys

base = "03939b8880f983d494406f0e10b213081b9f900a"
base_version = "20261011151720"
migration = Path("supabase/migrations/20261012082933_advance_scope_closure_lcia_metadata_scanner_revision.sql")
source = Path("supabase/tests/20260722_scope_closure_release_binding_e2e.sql")
verify_prefix(base, base_version, Path(sys.argv[2]))
body = source.read_text()
start = "-- SCANNER_R5_MIGRATION_BEGIN"
end = "-- SCANNER_R5_MIGRATION_END"
if body.count(start) != 1 or body.count(end) != 1:
    raise SystemExit("Expected one explicit scanner migration injection boundary")
before, rest = body.split(start)
_, after = rest.split(end)
sql = migration.read_text()
checks = """
select is((select expected_validator_scanner_fingerprint from private.lcia_scope_closure_config where singleton),
  'scope-closure-validator-scanner.v1+cutoff-readiness-r5', 'actual migration activates R5');
select is((select to_jsonb(c) - 'expected_validator_scanner_fingerprint' - 'updated_at'
           from private.lcia_scope_closure_config c where singleton),
          (select body from scanner_upgrade_config_before),
          'actual migration preserves every other configuration field');
"""
rendered = (
    "\\set scope_closure_initial_scanner 'scope-closure-validator-scanner.v1+cutoff-readiness-r4'\n"
    + before
    + "create temporary table scanner_upgrade_config_before as select to_jsonb(c) - 'expected_validator_scanner_fingerprint' - 'updated_at' as body from private.lcia_scope_closure_config c where singleton;\n"
    + sql + checks + sql + checks + after
)
Path(sys.argv[1]).write_text(rendered)
print(f"Canonical base: {base}; migration SHA256: {hashlib.sha256(sql.encode()).hexdigest()}; two actual SQL applications in rollback fixture")
PY

supabase db reset --local --version 20261011151720 --no-seed --workdir "$canonical"
# pg_prove, used by the existing Supabase runner, fails on not-ok TAP results as
# well as SQL errors. The shared fixture verifies populated R4 rows are intact.
supabase test db "$fixture"
# The bounded proof above ran only the R5 migration against canonical R4.
# Restore the normal checkout state for subsequent CI suites; later migrations
# cannot affect what the preceding upgrade assertions proved.
supabase migration up --local
