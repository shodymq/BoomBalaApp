"""Distinguish the credential generation of dormant Profile A sessions."""
from alembic import op
import sqlalchemy as sa

revision = '20261211_0072'
down_revision = '20261211_0071'
branch_labels = None
depends_on = None
_TABLE = 'mobile_sessions'
_CHECK = 'ck_mobile_sessions_v2_generation'


def upgrade() -> None:
    with op.batch_alter_table(_TABLE) as batch:
        batch.add_column(sa.Column('v2_credential_generation', sa.BigInteger(), nullable=True))
        batch.create_check_constraint(_CHECK, 'v2_credential_generation > 0')


def downgrade() -> None:
    if op.get_bind().execute(sa.text(
        'SELECT 1 FROM mobile_sessions WHERE v2_credential_generation IS NOT NULL LIMIT 1'
    )).first() is not None:
        raise RuntimeError('Refusing to reclassify retained V2 sessions as legacy')
    with op.batch_alter_table(_TABLE) as batch:
        batch.drop_constraint(_CHECK, type_='check')
        batch.drop_column('v2_credential_generation')
