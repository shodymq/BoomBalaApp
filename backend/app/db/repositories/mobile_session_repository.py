from datetime import UTC, datetime

from sqlalchemy import select

from ..models.mobile_session import MobileSession
from .base import Repository


class MobileSessionRepository(Repository):
    def get_by_id(self, session_id: str) -> MobileSession | None:
        return self.db.scalar(select(MobileSession).where(MobileSession.id == session_id))

    def get_by_id_for_update(self, session_id: str) -> MobileSession | None:
        """Load one session while holding its row lock for a mutation flow."""
        return self.db.scalar(
            select(MobileSession)
            .where(MobileSession.id == session_id)
            .with_for_update()
        )

    def create(
        self,
        *,
        session_id: str,
        mobile_user_id: str,
        refresh_token_hash: str,
        expires_at: datetime,
        commit: bool = True,
    ) -> MobileSession:
        session = MobileSession(
            id=session_id,
            mobile_user_id=mobile_user_id,
            refresh_token_hash=refresh_token_hash,
            expires_at=expires_at,
            last_used_at=datetime.now(UTC),
        )
        self.db.add(session)
        if commit:
            self.db.commit()
            self.db.refresh(session)
        return session

    def rotate_refresh_token(
        self,
        session: MobileSession,
        *,
        refresh_token_hash: str,
        expires_at: datetime,
    ) -> MobileSession:
        session.refresh_token_hash = refresh_token_hash
        session.expires_at = expires_at
        session.last_used_at = datetime.now(UTC)
        session.revoked_at = None
        self.db.add(session)
        self.db.commit()
        self.db.refresh(session)
        return session

    def rotate_refresh_token_in_transaction(
        self,
        session: MobileSession,
        *,
        refresh_token_hash: str,
        expires_at: datetime,
    ) -> MobileSession:
        """Apply refresh rotation without committing the caller's transaction."""
        session.refresh_token_hash = refresh_token_hash
        session.expires_at = expires_at
        session.last_used_at = datetime.now(UTC)
        session.revoked_at = None
        self.db.add(session)
        return session

    def revoke_others(self, mobile_user_id: str, keep_session_id: str | None) -> int:
        """Revoke every live session of the account except ``keep_session_id``
        (no commit). Used after a sign-in method is removed or the phone
        changes, so a device signed in through the old method is logged out."""
        from sqlalchemy import update

        stmt = update(MobileSession).where(
            MobileSession.mobile_user_id == mobile_user_id,
            MobileSession.revoked_at.is_(None),
        )
        if keep_session_id:
            stmt = stmt.where(MobileSession.id != keep_session_id)
        return self.db.execute(stmt.values(revoked_at=datetime.now(UTC))).rowcount or 0

    def revoke(self, session: MobileSession) -> MobileSession:
        session.revoked_at = datetime.now(UTC)
        session.last_used_at = datetime.now(UTC)
        self.db.add(session)
        self.db.commit()
        self.db.refresh(session)
        return session
