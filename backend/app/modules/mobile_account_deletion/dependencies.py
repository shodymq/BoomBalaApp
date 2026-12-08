from fastapi import Depends
from sqlalchemy.orm import Session

from ...core.config.settings import Settings, get_settings
from ...core.database.session import get_db_session
from ..mobile_auth.clerk_verifier import ClerkSessionVerifier
from ..mobile_auth.dependencies import get_clerk_session_verifier
from ..mobile_profile.dependencies import get_mobile_profile_service
from ..mobile_profile.service import MobileProfileService
from ..mobile_phone_auth.dependencies import get_phone_auth_service
from ..mobile_phone_auth.service import PhoneAuthService
from .clerk_deleter import ClerkIdentityDeleter
from .journal import DeletionJournal
from .service import AccountDeletionService


def build_journal(settings: Settings) -> DeletionJournal:
    # Required where real people's data lives: erasing without a journal would
    # silently leave restored backups able to resurrect the account.
    return DeletionJournal(
        settings.account_deletion_journal_path,
        required=settings.is_staging or settings.is_production,
    )


def get_account_deletion_service(
    session: Session = Depends(get_db_session),
    profile_service: MobileProfileService = Depends(get_mobile_profile_service),
    verifier: ClerkSessionVerifier = Depends(get_clerk_session_verifier),
    settings: Settings = Depends(get_settings),
    phone_service: PhoneAuthService = Depends(get_phone_auth_service),
) -> AccountDeletionService:
    return AccountDeletionService(
        session=session,
        profile_service=profile_service,
        verifier=verifier,
        clerk_deleter=ClerkIdentityDeleter(settings),
        escalation_days=settings.account_deletion_escalation_days,
        journal=build_journal(settings),
        phone_reauth=phone_service.verify_for_deletion,
    )
