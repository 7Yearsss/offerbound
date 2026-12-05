"""App Attest verification, following Apple's "Validating apps that connect to your server".

Attestation (once per device key): the certificate chain ends at Apple's App Attestation root, the certificate's nonce
is SHA256(authData || SHA256(challenge)), the key id is the hash of the certificate's key, and authData names our app.
Assertion (per request): the stored key signed SHA256(authData || SHA256(clientData)) and the counter went up.
"""

import hashlib
from dataclasses import dataclass
from datetime import UTC, datetime
from pathlib import Path

import cbor2
from cryptography import x509
from cryptography.exceptions import InvalidSignature
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec

NONCE_OID = x509.ObjectIdentifier("1.2.840.113635.100.8.2")
APPLE_ROOT = Path(__file__).with_name("apple_app_attestation_root_ca.pem")
_AAGUIDS = {b"appattestdevelop": "development", b"appattest" + b"\x00" * 7: "production"}


class AttestError(Exception):
    pass


class ReplayError(AttestError):
    """A valid signature whose counter isn't newer than the last one seen: the request was sent before."""


@dataclass(frozen=True, slots=True)
class AttestedKey:
    public_key: bytes  # X9.62 uncompressed point
    sign_count: int
    environment: str
    receipt: bytes


def apple_roots() -> list[x509.Certificate]:
    return [x509.load_pem_x509_certificate(APPLE_ROOT.read_bytes())]


def _public_bytes(cert: x509.Certificate) -> bytes:
    key = cert.public_key()
    if not isinstance(key, ec.EllipticCurvePublicKey):
        raise AttestError("credential key is not EC")
    return key.public_bytes(serialization.Encoding.X962, serialization.PublicFormat.UncompressedPoint)


def _check_chain(chain: list[x509.Certificate], roots: list[x509.Certificate], now: datetime) -> None:
    for cert in chain:
        if not cert.not_valid_before_utc <= now <= cert.not_valid_after_utc:
            raise AttestError("certificate outside its validity period")
    try:
        for child, parent in zip(chain, chain[1:], strict=False):
            child.verify_directly_issued_by(parent)
    except (ValueError, TypeError, InvalidSignature) as error:
        raise AttestError("broken certificate chain") from error
    top = chain[-1]
    for root in roots:
        try:
            top.verify_directly_issued_by(root)
            return
        except (ValueError, TypeError, InvalidSignature):
            continue
    raise AttestError("chain does not end at the App Attest root")


def _nonce(cert: x509.Certificate) -> bytes:
    try:
        value = cert.extensions.get_extension_for_oid(NONCE_OID).value
    except x509.ExtensionNotFound as error:
        raise AttestError("no nonce extension") from error
    raw = value.value if isinstance(value, x509.UnrecognizedExtension) else b""
    # DER: SEQUENCE { [1] { OCTET STRING (32) } }; the nonce is the trailing octet string.
    if len(raw) < 34 or raw[-34:-32] != b"\x04\x20":
        raise AttestError("malformed nonce extension")
    return raw[-32:]


def _auth_data(data: bytes) -> tuple[bytes, int, bytes]:
    if len(data) < 37:
        raise AttestError("authenticator data too short")
    return data[:32], int.from_bytes(data[33:37], "big"), data[37:]


def verify_attestation(
    attestation: bytes,
    key_id: bytes,
    challenge: bytes,
    app_id: str,
    roots: list[x509.Certificate] | None = None,
    now: datetime | None = None,
) -> AttestedKey:
    try:
        obj = cbor2.loads(attestation)
        statement, auth_data = obj["attStmt"], obj["authData"]
        if obj["fmt"] != "apple-appattest":
            raise AttestError("unexpected attestation format")
        chain = [x509.load_der_x509_certificate(c) for c in statement["x5c"]]
        receipt = statement.get("receipt", b"")
    except AttestError:
        raise
    except Exception as error:
        raise AttestError("unreadable attestation") from error
    if not chain:
        raise AttestError("empty certificate chain")
    _check_chain(chain, roots if roots is not None else apple_roots(), now or datetime.now(UTC))

    credential = chain[0]
    expected = hashlib.sha256(auth_data + hashlib.sha256(challenge).digest()).digest()
    if _nonce(credential) != expected:
        raise AttestError("nonce mismatch")
    public_key = _public_bytes(credential)
    if hashlib.sha256(public_key).digest() != key_id:
        raise AttestError("key id does not match the certificate")

    rp_id_hash, counter, rest = _auth_data(auth_data)
    if rp_id_hash != hashlib.sha256(app_id.encode()).digest():
        raise AttestError("attestation is for another app")
    if counter != 0:
        raise AttestError("counter must start at 0")
    if len(rest) < 18:
        raise AttestError("missing attested credential data")
    environment = _AAGUIDS.get(rest[:16])
    if environment is None:
        raise AttestError("unknown App Attest environment")
    length = int.from_bytes(rest[16:18], "big")
    if rest[18 : 18 + length] != key_id:
        raise AttestError("credential id does not match the key id")
    return AttestedKey(public_key, 0, environment, bytes(receipt))


def verify_assertion(assertion: bytes, client_data: bytes, public_key: bytes, previous_count: int, app_id: str) -> int:
    """Returns the new counter."""
    try:
        obj = cbor2.loads(assertion)
        signature, auth_data = obj["signature"], obj["authenticatorData"]
        key = ec.EllipticCurvePublicKey.from_encoded_point(ec.SECP256R1(), public_key)
    except Exception as error:
        raise AttestError("unreadable assertion") from error
    nonce = hashlib.sha256(auth_data + hashlib.sha256(client_data).digest()).digest()
    try:
        key.verify(signature, nonce, ec.ECDSA(hashes.SHA256()))
    except InvalidSignature as error:
        raise AttestError("bad assertion signature") from error
    rp_id_hash, counter, _ = _auth_data(auth_data)
    if rp_id_hash != hashlib.sha256(app_id.encode()).digest():
        raise AttestError("assertion is for another app")
    if counter <= previous_count:
        raise ReplayError("assertion counter did not increase")
    return counter
