"""Durable journal primitive for isolated Profile A restore rehearsals.

The witness is an independently durable compare-and-swap service, not a
second read of this database. No production adapter or bootstrap fallback.
"""
from contextlib import closing
from dataclasses import dataclass
from hashlib import sha256
import json
from pathlib import Path
from re import fullmatch
import sqlite3
from typing import Protocol

from .session_authority import V2AuthorityUnavailable

_KINDS = frozenset({
    'enroll', 'authorize_session', 'revoke_session', 'revoke_others',
    'password_pending', 'password_committed', 'advance_handle', 'erase_account',
})
_SCHEMA = """
CREATE TABLE checkpoint_head (
    singleton INTEGER PRIMARY KEY CHECK (singleton = 1),
    sequence INTEGER NOT NULL CHECK (sequence >= 0),
    digest TEXT NOT NULL
);
CREATE TABLE checkpoint_event (
    sequence INTEGER PRIMARY KEY,
    kind TEXT NOT NULL,
    account_id TEXT NOT NULL,
    generation INTEGER NOT NULL,
    session_id TEXT,
    operation_id TEXT,
    handle_revision INTEGER,
    digest TEXT NOT NULL
);
"""


@dataclass(frozen=True)
class CheckpointStamp:
    sequence: int
    digest: str


@dataclass(frozen=True, repr=False)
class CheckpointEvent:
    kind: str
    account_id: str
    generation: int
    session_id: str | None = None
    operation_id: str | None = None
    handle_revision: int | None = None

    def fields(self):
        if self.kind not in _KINDS or fullmatch('[0-9a-f]{32}', self.account_id) is None:
            raise ValueError('Invalid checkpoint operation identity')
        for opaque in (self.session_id, self.operation_id):
            if opaque is not None and fullmatch('[0-9a-f]{32}', opaque) is None:
                raise ValueError('Invalid checkpoint operation identity')
        if self.generation is None:
            raise ValueError('Checkpoint generation is required')
        for counter in (self.generation, self.handle_revision):
            if counter is not None and (type(counter) is not int or not 0 < counter < 2**63):
                raise ValueError('Invalid checkpoint generation')
        return (self.kind, self.account_id, self.generation, self.session_id,
                self.operation_id, self.handle_revision)


class CheckpointWitness(Protocol):
    def read(self, instance: str) -> CheckpointStamp | None:
        """Read the independently verified latest stamp, never a cached fallback."""
        ...

    def advance(self, instance: str, old: CheckpointStamp, new: CheckpointStamp) -> bool:
        """Durably and atomically compare-and-swap the independently witnessed stamp."""
        ...


def checkpoint_genesis(instance: str) -> CheckpointStamp:
    if fullmatch('[0-9a-f]{32}', instance) is None:
        raise ValueError('Invalid checkpoint instance')
    return CheckpointStamp(0, sha256(('auth-v2-checkpoint-v1:' + instance).encode()).hexdigest())


def _next(head: CheckpointStamp, event: CheckpointEvent) -> CheckpointStamp:
    sequence = head.sequence + 1
    body = json.dumps([head.digest, sequence, *event.fields()], separators=(',', ':')).encode('ascii')
    return CheckpointStamp(sequence, sha256(body).hexdigest())


class WitnessedCheckpointJournal:
    def __init__(self, path: Path, *, instance: str, witness: CheckpointWitness):
        self._genesis = checkpoint_genesis(instance)
        if not path.is_absolute():
            raise ValueError('Checkpoint path must be absolute')
        self._uri = path.as_uri() + '?mode=rw'
        self._instance = instance
        self._witness = witness

    def _connect(self):
        conn = sqlite3.connect(self._uri, uri=True, isolation_level=None, timeout=2)
        try:
            conn.execute('PRAGMA synchronous=FULL')
        except Exception:
            conn.close()
            raise
        return conn

    def _verified_head(self, conn) -> CheckpointStamp:
        head = conn.execute('SELECT sequence, digest FROM checkpoint_head WHERE singleton=1').fetchone()
        if head is None or self._witness.read(self._instance) != CheckpointStamp(*head):
            raise V2AuthorityUnavailable('Checkpoint is missing, stale, or between confirmed states')
        return CheckpointStamp(*head)

    def append(self, event: CheckpointEvent, *, expected: CheckpointStamp) -> CheckpointStamp:
        """Fsync event and advance its witness before returning success.

        An uncertain outcome quarantines the journal until independent
        reconciliation. Requests may not reset the head or discard an event.
        """
        event.fields()
        try:
            with closing(self._connect()) as conn:
                conn.execute('BEGIN IMMEDIATE')
                previous = self._verified_head(conn)
                if previous != expected:
                    raise V2AuthorityUnavailable('Checkpoint changed before write')
                new = _next(previous, event)
                conn.execute('INSERT INTO checkpoint_event VALUES (?,?,?,?,?,?,?,?)',
                             (new.sequence, *event.fields(), new.digest))
                conn.execute('UPDATE checkpoint_head SET sequence=?, digest=? WHERE singleton=1',
                             (new.sequence, new.digest))
                conn.commit()
            if not self._witness.advance(self._instance, previous, new):
                raise V2AuthorityUnavailable('Checkpoint witness did not confirm the update')
            return new
        except (sqlite3.Error, OSError) as exc:
            raise V2AuthorityUnavailable('Checkpoint storage unavailable') from exc

    def verified_history(self) -> tuple[CheckpointStamp, list[CheckpointEvent]]:
        """Verify the entire journal for restore/preflight, not a per-request hot path."""
        try:
            with closing(self._connect()) as conn:
                conn.execute('BEGIN')
                expected = self._verified_head(conn)
                current = self._genesis
                events = []
                for sequence, *fields, digest in conn.execute(
                    'SELECT sequence,kind,account_id,generation,session_id,operation_id,handle_revision,digest '
                    'FROM checkpoint_event ORDER BY sequence'
                ):
                    event = CheckpointEvent(*fields)
                    current = _next(current, event)
                    if (sequence, digest) != (current.sequence, current.digest):
                        raise V2AuthorityUnavailable('Checkpoint history failed verification')
                    events.append(event)
                if current != expected:
                    raise V2AuthorityUnavailable('Checkpoint history does not reach its witnessed head')
                return expected, events
        except (sqlite3.Error, OSError, ValueError, TypeError) as exc:
            raise V2AuthorityUnavailable('Checkpoint history unavailable') from exc
