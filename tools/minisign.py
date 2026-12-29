#!/usr/bin/env python3
"""Minisign signatures (Ed25519, the prehashed "ED" kind) in plain Python.

Only what this registry needs: make a key, sign index.json, check a signature.
No package to install. The Ed25519 code is the one of RFC 8032, section 6; it
is not constant-time, which is fine for signing in CI, not for a server.

    python3 tools/minisign.py keygen 3>public.txt | <store the secret>
    MINISIGN_SECRET=<hex seed> python3 tools/minisign.py sign index.json "<trusted comment>"
    python3 tools/minisign.py verify index.json public.txt
    python3 tools/minisign.py selftest
"""
import base64
import hashlib
import os
import sys

# --- Ed25519 (RFC 8032, 6) -------------------------------------------------

p = 2**255 - 19
L = 2**252 + 27742317777372353535851937790883648493
d = -121665 * pow(121666, p - 2, p) % p
SQRT_M1 = pow(2, (p - 1) // 4, p)


def _sha512(b):
    return hashlib.sha512(b).digest()


def _add(P, Q):
    A, B = (P[1] - P[0]) * (Q[1] - Q[0]) % p, (P[1] + P[0]) * (Q[1] + Q[0]) % p
    C, D = 2 * P[3] * Q[3] * d % p, 2 * P[2] * Q[2] % p
    E, F, G, H = B - A, D - C, D + C, B + A
    return (E * F % p, G * H % p, F * G % p, E * H % p)


def _mul(s, P):
    Q = (0, 1, 1, 0)
    while s > 0:
        if s & 1:
            Q = _add(Q, P)
        P = _add(P, P)
        s >>= 1
    return Q


def _equal(P, Q):
    if (P[0] * Q[2] - Q[0] * P[2]) % p != 0:
        return False
    return (P[1] * Q[2] - Q[1] * P[2]) % p == 0


def _recover_x(y, sign):
    if y >= p:
        return None
    x2 = (y * y - 1) * pow(d * y * y + 1, p - 2, p)
    if x2 == 0:
        return None if sign else 0
    x = pow(x2, (p + 3) // 8, p)
    if (x * x - x2) % p != 0:
        x = x * SQRT_M1 % p
    if (x * x - x2) % p != 0:
        return None
    if (x & 1) != sign:
        x = p - x
    return x


g_y = 4 * pow(5, p - 2, p) % p
g_x = _recover_x(g_y, 0)
G = (g_x, g_y, 1, g_x * g_y % p)


def _compress(P):
    zinv = pow(P[2], p - 2, p)
    x, y = P[0] * zinv % p, P[1] * zinv % p
    return int.to_bytes(y | ((x & 1) << 255), 32, "little")


def _decompress(s):
    if len(s) != 32:
        return None
    y = int.from_bytes(s, "little")
    sign = y >> 255
    y &= (1 << 255) - 1
    x = _recover_x(y, sign)
    if x is None:
        return None
    return (x, y, 1, x * y % p)


def _expand(secret):
    h = _sha512(secret)
    a = int.from_bytes(h[:32], "little")
    a &= (1 << 254) - 8
    a |= 1 << 254
    return a, h[32:]


def public_of(secret):
    a, _ = _expand(secret)
    return _compress(_mul(a, G))


def sign_raw(secret, msg):
    a, prefix = _expand(secret)
    A = _compress(_mul(a, G))
    r = int.from_bytes(_sha512(prefix + msg), "little") % L
    R = _compress(_mul(r, G))
    h = int.from_bytes(_sha512(R + A + msg), "little") % L
    s = (r + h * a) % L
    return R + int.to_bytes(s, 32, "little")


def verify_raw(public, msg, sig):
    if len(public) != 32 or len(sig) != 64:
        return False
    A = _decompress(public)
    R = _decompress(sig[:32])
    if A is None or R is None:
        return False
    s = int.from_bytes(sig[32:], "little")
    if s >= L:
        return False
    h = int.from_bytes(_sha512(sig[:32] + public + msg), "little") % L
    return _equal(_mul(s, G), _add(R, _mul(h, A)))


# --- minisign --------------------------------------------------------------


def public_line(key_id, public):
    return base64.b64encode(b"Ed" + key_id + public).decode()


def read_public(text):
    lines = [l for l in text.splitlines() if l and not l.startswith("untrusted comment:")]
    raw = base64.b64decode(lines[0])
    if len(raw) != 42 or raw[:2] != b"Ed":
        sys.exit("not a minisign public key")
    return raw[2:10], raw[10:]


def sign(secret, key_id, data, trusted):
    if "\n" in trusted or "\r" in trusted:
        sys.exit("a trusted comment is one line")
    sig = sign_raw(secret, hashlib.blake2b(data, digest_size=64).digest())
    glob = sign_raw(secret, sig + trusted.encode())
    return (
        "untrusted comment: signature from the hdir_plugins key\n"
        + base64.b64encode(b"ED" + key_id + sig).decode() + "\n"
        + "trusted comment: " + trusted + "\n"
        + base64.b64encode(glob).decode() + "\n"
    )


def verify(public_text, data, sig_text):
    key_id, public = read_public(public_text)
    lines = sig_text.splitlines()
    if len(lines) < 4 or not lines[2].startswith("trusted comment: "):
        return None
    raw = base64.b64decode(lines[1])
    if len(raw) != 74 or raw[:2] != b"ED" or raw[2:10] != key_id:
        return None
    sig = raw[10:]
    if not verify_raw(public, hashlib.blake2b(data, digest_size=64).digest(), sig):
        return None
    trusted = lines[2][len("trusted comment: "):]
    if not verify_raw(public, sig + trusted.encode(), base64.b64decode(lines[3])):
        return None
    return trusted


def secret_from_env():
    # (a key file may carry lines of its own that begin with #)
    lines = [l.strip() for l in os.environ.get("MINISIGN_SECRET", "").splitlines()]
    text = "".join(l for l in lines if l and not l.startswith("#"))
    try:
        raw = bytes.fromhex(text)
    except ValueError:
        raw = b""
    if len(raw) != 40:
        sys.exit("MINISIGN_SECRET: 80 hex digits (8 of the key id, 32 of the seed)")
    return raw[8:], raw[:8]


def selftest():
    # RFC 8032, 7.1, test 1 and 2
    s = bytes.fromhex("9d61b19deffd5a60ba844af492ec2cc44449c5697b326919703bac031cae7f60")
    assert public_of(s).hex() == "d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a"
    assert sign_raw(s, b"").hex() == (
        "e5564300c360ac729086e2cc806e828a84877f1eb8e5d974d873e065"
        "224901555fb8821590a33bacc61e39701cf9b46bd25bf5f0595bbe24655141438e7a100b")
    s = bytes.fromhex("4ccd089b28ff96da9db6c346ec114e0f5b8a319f35aba624da8cf6ed4fb8a6fb")
    assert sign_raw(s, bytes([0x72])).hex() == (
        "92a009a9f0d4cab8720e820b5f642540a2b27b5416503f8fb3762223ebdb69da"
        "085ac1e43e15996e458f3613d0f11d8c387b2eaeb4302aeeb00d291612bb0c00")
    key_id = os.urandom(8)
    seed = os.urandom(32)
    pub = "untrusted comment: test\n" + public_line(key_id, public_of(seed)) + "\n"
    sig = sign(seed, key_id, b"data", "c=1")
    assert verify(pub, b"data", sig) == "c=1"
    assert verify(pub, b"datA", sig) is None
    assert verify(pub, b"data", sig.replace("c=1", "c=2")) is None
    print("ok")


def main():
    cmd = sys.argv[1:2]
    if cmd == ["selftest"]:
        selftest()
    elif cmd == ["keygen"]:
        key_id, seed = os.urandom(8), os.urandom(32)
        # the secret to stdout only; the public key to fd 3
        sys.stdout.write((key_id + seed).hex())
        with os.fdopen(3, "w") as out:
            out.write("untrusted comment: hdir_plugins public key\n")
            out.write(public_line(key_id, public_of(seed)) + "\n")
    elif cmd == ["sign"] and len(sys.argv) == 4:
        seed, key_id = secret_from_env()
        with open(sys.argv[2], "rb") as f:
            data = f.read()
        with open(sys.argv[2] + ".minisig", "w", newline="\n") as f:
            f.write(sign(seed, key_id, data, sys.argv[3]))
    elif cmd == ["verify"] and len(sys.argv) == 4:
        with open(sys.argv[2], "rb") as f:
            data = f.read()
        with open(sys.argv[2] + ".minisig") as f:
            sig = f.read()
        with open(sys.argv[3]) as f:
            pub = f.read()
        trusted = verify(pub, data, sig)
        if trusted is None:
            sys.exit("bad signature")
        print(trusted)
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main()
