"""Staff tool for account deletion: web requests, escalations, retries.

There is NO override for active obligations. An account with a valid ticket or
pass, an open payment, an active visit or a confirmed birthday is SCHEDULED for
deletion (it takes no new obligations and is erased automatically when the last
one ends). Settling an obligation early (refund / cancellation) is a commercial
and legal decision taken with the customer in the normal CRM tools; this script
never refunds, cancels or deletes financial records.

  python scripts/delete_mobile_account.py --list-requests
  python scripts/delete_mobile_account.py --process-request <id> --operator <name> --identity-verified
  python scripts/delete_mobile_account.py --email a@b.kz --operator <name> --identity-verified [--dry-run]
  python scripts/delete_mobile_account.py --maintenance      # run from cron, e.g. hourly

--identity-verified asserts that YOU confirmed the requester out of band
(reply from the registered email, call to the registered phone). The operator
name is stored with the request for audit. --maintenance retries Clerk /
avatar steps, erases scheduled accounts whose obligations ended, and prints the
accounts that waited longer than ACCOUNT_DELETION_ESCALATION_DAYS and need a
person to settle them.
"""

from __future__ import annotations

import argparse
from datetime import UTC, datetime
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from app.core.config.settings import get_settings
from app.core.database.session import SessionLocal
from app.core.storage.backend import get_storage_backend
from app.db.models.account_deletion_request import AccountDeletionRequest
from app.db.models.mobile_user import MobileUser
from app.db.repositories.mobile_request_history_repository import MobileRequestHistoryRepository
from app.db.repositories.mobile_user_repository import MobileUserRepository
from app.modules.mobile_account_deletion.clerk_deleter import ClerkIdentityDeleter
from app.modules.mobile_account_deletion.dependencies import build_journal
from app.modules.mobile_account_deletion.service import REDACTED, AccountDeletionService
from app.modules.mobile_auth.clerk_verifier import ClerkSessionVerifier
from app.modules.mobile_profile.service import MobileProfileService
from sqlalchemy import select


def build_service(session) -> AccountDeletionService:  # noqa: ANN001
    settings = get_settings()
    return AccountDeletionService(
        session=session,
        profile_service=MobileProfileService(
            user_repository=MobileUserRepository(session),
            request_history_repository=MobileRequestHistoryRepository(session),
            storage=get_storage_backend(settings),
            settings=settings,
        ),
        verifier=ClerkSessionVerifier(settings=settings),
        clerk_deleter=ClerkIdentityDeleter(settings),
        escalation_days=settings.account_deletion_escalation_days,
        journal=build_journal(settings),
    )


def find_user(session, *, user_id=None, email=None, phone=None):  # noqa: ANN001
    query = select(MobileUser)
    if user_id:
        query = query.where(MobileUser.id == user_id)
    elif email:
        query = query.where(MobileUser.email == email.lower().strip())
    elif phone:
        from app.modules.mobile_account_deletion.schemas import normalize_contact

        try:
            phone = normalize_contact(phone)
        except ValueError:
            return None
        query = query.where(MobileUser.phone == phone)
    else:
        return None
    return session.scalar(query)


def report_unlinked_copies(session, user) -> None:  # noqa: ANN001
    """Leads made on the website / via WhatsApp are not linked to the account
    (mobile_user_id is NULL), so erasure does not touch them. They may belong
    to someone else sharing the number, so they are only REPORTED: review them
    in the CRM and handle by hand."""
    from app.db.models.birthday_request import BirthdayRequest
    from app.db.models.contact_lead import ContactLead
    from sqlalchemy import func, or_

    for model, label in ((ContactLead, 'contact leads'), (BirthdayRequest, 'birthday requests')):
        conds = []
        if user.phone:
            conds.append(model.phone == user.phone)
        if getattr(model, 'email', None) is not None and user.email:
            conds.append(model.email == user.email)
        if not conds:
            continue
        n = session.scalar(
            select(func.count()).select_from(model).where(model.mobile_user_id.is_(None), or_(*conds))
        )
        if n:
            print(f'REVIEW: {n} unlinked {label} match this phone/e-mail (CRM copy, not erased automatically)')


def process(service, session, user, *, operator: str, dry_run: bool) -> str:  # noqa: ANN001
    reasons = service.blocking_reasons(user)
    print(f'account {user.id}: open obligations = {reasons or "none"}')
    report_unlinked_copies(session, user)
    if dry_run:
        return 'dry-run'
    outcome = service.request_deletion(user, channel=f'staff:{operator}')
    if outcome.status == 'scheduled':
        print('scheduled: erased automatically when the obligations end (run --maintenance)')
    else:
        print(
            f'erased; identity deletion: {outcome.identity_deletion}; '
            f'Apple revocation: {outcome.apple_revocation}'
        )
        if outcome.apple_revocation == 'not_confirmed':
            print('FOLLOW UP: Apple revocation not confirmed - see docs/account-deletion')
    return outcome.status


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    target = parser.add_mutually_exclusive_group()
    target.add_argument('--user-id')
    target.add_argument('--email')
    target.add_argument('--phone')
    target.add_argument('--process-request', metavar='REQUEST_ID')
    target.add_argument('--list-requests', action='store_true')
    target.add_argument('--maintenance', action='store_true')
    parser.add_argument('--identity-verified', action='store_true')
    parser.add_argument('--operator', help='who verified the requester (stored for audit)')
    parser.add_argument('--dry-run', action='store_true')
    parser.add_argument('--confirm-no-account', action='store_true',
                        help='close a web request that matches no account (the requester loses the request)')
    args = parser.parse_args()

    session = SessionLocal()
    try:
        service = build_service(session)
        if args.list_requests:
            rows = session.scalars(
                select(AccountDeletionRequest)
                .where(AccountDeletionRequest.status == 'received')
                .order_by(AccountDeletionRequest.created_at)
            ).all()
            for r in rows:
                # repr(): control characters in user input cannot forge lines
                print(f'{r.id}  {r.created_at:%Y-%m-%d %H:%M}  {r.contact!r}')
            print(f'{len(rows)} open request(s)')
            return 0
        if args.maintenance:
            report = service.run_maintenance()
            print(
                f'erased scheduled: {report.erased_scheduled}; identities finalized: '
                f'{report.identities_finalized}; avatars cleaned: {report.avatars_cleaned}'
            )
            for uid in report.escalated_user_ids:
                print(f'ESCALATE (settle with the customer): account {uid}')
            for uid in report.apple_unconfirmed_user_ids:
                print(f'FOLLOW UP (Apple revocation not confirmed, Clerk identity kept): account {uid}')
            return 0

        if not (args.user_id or args.email or args.phone or args.process_request):
            parser.error('give a target or --list-requests / --maintenance')
        if not args.identity_verified or not args.operator:
            print('refusing: --identity-verified and --operator are both required')
            return 2

        if args.process_request:
            request = session.get(AccountDeletionRequest, args.process_request)
            if request is None or request.status != 'received':
                print('no such open request')
                return 1
            contact = request.contact
            user = find_user(
                session,
                **({'email': contact} if '@' in contact else {'phone': contact}),
            )
            if user is None:
                if not args.confirm_no_account:
                    print(f'no account matches {contact!r}. Check for another spelling or a legacy account, '
                          'then re-run with --confirm-no-account to close the request')
                    return 4
                status = 'no_account'
                print('no account matches this contact (nothing to erase)')
            else:
                status = process(service, session, user, operator=args.operator, dry_run=args.dry_run)
                request.mobile_user_id = user.id
            if args.dry_run:
                return 0
            request.status = 'processed' if status in ('deleted', 'scheduled') else status
            request.operator = args.operator[:64]
            request.closed_at = datetime.now(UTC)
            request.contact = REDACTED  # personal data not kept once handled
            request.note = None
            session.commit()
            return 0

        user = find_user(session, user_id=args.user_id, email=args.email, phone=args.phone)
        if user is None:
            print('no such account (already erased or wrong identifier)')
            return 1
        process(service, session, user, operator=args.operator, dry_run=args.dry_run)
        return 0
    finally:
        session.close()


if __name__ == '__main__':
    raise SystemExit(main())
