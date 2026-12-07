"""Database #912 exact owned-project utilities; no reset/creation on import."""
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

CONTAINER = 'supabase_db_study912'


def command(application='study912-control'):
    return build_command(CONTAINER, application)


def sql(statement, timeout=60):
    return run_sql(CONTAINER, 'study912', statement, timeout=timeout)


def verify_owned(workdir):
    return verify_owned_project(
        workdir,
        project='study912',
        issue='database#912',
        port=56922,
        container=CONTAINER,
    )


def request(operation, fields=None, key='request'):
    return build_request('lca.study-api.v6', operation, fields=fields, key=key)
