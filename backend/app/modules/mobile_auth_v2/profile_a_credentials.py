"""Internal phone/password operations for Profile A (no OTP and no token issuance).

No router imports this module. Route/permission and external checkpoint adapters
must be accepted independently before any session may be issued from it.
"""
from __future__ import annotations

from collections.abc import Callable, Collection
from dataclasses import dataclass
from datetime import UTC, datetime
import hmac
import re
import secrets

from sqlalchemy import Engine, select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from ...core.exceptions.http import DomainHTTPException
from ...core.rate_limit.service import RateLimitService
from ...core.security.passwords import (
    PasswordPolicyError, hash_password, normalize_v2_password, run_dummy_password_verification,
    validate_new_v2_password, verify_password,
)
from ...db.models import MobilePhoneCredential, MobileUser
from .admission import run_v2_kdf
from .foundation import TrustedCredentialState, credential_may_authenticate
from .profile_a_lease import LookupEligibility, VerifiedCohortTransition, unverified_lookup_eligibility

_PHONE = re.compile(r'\+7[0-9]{10}\Z')
_BASE32 = '0123456789ABCDEFGHJKMNPQRSTVWXYZ'


def _opaque_key() -> str:
    value = int.from_bytes(secrets.token_bytes(16), 'big')
    encoded = ''.join(_BASE32[(value >> (i * 5)) & 31] for i in reversed(range(26)))
    check = _BASE32[sum((i + 1) * _BASE32.index(char) for i, char in enumerate(encoded)) % 32]
    return encoded + check


def _error(code: str, status: int) -> DomainHTTPException:
    return DomainHTTPException(code=code, status_code=status, message='Unable to complete authentication.')


@dataclass(frozen=True, repr=False)
class PendingRegistration:
    user_id: str
    account_key: str


class ProfileACredentials:
    def __init__(self, *, engine: Engine, limiter: RateLimitService, lookup_key: bytes,
                 key_version: int, consent_versions: Collection[str]):
        if len(lookup_key) < 32 or key_version < 1:
            raise ValueError('A dedicated V2 keyed digest configuration is required')
        self._engine = engine
        self._limiter = limiter
        self._lookup_key = lookup_key
        self._version = key_version
        self._consent_versions = frozenset(consent_versions)

    def _digest(self, purpose: str, value: str) -> str:
        return hmac.digest(self._lookup_key, f'auth-v2:{purpose}:{value}'.encode(), 'sha256').hex()

    def _lookup(self, number: str) -> str:
        # API boundary must supply canonical validated E.164. Do not normalise
        # by silently deleting arbitrary letters or interpreting other markets.
        if not _PHONE.fullmatch(number):
            raise _error('validation_error', 422)
        return self._digest('lookup', number)

    def _hash(self, lookup: str, client: str, work: Callable):
        return run_v2_kdf(self._engine, self._limiter, account_fingerprint=lookup,
                          client_fingerprint=client, work=work)

    def register(
        self, db: Session, *, number: str, password: str, consent_version: str,
        client_fingerprint: str, transition: VerifiedCohortTransition | None,
    ) -> PendingRegistration:
        """Stage a new account in the caller transaction without committing.

        The caller must establish the independent credential checkpoint before
        treating this as a successful registration. No V2 data is imported from
        legacy/social accounts and no registration reward is issued here.
        """
        if transition is None or transition.activated_at is not None:
            raise _error('feature_unavailable', 404)
        lookup = self._lookup(number)
        if consent_version not in self._consent_versions:
            raise _error('validation_error', 422)
        try:
            normalised = validate_new_v2_password(password)
        except PasswordPolicyError:
            raise _error('validation_error', 422) from None
        hashed = self._hash(lookup, client_fingerprint, lambda: hash_password(normalised))
        key = _opaque_key()
        try:
            with db.begin_nested():
                if db.scalar(select(MobileUser.id).where(MobileUser.phone == number)) is not None:
                    raise _error('credential_unavailable', 409)
                user = MobileUser(is_active=True, privacy_consent_at=datetime.now(UTC),
                                  privacy_consent_version=consent_version)
                db.add(user)
                db.flush()
                db.add(MobilePhoneCredential(user_id=user.id, state='unverified', lookup_mode='no_otp_launch',
                                             generation=1, key_version=self._version, lookup_digest=lookup,
                                             handle_digest=self._digest('handle', key), password_hash=hashed))
                db.flush()
        except IntegrityError as exc:
            # A concurrent retry may conflict with the unique active lookup.
            # Unexpected DB invariant errors still surface to operators.
            if getattr(getattr(exc.orig, 'diag', None), 'constraint_name', None) != 'uq_v2_active_lookup':
                raise
            raise _error('credential_unavailable', 409) from None
        grouped = '-'.join(key[i:i + 5] for i in range(0, len(key), 5))
        return PendingRegistration(user.id, grouped)

    def authenticate_lookup(
        self, db: Session, *, number: str, password: str, client_fingerprint: str,
        transition: VerifiedCohortTransition | None,
        trusted_lookup: Callable[[str], TrustedCredentialState | None] | None,
    ) -> MobileUser:
        """Check phone/password, then revalidate under account → credential locks.

        The lock remains held for a future caller to use the existing session
        issuer in the same transaction. No tokens are created by this method.
        """
        lookup = self._lookup(number)
        try:
            normalised = normalize_v2_password(password)
        except PasswordPolicyError:
            raise _error('invalid_credentials', 401) from None
        stmt = select(MobilePhoneCredential).where(
            MobilePhoneCredential.key_version == self._version,
            MobilePhoneCredential.lookup_digest == lookup,
            MobilePhoneCredential.state == 'unverified',
        )
        candidate = db.scalar(stmt)
        generation = candidate.generation if candidate is not None else None
        snapshot_hash = candidate.password_hash if candidate is not None else None
        def check() -> bool:
            if snapshot_hash is None:
                run_dummy_password_verification(normalised)
                return False
            return verify_password(normalised, snapshot_hash)
        if not self._hash(lookup, client_fingerprint, check) or candidate is None:
            raise _error('invalid_credentials', 401)
        user = db.scalar(select(MobileUser).where(MobileUser.id == candidate.user_id)
                         .execution_options(populate_existing=True).with_for_update())
        cred = db.scalar(stmt.execution_options(populate_existing=True).with_for_update())
        if (user is None or not user.is_active or user.deleted_at is not None or cred is None
                or cred.user_id != user.id or cred.generation != generation
                or cred.password_hash != snapshot_hash
                or db.scalar(select(MobileUser.id).where(MobileUser.phone == number)) is not None
                or unverified_lookup_eligibility(cred, now=datetime.now(UTC), transition=transition)
                is not LookupEligibility.ELIGIBLE
                or not credential_may_authenticate(cred, trusted_lookup)):
            raise _error('invalid_credentials', 401)
        return user
