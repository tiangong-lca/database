"""Test the correction reader probe on an isolated, empty pre-migration database."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import subprocess

ROOT = Path(__file__).resolve().parents[1]
PROBE = ROOT / "scripts/check_correction_readers.sql"
MIGRATION = ROOT / "supabase/migrations/20261214070500_lca_result_corrections.sql"


def fixture_sql():
    # The wrapper requires a fresh read-only session. Run the same catalog
    # block inside a transaction that can also hold uncommitted role fixtures.
    blocks = re.findall(r"do \$check\$.*?\$check\$;", PROBE.read_text(), re.S)
    source = MIGRATION.read_text()
    if hashlib.sha256(source.encode()).hexdigest() != "2248016bf30021a0d18dee7a371a88c4fee35786e293bd12e4bbde924faef8ab":
        raise ValueError("Check the reviewed creation and revocation list before changing the migration pin")
    prefix = source.split("-- The caller must verify", 1)
    if len(blocks) != 1 or len(prefix) != 2 or prefix[0].count("private.lca_result_corrections") != 3:
        raise ValueError("Review changed probe or migration before testing")
    return f"""
begin;
set local lock_timeout = '2s';
set local statement_timeout = '15s';
set local search_path = pg_catalog;
do $scope$
begin
  if to_regclass('private.lca_result_corrections') is not null
     or exists (select from auth.users) or exists (select from public.processes)
     or current_user <> 'supabase_admin' or current_setting('server_version_num')::int < 160000 then
    raise exception 'Requires a disposable empty predecessor';
  end if;
end;
$scope$;
create role correction_test_reader nologin bypassrls;
create role correction_test_group nologin;
create role correction_test_parent nologin;
set local correction_check.creator = 'postgres';
set local correction_check.reader = 'correction_test_reader';
set local correction_check.phase = 'before';
create function pg_temp.expect_reader(expected text) returns void language plpgsql as $fixture$
declare
  problem text;
begin
  begin
    execute $probe$ {blocks[0]} $probe$;
  exception when others then
    problem := sqlerrm;
  end;
  if (expected is null) <> (problem is null) or position(expected in problem) = 0 then
    raise exception 'Expected %, got %', expected, problem;
  end if;
end;
$fixture$;

select pg_temp.expect_reader(null);
select pg_temp.expect_reader(null);
set local correction_check.reader = 'correction_test_absent';
select pg_temp.expect_reader('invalid creator');
set local correction_check.reader = 'anon';
select pg_temp.expect_reader('invalid creator');
set local correction_check.reader = 'correction_test_reader';
set local correction_check.creator = 'correction_test_absent';
select pg_temp.expect_reader('invalid creator');
set local correction_check.creator = 'postgres';
set local correction_check.phase = 'after';
select pg_temp.expect_reader('Missing correction table');
set local correction_check.phase = 'before';
savepoint rollout;
update private.portal_display_rollout set mode = 'unavailable';
select pg_temp.expect_reader('Portal display rollout');
rollback to rollout;
delete from private.portal_display_rollout;
select pg_temp.expect_reader('Portal display rollout');
rollback to rollout;
set local correction_check.phase = 'invalid';
select pg_temp.expect_reader('Expected phase');
set local correction_check.phase = 'before';
set local correction_check.reader = 'supabase_admin';
select pg_temp.expect_reader('Correction reader exposure');
set local correction_check.reader = 'correction_test_reader';

alter default privileges for role postgres grant select on tables to public, service_role;
select pg_temp.expect_reader(null);
alter default privileges for role postgres grant select on tables to correction_test_group;
grant correction_test_group to correction_test_parent with inherit true, set false;
grant correction_test_parent to correction_test_reader with inherit false, set false;
select pg_temp.expect_reader(null);
grant correction_test_parent to correction_test_reader with inherit false, set true;
select pg_temp.expect_reader('SET path=t');
grant correction_test_parent to correction_test_reader with inherit true, set false;
select pg_temp.expect_reader('global default=t');
alter default privileges for role postgres revoke select on tables from correction_test_group;
grant pg_read_all_data to correction_test_group with inherit true, set false;
select pg_temp.expect_reader('read_all=t');
revoke pg_read_all_data from correction_test_group;
alter default privileges for role postgres in schema private grant select on tables to correction_test_reader;
select pg_temp.expect_reader('schema default=t');

set local role postgres;
{prefix[0]}
reset role;
select pg_temp.expect_reader('already exists');
set local correction_check.phase = 'after';
select pg_temp.expect_reader('direct grant=t');
set local correction_check.creator = 'supabase_admin';
select pg_temp.expect_reader('unexpected owner');
set local correction_check.creator = 'postgres';
revoke select on private.lca_result_corrections from correction_test_reader;
select pg_temp.expect_reader(null);
grant select(original_id) on private.lca_result_corrections to correction_test_group;
select pg_temp.expect_reader('column only=t');
revoke select(original_id) on private.lca_result_corrections from correction_test_group;
grant select on private.lca_result_corrections to correction_test_group;
select pg_temp.expect_reader('direct grant=f');
revoke select on private.lca_result_corrections from correction_test_group;
grant pg_read_all_data to correction_test_reader;
select pg_temp.expect_reader('read_all=t');
revoke pg_read_all_data from correction_test_reader;
alter table private.lca_result_corrections disable row level security;
select pg_temp.expect_reader('row security');
alter table private.lca_result_corrections enable row level security;
create policy fixture on private.lca_result_corrections using (false);
select pg_temp.expect_reader('policy');
drop policy fixture on private.lca_result_corrections;
select pg_temp.expect_reader(null);
select private.portal_display_assert_contract_v1();
rollback;
select to_regrole('correction_test_reader') is null
   and to_regrole('correction_test_group') is null
   and to_regrole('correction_test_parent') is null
   and to_regclass('private.lca_result_corrections') is null;
"""


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--local-container", required=True)
    args = parser.parse_args()
    cid = args.local_container
    if not re.fullmatch(r"[a-f0-9]{64}", cid):
        parser.error("requires a full task-owned container ID")
    # Inspect only isolation metadata. Never request the container environment.
    fields = ['.Id', '.HostConfig.Tmpfs', '.HostConfig.PortBindings',
              '.NetworkSettings.Networks', '.Mounts',
              'index .Config.Labels "io.tiangong.workspace.classification"']
    fmt = "\n".join("{{json (" + field + ")}}" for field in fields)
    facts = subprocess.check_output(["docker", "inspect", "--format", fmt, cid], text=True, timeout=15)
    identity, tmpfs, ports, networks, mounts, kind = map(json.loads, facts.splitlines())
    if (identity != cid or kind != "disposable-test" or ports or len(networks) != 1
            or "/var/lib/postgresql/data" not in (tmpfs or {}) or any(m["RW"] for m in mounts)):
        parser.error("requires one isolated disposable test database with tmpfs data")
    net = next(iter(networks.values()))["NetworkID"]
    members = subprocess.check_output(
        ["docker", "network", "inspect", "--format", '{{.Internal}} {{range $id, $c := .Containers}}{{$id}} {{end}}', net], text=True, timeout=15)
    if members.split() != ["true", cid]:
        parser.error("requires an internal network")
    cmd = ["docker", "exec", "-i", cid, "psql", "-XqAt", "-h", "127.0.0.1",
           "-U", "supabase_admin", "-d", "postgres", "-v", "ON_ERROR_STOP=1"]
    result = subprocess.run(cmd, input=fixture_sql(), text=True, timeout=60, capture_output=True)
    if result.returncode or result.stdout.strip() != "t":
        raise SystemExit("Correction reader regression or fixture rollback failed")
    print("Correction reader tests passed, synthetic roles and table rolled back")


if __name__ == "__main__":
    main()
