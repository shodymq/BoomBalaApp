from __future__ import annotations

from datetime import UTC, date, datetime
from typing import Any

from sqlalchemy import select

from ..models.mobile_user import MobileUser
from .base import Repository

_SENTINEL = object()


class MobileUserRepository(Repository):
    def find_by_phone(self, phone: str) -> MobileUser | None:
        return self.db.scalar(select(MobileUser).where(MobileUser.phone == phone.strip()))

    def find_by_email(self, email: str) -> MobileUser | None:
        return self.db.scalar(
            select(MobileUser).where(MobileUser.email == email.lower().strip())
        )

    def find_by_email_for_update(self, email: str) -> MobileUser | None:
        return self.db.scalar(
            select(MobileUser)
            .where(MobileUser.email == email.lower().strip())
            .with_for_update()
        )

    def find_by_clerk_user_id(self, clerk_user_id: str) -> MobileUser | None:
        """The account a Clerk identity belongs to: linked identities first,
        then the primary column (rows created before identities existed)."""
        from ..models.mobile_user_identity import MobileUserIdentity

        subject = clerk_user_id.strip()
        linked = self.db.scalar(
            select(MobileUser)
            .join(MobileUserIdentity, MobileUserIdentity.mobile_user_id == MobileUser.id)
            .where(MobileUserIdentity.provider == 'clerk', MobileUserIdentity.subject == subject)
        )
        if linked is not None:
            return linked
        return self.db.scalar(select(MobileUser).where(MobileUser.clerk_user_id == subject))

    def add_identity(self, user: MobileUser, *, subject: str, method: str | None) -> None:
        """Stage a linked Clerk identity (flushed; caller commits). Raises
        IntegrityError when the identity already belongs to an account."""
        from ..models.mobile_user_identity import MobileUserIdentity

        self.db.flush()  # assigns user.id for a new account
        self.db.add(MobileUserIdentity(
            mobile_user_id=user.id, provider='clerk', subject=subject.strip(), method=(method or 'unknown')[:16],
        ))
        self.db.flush()

    def get_by_id(self, user_id: str) -> MobileUser | None:
        return self.db.scalar(select(MobileUser).where(MobileUser.id == user_id))

    def get_by_id_for_update(self, user_id: str) -> MobileUser | None:
        return self.db.scalar(
            select(MobileUser).where(MobileUser.id == user_id).with_for_update()
        )

    def create(
        self,
        *,
        phone: str | None = None,
        email: str | None = None,
        clerk_user_id: str | None = None,
        password_hash: str | None = None,
        is_active: bool = True,
        first_name: str | None = None,
        last_name: str | None = None,
        avatar_url: str | None = None,
        email_verified_at: datetime | None = None,
        commit: bool = True,
    ) -> MobileUser:
        normalized_phone = phone.strip() if phone is not None else None
        normalized_email = email.lower().strip() if email is not None else None
        if not normalized_phone and not normalized_email:
            raise ValueError('Mobile user requires phone or email.')

        user = MobileUser(
            phone=normalized_phone,
            email=normalized_email,
            clerk_user_id=clerk_user_id.strip() if clerk_user_id is not None else None,
            password_hash=password_hash,
            is_active=is_active,
            first_name=first_name,
            last_name=last_name,
            avatar_url=avatar_url,
            email_verified_at=email_verified_at,
        )
        self.db.add(user)
        if not commit:
            self.db.flush()
            return user
        self.db.commit()
        self.db.refresh(user)
        return user

    def update(
        self,
        user: MobileUser,
        *,
        first_name: Any = _SENTINEL,
        last_name: Any = _SENTINEL,
        email: Any = _SENTINEL,
        clerk_user_id: Any = _SENTINEL,
        avatar_url: Any = _SENTINEL,
        email_verified_at: Any = _SENTINEL,
    ) -> MobileUser:
        if first_name is not _SENTINEL:
            user.first_name = first_name
        if last_name is not _SENTINEL:
            user.last_name = last_name
        if email is not _SENTINEL:
            user.email = email.lower().strip() if email is not None else None
        if clerk_user_id is not _SENTINEL:
            user.clerk_user_id = (
                clerk_user_id.strip() if clerk_user_id is not None else None
            )
        if avatar_url is not _SENTINEL:
            user.avatar_url = avatar_url
        if email_verified_at is not _SENTINEL:
            user.email_verified_at = email_verified_at
        self.db.commit()
        self.db.refresh(user)
        return user

    def update_password_hash(
        self,
        user: MobileUser,
        *,
        password_hash: str,
    ) -> MobileUser:
        user.password_hash = password_hash
        self.db.add(user)
        self.db.commit()
        self.db.refresh(user)
        return user

    def record_successful_login(self, user: MobileUser) -> MobileUser:
        user.last_login_at = datetime.now(UTC)
        self.db.add(user)
        self.db.commit()
        self.db.refresh(user)
        return user
