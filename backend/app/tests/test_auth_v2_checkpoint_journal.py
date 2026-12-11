"""Restart and stale-checkpoint tests without any application or production DB."""
from concurrent.futures import ThreadPoolExecutor
from contextlib import closing
from pathlib import Path
import sqlite3
from tempfile import TemporaryDirectory
from unittest import TestCase
from uuid import uuid4

from app.modules.mobile_auth_v2.checkpoint_authority import RehearsalCheckpointAuthority
from app.modules.mobile_auth_v2.checkpoint_journal import (
    _SCHEMA, CheckpointEvent, CheckpointStamp, WitnessedCheckpointJournal, checkpoint_genesis,
)
from app.modules.mobile_auth_v2.checkpoint_replay import replay_checkpoint
from app.modules.mobile_auth_v2.session_authority import V2AuthorityUnavailable


class FixtureWitness:
    """Separate durable database; independent operations continue after process restart."""

    def __init__(self, path):
        self.path = path

    def read(self, scope):
        with closing(sqlite3.connect(self.path)) as db:
            row = db.execute('SELECT seq,digest FROM witness WHERE scope=?', (scope,)).fetchone()
        return CheckpointStamp(*row) if row else None

    def advance(self, scope, old, new):
        with closing(sqlite3.connect(self.path)) as db:
            count = db.execute('UPDATE witness SET seq=?, digest=? WHERE scope=? AND seq=? AND digest=?',
                               (new.sequence, new.digest, scope, old.sequence, old.digest)).rowcount
            db.commit()
            return count == 1


def create_rehearsal_journal(root: Path) -> WitnessedCheckpointJournal:
    scope = uuid4().hex
    stamp = checkpoint_genesis(scope)
    local, witness_path = root / 'fixture-checkpoint.sqlite', root / 'fixture-witness.sqlite'
    with closing(sqlite3.connect(local)) as db:
        db.executescript(_SCHEMA)
        db.execute('INSERT INTO checkpoint_head VALUES (1,?,?)', (0, stamp.digest))
        db.commit()
    with closing(sqlite3.connect(witness_path)) as db:
        db.execute('CREATE TABLE witness (scope TEXT PRIMARY KEY, seq INTEGER, digest TEXT)')
        db.execute('INSERT INTO witness VALUES (?,?,?)', (scope, 0, stamp.digest))
        db.commit()
    return WitnessedCheckpointJournal(local, instance=scope, witness=FixtureWitness(witness_path))


class CheckpointJournalTests(TestCase):
    def setUp(self):
        directory = TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        root = Path(directory.name).resolve()
        self.local = root / 'checkpoint.sqlite'
        self.witness_path = root / 'witness.sqlite'
        self.backup = root / 'snapshot.sqlite'
        self.scope = uuid4().hex
        self.zero = checkpoint_genesis(self.scope)
        with closing(sqlite3.connect(self.local)) as db:
            db.executescript(_SCHEMA)
            db.execute('INSERT INTO checkpoint_head VALUES (1,?,?)', (0, self.zero.digest))
            db.commit()
            with closing(sqlite3.connect(self.backup)) as snapshot:
                db.backup(snapshot)
        with closing(sqlite3.connect(self.witness_path)) as db:
            db.execute('CREATE TABLE witness (scope TEXT PRIMARY KEY, seq INTEGER, digest TEXT)')
            db.execute('INSERT INTO witness VALUES (?,?,?)', (self.scope, 0, self.zero.digest))
            db.commit()
        self.witness = FixtureWitness(self.witness_path)
        self.journal = WitnessedCheckpointJournal(self.local, instance=self.scope, witness=self.witness)
        self.account = uuid4().hex

    def test_restart_and_stale_snapshot_never_reopen_revoked_state(self):
        first = CheckpointEvent('enroll', self.account, 1)
        second = CheckpointEvent('erase_account', self.account, 1, session_id=uuid4().hex)
        one = self.journal.append(first, expected=self.zero)
        two = self.journal.append(second, expected=one)
        restarted = WitnessedCheckpointJournal(self.local, instance=self.scope,
                                                witness=FixtureWitness(self.witness_path))
        self.assertEqual(restarted.verified_history(), (two, [first, second]))
        restored = WitnessedCheckpointJournal(self.backup, instance=self.scope, witness=self.witness)
        with self.assertRaises(V2AuthorityUnavailable):
            restored.verified_history()
        with self.assertRaises(V2AuthorityUnavailable):
            restored.append(first, expected=self.zero)
        self.assertEqual(self.witness.read(self.scope), two)

    def test_unconfirmed_mutation_quarantines_without_rewinding(self):
        event = CheckpointEvent('erase_account', self.account, 1)
        self.witness.advance = lambda *_: False
        with self.assertRaises(V2AuthorityUnavailable):
            self.journal.append(event, expected=self.zero)
        self.assertEqual(self.witness.read(self.scope), self.zero)
        with self.assertRaises(V2AuthorityUnavailable):
            self.journal.verified_history()
        with self.assertRaises(V2AuthorityUnavailable):
            self.journal.append(event, expected=self.zero)

    def test_conflicting_writes_have_exactly_one_winner(self):
        def append(event):
            try:
                return self.journal.append(event, expected=self.zero)
            except V2AuthorityUnavailable:
                return None

        first = CheckpointEvent('enroll', self.account, 1)
        second = CheckpointEvent('enroll', uuid4().hex, 1)
        with ThreadPoolExecutor(max_workers=2) as workers:
            results = list(workers.map(append, (first, second)))
        self.assertEqual(sum(value is not None for value in results), 1)
        stamp, written = self.journal.verified_history()
        self.assertEqual(written, [first if results[0] else second])
        self.assertEqual(self.witness.read(self.scope), stamp)

    def test_missing_witness_and_broken_history_deny_access(self):
        first = CheckpointEvent('enroll', self.account, 1)
        self.journal.append(first, expected=self.zero)
        with closing(sqlite3.connect(self.local)) as db:
            db.execute("UPDATE checkpoint_event SET kind='erase_account' WHERE sequence=1")
            db.commit()
        with self.assertRaises(V2AuthorityUnavailable):
            self.journal.verified_history()
        with closing(sqlite3.connect(self.witness_path)) as db:
            db.execute('DELETE FROM witness')
            db.commit()
        with self.assertRaises(V2AuthorityUnavailable):
            self.journal.verified_history()

    def test_authority_enforces_pending_fences_and_tombstones_after_restart(self):
        authority = RehearsalCheckpointAuthority(self.journal)
        uid, sid, other, third, operation = [uuid4().hex for _ in range(5)]
        self.assertTrue(authority.enroll(uid, 1))
        self.assertTrue(authority.authorize_new(uid, sid, 1))
        self.assertTrue(authority.authorize_new(uid, other, 1))
        self.assertTrue(authority.revoke_other_sessions(uid, sid, 1))
        self.assertTrue(authority.is_current(uid, sid, 1))
        self.assertFalse(authority.is_current(uid, other, 1))
        self.assertEqual(authority.advance_handle_revision(uid, sid, 1, 1), 2)
        self.assertTrue(authority.begin_password_change(uid, sid, 1, operation))
        self.assertFalse(authority.authorize_new(uid, third, 1))
        self.assertFalse(authority.authorize_new(uid, third, 2))
        self.assertFalse(authority.finish_password_change(uid, 1, uuid4().hex))
        self.assertTrue(authority.finish_password_change(uid, 1, operation))
        self.assertTrue(authority.authorize_new(uid, third, 2))
        self.assertTrue(authority.erase_account(uid, third, 2))
        restarted = RehearsalCheckpointAuthority(WitnessedCheckpointJournal(
            self.local, instance=self.scope, witness=FixtureWitness(self.witness_path),
        ))
        self.assertFalse(restarted.lookup(uid).active)
        self.assertFalse(restarted.authorize_new(uid, other, 2))
        self.assertFalse(restarted.enroll(uid, 1))


class CheckpointReplayTests(TestCase):
    def test_pending_and_terminal_erasure_block_all_old_sessions(self):
        uid, sid, other, op, replacement = [uuid4().hex for _ in range(5)]
        events = [
            CheckpointEvent('enroll', uid, 1),
            CheckpointEvent('authorize_session', uid, 1, session_id=sid),
            CheckpointEvent('authorize_session', uid, 1, session_id=other),
            CheckpointEvent('revoke_others', uid, 1, session_id=sid),
            CheckpointEvent('advance_handle', uid, 1, session_id=sid, handle_revision=2),
        ]
        self.assertEqual(replay_checkpoint(events)[uid].sessions, {sid})
        with self.assertRaises(V2AuthorityUnavailable):
            replay_checkpoint(events + [CheckpointEvent('authorize_session', uid, 1, session_id=other)])
        events.append(CheckpointEvent('password_pending', uid, 1, session_id=sid, operation_id=op))
        pending = replay_checkpoint(events)[uid]
        self.assertFalse(pending.active)
        self.assertEqual(pending.sessions, set())
        with self.assertRaises(V2AuthorityUnavailable):
            replay_checkpoint(events + [CheckpointEvent('password_committed', uid, 2, operation_id=uuid4().hex)])
        events.append(CheckpointEvent('password_committed', uid, 2, session_id=replacement, operation_id=op))
        current = replay_checkpoint(events)[uid]
        self.assertTrue(current.active)
        self.assertEqual((current.generation, current.handle_revision, current.sessions), (2, 2, {replacement}))
        events.append(CheckpointEvent('erase_account', uid, 2, session_id=replacement))
        self.assertFalse(replay_checkpoint(events)[uid].active)
        with self.assertRaises(V2AuthorityUnavailable):
            replay_checkpoint(events + [CheckpointEvent('enroll', uid, 1)])
