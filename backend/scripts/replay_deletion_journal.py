"""Replay the account-deletion journal after a database restore.

A restored backup can contain accounts that were erased later. Run this BEFORE
the API is reopened to traffic (and before any export/CRM sync):

  python scripts/replay_deletion_journal.py            # dry run: lists what would be erased
  python scripts/replay_deletion_journal.py --apply    # erase them again

For every journaled account id that exists in the restored database with
deleted_at IS NULL, personal data is removed again (same code as the normal
erasure, no blocker check: the person already asked and was erased). Financial
and visit facts stay. Ids not present in the restored database are skipped.
Idempotent: a second run reports 'already erased'. Then run
`delete_mobile_account.py --maintenance` to finish Clerk/avatar steps.
"""

from __future__ import annotations

import argparse
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from app.core.config.settings import get_settings
from app.core.database.session import SessionLocal
from app.db.models.mobile_user import MobileUser
from app.modules.mobile_account_deletion.dependencies import build_journal
from scripts.delete_mobile_account import build_service  # noqa: E402


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('--apply', action='store_true', help='actually erase (default: dry run)')
    args = parser.parse_args()

    journal = build_journal(get_settings())
    if not journal.configured:
        print('refusing: ACCOUNT_DELETION_JOURNAL_PATH is not set - nothing to replay from')
        return 2
    ids = journal.read_user_ids()
    print(f'{len(ids)} journaled account id(s)')
    counts = {'missing': 0, 'already_erased': 0, 'erased': 0, 'would_erase': 0}
    session = SessionLocal()
    try:
        service = build_service(session)
        for uid in ids:
            if not args.apply:
                row = session.get(MobileUser, uid)
                if row is None:
                    counts['missing'] += 1
                elif row.deleted_at is not None:
                    counts['already_erased'] += 1
                else:
                    counts['would_erase'] += 1
                    print(f'WOULD ERASE: account {uid}')
                continue
            try:
                result = service.replay_erasure(uid)
            except Exception as exc:  # one failure must not stop the rest
                session.rollback()
                print(f'FAILED: account {uid}: {type(exc).__name__}')
                continue
            counts[result] += 1
            if result == 'erased':
                print(f'erased again: account {uid}')
    finally:
        session.close()
    print(counts)
    if not args.apply and counts['would_erase']:
        print('dry run: re-run with --apply to erase them')
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
