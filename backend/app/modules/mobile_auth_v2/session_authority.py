"""Contract for independently stored session authorization and revocation.

Only synthetic implementations exist at this stage. A restored database and
its cache cannot act as this authority. Implementations must verify freshness,
deny missing state and make a revocation durable ahead of returning success.
"""
from typing import Protocol


class V2AuthorityUnavailable(RuntimeError):
    """Transient failure must not masquerade as a completed revocation."""


class V2SessionAuthority(Protocol):
    def authorize_new(self, user_id: str, session_id: str, generation: int) -> bool: ...

    def is_current(self, user_id: str, session_id: str, generation: int) -> bool: ...

    def revoke(self, user_id: str, session_id: str, generation: int) -> bool: ...
