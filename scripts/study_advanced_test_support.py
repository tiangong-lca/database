"""Database #909 exact owned-project utilities; no reset/creation on import."""
from _study_test_support import (
    ROOT,
    STUDY,
    build_command,
    build_request,
    claim,
    expand,
    json_lines,
    quote,
    run_sql,
    sql_json,
    verify_owned_project,
)

CONTAINER = 'supabase_db_study909'


def command(application='study909-control'):
    return build_command(CONTAINER, application)


def sql(statement, timeout=60):
    return run_sql(CONTAINER, 'study909', statement, timeout=timeout)


def verify_owned(workdir):
    return verify_owned_project(
        workdir,
        project='study909',
        issue='database#909',
        port=56822,
        container=CONTAINER,
    )


def request(operation, fields=None, key='request'):
    return build_request('lca.study-api.v5', operation, fields=fields, key=key)
