"""Persist the independent resume-key revision without changing session generation."""
from alembic import op
import sqlalchemy as sa

revision = '20261211_0073'
down_revision = '20261211_0072'
branch_labels = None
depends_on = None
_TABLE = 'mobile_phone_credentials'
_CHECK = 'ck_v2_handle_revision'


def upgrade():
    with op.batch_alter_table(_TABLE) as batch:
        batch.add_column(sa.Column('handle_revision', sa.BigInteger(), server_default='1', nullable=False))
        batch.create_check_constraint(_CHECK, 'handle_revision >= 1')


def downgrade():
    if op.get_bind().execute(sa.text(
        'SELECT 1 FROM mobile_phone_credentials WHERE handle_revision <> 1 LIMIT 1'
    )).first() is not None:
        raise RuntimeError('Refusing to drop the resume-key revocation boundary')
    with op.batch_alter_table(_TABLE) as batch:
        batch.drop_constraint(_CHECK, type_='check')
        batch.drop_column('handle_revision')
