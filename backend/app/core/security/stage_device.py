"""Purpose-bound proof for the explicitly pinned closed iPhone staging key."""
from base64 import urlsafe_b64decode, urlsafe_b64encode
from hashlib import sha256

from cryptography.exceptions import InvalidSignature
from cryptography.hazmat.primitives import hashes
from cryptography.hazmat.primitives.asymmetric import ec

PREFIX = b'boombala:private-iphone-staging:sign-in:v1\0mobile-staging.boombala.kz:18443\0'
TTL_SECONDS = 60
DevicePublicKey = ec.EllipticCurvePublicKey


def encode(value: bytes) -> str:
    return urlsafe_b64encode(value).decode('ascii').rstrip('=')


def decode(value: str) -> bytes:
    raw = urlsafe_b64decode(value + '=' * (-len(value) % 4))
    if encode(raw) != value:
        raise ValueError('Non-canonical base64url')
    return raw


def public_key(value: str) -> tuple[DevicePublicKey, bytes]:
    raw = decode(value)
    if len(raw) != 65 or raw[0] != 4:
        raise ValueError('Expected an uncompressed P-256 key')
    return ec.EllipticCurvePublicKey.from_encoded_point(ec.SECP256R1(), raw), sha256(raw).digest()


def message(challenge_id: str, nonce: bytes, user_id: str, fingerprint: bytes) -> bytes:
    return PREFIX + bytes.fromhex(challenge_id.removeprefix('sdev_')) + nonce + bytes.fromhex(user_id) + fingerprint


def matches_message(raw: bytes, challenge_id: str, user_id: str, fingerprint: bytes) -> bool:
    start = PREFIX + bytes.fromhex(challenge_id.removeprefix('sdev_'))
    return (len(raw) == len(start) + 32 + 16 + 32 and raw.startswith(start)
            and raw.endswith(bytes.fromhex(user_id) + fingerprint))


def valid_signature(key: DevicePublicKey, raw: bytes, encoded: str) -> bool:
    try:
        signature = decode(encoded)
        if not 8 <= len(signature) <= 72:
            return False
        key.verify(signature, raw, ec.ECDSA(hashes.SHA256()))
        return True
    except (ValueError, InvalidSignature):
        return False
