"""
Generates NeonPlayer Premium friend codes, signed with the secret in
lib/services/premium_secret.dart.

    python tools/make_codes.py 20 releases/codigos-premium.txt
"""
import hashlib
import hmac
import re
import secrets
import sys
from pathlib import Path

ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"  # same as PremiumService
SECRET = re.search(r"premiumSecret = '([0-9a-f]+)'", Path("lib/services/premium_secret.dart").read_text()).group(1)


def signature(body: str) -> str:
    digest = hmac.new(SECRET.encode(), body.encode(), hashlib.sha256).digest()
    return "".join(ALPHABET[digest[i] % len(ALPHABET)] for i in range(8))


def code() -> str:
    body = "".join(secrets.choice(ALPHABET) for _ in range(8))
    c = body + signature(body)
    return f"NEON-{c[:4]}-{c[4:8]}-{c[8:12]}-{c[12:]}"


count = int(sys.argv[1]) if len(sys.argv) > 1 else 20
out = Path(sys.argv[2] if len(sys.argv) > 2 else "releases/codigos-premium.txt")
codes = [code() for _ in range(count)]
with out.open("a", encoding="utf-8") as f:
    f.write("\n".join(codes) + "\n")
print("\n".join(codes))
