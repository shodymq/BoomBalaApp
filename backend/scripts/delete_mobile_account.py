"""Staff-processed account erasure (web request path and Clerk retries).

Usage (identity MUST have been verified out of band, e.g. reply from the
registered email or a call to the registered phone):

  python scripts/delete_mobile_account.py --email user@example.com --identity-verified
  python scripts/delete_mobile_account.py --user-id <id> --identity-verified --dry-run
  python scripts/delete_mobile_account.py --finalize-pending

Refuses accounts with active obligations (valid tickets, active passes, open
payments, active visits, confirmed future birthdays) unless --force is given,
and never deletes financial records. Run on the server with its normal env.
"""

from __future__ import annotations

import argparse
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from app.core.config.settings import get_settings
from app.core.database.session import SessionLocal
from app.core.storage.backend import get_storage_backend
from app.db.models.mobile_user import MobileUser
from app.db.repositories.mobile_request_history_repository import MobileRequestHistoryRepository
from app.db.repositories.mobile_user_repository import MobileUserRepository
from app.modules.mobile_account_deletion.clerk_deleter import ClerkIdentityDeleter
from app.modules.mobile_account_deletion.service import AccountDeletionService
from app.modules.mobile_auth.clerk_verifier import ClerkSessionVerifier
from app.modules.mobile_profile.service import MobileProfileService
from sqlalchemy import select


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    target = parser.add_mutually_exclusive_group()
    target.add_argument('--user-id')
    target.add_argument('--email')
    target.add_argument('--phone')
    parser.add_argument('--finalize-pending', action='store_true')
    parser.add_argument('--identity-verified', action='store_true',
                        help='confirm that staff verified the requester out of band')
    parser.add_argument('--dry-run', action='store_true')
    parser.add_argument('--force', action='store_true',
                        help='erase even with active obligations (needs legal sign-off)')
    args = parser.parse_args()

    settings = get_settings()
    session = SessionLocal()
    try:
        service = AccountDeletionService(
            session=session,
            profile_service=MobileProfileService(
                user_repository=MobileUserRepository(session),
                request_history_repository=MobileRequestHistoryRepository(session),
                storage=get_storage_backend(settings),
                settings=settings,
            ),
            verifier=ClerkSessionVerifier(settings=settings),
            clerk_deleter=ClerkIdentityDeleter(settings),
        )
        if args.finalize_pending:
            print(f'identities finalized: {service.finalize_pending_identities()}')
            return 0
        if not (args.user_id or args.email or args.phone):
            parser.error('give --user-id, --email, --phone or --finalize-pending')
        if not args.identity_verified:
            print('refusing: pass --identity-verified once identity was confirmed out of band')
            return 2

        query = select(MobileUser)
        if args.user_id:
            query = query.where(MobileUser.id == args.user_id)
        elif args.email:
            query = query.where(MobileUser.email == args.email.lower().strip())
        else:
            query = query.where(MobileUser.phone == args.phone.strip())
        user = session.scalar(query)
        if user is None:
            print('no such account (already erased or wrong identifier)')
            return 1
        reasons = service.blocking_reasons(user)
        print(f'account {user.id}: blocking reasons = {reasons or "none"}')
        if reasons and not args.force:
            print('refusing: resolve the obligations or use --force with legal sign-off')
            return 3
        if args.dry_run:
            print('dry run: nothing changed')
            return 0
        outcome = service.erase(user)
        print(f'erased; identity deletion: {outcome.identity_deletion}')
        return 0
    finally:
        session.close()


if __name__ == '__main__':
    raise SystemExit(main())
