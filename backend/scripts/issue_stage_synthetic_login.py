"""Issue a one-time credential for the pinned synthetic staging account.

Staging only (STAGE_SYNTHETIC_LOGIN_ENABLED=true). The account is taken from
STAGE_SYNTHETIC_LOGIN_USER_ID/PHONE; there is no account argument or user creation.
"""

from __future__ import annotations

from datetime import UTC, datetime, timedelta
import secrets
import sys

from app.core.config.settings import get_settings
from app.core.config.validation import validate_runtime_configuration
from app.core.security.tokens import hash_secret_value
from app.db.repositories.mobile_otp_challenge_repository import MobileOtpChallengeRepository
from app.db.repositories.mobile_user_repository import MobileUserRepository
from app.modules.mobile_auth.service import STAGE_SYNTHETIC_LOGIN_PURPOSE


def main() -> int:
    settings = get_settings()
    validate_runtime_configuration(settings)
    if not (settings.is_staging and settings.stage_synthetic_login_enabled):
        print(
            'STAGE_SYNTHETIC_LOGIN_ENABLED=true is required with APP_ENV=staging.',
            file=sys.stderr,
        )
        return 2

    if settings.stage_synthetic_device_required:
        print('Manual staging credential is disabled in device-only mode.', file=sys.stderr)
        return 2

    from app.core.database.session import SessionLocal

    phone = settings.stage_synthetic_login_phone.strip()
    now = datetime.now(UTC)
    credential = secrets.token_urlsafe(32)
    verification_id = f'stg_{secrets.token_hex(16)}'

    with SessionLocal() as session:
        user = MobileUserRepository(session).get_by_id(settings.stage_synthetic_login_user_id)
        if (
            user is None or not user.is_active or user.phone != phone
            or user.clerk_user_id is not None or user.email is not None
            or user.password_hash is not None or user.deleted_at is not None
            or user.deletion_requested_at is not None
        ):
            print('No active synthetic MobileUser exists for the pinned account.', file=sys.stderr)
            return 1
        challenge_repository = MobileOtpChallengeRepository(session)
        challenge_repository.invalidate_active_for_phone(
            phone,
            purpose=STAGE_SYNTHETIC_LOGIN_PURPOSE,
            consumed_at=now,
        )
        challenge_repository.create(
            verification_id=verification_id,
            phone=phone,
            purpose=STAGE_SYNTHETIC_LOGIN_PURPOSE,
            mobile_user_id=user.id,
            code_hash=hash_secret_value(
                credential,
                secret_key=settings.jwt_secret_key,
                purpose=STAGE_SYNTHETIC_LOGIN_PURPOSE,
            ),
            expires_at=now
            + timedelta(seconds=settings.stage_synthetic_login_credential_ttl_seconds),
            max_attempts=1,
        )
        session.commit()

    print(f'verification_id={verification_id}')
    print(f'credential={credential}')
    print(f'expires_in_seconds={settings.stage_synthetic_login_credential_ttl_seconds}')
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
