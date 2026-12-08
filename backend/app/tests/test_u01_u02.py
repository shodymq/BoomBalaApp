"""Antigravity acceptance of 5b8f3e6: U-01 (Apple result aggregation over all
linked identities) and U-02 (fail-closed production guard)."""

from __future__ import annotations

from datetime import UTC, datetime
import unittest
from unittest import mock

from sqlalchemy import create_engine, select
from sqlalchemy.orm import sessionmaker
from sqlalchemy.pool import StaticPool

from app.core.config.validation import ProductionConfigurationError, validate_runtime_configuration
from app.db.models import Base, MobileUser, MobileUserIdentity
from app.modules.mobile_account_deletion.clerk_deleter import IdentityDeletionResult
from app.modules.mobile_account_deletion.service import AccountDeletionService, aggregate_apple
from app.tests.test_production_guards import production_settings


class PerSubjectDeleter:
    def __init__(self, apple: dict[str, str], is_apple: dict[str, bool] | None = None) -> None:
        self.apple = apple
        self._is_apple = is_apple
        self.calls: list[tuple[str, bool]] = []

    def delete(self, subject: str, *, apple_already_revoked: bool = False) -> IdentityDeletionResult:
        self.calls.append((subject, apple_already_revoked))
        result = 'revoked' if apple_already_revoked else self.apple.get(subject, 'not_applicable')
        return IdentityDeletionResult(deleted=True, apple=result)


class AppleAwareDeleter(PerSubjectDeleter):
    def is_apple(self, subject: str) -> bool | None:
        return self._is_apple.get(subject) if self._is_apple is not None else None


class U01AggregationTests(unittest.TestCase):
    def setUp(self) -> None:
        engine = create_engine('sqlite://', connect_args={'check_same_thread': False}, poolclass=StaticPool)
        Base.metadata.create_all(engine)
        self.db = sessionmaker(bind=engine, expire_on_commit=False)()

    def _user(self, *subjects: str, revoked: bool = False) -> MobileUser:
        user = MobileUser(email='p@x.kz', clerk_user_id=subjects[0], is_active=False,
                          deleted_at=datetime.now(UTC),
                          apple_revoked_at=datetime.now(UTC) if revoked else None)
        self.db.add(user)
        self.db.flush()
        for s in subjects:
            self.db.add(MobileUserIdentity(mobile_user_id=user.id, provider='clerk', subject=s))
        self.db.commit()
        return user

    def _finish(self, user, deleter):
        svc = AccountDeletionService(session=self.db, profile_service=mock.MagicMock(),
                                     verifier=mock.MagicMock(), clerk_deleter=deleter)
        return svc._finish(user)

    def test_aggregate_rule(self) -> None:
        self.assertEqual(aggregate_apple([]), 'not_applicable')
        self.assertEqual(aggregate_apple(['not_applicable', 'revoked']), 'revoked')
        self.assertEqual(aggregate_apple(['revoked', 'not_confirmed']), 'not_confirmed')

    def test_secondary_apple_identity_that_cannot_be_revoked_is_reported(self) -> None:
        user = self._user('c_google', 'c_apple')
        deleter = PerSubjectDeleter({'c_google': 'not_applicable', 'c_apple': 'not_confirmed'})
        out = self._finish(user, deleter)
        self.assertEqual(out.apple_revocation, 'not_confirmed')  # was 'not_applicable' (primary only)
        self.assertEqual([c[0] for c in deleter.calls], ['c_google', 'c_apple'])
        self.assertEqual(self.db.scalars(select(MobileUserIdentity)).all(), [])

    def test_code_revocation_is_credited_to_the_single_apple_identity_only(self) -> None:
        user = self._user('c_google', 'c_apple', revoked=True)
        deleter = AppleAwareDeleter({}, {'c_google': False, 'c_apple': True})
        out = self._finish(user, deleter)
        self.assertEqual(deleter.calls, [('c_google', False), ('c_apple', True)])
        self.assertEqual(out.apple_revocation, 'revoked')

    def test_code_revocation_is_not_credited_when_two_apple_identities_exist(self) -> None:
        user = self._user('c_apple1', 'c_apple2', revoked=True)
        deleter = AppleAwareDeleter({'c_apple1': 'not_confirmed', 'c_apple2': 'not_confirmed'},
                                    {'c_apple1': True, 'c_apple2': True})
        out = self._finish(user, deleter)
        self.assertEqual(deleter.calls, [('c_apple1', False), ('c_apple2', False)])
        self.assertEqual(out.apple_revocation, 'not_confirmed')


class U02GuardTests(unittest.TestCase):
    def test_production_refuses_linked_account_phone_sign_in(self) -> None:
        with self.assertRaises(ProductionConfigurationError) as ctx:
            validate_runtime_configuration(production_settings(whatsapp_otp_linked_account_sign_in=True))
        self.assertIn('WHATSAPP_OTP_LINKED_ACCOUNT_SIGN_IN', str(ctx.exception))

    def test_production_default_is_unaffected(self) -> None:
        validate_runtime_configuration(production_settings())


if __name__ == '__main__':
    unittest.main()
