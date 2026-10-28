from datetime import UTC, datetime

from sqlalchemy import select
from sqlalchemy.exc import IntegrityError

from ..models.admin_session import AdminSession
from .base import Repository


class AdminSessionRepository(Repository):
    def get_by_id(self, session_id: str) -> AdminSession | None:
        return self.db.scalar(select(AdminSession).where(AdminSession.id == session_id))

    def create(
        self,
        *,
        session_id: str,
        admin_user_id: str,
        refresh_token_hash: str,
        expires_at: datetime,
        source: str = 'login',
    ) -> AdminSession:
        session = AdminSession(
            id=session_id,
            admin_user_id=admin_user_id,
            refresh_token_hash=refresh_token_hash,
            expires_at=expires_at,
            last_used_at=datetime.now(UTC),
            source=source,
        )
        self.db.add(session)
        self.db.commit()
        self.db.refresh(session)
        return session

    def get_active_bridge_session(self, admin_user_id: str) -> AdminSession | None:
        """Return the single reusable bridge session for a staff member, if present."""
        return self.db.scalar(
            select(AdminSession)
            .where(
                AdminSession.admin_user_id == admin_user_id,
                AdminSession.source == 'crm_bridge',
                AdminSession.revoked_at.is_(None),
            )
            .order_by(AdminSession.created_at.desc(), AdminSession.id.desc())
            .limit(1)
        )

    def renew_bridge_session(
        self,
        session: AdminSession,
        *,
        refresh_token_hash: str,
        expires_at: datetime,
    ) -> AdminSession:
        """Renew the one short-lived bridge session without revoking concurrent access tokens."""
        session.refresh_token_hash = refresh_token_hash
        session.expires_at = expires_at
        session.last_used_at = datetime.now(UTC)
        self.db.add(session)
        self.db.commit()
        self.db.refresh(session)
        return session

    def create_bridge_session_or_get_existing(
        self,
        *,
        session_id: str,
        admin_user_id: str,
        refresh_token_hash: str,
        expires_at: datetime,
    ) -> AdminSession:
        """Create one bridge session, or recover the concurrently-created one."""
        try:
            return self.create(
                session_id=session_id,
                admin_user_id=admin_user_id,
                refresh_token_hash=refresh_token_hash,
                expires_at=expires_at,
                source='crm_bridge',
            )
        except IntegrityError:
            self.db.rollback()
            existing = self.get_active_bridge_session(admin_user_id)
            if existing is None:
                raise
            return self.renew_bridge_session(
                existing,
                refresh_token_hash=refresh_token_hash,
                expires_at=expires_at,
            )

    def rotate_refresh_token(
        self,
        session: AdminSession,
        *,
        refresh_token_hash: str,
        expires_at: datetime,
    ) -> AdminSession:
        session.refresh_token_hash = refresh_token_hash
        session.expires_at = expires_at
        session.last_used_at = datetime.now(UTC)
        session.revoked_at = None
        self.db.add(session)
        self.db.commit()
        self.db.refresh(session)
        return session

    def revoke(self, session: AdminSession) -> AdminSession:
        session.revoked_at = datetime.now(UTC)
        session.last_used_at = datetime.now(UTC)
        self.db.add(session)
        self.db.commit()
        self.db.refresh(session)
        return session
