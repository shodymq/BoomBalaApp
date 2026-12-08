"""Join the OTP (0065) and hardening (0066) heads.

0065 (phone_verified_at, branch claude/whatsapp-otp) and 0066
(email_verified_at + apple_revoked_at, hardening line) were both written on
top of 0064 and touch different columns. Neither is rewritten: databases that
already applied one of them keep their history, and this empty merge revision
restores a single head. Upgrading from 0064 applies both in either order.

Revision ID: 20261208_0067
Revises: 20261207_0065, 20261207_0066
"""

from __future__ import annotations

revision = '20261208_0067'
down_revision = ('20261207_0065', '20261207_0066')
branch_labels = None
depends_on = None


def upgrade() -> None:
    pass


def downgrade() -> None:
    pass
