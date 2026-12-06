from __future__ import annotations

from datetime import UTC, datetime

from fastapi import status
from sqlalchemy import select
from sqlalchemy.orm import Session

from ...core.config.settings import Settings, get_settings
from ...core.exceptions.http import DomainHTTPException
from ...db.models.mobile_child import MobileChild
from ...db.models.mobile_user import MobileUser
from ..mobile_children.schemas import ChildResponse
from ..mobile_profile.schemas import MobileProfileResponse
from .schemas import OnboardingCompleteRequest, OnboardingCompleteResponse


class MobileOnboardingService:
    def __init__(self, *, session: Session, settings: Settings | None = None) -> None:
        self._session = session
        self._settings = settings or get_settings()

    def _validate_consent_version(self, version: str) -> None:
        """The server, not the client, decides which policy version counts as
        consent. Accepted versions come from the legally approved configuration
        (PRIVACY_CONSENT_ACCEPTED_VERSIONS); engineering never invents one."""
        accepted = self._settings.privacy_consent_versions_list
        if accepted:
            if version.strip() not in accepted:
                raise DomainHTTPException(
                    code='consent_version_not_accepted',
                    message='Версия политики конфиденциальности устарела. Обновите приложение.',
                    status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
                    details=[{'field': 'privacyConsentVersion', 'message': 'not an approved version'}],
                )
            return
        if self._settings.is_production or self._settings.is_staging:
            raise DomainHTTPException(
                code='consent_not_configured',
                message='Согласие временно недоступно.',
                status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            )

    def complete(
        self,
        *,
        user: MobileUser,
        payload: OnboardingCompleteRequest,
    ) -> OnboardingCompleteResponse:
        if not payload.privacyConsentAccepted:
            raise DomainHTTPException(
                code='consent_required',
                message='Подтвердите согласие на обработку персональных данных.',
                status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            )

        self._validate_consent_version(payload.privacyConsentVersion)

        locked_user = self._session.scalar(
            select(MobileUser)
            .where(MobileUser.id == user.id)
            .with_for_update()
            .execution_options(populate_existing=True)
        )
        if locked_user is None:
            raise DomainHTTPException(
                code='user_not_found',
                message='Профиль пользователя не найден.',
                status_code=status.HTTP_404_NOT_FOUND,
            )

        # A completed request is its own idempotency result. This also makes a
        # retry after a lost response safe and prevents duplicate children.
        if locked_user.onboarding_completed_at is None:
            now = datetime.now(UTC)
            locked_user.first_name = payload.firstName
            locked_user.onboarding_completed_at = now
            locked_user.privacy_consent_at = now
            locked_user.privacy_consent_version = payload.privacyConsentVersion

            for child_payload in payload.children:
                # Child fields are not identity. Twins and children with the
                # same name/birth date/gender are valid domain records. Retry
                # safety comes from the terminal onboarding state plus the
                # row lock above, not from collapsing payload entries.
                self._session.add(
                    MobileChild(
                        user_id=locked_user.id,
                        name=child_payload.name,
                        birth_date=child_payload.birthDate,
                        gender=child_payload.gender.value,
                    )
                )

            self._session.add(locked_user)
            self._session.commit()

        children = list(
            self._session.scalars(
                select(MobileChild)
                .where(MobileChild.user_id == locked_user.id)
                .order_by(MobileChild.created_at, MobileChild.id)
            )
        )
        return OnboardingCompleteResponse(
            onboardingCompleted=locked_user.onboarding_completed_at is not None,
            onboardingCompletedAt=locked_user.onboarding_completed_at,
            privacyConsentAt=locked_user.privacy_consent_at,
            privacyConsentVersion=locked_user.privacy_consent_version,
            profile=MobileProfileResponse.from_user(locked_user),
            children=[ChildResponse.from_model(child) for child in children],
        )
