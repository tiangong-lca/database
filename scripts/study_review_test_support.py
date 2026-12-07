"""Database #906 exact owned-project proof utilities; no reset/drop on import."""
import select
import subprocess
import time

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
    sql_json as _sql_json,
    verify_owned_project,
)

CONTAINER = 'supabase_db_study906'
REPORT = '90600000-0000-4000-8000-000000000002'


def sql_json(value):
    return _sql_json(value, ensure_ascii=True)


def command(application='study906-control'):
    return build_command(CONTAINER, application)


def sql(statement, timeout=60):
    return run_sql(CONTAINER, 'study906', statement, timeout=timeout)


def verify_owned(workdir):
    return verify_owned_project(
        workdir,
        project='study906',
        issue='database#906',
        port=56622,
        container=CONTAINER,
    )


def request(operation, fields=None, key='request'):
    return build_request('lca.study-api.v4', operation, fields=fields, key=key)


def call(req, write=True):
    return 'select api.' + ('cmd' if write else 'qry') + '_study_review_v1(' + sql_json(req) + ');'


def invoke(statement, actor=1, client=None, service=False):
    return json_lines(sql('begin;' + claim(actor, client, service) + statement + 'commit;'))[0]


def wait_for(condition, description):
    deadline = time.monotonic() + 12
    while time.monotonic() < deadline:
        if condition():
            return
        time.sleep(.05)
    raise AssertionError('did not observe ' + description)


def race(name, first, second, first_claim=None, second_claim=None, second_wait=True):
    lock = 9062180
    barrier = subprocess.Popen(
        command('study906-barrier'),
        stdin=subprocess.PIPE,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
        bufsize=1,
    )
    writers = []
    try:
        barrier.stdin.write(
            "begin;set local idle_in_transaction_session_timeout='25s';"
            "select 'held' from pg_advisory_xact_lock(%d);\n" % lock
        )
        barrier.stdin.flush()
        deadline = time.monotonic() + 10
        while time.monotonic() < deadline:
            if select.select([barrier.stdout], [], [], .2)[0] and barrier.stdout.readline().strip() == 'held':
                break
        else:
            raise AssertionError('barrier unavailable')
        a = subprocess.Popen(
            command('study906-writer-a'),
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
        )
        writers.append(a)
        a.stdin.write(
            "begin;set local statement_timeout='20s';"
            + (first_claim or claim())
            + first
            + 'select pg_advisory_xact_lock(%d);commit;\n' % lock
        )
        a.stdin.close()
        a.stdin = None
        wait_for(
            lambda: sql(
                "select exists(select 1 from pg_stat_activity "
                "where application_name='study906-writer-a' and wait_event='advisory');"
            ) == 't',
            'first transaction at domain-lock barrier',
        )
        b = subprocess.Popen(
            command('study906-writer-b'),
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
        )
        writers.append(b)
        b.stdin.write(
            "begin;set local statement_timeout='20s';"
            + (second_claim or claim())
            + second
            + 'commit;\n'
        )
        b.stdin.close()
        b.stdin = None
        if second_wait:
            wait_for(
                lambda: sql(
                    "select exists(select 1 from pg_stat_activity "
                    "where application_name='study906-writer-b' "
                    "and wait_event_type='Lock' and wait_event in('transactionid','tuple'));"
                ) == 't',
                'second transaction waiting on actual row lock',
            )
        else:
            wait_for(lambda: b.poll() is not None, 'nonblocking source fence rejection')
        barrier.stdin.write('commit;\n\\q\n')
        barrier.stdin.flush()
        barrier.communicate(timeout=10)
        one, err1 = a.communicate(timeout=12)
        two, err2 = b.communicate(timeout=12)
        assert a.returncode == b.returncode == 0, (err1, err2)
        return {
            'name': name,
            'first': json_lines(one)[0],
            'second': json_lines(two)[0],
            'observedFirstAdvisoryWait': True,
            'observedSecondRowWait': second_wait,
        }
    finally:
        for p in [barrier, *writers]:
            if p.poll() is None:
                p.kill()
                p.communicate(timeout=5)
