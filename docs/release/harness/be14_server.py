"""DEV-ONLY harness for BE-14 (e58838dc). NO dependency overrides, NO response rewriting:
it only does what the repo's own rehearsal does - installs the in-process ProfileABinding
(APP_ENV=test only) - then serves the real app over loopback for the Flutter client."""
import os, sys
from pathlib import Path
from secrets import token_bytes

def main():
    root = Path(sys.argv[1]).resolve(strict=True)
    port = int(sys.argv[2])
    assert os.environ.get('APP_ENV') == 'test'
    assert '127.0.0.1' in os.environ['DATABASE_URL'] and '127.0.0.1' in os.environ['REDIS_URL']
    import uvicorn
    from app.core.config.settings import Settings, get_settings
    from app.core.database.session import engine
    from app.core.rate_limit.service import RateLimitService
    from app.main import app
    from app.modules.mobile_auth_v2.checkpoint_authority import BoundedCheckpointAuthority
    from app.modules.mobile_auth_v2.profile_a_credentials import ProfileACredentials
    from app.modules.mobile_auth_v2.profile_a_lease import VerifiedCohortTransition
    from app.modules.mobile_auth_v2.runtime_binding import ProfileABinding
    from app.tests.test_auth_v2_checkpoint_journal import create_rehearsal_journal
    settings = get_settings()
    assert settings.account_deletion_journal_path == str(root / 'delete.jsonl')
    assert not app.dependency_overrides
    authority = BoundedCheckpointAuthority(create_rehearsal_journal(root, resume=(root / 'fixture-instance').exists()))
    authority.warm_up()
    # DEV-ONLY outage switch: makes the REAL authority raise its own V2AuthorityUnavailable.
    from app.modules.mobile_auth_v2.checkpoint_authority import V2AuthorityUnavailable
    outage = {'on': False}
    _orig_read = authority._read_account
    def _read(uid):
        if outage['on']:
            raise V2AuthorityUnavailable('e2e outage switch')
        return _orig_read(uid)
    authority._read_account = _read
    from fastapi import Request
    @app.post('/__e2e/reset-limits')
    def _reset(request: Request):
        assert request.client.host == '127.0.0.1'
        import redis
        r = redis.Redis.from_url(os.environ['REDIS_URL'])
        n = 0
        for k in r.scan_iter('be14-flutter-e2e*'):
            r.delete(k); n += 1
        return {'cleared': n}
    @app.post('/__e2e/outage')
    def _outage(request: Request, on: int = 0):
        assert request.client.host == '127.0.0.1'
        outage['on'] = bool(on)
        return {'outage': outage['on']}
    def cohort():
        authority.check_ready()
        return VerifiedCohortTransition(None)
    limiter = RateLimitService(settings=Settings(app_env='staging', redis_url=os.environ['REDIS_URL'],
                                                 redis_key_prefix='be14-flutter-e2e'))
    # Persist the lookup key across restarts (a fresh key orphans every stored credential).
    kf = root / 'lookup.key'
    if kf.exists():
        key = kf.read_bytes()
    else:
        key = token_bytes(32)
        fd = os.open(kf, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
        with os.fdopen(fd, 'wb') as f: f.write(key)
    assert len(key) == 32
    app.state.profile_a_binding = ProfileABinding(
        ProfileACredentials(engine=engine, limiter=limiter, lookup_key=key, key_version=1,
                            consent_versions={'v1-e2e', 'v1-pending-legal'}),
        authority, cohort, registration=True, password_change=True, password_deletion=True)
    assert not app.dependency_overrides
    uvicorn.Server(uvicorn.Config(app, host='127.0.0.1', port=port, access_log=False,
                                  proxy_headers=False, log_level='warning')).run()

if __name__ == '__main__':
    main()
