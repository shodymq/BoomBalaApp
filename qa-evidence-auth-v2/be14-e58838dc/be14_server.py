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
    authority = BoundedCheckpointAuthority(create_rehearsal_journal(root))
    authority.warm_up()
    def cohort():
        authority.check_ready()
        return VerifiedCohortTransition(None)
    limiter = RateLimitService(settings=Settings(app_env='staging', redis_url=os.environ['REDIS_URL'],
                                                 redis_key_prefix='be14-flutter-e2e'))
    key = token_bytes(32)
    app.state.profile_a_binding = ProfileABinding(
        ProfileACredentials(engine=engine, limiter=limiter, lookup_key=key, key_version=1,
                            consent_versions={'v1-e2e', 'v1-pending-legal'}),
        authority, cohort, registration=True, password_change=True, password_deletion=True)
    assert not app.dependency_overrides
    uvicorn.Server(uvicorn.Config(app, host='127.0.0.1', port=port, access_log=False,
                                  proxy_headers=False, log_level='warning')).run()

if __name__ == '__main__':
    main()
