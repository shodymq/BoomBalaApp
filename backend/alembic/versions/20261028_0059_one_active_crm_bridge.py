"""Keep one reusable active CRM bridge session per staff member."""

from alembic import op
import sqlalchemy as sa


revision = '20261028_0059'
down_revision = '20261028_0058'
branch_labels = None
depends_on = None


INDEX = 'uq_admin_sessions_one_active_bridge'


def upgrade() -> None:
    # PR 0057 allowed multiple active bridge rows. Retain the newest row for
    # each staff member and revoke older rows before adding the invariant.
    op.execute(
        sa.text(
            """
            WITH ranked AS (
                SELECT id,
                       row_number() OVER (
                           PARTITION BY admin_user_id
                           ORDER BY created_at DESC NULLS LAST, id DESC
                       ) AS row_number
                FROM admin_sessions
                WHERE source = 'crm_bridge' AND revoked_at IS NULL
            )
            UPDATE admin_sessions AS sessions
            SET revoked_at = CURRENT_TIMESTAMP
            FROM ranked
            WHERE sessions.id = ranked.id AND ranked.row_number > 1
            """
        )
    )
    op.create_index(
        INDEX,
        'admin_sessions',
        ['admin_user_id'],
        unique=True,
        postgresql_where=sa.text("source = 'crm_bridge' AND revoked_at IS NULL"),
        sqlite_where=sa.text("source = 'crm_bridge' AND revoked_at IS NULL"),
    )


def downgrade() -> None:
    op.drop_index(INDEX, table_name='admin_sessions')
