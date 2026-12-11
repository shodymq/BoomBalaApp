"""Internal phone/password operations for Profile A (no OTP and no token issuance).

No router imports this module. Route/permission and external checkpoint adapters
must be accepted independently before any session may be issued from it.
"""
from __future__ import annotations

from collections.abc import Callable, Collection
from dataclasses import dataclass
from datetime import UTC, datetime, timedelta
import hmac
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
from ...db.models import MobilePasswordReauthProof, MobilePhoneCredential, MobileSession, MobileUser
from ..mobile_phone_auth.kz_phone import InvalidKazakhstanPhone, normalize_kz_mobile
from .admission import run_v2_kdf
from .foundation import TrustedCredentialState, credential_may_authenticate
from .profile_a_lease import LookupEligibility, VerifiedCohortTransition, unverified_lookup_eligibility

_BASE32 = '0123456789ABCDEFGHJKMNPQRSTVWXYZ'
PASSWORD_PROOF_TTL_SECONDS = 300
_ISOLATED_PROOF_PURPOSES = frozenset({'password_change', 'handle_rotate', 'account_deletion'})


def _opaque_key() -> str:
    value = int.from_bytes(secrets.token_bytes(16), 'big')
    encoded = ''.join(_BASE32[(value >> (i * 5)) & 31] for i in reversed(range(26)))
    check = _BASE32[sum((i + 1) * _BASE32.index(char) for i, char in enumerate(encoded)) % 32]
    return encoded + check


def _parse_account_key(value: str) -> str | None:
    if len(value) > 40 or not value.isascii():
        return None
    compact = value.replace('-', '').upper()
    if len(compact) != 27 or any(c not in _BASE32 for c in compact):
        return None
    body = compact[:-1]
    check = _BASE32[sum((i + 1) * _BASE32.index(char) for i, char in enumerate(body)) % 32]
    return compact if compact[-1] == check else None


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

    def client_fingerprint(self, network_address: str) -> str:
        return self._digest('admission-client', network_address)

    def _lookup(self, number: str) -> tuple[str, str]:
        # Apply the shared market allowlist before generating quota keys,
        # acquiring a KDF slot, or looking at persisted identities.
        try:
            canonical = normalize_kz_mobile(number)
        except InvalidKazakhstanPhone:
            raise _error('validation_error', 422) from None
        return canonical, self._digest('lookup', canonical)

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
        number, lookup = self._lookup(number)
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
        number, lookup = self._lookup(number)

        def permitted(cred: MobilePhoneCredential) -> bool:
            return (
                unverified_lookup_eligibility(cred, now=datetime.now(UTC), transition=transition)
                is LookupEligibility.ELIGIBLE
                and db.scalar(select(MobileUser.id).where(MobileUser.phone == number)) is None
            )

        return self._authenticate(
            db,
            stmt=select(MobilePhoneCredential).where(
                MobilePhoneCredential.key_version == self._version,
                MobilePhoneCredential.lookup_digest == lookup,
                MobilePhoneCredential.state == 'unverified',
            ),
            fingerprint=lookup, client_fingerprint=client_fingerprint, password=password,
            trusted_lookup=trusted_lookup, permitted=permitted,
        )

    def resume(
        self, db: Session, *, account_key: str, password: str, client_fingerprint: str,
        trusted_lookup: Callable[[str], TrustedCredentialState | None] | None,
    ) -> MobileUser:
        """Only the matching limited account; no reacquisition of its former lookup."""
        compact = _parse_account_key(account_key)
        digest = self._digest('handle', compact) if compact is not None else None
        stmt = select(MobilePhoneCredential).where(
            MobilePhoneCredential.key_version == self._version,
            MobilePhoneCredential.handle_digest == digest,
            MobilePhoneCredential.state.in_(('unverified', 'detached')),
        ) if digest is not None else None
        return self._authenticate(
            db, stmt=stmt, fingerprint=digest or self._digest('invalid-handle', ''),
            client_fingerprint=client_fingerprint, password=password,
            trusted_lookup=trusted_lookup, permitted=lambda cred: cred.state in {'unverified', 'detached'},
        )

    def proof_digest(self, secret: str) -> str:
        return self._digest('password-reauth-proof', secret)


    @property
    def handle_key_version(self) -> int:
        return self._version

    def hash_replacement_password(self, *, user_id: str, password: str, client_fingerprint: str) -> str:
        try:
            normalised = validate_new_v2_password(password)
        except PasswordPolicyError:
            raise _error('validation_error', 422) from None
        return self._hash(self._digest('password-step-up-user', user_id), client_fingerprint,
                          lambda: hash_password(normalised))

    def stage_password_proof(
        self, db: Session, *, user_id: str, session_id: str, purpose: str, password: str,
        client_fingerprint: str, trusted_lookup: Callable[[str], TrustedCredentialState | None],
        session_is_current: Callable[[], bool],
    ) -> str:
        """Verify one password and add a scoped proof; caller commits before disclosure."""
        if purpose not in _ISOLATED_PROOF_PURPOSES:
            raise _error('feature_unavailable', 404)
        try:
            candidate_password = normalize_v2_password(password)
        except PasswordPolicyError:
            raise _error('invalid_credentials', 401) from None
        row = db.get(MobilePhoneCredential, user_id)
        auth_session = db.get(MobileSession, session_id)
        is_v2 = (
            row is not None and auth_session is not None and auth_session.mobile_user_id == user_id
            and auth_session.v2_credential_generation == row.generation
            and self._active(db.get(MobileUser, user_id))
            and credential_may_authenticate(row, trusted_lookup)
        )
        initial_hash = row.password_hash if is_v2 else None
        generation = row.generation if is_v2 else None

        def verify() -> bool:
            if initial_hash is None:
                run_dummy_password_verification(candidate_password)
                return False
            return verify_password(candidate_password, initial_hash)

        if not self._hash(self._digest('password-step-up-user', user_id), client_fingerprint, verify):
            raise _error('invalid_credentials', 401)

        user = db.scalar(select(MobileUser).where(MobileUser.id == user_id)
                         .execution_options(populate_existing=True).with_for_update())
        credential = db.scalar(select(MobilePhoneCredential).where(MobilePhoneCredential.user_id == user_id)
                               .execution_options(populate_existing=True).with_for_update())
        session = db.scalar(select(MobileSession).where(MobileSession.id == session_id)
                            .execution_options(populate_existing=True).with_for_update())
        now = datetime.now(UTC)
        if (not self._active(user) or credential is None or credential.generation != generation
                or credential.password_hash != initial_hash or session is None or session.mobile_user_id != user_id
                or session.revoked_at is not None or session.expires_at <= now
                or session.v2_credential_generation != generation
                or not credential_may_authenticate(credential, trusted_lookup)
                or not session_is_current()):
            raise _error('invalid_credentials', 401)

        raw_proof = secrets.token_urlsafe(32)
        db.add(MobilePasswordReauthProof(
            digest=self.proof_digest(raw_proof), user_id=user_id, session_id=session_id,
            purpose=purpose, generation=generation, expires_at=now + timedelta(seconds=PASSWORD_PROOF_TTL_SECONDS),
        ))
        return raw_proof

    @staticmethod
    def _active(user: MobileUser | None) -> bool:
        return bool(user and user.is_active and user.deleted_at is None)

    def _authenticate(
        self, db: Session, *, stmt, fingerprint: str, client_fingerprint: str, password: str,
        trusted_lookup: Callable[[str], TrustedCredentialState | None] | None,
        permitted: Callable[[MobilePhoneCredential], bool],
    ) -> MobileUser:
        """Exactly one real or dummy KDF after admission, then locked recheck."""
        try:
            normalised = normalize_v2_password(password)
        except PasswordPolicyError:
            raise _error('invalid_credentials', 401) from None
        candidate = db.scalar(stmt) if stmt is not None else None
        uid = candidate.user_id if candidate is not None else None
        generation = candidate.generation if candidate is not None else None
        eligible = (
            candidate is not None
            and self._active(db.get(MobileUser, uid))
            and permitted(candidate)
            and credential_may_authenticate(candidate, trusted_lookup)
        )
        snapshot_hash = candidate.password_hash if eligible else None

        def check() -> bool:
            if snapshot_hash is None:
                run_dummy_password_verification(normalised)
                return False
            return verify_password(normalised, snapshot_hash)

        if not self._hash(fingerprint, client_fingerprint, check) or uid is None:
            raise _error('invalid_credentials', 401)
        user = db.scalar(select(MobileUser).where(MobileUser.id == uid)
                         .execution_options(populate_existing=True).with_for_update())
        cred = db.scalar(stmt.execution_options(populate_existing=True).with_for_update())
        if (not self._active(user) or cred is None or cred.user_id != uid
                or cred.generation != generation or cred.password_hash != snapshot_hash
                or not permitted(cred) or not credential_may_authenticate(cred, trusted_lookup)):
            raise _error('invalid_credentials', 401)
        return user
