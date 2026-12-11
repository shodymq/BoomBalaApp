"""Typed Auth V2 authority for isolated E2E; never auto-installed at runtime."""
from dataclasses import dataclass

from .checkpoint_journal import CheckpointEvent, WitnessedCheckpointJournal
from .checkpoint_replay import AccountFloor, replay_checkpoint
from .foundation import TrustedCredentialState


@dataclass(frozen=True)
class RestorableCredentialState(TrustedCredentialState):
    handle_revision: int = 1


class RehearsalCheckpointAuthority:
    """Operate against a witnessed journal in disposable restore tests only.

    Full replay is deliberate here. Production needs an accepted independent
    witness and a separately verified bounded read path.
    """

    def __init__(self, journal: WitnessedCheckpointJournal):
        self._journal = journal

    def _snapshot(self):
        head, events = self._journal.verified_history()
        return head, replay_checkpoint(events)

    def _mutate(self, uid, build):
        head, accounts = self._snapshot()
        event = build(accounts.get(uid))
        if event is None:
            return False
        self._journal.append(event, expected=head)
        return True

    @staticmethod
    def _current(state: AccountFloor | None, generation: int, sid: str | None = None) -> bool:
        return bool(state and state.active and state.generation == generation
                    and (sid is None or sid in state.sessions))

    def lookup(self, uid: str) -> RestorableCredentialState | None:
        _, accounts = self._snapshot()
        state = accounts.get(uid)
        if state is None:
            return None
        return RestorableCredentialState(state.generation, state.active, state.handle_revision)

    def enroll(self, uid: str, generation: int) -> bool:
        return self._mutate(uid, lambda s: CheckpointEvent('enroll', uid, 1)
                            if s is None and generation == 1 else None)

    def authorize_new(self, uid: str, sid: str, generation: int) -> bool:
        return self._mutate(uid, lambda s: CheckpointEvent('authorize_session', uid, generation, session_id=sid)
                            if self._current(s, generation) and sid not in s.issued_sessions else None)

    def is_current(self, uid: str, sid: str, generation: int) -> bool:
        _, accounts = self._snapshot()
        return self._current(accounts.get(uid), generation, sid)

    def revoke(self, uid: str, sid: str, generation: int) -> bool:
        head, accounts = self._snapshot()
        state = accounts.get(uid)
        if state is None or sid not in state.issued_sessions:
            return False
        if not self._current(state, generation, sid):
            # The named previously issued session is already unusable.
            return sid not in state.sessions
        self._journal.append(CheckpointEvent('revoke_session', uid, generation, session_id=sid), expected=head)
        return True

    def revoke_other_sessions(self, uid: str, sid: str, generation: int) -> bool:
        return self._mutate(uid, lambda s: CheckpointEvent('revoke_others', uid, generation, session_id=sid)
                            if self._current(s, generation, sid) else None)

    def erase_account(self, uid: str, sid: str, generation: int) -> bool:
        return self._mutate(uid, lambda s: CheckpointEvent('erase_account', uid, generation, session_id=sid)
                            if self._current(s, generation, sid) else None)

    def advance_handle_revision(self, uid: str, sid: str, generation: int, stored: int) -> int | None:
        head, accounts = self._snapshot()
        state = accounts.get(uid)
        if not self._current(state, generation, sid) or state.handle_revision < stored:
            return None
        revision = state.handle_revision + 1
        self._journal.append(CheckpointEvent('advance_handle', uid, generation, session_id=sid,
                                             handle_revision=revision), expected=head)
        return revision

    def begin_password_change(self, uid: str, sid: str, generation: int, operation: str) -> bool:
        return self._mutate(uid, lambda s: CheckpointEvent('password_pending', uid, generation, session_id=sid,
                                                         operation_id=operation)
                            if self._current(s, generation, sid) else None)

    def finish_password_change(self, uid: str, generation: int, operation: str) -> bool:
        return self._mutate(uid, lambda s: CheckpointEvent('password_committed', uid, generation + 1,
                                                         operation_id=operation)
                            if s and not s.erased and s.generation == generation and s.pending_operation == operation
                            else None)
