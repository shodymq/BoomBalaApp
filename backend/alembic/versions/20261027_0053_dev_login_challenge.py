"""Add scoped, single-use local development login challenges."""

from alembic import op
import sqlalchemy as sa


revision = '20261027_0053'
down_revision = '20261027_0052'
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.add_column(
        'mobile_otp_challenges',
        sa.Column('purpose', sa.String(length=32), nullable=False, server_default='phone_otp'),
    )
    op.add_column(
        'mobile_otp_challenges',
        sa.Column('mobile_user_id', sa.String(length=32), nullable=True),
    )
    op.create_foreign_key(
        'fk_mobile_otp_challenges_mobile_user_id',
        'mobile_otp_challenges',
        'mobile_users',
        ['mobile_user_id'],
        ['id'],
        ondelete='CASCADE',
    )
    op.drop_index('uq_mobile_otp_challenges_active_phone', table_name='mobile_otp_challenges')
    op.create_index(
        'uq_mobile_otp_challenges_active_phone',
        'mobile_otp_challenges',
        ['phone', 'purpose'],
        unique=True,
        postgresql_where=sa.text('consumed_at IS NULL'),
        sqlite_where=sa.text('consumed_at IS NULL'),
    )
    op.create_index(
        'ix_mobile_otp_challenges_mobile_user_id',
        'mobile_otp_challenges',
        ['mobile_user_id'],
    )
    op.alter_column('mobile_otp_challenges', 'purpose', server_default=None)


def downgrade() -> None:
    # The pre-0053 schema allowed one active challenge per phone, regardless
    # of purpose. Consume local-only dev challenges before restoring that
    # invariant; never make a production rollback depend on deleting rows.
    op.execute(
        sa.text(
            "UPDATE mobile_otp_challenges "
            "SET consumed_at = CURRENT_TIMESTAMP "
            "WHERE purpose = 'dev_login' AND consumed_at IS NULL"
        )
    )
    op.drop_index(
        'ix_mobile_otp_challenges_mobile_user_id',
        table_name='mobile_otp_challenges',
    )
    op.drop_index('uq_mobile_otp_challenges_active_phone', table_name='mobile_otp_challenges')
    op.create_index(
        'uq_mobile_otp_challenges_active_phone',
        'mobile_otp_challenges',
        ['phone'],
        unique=True,
        postgresql_where=sa.text('consumed_at IS NULL'),
        sqlite_where=sa.text('consumed_at IS NULL'),
    )
    op.drop_constraint(
        'fk_mobile_otp_challenges_mobile_user_id',
        'mobile_otp_challenges',
        type_='foreignkey',
    )
    op.drop_column('mobile_otp_challenges', 'mobile_user_id')
    op.drop_column('mobile_otp_challenges', 'purpose')
