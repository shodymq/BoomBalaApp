"""Pure checkpoint replay for restore acceptance; does not enable Auth V2."""
from dataclasses import dataclass, field

from .checkpoint_journal import CheckpointEvent
from .session_authority import V2AuthorityUnavailable


@dataclass
class AccountFloor:
    generation: int = 1
    handle_revision: int = 1
    sessions: set[str] = field(default_factory=set, repr=False)
    issued_sessions: set[str] = field(default_factory=set, repr=False)
    pending_operation: str | None = field(default=None, repr=False)
    erased: bool = False

    @property
    def active(self) -> bool:
        return not self.erased and self.pending_operation is None


def replay_checkpoint(events: list[CheckpointEvent]) -> dict[str, AccountFloor]:
    accounts: dict[str, AccountFloor] = {}
    for event in events:
        kind, uid, generation, sid, operation, handle = event.fields()
        current = accounts.get(uid)
        valid = False
        if kind == 'enroll':
            valid = current is None and generation == 1 and all(x is None for x in (sid, operation, handle))
            if valid:
                accounts[uid] = AccountFloor()
        elif current is not None and not current.erased:
            if kind == 'password_committed':
                valid = (current.pending_operation is not None and operation == current.pending_operation
                         and generation == current.generation + 1 and handle is None
                         and (sid is None or sid not in current.issued_sessions))
                if valid:
                    current.generation = generation
                    current.pending_operation = None
                    if sid is not None:
                        current.sessions.add(sid)
                        current.issued_sessions.add(sid)
            elif current.active and generation == current.generation:
                if kind == 'authorize_session':
                    valid = sid is not None and sid not in current.issued_sessions and operation is None and handle is None
                    if valid:
                        current.sessions.add(sid)
                        current.issued_sessions.add(sid)
                elif kind in {'revoke_session', 'revoke_others', 'erase_account'}:
                    valid = sid in current.sessions and operation is None and handle is None
                    if valid:
                        if kind == 'revoke_session':
                            current.sessions.remove(sid)
                        elif kind == 'revoke_others':
                            current.sessions.intersection_update({sid})
                        else:
                            current.sessions.clear()
                            current.erased = True
                elif kind == 'password_pending':
                    valid = sid in current.sessions and operation is not None and handle is None
                    if valid:
                        current.pending_operation = operation
                        current.sessions.clear()
                elif kind == 'advance_handle':
                    valid = sid in current.sessions and operation is None and handle == current.handle_revision + 1
                    if valid:
                        current.handle_revision = handle
        if not valid:
            raise V2AuthorityUnavailable('Checkpoint history violates the account transition contract')
    return accounts
