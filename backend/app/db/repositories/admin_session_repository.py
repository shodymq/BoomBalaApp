from datetime import UTC, datetime

from sqlalchemy import select, update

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

    def revoke_active_bridge_sessions(self, admin_user_id: str) -> None:
        """At most one live CRM bridge session per staff member: a new issuance replaces the previous one."""
        self.db.execute(
            update(AdminSession)
            .where(
                AdminSession.admin_user_id == admin_user_id,
                AdminSession.source == 'crm_bridge',
                AdminSession.revoked_at.is_(None),
            )
            .values(revoked_at=datetime.now(UTC))
        )
        self.db.commit()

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
