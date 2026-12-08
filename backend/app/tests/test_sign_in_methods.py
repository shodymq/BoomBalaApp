"""Linking/unlinking sign-in methods: one account, no merges, no lock-out."""

from __future__ import annotations

from datetime import UTC, datetime
import unittest

from sqlalchemy import create_engine, select
from sqlalchemy.orm import sessionmaker
from sqlalchemy.pool import StaticPool

from app.core.config.settings import Settings
from app.core.exceptions.http import DomainHTTPException
from app.db.models import Base, MobileSession, MobileUser, MobileUserIdentity
from app.db.repositories.mobile_user_repository import MobileUserRepository
from app.modules.mobile_account_deletion.clerk_deleter import IdentityDeletionResult
from app.modules.mobile_auth.clerk_verifier import ClerkTokenVerificationError, VerifiedClerkIdentity
from app.modules.mobile_sign_in_methods.service import SignInMethodsService


class FakeVerifier:
    def __init__(self) -> None:
        self.kwargs: list[dict] = []

    def verify(self, token: str, **kwargs):
        self.kwargs.append(kwargs)
        if token.startswith('stale'):
            raise ClerkTokenVerificationError('too old')
        subject, method = token.split(':')
        return VerifiedClerkIdentity(clerk_user_id=subject, email=None, email_verified=False, method=method)


class FakeDeleter:
    def __init__(self) -> None:
        self.ok = True
        self.deleted: list[str] = []

    def delete(self, subject: str, *, apple_already_revoked: bool = False) -> IdentityDeletionResult:
        self.deleted.append(subject)
        return IdentityDeletionResult(deleted=self.ok)


class SignInMethodsTests(unittest.TestCase):
    def setUp(self) -> None:
        engine = create_engine('sqlite://', connect_args={'check_same_thread': False}, poolclass=StaticPool)
        Base.metadata.create_all(engine)
        self.Session = sessionmaker(bind=engine, expire_on_commit=False)
        self.db = self.Session()
        self.deleter = FakeDeleter()
        self.verifier = FakeVerifier()
        self.settings = Settings(app_env='test')

    def tearDown(self) -> None:
        self.db.close()

    def _svc(self, **settings) -> SignInMethodsService:
        s = self.settings.model_copy(update=settings) if settings else self.settings
        return SignInMethodsService(session=self.db, settings=s, verifier=self.verifier, clerk_deleter=self.deleter)

    def _user(self, clerk: str | None = 'c_google', **kw) -> MobileUser:
        u = MobileUser(email=kw.pop('email', f'{clerk}@x.kz'), clerk_user_id=clerk, **kw)
        self.db.add(u)
        self.db.commit()
        return u

    def _rows(self, user: MobileUser) -> list[str]:
        return sorted(self.db.scalars(
            select(MobileUserIdentity.subject).where(MobileUserIdentity.mobile_user_id == user.id)).all())

    def _code(self, call) -> str:
        with self.assertRaises(DomainHTTPException) as ctx:
            call()
        return ctx.exception.code

    def test_link_second_provider_and_sign_in_with_either(self) -> None:
        user = self._user()
        result = self._svc().link_clerk(user, 'c_apple:apple')
        self.assertEqual(self._rows(user), ['c_apple', 'c_google'])
        self.assertIn('apple', [i.method for i in result.identities])
        self.assertTrue(self.verifier.kwargs[0]['max_first_factor_age_minutes'] <= 5)  # fresh proof
        repo = MobileUserRepository(self.db)
        self.assertEqual(repo.find_by_clerk_user_id('c_apple').id, user.id)
        self.assertEqual(repo.find_by_clerk_user_id('c_google').id, user.id)

    def test_identity_of_another_account_is_a_conflict_never_a_merge(self) -> None:
        user = self._user()
        other = self._user('c_apple')
        code = self._code(lambda: self._svc().link_clerk(user, 'c_apple:apple'))
        self.assertEqual(code, 'identity_belongs_to_other_account')
        self.assertEqual(self._rows(user), [])  # rolled back
        self.assertEqual(MobileUserRepository(self.db).find_by_clerk_user_id('c_apple').id, other.id)

    def test_relinking_own_identity_is_idempotent_and_stale_proof_is_refused(self) -> None:
        user = self._user()
        self._svc().link_clerk(user, 'c_google:google')
        self.assertEqual(self._rows(user), ['c_google'])
        self.assertEqual(self._code(lambda: self._svc().link_clerk(user, 'stale:apple')), 'reauthentication_failed')

    def test_last_method_cannot_be_removed(self) -> None:
        user = self._user()
        ident = self._svc().list(user).identities[0]
        code = self._code(lambda: self._svc().unlink(user, ident.id, clerk_session_token='c_google:google'))
        self.assertEqual(code, 'last_sign_in_method')
        self.assertEqual(self.deleter.deleted, [])

    def test_unlink_deletes_clerk_user_and_moves_primary(self) -> None:
        user = self._user()
        methods = self._svc().link_clerk(user, 'c_apple:apple')
        google = next(i for i in methods.identities if i.method == 'unknown')  # backfilled primary
        self._svc().unlink(user, google.id, clerk_session_token='c_apple:apple')
        self.assertEqual(self.deleter.deleted, ['c_google'])
        self.assertEqual(self._rows(user), ['c_apple'])
        self.assertEqual(self.db.get(MobileUser, user.id).clerk_user_id, 'c_apple')
        self.assertIsNone(MobileUserRepository(self.db).find_by_clerk_user_id('c_google'))

    def test_unlink_keeps_row_when_clerk_deletion_fails(self) -> None:
        user = self._user()
        methods = self._svc().link_clerk(user, 'c_apple:apple')
        apple = next(i for i in methods.identities if i.method == 'apple')
        self.deleter.ok = False
        code = self._code(lambda: self._svc().unlink(user, apple.id, clerk_session_token='c_google:google'))
        self.assertEqual(code, 'sign_in_method_removal_pending')
        self.assertEqual(self._rows(user), ['c_apple', 'c_google'])

    def test_unlink_requires_fresh_proof_of_this_account(self) -> None:
        user = self._user()
        self._user('c_stranger')
        methods = self._svc().link_clerk(user, 'c_apple:apple')
        apple = next(i for i in methods.identities if i.method == 'apple')
        for token in ('c_stranger:google', 'stale:x'):
            code = self._code(lambda: self._svc().unlink(user, apple.id, clerk_session_token=token))
            self.assertEqual(code, 'reauthentication_failed')
        self.assertEqual(self.deleter.deleted, [])

    def test_verified_phone_counts_only_when_d1_is_enabled(self) -> None:
        user = self._user(phone='+77011234567', phone_verified_at=datetime.now(UTC))
        ident = self._svc().list(user).identities[0]
        self.assertFalse(self._svc(whatsapp_otp_enabled=True).list(user).phone_sign_in)
        code = self._code(lambda: self._svc(whatsapp_otp_enabled=True).unlink(
            user, ident.id, clerk_session_token='c_google:google'))
        self.assertEqual(code, 'last_sign_in_method')
        svc = self._svc(whatsapp_otp_enabled=True, whatsapp_otp_linked_account_sign_in=True)
        self.assertTrue(svc.list(user).phone_sign_in)
        svc.unlink(user, ident.id, clerk_session_token='c_google:google')
        self.assertEqual(self._rows(user), [])


class SessionsAndPhoneChangeTests(SignInMethodsTests):
    def _sessions(self, user, n=3):
        ids = []
        for i in range(n):
            sess = MobileSession(mobile_user_id=user.id, refresh_token_hash=f'h{i}-{user.id}',
                                 expires_at=datetime(2030, 1, 1, tzinfo=UTC))
            self.db.add(sess)
            self.db.flush()
            ids.append(sess.id)
        self.db.commit()
        return ids

    def _live(self, user):
        return sorted(self.db.scalars(select(MobileSession.id).where(
            MobileSession.mobile_user_id == user.id, MobileSession.revoked_at.is_(None))).all())

    def test_unlink_signs_out_every_other_device(self) -> None:
        user = self._user()
        current, *others = self._sessions(user)
        methods = self._svc().link_clerk(user, 'c_apple:apple')
        apple = next(i for i in methods.identities if i.method == 'apple')
        self._svc().unlink(user, apple.id, clerk_session_token='c_google:google', current_session_id=current)
        self.assertEqual(self._live(user), [current])

    def test_phone_change_needs_fresh_identity_proof_and_signs_out_others(self) -> None:
        class FakePhone:
            calls = []

            def link(self, user, phone, vid, code, context=None, *, allow_replace=False):
                self.calls.append((phone, allow_replace))
                user.phone, user.phone_verified_at = phone, datetime.now(UTC)
                return user

        user = self._user(phone='+77011234567', phone_verified_at=datetime.now(UTC))
        current, *_ = self._sessions(user)
        phone = FakePhone()
        svc = SignInMethodsService(session=self.db, settings=self.settings, verifier=self.verifier,
                                   clerk_deleter=self.deleter, phone_service=phone)
        self._user('c_stranger')
        for token in ('stale:x', 'c_stranger:google'):
            with self.assertRaises(DomainHTTPException):
                svc.change_phone(user, phone='+77029998877', verification_id='v', code='123456',
                                 clerk_session_token=token, current_session_id=current)
        self.assertEqual(phone.calls, [])  # no proof, no code consumed
        result = svc.change_phone(user, phone='+77029998877', verification_id='v', code='123456',
                                  clerk_session_token='c_google:google', current_session_id=current)
        self.assertEqual(phone.calls, [('+77029998877', True)])
        self.assertEqual(result.phone, '+77029998877')
        self.assertEqual(self._live(user), [current])


if __name__ == '__main__':
    unittest.main()
