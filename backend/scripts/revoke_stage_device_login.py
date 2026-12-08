"""Revoke existing sessions and challenges for the pinned iPhone fixture.

Operator only: first close the private ingress and disable the key in the
running isolated service. Use the same stage configuration, with
STAGE_SYNTHETIC_DEVICE_REQUIRED retained and STAGE_SYNTHETIC_DEVICE_PUBLIC_KEY
empty. This script has no network route and no account or database arguments.
It prints only counts. It does not change the WireGuard peer or service.
"""

from __future__ import annotations

from datetime import UTC, datetime
import sys

from sqlalchemy import update
from sqlalchemy.orm import Session

from app.core.config.settings import Settings, get_settings
from app.core.config.validation import validate_runtime_configuration
from app.db.models.mobile_otp_challenge import MobileOtpChallenge
from app.db.models.mobile_session import MobileSession
from app.db.repositories.mobile_user_repository import MobileUserRepository
from app.modules.mobile_auth.service import STAGE_DEVICE_PURPOSE, STAGE_SYNTHETIC_LOGIN_PURPOSE


class RevocationScopeError(ValueError):
    pass


def require_disabled_stage_device(settings: Settings) -> None:
    validate_runtime_configuration(settings)
    if not (
        settings.is_staging
        and settings.stage_synthetic_login_enabled
        and settings.stage_synthetic_device_required
        and not settings.stage_synthetic_device_public_key
    ):
        raise RevocationScopeError('The isolated staging device key must already be disabled.')


def revoke_pinned_stage_device(settings: Settings, db: Session) -> tuple[int, int]:
    require_disabled_stage_device(settings)
    user = MobileUserRepository(db).get_by_id_for_update(settings.stage_synthetic_login_user_id)
    if (
        user is None or not user.is_active
        or user.phone != settings.stage_synthetic_login_phone.strip()
        or user.clerk_user_id is not None or user.email is not None
        or user.password_hash is not None or user.deleted_at is not None
        or user.deletion_requested_at is not None
    ):
        raise RevocationScopeError('The pinned account is not an active synthetic account.')

    now = datetime.now(UTC)
    sessions = db.execute(
        update(MobileSession)
        .where(MobileSession.mobile_user_id == user.id, MobileSession.revoked_at.is_(None))
        .values(revoked_at=now, last_used_at=now)
    )
    challenges = db.execute(
        update(MobileOtpChallenge)
        .where(
            MobileOtpChallenge.mobile_user_id == user.id,
            MobileOtpChallenge.phone == user.phone,
            MobileOtpChallenge.purpose.in_((STAGE_DEVICE_PURPOSE, STAGE_SYNTHETIC_LOGIN_PURPOSE)),
            MobileOtpChallenge.consumed_at.is_(None),
        )
        .values(consumed_at=now)
    )
    counts = (sessions.rowcount, challenges.rowcount)
    db.commit()
    return counts


def main() -> int:
    if len(sys.argv) != 1:
        print('This operation accepts no arguments.', file=sys.stderr)
        return 2
    try:
        settings = get_settings()
        require_disabled_stage_device(settings)
        from app.core.database.session import SessionLocal
        with SessionLocal() as db:
            sessions, challenges = revoke_pinned_stage_device(settings, db)
    except Exception:
        print('Revocation refused or not committed; verify the isolated stage configuration.', file=sys.stderr)
        return 1
    print(f'revoked_sessions={sessions} consumed_challenges={challenges}')
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
