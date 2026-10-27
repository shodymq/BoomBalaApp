"""Store website lead provenance and the exact consent metadata."""

from alembic import op
import sqlalchemy as sa


revision = '20261027_0055'
down_revision = '20261027_0054'
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.add_column('birthday_requests', sa.Column('source_page', sa.String(length=200), nullable=True))
    op.add_column('birthday_requests', sa.Column('source_referrer', sa.String(length=300), nullable=True))
    op.add_column('birthday_requests', sa.Column('utm_source', sa.String(length=100), nullable=True))
    op.add_column('birthday_requests', sa.Column('utm_medium', sa.String(length=100), nullable=True))
    op.add_column('birthday_requests', sa.Column('utm_campaign', sa.String(length=100), nullable=True))
    op.add_column('birthday_requests', sa.Column('consent_document_kind', sa.String(length=64), nullable=True))
    op.add_column('birthday_requests', sa.Column('consent_document_version', sa.Integer(), nullable=True))
    op.add_column('birthday_requests', sa.Column('consent_method', sa.String(length=32), nullable=True))
    op.add_column('birthday_requests', sa.Column('consent_at', sa.DateTime(timezone=True), nullable=True))
    op.create_check_constraint(
        'ck_birthday_requests_consent_method',
        'birthday_requests',
        "consent_method IS NULL OR consent_method = 'web_checkbox'",
    )


def downgrade() -> None:
    op.drop_constraint('ck_birthday_requests_consent_method', 'birthday_requests', type_='check')
    op.drop_column('birthday_requests', 'consent_at')
    op.drop_column('birthday_requests', 'consent_method')
    op.drop_column('birthday_requests', 'consent_document_version')
    op.drop_column('birthday_requests', 'consent_document_kind')
    op.drop_column('birthday_requests', 'utm_campaign')
    op.drop_column('birthday_requests', 'utm_medium')
    op.drop_column('birthday_requests', 'utm_source')
    op.drop_column('birthday_requests', 'source_referrer')
    op.drop_column('birthday_requests', 'source_page')
