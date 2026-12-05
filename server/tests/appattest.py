"""A fake App Attest device: its own CA in place of Apple's, producing attestations and assertions the way iOS does."""

import base64
import hashlib
from datetime import UTC, datetime, timedelta

import cbor2
from cryptography import x509
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec
from cryptography.x509.oid import NameOID

from app.account.attest import NONCE_OID

APP_ID = "4C5V45WD8H.com.xxb.offerbound"


def _name(cn: str) -> x509.Name:
    return x509.Name([x509.NameAttribute(NameOID.COMMON_NAME, cn)])


def _cert(subject, issuer, public_key, signer, extensions=(), ca=False) -> x509.Certificate:
    now = datetime.now(UTC)
    builder = (
        x509.CertificateBuilder()
        .subject_name(subject)
        .issuer_name(issuer)
        .public_key(public_key)
        .serial_number(x509.random_serial_number())
        .not_valid_before(now - timedelta(days=1))
        .not_valid_after(now + timedelta(days=30))
        .add_extension(x509.BasicConstraints(ca=ca, path_length=None), critical=True)
    )
    for ext in extensions:
        builder = builder.add_extension(ext, critical=False)
    return builder.sign(signer, hashes.SHA256() if isinstance(signer, ec.EllipticCurvePrivateKey) else None)


class FakeCA:
    def __init__(self) -> None:
        self.root_key = ec.generate_private_key(ec.SECP384R1())
        self.root = _cert(
            _name("Fake App Attestation Root CA"),
            _name("Fake App Attestation Root CA"),
            self.root_key.public_key(),
            self.root_key,
            ca=True,
        )
        self.inter_key = ec.generate_private_key(ec.SECP384R1())
        self.intermediate = _cert(
            _name("Fake App Attestation CA 1"), self.root.subject, self.inter_key.public_key(), self.root_key, ca=True
        )


class FakeDevice:
    def __init__(self, ca: FakeCA, app_id: str = APP_ID, environment: bytes = b"appattestdevelop") -> None:
        self.ca, self.app_id, self.aaguid = ca, app_id, environment
        self.key = ec.generate_private_key(ec.SECP256R1())
        self.public = self.key.public_key().public_bytes(
            serialization.Encoding.X962, serialization.PublicFormat.UncompressedPoint
        )
        self.key_id = hashlib.sha256(self.public).digest()
        self.counter = 0

    def attest(self, challenge: bytes, nonce_override: bytes | None = None) -> bytes:
        auth_data = (
            hashlib.sha256(self.app_id.encode()).digest()
            + b"\x40"
            + (0).to_bytes(4, "big")
            + self.aaguid
            + len(self.key_id).to_bytes(2, "big")
            + self.key_id
        )
        nonce = nonce_override or hashlib.sha256(auth_data + hashlib.sha256(challenge).digest()).digest()
        # SEQUENCE { [1] { OCTET STRING nonce } }
        der = b"\x30\x24\xa1\x22\x04\x20" + nonce
        leaf = _cert(
            _name(self.key_id.hex()),
            self.ca.intermediate.subject,
            self.key.public_key(),
            self.ca.inter_key,
            [x509.UnrecognizedExtension(NONCE_OID, der)],
        )
        statement = {
            "x5c": [
                leaf.public_bytes(serialization.Encoding.DER),
                self.ca.intermediate.public_bytes(serialization.Encoding.DER),
            ],
            "receipt": b"receipt",
        }
        return cbor2.dumps({"fmt": "apple-appattest", "attStmt": statement, "authData": auth_data})

    def assert_(self, client_data: bytes, counter: int | None = None) -> bytes:
        self.counter = counter if counter is not None else self.counter + 1
        auth_data = hashlib.sha256(self.app_id.encode()).digest() + b"\x40" + self.counter.to_bytes(4, "big")
        nonce = hashlib.sha256(auth_data + hashlib.sha256(client_data).digest()).digest()
        signature = self.key.sign(nonce, ec.ECDSA(hashes.SHA256()))
        return cbor2.dumps({"signature": signature, "authenticatorData": auth_data})

    def b64(self, data: bytes) -> str:
        return base64.b64encode(data).decode()
