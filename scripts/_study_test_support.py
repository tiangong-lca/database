"""Shared owned-project utilities for Study P3/P4/method proof helpers."""
from __future__ import annotations

import json
from pathlib import Path
import subprocess

from prepare_study_runtime_project import settings

ROOT = Path(__file__).resolve().parents[1]
STUDY = '89400000-0000-4000-8000-000000000010'


def quote(value: str) -> str:
    return "'" + value.replace("'", "''") + "'"


def sql_json(value, *, ensure_ascii: bool = False) -> str:
    return quote(json.dumps(value, separators=(',', ':'), ensure_ascii=ensure_ascii)) + '::jsonb'


def build_command(container: str, application: str) -> list[str]:
    return [
        'docker', 'exec', '-i', '-e', 'PGAPPNAME=' + application, container,
        'psql', '-X', '-qAt', '-U', 'postgres', '-d', 'postgres', '-v', 'ON_ERROR_STOP=1',
    ]


def run_sql(container: str, project: str, statement: str, *, timeout: int = 60) -> str:
    result = subprocess.run(
        build_command(container, f'{project}-control'),
        input=statement,
        text=True,
        capture_output=True,
        timeout=timeout,
    )
    if result.returncode:
        raise RuntimeError(f'owned {project} SQL failed: ' + result.stderr[-2000:])
    return result.stdout.strip()


def json_lines(output: str) -> list[dict]:
    return [json.loads(line) for line in output.splitlines() if line.startswith('{')]


def expand(path: Path) -> str:
    return '\n'.join(
        expand(path.parent / line[4:].strip()) if line.startswith('\\ir ') else line
        for line in path.read_text().splitlines()
    )


def verify_owned_project(
    workdir: Path,
    *,
    project: str,
    issue: str,
    port: int,
    container: str,
) -> dict:
    workdir = workdir.resolve()
    receipt = json.loads((workdir / 'ownership.json').read_text())
    assert receipt['project'] == project and receipt['issue'] == issue
    assert Path(receipt['destination']).resolve() == workdir and receipt['sharedProjectTouched'] is False
    config = (workdir / 'supabase/config.toml').read_text()
    assert settings(config) == (project, port, 17) and '\n[remotes.' not in config
    info = json.loads(subprocess.check_output(['docker', 'inspect', container], text=True))[0]
    assert info['Config']['Labels']['com.supabase.cli.project'] == project
    assert {x['HostPort'] for x in info['HostConfig']['PortBindings']['5432/tcp']} == {str(port)}
    assert run_sql(container, project, "select current_setting('server_version_num')::integer/10000;") == '17'
    return receipt


def claim(actor: int | None = 1, client: str | None = None, service: bool = False) -> str:
    claims: dict[str, str] = {'role': 'service_role' if service else 'authenticated'}
    if actor is not None and not service:
        claims['sub'] = '89400000-0000-4000-8000-' + str(actor).zfill(12)
    if client:
        claims['client_id'] = client
    return "select set_config('request.jwt.claims'," + quote(json.dumps(claims)) + ",true) is not null;"


def build_request(
    schema_version: str,
    operation: str,
    fields: dict | None = None,
    key: str = 'request',
) -> dict:
    return {'schemaVersion': schema_version, 'requestId': key, 'operation': operation, **(fields or {})}
