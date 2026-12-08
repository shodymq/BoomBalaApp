"""Deletion journal: written before commit, fail-closed where required, and
replayable after a database restore."""

from __future__ import annotations

import json
import tempfile
import unittest
from pathlib import Path

from sqlalchemy import create_engine, update
from sqlalchemy.orm import Session, sessionmaker
from sqlalchemy.pool import StaticPool

from app.core.exceptions.http import DomainHTTPException
from app.db.models import Base
from app.db.models.mobile_user import MobileUser
from app.modules.mobile_account_deletion.clerk_deleter import IdentityDeletionResult
from app.modules.mobile_account_deletion.journal import DeletionJournal
from app.modules.mobile_account_deletion.service import AccountDeletionService


class _Deleter:
    def delete(self, clerk_user_id):  # noqa: ANN001
        return IdentityDeletionResult(deleted=True)


class _Profile:
    def delete_avatar(self, user):  # noqa: ANN001
        return None


class JournalTests(unittest.TestCase):
    def setUp(self) -> None:
        self.engine = create_engine('sqlite://', connect_args={'check_same_thread': False}, poolclass=StaticPool)
        Base.metadata.create_all(self.engine)
        self.Session = sessionmaker(bind=self.engine, autoflush=False, expire_on_commit=False, class_=Session)
        self.tmp = tempfile.TemporaryDirectory()
        self.path = Path(self.tmp.name) / 'journal' / 'deletions.jsonl'

    def tearDown(self) -> None:
        self.tmp.cleanup()

    def _service(self, session, journal):  # noqa: ANN001
        return AccountDeletionService(session=session, profile_service=_Profile(), verifier=None,
                                      clerk_deleter=_Deleter(), journal=journal)

    def _user(self, email='j@example.com') -> str:
        with self.Session() as s:
            u = MobileUser(email=email, first_name='Aigerim', is_active=True)
            s.add(u)
            s.commit()
            return u.id

    def test_erasure_is_journaled_without_personal_data(self) -> None:
        uid = self._user()
        with self.Session() as s:
            out = self._service(s, DeletionJournal(str(self.path), required=True)).request_deletion(
                s.get(MobileUser, uid), channel='app')
        self.assertEqual(out.status, 'deleted')
        text = self.path.read_text()
        record = json.loads(text.strip())
        self.assertEqual((record['user_id'], record['channel']), (uid, 'app'))
        self.assertNotIn('example.com', text)
        self.assertNotIn('Aigerim', text)

    def test_required_journal_fails_closed_and_nothing_is_erased(self) -> None:
        uid = self._user()
        blocked = Path(self.tmp.name) / 'a-file'
        blocked.write_text('x')
        for journal in (DeletionJournal(str(blocked / 'j.jsonl'), required=True),  # parent is a file
                        DeletionJournal(None, required=True)):                     # not configured
            with self.Session() as s:
                with self.assertRaises(DomainHTTPException) as ctx:
                    self._service(s, journal).request_deletion(s.get(MobileUser, uid), channel='app')
                self.assertEqual((ctx.exception.status_code, ctx.exception.code),
                                 (503, 'deletion_journal_unavailable'))
                s.rollback()
            with self.Session() as s:
                u = s.get(MobileUser, uid)
                self.assertIsNone(u.deleted_at)
                self.assertEqual(u.email, 'j@example.com')  # rolled back, still intact

    def test_optional_journal_does_not_block_erasure(self) -> None:
        uid = self._user()
        with self.Session() as s:
            out = self._service(s, DeletionJournal(None, required=False)).request_deletion(
                s.get(MobileUser, uid), channel='app')
        self.assertEqual(out.status, 'deleted')

    def test_replay_reerases_a_restored_account_and_is_idempotent(self) -> None:
        uid = self._user()
        other = self._user('keep@example.com')  # never erased: must stay untouched
        journal = DeletionJournal(str(self.path), required=True)
        with self.Session() as s:
            self._service(s, journal).request_deletion(s.get(MobileUser, uid), channel='app')
        # Simulate restoring a backup taken BEFORE the erasure.
        with self.Session() as s:
            # (a real restore replaces the files underneath the ORM, so use Core)
            s.execute(update(MobileUser).where(MobileUser.id == uid).values(
                email='j@example.com', first_name='Aigerim', is_active=True, deleted_at=None))
            s.commit()
        ids = journal.read_user_ids()
        self.assertEqual(ids, [uid])
        with self.Session() as s:
            svc = self._service(s, journal)
            self.assertEqual([svc.replay_erasure(i) for i in ids], ['erased'])
        with self.Session() as s:
            u = s.get(MobileUser, uid)
            self.assertIsNotNone(u.deleted_at)
            self.assertIsNone(u.email)
            self.assertIsNone(u.first_name)
            self.assertFalse(u.is_active)
            self.assertEqual(s.get(MobileUser, other).email, 'keep@example.com')
            self.assertEqual(self._service(s, journal).replay_erasure(uid), 'already_erased')
            self.assertEqual(self._service(s, journal).replay_erasure('no-such-id'), 'missing')
        self.assertEqual(len(self.path.read_text().strip().splitlines()), 1)  # replay adds no line

    def test_malformed_journal_lines_are_skipped(self) -> None:
        self.path.parent.mkdir(parents=True)
        self.path.write_text('not json\n{"user_id":"u1"}\n{"user_id":"u1"}\n[1]\n{"user_id":5}\n')
        self.assertEqual(DeletionJournal(str(self.path), required=True).read_user_ids(), ['u1'])


if __name__ == '__main__':
    unittest.main()
