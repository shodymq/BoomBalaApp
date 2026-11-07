"""Classify booking deposits and allocate refunds to receipts."""

from alembic import op
import sqlalchemy as sa


revision = '20261102_0065'
down_revision = '20261031_0064'
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.create_unique_constraint(
        'uq_birthday_payment_facts_id_request',
        'birthday_payment_facts',
        ['id', 'birthday_request_id'],
    )
    op.add_column(
        'birthday_payment_facts',
        sa.Column('payment_kind', sa.String(length=32), nullable=True),
    )
    op.create_check_constraint(
        'ck_birthday_payment_facts_payment_kind',
        'birthday_payment_facts',
        "payment_kind IS NULL OR payment_kind IN ('initial_deposit', 'additional')",
    )
    op.create_check_constraint(
        'ck_birthday_payment_facts_initial_deposit_amount',
        'birthday_payment_facts',
        "payment_kind IS NULL OR payment_kind <> 'initial_deposit' OR amount_kzt = 10000",
    )
    op.create_index(
        'uq_birthday_payment_facts_initial_deposit',
        'birthday_payment_facts',
        ['birthday_request_id'],
        unique=True,
        postgresql_where=sa.text("payment_kind = 'initial_deposit'"),
    )
    op.add_column(
        'birthday_refund_facts',
        sa.Column('payment_fact_id', sa.String(length=32), nullable=True),
    )
    op.create_foreign_key(
        'fk_birthday_refund_facts_payment_request',
        'birthday_refund_facts',
        'birthday_payment_facts',
        ['payment_fact_id', 'birthday_request_id'],
        ['id', 'birthday_request_id'],
        ondelete='RESTRICT',
    )
    op.create_index(
        'ix_birthday_refund_facts_payment_fact_id',
        'birthday_refund_facts',
        ['payment_fact_id'],
    )


def downgrade() -> None:
    op.drop_index('ix_birthday_refund_facts_payment_fact_id', table_name='birthday_refund_facts')
    op.drop_constraint(
        'fk_birthday_refund_facts_payment_request',
        'birthday_refund_facts',
        type_='foreignkey',
    )
    op.drop_column('birthday_refund_facts', 'payment_fact_id')
    op.drop_index('uq_birthday_payment_facts_initial_deposit', table_name='birthday_payment_facts')
    op.drop_constraint(
        'ck_birthday_payment_facts_initial_deposit_amount',
        'birthday_payment_facts',
        type_='check',
    )
    op.drop_constraint(
        'ck_birthday_payment_facts_payment_kind',
        'birthday_payment_facts',
        type_='check',
    )
    op.drop_column('birthday_payment_facts', 'payment_kind')
    op.drop_constraint(
        'uq_birthday_payment_facts_id_request',
        'birthday_payment_facts',
        type_='unique',
    )
