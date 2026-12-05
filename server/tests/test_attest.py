import pytest

from app.account import tokens
from app.account.attest import AttestError, apple_roots, verify_assertion, verify_attestation
from tests.appattest import APP_ID, FakeCA, FakeDevice

CHALLENGE = b"c" * 32


def test_apples_root_is_bundled():
    assert "Apple App Attestation Root CA" in apple_roots()[0].subject.rfc4514_string()


def test_a_genuine_attestation_verifies():
    ca = FakeCA()
    device = FakeDevice(ca)
    key = verify_attestation(device.attest(CHALLENGE), device.key_id, CHALLENGE, APP_ID, [ca.root])
    assert key.public_key == device.public and key.environment == "development" and key.receipt == b"receipt"
    prod = FakeDevice(ca, environment=b"appattest" + b"\x00" * 7)
    assert (
        verify_attestation(prod.attest(CHALLENGE), prod.key_id, CHALLENGE, APP_ID, [ca.root]).environment
        == "production"
    )


@pytest.mark.parametrize("case", ["other_root", "other_challenge", "other_key", "other_app", "bad_nonce", "garbage"])
def test_forged_attestations_fail(case):
    ca = FakeCA()
    device = FakeDevice(ca, app_id="X.other.app" if case == "other_app" else APP_ID)
    attestation = device.attest(CHALLENGE, nonce_override=b"\x00" * 32 if case == "bad_nonce" else None)
    roots = [FakeCA().root] if case == "other_root" else [ca.root]
    challenge = b"d" * 32 if case == "other_challenge" else CHALLENGE
    key_id = FakeDevice(ca).key_id if case == "other_key" else device.key_id
    if case == "garbage":
        attestation = b"\x01\x02"
    with pytest.raises(AttestError):
        verify_attestation(attestation, key_id, challenge, APP_ID, roots)


def test_assertions_sign_the_body_and_count_up():
    device = FakeDevice(FakeCA())
    body = b'{"answer": "x"}'
    assert verify_assertion(device.assert_(body), body, device.public, 0, APP_ID) == 1
    with pytest.raises(AttestError, match="signature"):
        verify_assertion(device.assert_(body), b'{"answer": "y"}', device.public, 1, APP_ID)
    with pytest.raises(AttestError, match="counter"):
        verify_assertion(device.assert_(body, counter=1), body, device.public, 1, APP_ID)
    with pytest.raises(AttestError, match="another app"):
        verify_assertion(device.assert_(body), body, device.public, 0, "X.other.app")


def test_tokens_round_trip_and_expire():
    import uuid

    device = uuid.uuid4()
    token = tokens.issue("s3cret", device, 60, now=1000)
    assert tokens.read("s3cret", token, now=1030) == device
    assert tokens.read("s3cret", token, now=1061) is None
    assert tokens.read("other", token, now=1030) is None
    assert tokens.read("s3cret", token.replace(str(device)[:8], "00000000"), now=1030) is None
    assert tokens.read("s3cret", "nonsense", now=1030) is None
