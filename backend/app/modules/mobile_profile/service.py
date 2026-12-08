from __future__ import annotations

from uuid import uuid4

from fastapi import status

from ...core.exceptions.http import DomainHTTPException
from ...core.storage.backend import StorageBackend
from ...core.storage.keys import is_user_avatar_key, key_from_media_url
from ...db.models.mobile_user import MobileUser
from ...db.repositories.mobile_request_history_repository import MobileRequestHistoryRepository
from ...db.repositories.mobile_user_repository import MobileUserRepository
from ..mobile_request_history.schemas import (
    MobileRequestHistoryBranchSummary,
    MobileRequestHistoryPackageSummary,
)
from .schemas import (
    MobileAvatarUploadResponse,
    MobileProfileRequestItem,
    MobileProfileRequestListResponse,
    MobileProfileResponse,
    MobileProfileUpdateRequest,
    MobileCustomerQrResponse,
)
from .customer_qr_service import CustomerQrService

_MIME_TO_EXT = {
    'jpeg': 'jpg',
    'png': 'png',
    'webp': 'webp',
}
_ALLOWED_IMAGE_TYPES = {'jpeg', 'png', 'webp'}

# Magic-byte signatures — replaces deprecated imghdr
_IMAGE_SIGNATURES: list[tuple[bytes, str]] = [
    (b'\xff\xd8\xff', 'jpeg'),
    (b'\x89PNG\r\n\x1a\n', 'png'),
    (b'RIFF', 'webp'),  # also check bytes 8-12 == WEBP below
]


def _detect_image_type(data: bytes) -> str | None:
    if data[:3] == b'\xff\xd8\xff':
        return 'jpeg'
    if data[:8] == b'\x89PNG\r\n\x1a\n':
        return 'png'
    if data[:4] == b'RIFF' and data[8:12] == b'WEBP':
        return 'webp'
    return None


class MobileProfileService:
    def __init__(
        self,
        *,
        user_repository: MobileUserRepository,
        request_history_repository: MobileRequestHistoryRepository,
        storage: StorageBackend,
        settings,
        customer_qr_service: CustomerQrService | None = None,
    ) -> None:
        self._user_repository = user_repository
        self._request_history_repository = request_history_repository
        self._storage = storage
        self._settings = settings
        self._customer_qr_service = customer_qr_service or CustomerQrService(
            settings.ticket_qr_secret,
        )

    def get_profile(self, user: MobileUser) -> MobileProfileResponse:
        return MobileProfileResponse.from_user(user)

    def get_customer_qr(self, user: MobileUser) -> MobileCustomerQrResponse:
        if not self._customer_qr_service.is_configured:
            raise DomainHTTPException(
                code='customer_qr_unavailable',
                message='Customer QR is temporarily unavailable.',
                status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            )
        payload, expires_at = self._customer_qr_service.build_payload(user.id)
        return MobileCustomerQrResponse(qrPayload=payload, expiresAt=expires_at)

    def update_profile(
        self,
        user: MobileUser,
        payload: MobileProfileUpdateRequest,
    ) -> MobileProfileResponse:
        fields_set = payload.model_fields_set
        kwargs: dict = {}

        if 'firstName' in fields_set:
            kwargs['first_name'] = payload.firstName
        if 'lastName' in fields_set:
            kwargs['last_name'] = payload.lastName
        if 'email' in fields_set:
            # F-03: the account email comes only from the identity provider
            # (Clerk proves it). A profile edit must never attach an unproven
            # address, because identity linking and account recovery key on
            # email. Older clients resend the current value: accept that no-op.
            new_email = str(payload.email).lower().strip() if payload.email is not None else None
            if new_email != (user.email or None):
                raise DomainHTTPException(
                    code='email_change_not_allowed',
                    message='Email is managed by the sign-in provider.',
                    status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
                    details=[
                        {
                            'field': 'email',
                            'message': 'Email меняется только в аккаунте Google или Apple.',
                        }
                    ],
                )
        if kwargs:
            user = self._user_repository.update(user, **kwargs)

        return MobileProfileResponse.from_user(user)

    def upload_avatar(
        self,
        user: MobileUser,
        content_type: str,
        data: bytes,
    ) -> MobileAvatarUploadResponse:
        if not data:
            raise DomainHTTPException(
                code='invalid_avatar',
                message='Avatar file is empty.',
                status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            )

        if len(data) > self._settings.max_avatar_size_bytes:
            raise DomainHTTPException(
                code='invalid_avatar',
                message='Avatar file is too large.',
                status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            )

        detected = _detect_image_type(data)
        if detected not in _ALLOWED_IMAGE_TYPES:
            raise DomainHTTPException(
                code='invalid_avatar',
                message='Only JPEG, PNG and WebP images are allowed.',
                status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            )

        ext = _MIME_TO_EXT.get(detected, detected)
        storage_key = f'avatars/{user.id}/{uuid4().hex}.{ext}'

        if user.avatar_url is not None:
            old_key = self._extract_storage_key(user.avatar_url, user.id)
            if old_key:
                self._storage.delete(old_key)

        stored = self._storage.save(data, storage_key, content_type)
        try:
            self._user_repository.update(user, avatar_url=stored.url)
        except Exception:
            # e.g. the account was erased meanwhile (account_guard): do not
            # leave an orphan personal file behind.
            self._user_repository.db.rollback()
            self._storage.delete(storage_key)
            raise

        return MobileAvatarUploadResponse(avatarUrl=stored.url)

    def delete_avatar(self, user: MobileUser) -> MobileProfileResponse:
        if user.avatar_url is not None:
            old_key = self._extract_storage_key(user.avatar_url, user.id)
            if old_key:
                self._storage.delete(old_key)
        user = self._user_repository.update(user, avatar_url=None)
        return MobileProfileResponse.from_user(user)

    def list_requests(
        self,
        user_id: str,
        limit: int,
        offset: int,
    ) -> MobileProfileRequestListResponse:
        records = self._request_history_repository.list_for_mobile_user(user_id)
        total = len(records)
        page = records[offset: offset + limit]
        items = [
            MobileProfileRequestItem(
                id=record.id,
                type=record.type,
                status=record.status,
                createdAt=record.created_at,
                requestedDate=record.requested_date,
                guestCount=record.guest_count,
                notes=record.notes,
                branch=(
                    MobileRequestHistoryBranchSummary(
                        id=record.branch_id,
                        name=record.branch_name,
                        shortLabel=record.branch_short_label,
                    )
                    if record.branch_id is not None
                    and record.branch_name is not None
                    and record.branch_short_label is not None
                    else None
                ),
                package=(
                    MobileRequestHistoryPackageSummary(
                        id=record.birthday_package_id,
                        name=record.birthday_package_name,
                    )
                    if record.birthday_package_id is not None
                    and record.birthday_package_name is not None
                    else None
                ),
            )
            for record in page
        ]
        return MobileProfileRequestListResponse(
            items=items,
            total=total,
            limit=limit,
            offset=offset,
        )

    def _extract_storage_key(self, url: str | None, user_id: str) -> str | None:
        """Key of an avatar this service stored for ``user_id``, else ``None``.

        F-04: provider avatars (Clerk image URLs), foreign hosts, traversal and
        other users' namespaces never reach ``StorageBackend.delete``.
        """
        key = key_from_media_url(
            url,
            media_url_prefix=self._settings.normalized_media_url_prefix,
            public_base_url=self._settings.public_base_url,
        )
        if key is None and url and self._settings.storage_backend.lower() == 's3':
            bases = [
                (self._settings.s3_public_base_url or '').rstrip('/'),
                f'https://{self._settings.s3_bucket}.s3.amazonaws.com'
                if self._settings.s3_bucket
                else '',
            ]
            for base in filter(None, bases):
                if url.startswith(base + '/'):
                    key = url[len(base) + 1:]
                    break
        return key if is_user_avatar_key(key, user_id) else None
