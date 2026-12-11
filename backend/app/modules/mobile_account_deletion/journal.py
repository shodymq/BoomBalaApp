"""Minimal durable deletion journal, kept OUTSIDE the database.

Why: erased accounts live on in database backups. Restoring a dump made before
`deleted_at` was set would bring the person back. The journal is an append-only
file of opaque account ids (never names, e-mails or phones) that survives a
database restore, so the erasure can be replayed (scripts/replay_deletion_journal.py).

It records `{"v":1,"user_id":...,"erased_at":...,"channel":...}` per line. A line
is written (fsync) BEFORE the erasure transaction commits, so a crash can leave
an id journaled but not erased (replay then finishes the erasure the person
asked for) but never the other way round.

Operational contract for DevOps (see docs/account-deletion): the file must be on
storage that a database restore does not touch, must never be rotated or
pruned by the 14-day backup retention, and must be copied off-host
(versioned / append-only) because a full-server snapshot restore would also
roll it back.
"""

from __future__ import annotations

import json
import logging
import os
from datetime import UTC, datetime
from pathlib import Path

from ...core.exceptions.http import DomainHTTPException

logger = logging.getLogger(__name__)


class DeletionJournal:
    def __init__(self, path: str | None, *, required: bool) -> None:
        self._path = Path(path) if path else None
        self._required = required

    @property
    def configured(self) -> bool:
        return self._path is not None

    @property
    def required_and_configured(self) -> bool:
        return self._required and self.configured

    def record(self, user_id: str, channel: str | None) -> None:
        """Durably append one line, or raise when the journal is required and unusable."""
        if self._path is None:
            if self._required:
                raise self._unavailable('ACCOUNT_DELETION_JOURNAL_PATH is not configured')
            return
        line = json.dumps(
            {
                'v': 1,
                'user_id': user_id,
                'erased_at': datetime.now(UTC).isoformat(),
                'channel': (channel or '')[:64],
            },
            separators=(',', ':'),
        ) + '\n'
        try:
            self._path.parent.mkdir(parents=True, exist_ok=True)
            fd = os.open(self._path, os.O_WRONLY | os.O_APPEND | os.O_CREAT, 0o600)
            try:
                os.write(fd, line.encode('utf-8'))  # one write: atomic for an O_APPEND line
                os.fsync(fd)
            finally:
                os.close(fd)
        except OSError as exc:
            if self._required:
                raise self._unavailable(type(exc).__name__) from exc
            logger.warning('Deletion journal not written (%s)', type(exc).__name__)

    @staticmethod
    def _unavailable(reason: str) -> DomainHTTPException:
        logger.error('Deletion journal unavailable: %s', reason)
        return DomainHTTPException(
            code='deletion_journal_unavailable',
            message='Account deletion is temporarily unavailable. Try again later.',
            status_code=503,
        )

    def read_user_ids(self) -> list[str]:
        """Distinct journaled ids, oldest first. Unreadable lines are skipped."""
        if self._path is None or not self._path.exists():
            return []
        seen: dict[str, None] = {}
        with self._path.open('r', encoding='utf-8') as handle:
            for raw in handle:
                try:
                    uid = json.loads(raw).get('user_id')
                except (ValueError, AttributeError):
                    logger.warning('Skipping a malformed deletion journal line')
                    continue
                if isinstance(uid, str) and uid:
                    seen.setdefault(uid)
        return list(seen)
