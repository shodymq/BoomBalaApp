"""Separate marketing push consent from system notifications.

`marketing_enabled` (default false): campaigns, reactivation, visit nudges and
birthday offers go only to devices that opted in. System notifications keep
using `notifications_enabled`. Existing devices start opted out (consent was
never asked separately).
"""

from alembic import op
import sqlalchemy as sa


revision = '20261208_0069'
down_revision = '20261208_0068'
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.add_column(
        'mobile_notification_devices',
        sa.Column('marketing_enabled', sa.Boolean(), nullable=False, server_default=sa.false()),
    )


def downgrade() -> None:
    op.drop_column('mobile_notification_devices', 'marketing_enabled')
