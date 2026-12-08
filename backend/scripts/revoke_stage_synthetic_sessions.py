"""Revoke every live session of the pinned synthetic staging account.

Staging only (STAGE_SYNTHETIC_LOGIN_ENABLED=true). Use together with clearing
STAGE_SYNTHETIC_LOGIN_DEVICE_KEY_SHA256 to fully withdraw a tester device:
the hash removal stops new "tester" sign-ins, this ends sessions already
issued (their next refresh returns 401 and the app signs out).
"""

from __future__ import annotations

from datetime import UTC, datetime
import sys

from app.core.config.settings import get_settings
from app.core.config.validation import validate_runtime_configuration
from app.db.models.mobile_session import MobileSession


def main() -> int:
    settings = get_settings()
    validate_runtime_configuration(settings)
    if not (settings.is_staging and settings.stage_synthetic_login_enabled):
        print(
            'STAGE_SYNTHETIC_LOGIN_ENABLED=true is required with APP_ENV=staging.',
            file=sys.stderr,
        )
        return 2

    from app.core.database.session import SessionLocal

    now = datetime.now(UTC)
    with SessionLocal() as session:
        revoked = (
            session.query(MobileSession)
            .filter(
                MobileSession.mobile_user_id == settings.stage_synthetic_login_user_id,
                MobileSession.revoked_at.is_(None),
            )
            .update({MobileSession.revoked_at: now}, synchronize_session=False)
        )
        session.commit()
    print(f'revoked_sessions={revoked}')
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
