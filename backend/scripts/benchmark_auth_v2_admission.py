"""Synthetic aggregate KDF benchmark across separate processes, no remote hosts."""
import multiprocessing as mp
import os
from pathlib import Path
import resource
import statistics
import sys
from time import monotonic
from uuid import uuid4

from sqlalchemy import create_engine
from sqlalchemy.engine import make_url

from app.core.config.settings import Settings
from app.core.exceptions.http import DomainHTTPException
from app.core.rate_limit.service import RateLimitService
from app.core.security.passwords import hash_password
from app.modules.mobile_auth_v2.admission import run_v2_kdf


def _worker(index, pg, redis, namespace, start, queue):
    engine = create_engine(pg)
    limiter = RateLimitService(settings=Settings(app_env='staging', redis_url=redis, redis_key_prefix=namespace))
    try:
        engine.connect().close()
        start.wait(timeout=12)
        ok, admitted_ms, denied, durations = 0, [], 0, []
        for round_number in range(6):
            start.wait(timeout=12)
            fingerprint = f'{index * 100 + round_number:064x}'
            t0 = monotonic()
            def work():
                start.wait(timeout=12)
                kdf_start = monotonic()
                result = hash_password('synthetic capacity probe')
                durations.append((monotonic() - kdf_start) * 1000)
                return result
            try:
                run_v2_kdf(engine, limiter, account_fingerprint=fingerprint,
                           client_fingerprint=fingerprint, work=work)
            except DomainHTTPException as exc:
                if exc.status_code != 429:
                    raise
                denied += 1
                start.wait(timeout=12)
            else:
                ok += 1
                admitted_ms.append((monotonic() - t0) * 1000)
        # ru_maxrss is bytes on Darwin, KiB on Linux.
        scale = 1024 * 1024 if sys.platform == 'darwin' else 1024
        queue.put((ok, denied, admitted_ms, durations, resource.getrusage(resource.RUSAGE_SELF).ru_maxrss / scale))
    finally:
        engine.dispose()


def main():
    pg = os.environ['AUTH_V2_DISPOSABLE_DATABASE_URL']
    redis = os.environ['AUTH_V2_DISPOSABLE_REDIS_URL']
    url = make_url(pg)
    assert url.database.startswith('auth_v2_ci_')
    host = Path(url.query['host'])
    assert host.parent == Path('/tmp') and host.name.startswith('auth-v2-pr1.')
    assert redis == f'unix://{host}/redis.sock'
    ctx = mp.get_context('spawn')
    workers = 4
    start = ctx.Barrier(workers)
    queue = ctx.Queue()
    prefix = f'auth-v2-benchmark:{uuid4().hex}'
    processes = [ctx.Process(target=_worker, args=(i, pg, redis, prefix, start, queue)) for i in range(workers)]
    for process in processes:
        process.start()
    try:
        reports = [queue.get(timeout=30) for _ in processes]
        for process in processes:
            process.join(10)
        assert all(process.exitcode == 0 for process in processes)
    finally:
        for process in processes:
            if process.is_alive():
                process.terminate()
                process.join()
    ok = sum(x[0] for x in reports)
    denied = sum(x[1] for x in reports)
    assert ok == denied == 12, (ok, denied)
    wall = [ms for x in reports for ms in x[2]]
    kdf = [ms for x in reports for ms in x[3]]
    print(f'BENCH workers={workers} admitted={ok} rejected_429={denied} '
          f'kdf_p50_ms={statistics.median(kdf):.1f} kdf_max_ms={max(kdf):.1f} '
          f'admitted_p50_ms={statistics.median(wall):.1f} '
          f'sum_worker_peak_rss_mib={sum(x[4] for x in reports):.1f}')


if __name__ == '__main__':
    main()
