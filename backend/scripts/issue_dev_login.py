"""Issue a one-time local development login credential for an existing user."""

from __future__ import annotations

from datetime import UTC, datetime, timedelta
import argparse
import secrets
import sys

from app.core.config.settings import get_settings
from app.core.config.validation import validate_runtime_configuration
from app.core.security.tokens import hash_secret_value
from app.db.repositories.mobile_otp_challenge_repository import MobileOtpChallengeRepository
from app.db.repositories.mobile_user_repository import MobileUserRepository
from app.modules.mobile_auth.service import DEV_LOGIN_PURPOSE, MobileAuthService


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--phone', required=True, help='Existing MobileUser phone number')
    parser.add_argument(
        '--create-synthetic',
        action='store_true',
        help='Create an active synthetic test user for this phone if none exists '
        '(development, test and staging only; never production).',
    )
    args = parser.parse_args()

    settings = get_settings()
    validate_runtime_configuration(settings)
    if not settings.dev_login_environment_allowed or not settings.dev_login_enabled:
        print('DEV_LOGIN_ENABLED must be true in development, test or staging.', file=sys.stderr)
        return 2

    from app.core.database.session import SessionLocal

    phone = MobileAuthService.normalize_phone(args.phone)
    now = datetime.now(UTC)
    credential = secrets.token_urlsafe(32)
    verification_id = f'dev_{secrets.token_hex(16)}'

    with SessionLocal() as session:
        user_repository = MobileUserRepository(session)
        user = user_repository.find_by_phone(phone)
        if user is None and args.create_synthetic:
            user = user_repository.create(
                phone=phone,
                first_name='Synthetic',
                last_name='Tester',
                commit=False,
            )
            session.flush()
        if user is None or not user.is_active:
            print('No active MobileUser exists for this phone.', file=sys.stderr)
            return 1
        challenge_repository = MobileOtpChallengeRepository(session)
        challenge_repository.invalidate_active_for_phone(
            phone,
            purpose=DEV_LOGIN_PURPOSE,
            consumed_at=now,
        )
        challenge_repository.create(
            verification_id=verification_id,
            phone=phone,
            purpose=DEV_LOGIN_PURPOSE,
            mobile_user_id=user.id,
            code_hash=hash_secret_value(
                credential,
                secret_key=settings.jwt_secret_key,
                purpose=DEV_LOGIN_PURPOSE,
            ),
            expires_at=now + timedelta(seconds=settings.dev_login_credential_ttl_seconds),
            max_attempts=1,
        )
        session.commit()

    print(f'verification_id={verification_id}')
    print(f'credential={credential}')
    print(f'expires_in_seconds={settings.dev_login_credential_ttl_seconds}')
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
