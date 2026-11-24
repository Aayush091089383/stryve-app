"""One-time e-mail codes for Stryve.

A code is bound to exactly ONE purpose (``register``, ``reset``,
``change_password``, ``teacher_bind``), so a code issued to prove an address can
never be replayed to reset a password, and one issued to reset a password can
never verify an address. Only an HMAC-SHA256 of the code is
stored, keyed with ``SECRET_KEY``: a database dump contains nothing a person
could type in.

A code never authenticates anyone. It proves one address, or authorises one
action, and is deleted as soon as it is used.

Nothing in this module logs a code, an address, a hash or a credential.
"""

from __future__ import annotations

import hashlib
import hmac
import secrets
from datetime import datetime, timedelta

from sqlalchemy.orm import Session

import models
from config import settings

PURPOSE_REGISTER = "register"
PURPOSE_RESET = "reset"
PURPOSE_CHANGE_PASSWORD = "change_password"
PURPOSE_TEACHER_BIND = "teacher_bind"

# A code is only ever accepted for the purpose it was issued for. The four
# purposes are kept together here so a new one cannot be added to the routes
# without being added to the hash and lookup above.
KNOWN_PURPOSES = frozenset(
    {
        PURPOSE_REGISTER,
        PURPOSE_RESET,
        PURPOSE_CHANGE_PASSWORD,
        PURPOSE_TEACHER_BIND,
    }
)

TTL_MINUTES = 10
MAX_ATTEMPTS = 5
RESEND_COOLDOWN_SECONDS = 60


class OtpError(Exception):
    """Base class. Callers show a generic message, never the reason."""


class OtpInvalid(OtpError):
    """No code, wrong code, expired code, or too many wrong attempts."""


class OtpCooldown(OtpError):
    """A code was issued moments ago; the caller must stay silent about it."""

    def __init__(self, retry_after: int) -> None:
        super().__init__("A code was sent moments ago")
        self.retry_after = max(1, int(retry_after))


def normalise_email(email: str) -> str:
    """One address has one identity: trimmed and lowercased."""
    return (email or "").strip().lower()


def _code_hash(email: str, purpose: str, code: str) -> str:
    """HMAC-SHA256 over (email, purpose, code), keyed with SECRET_KEY."""
    material = f"{normalise_email(email)}\x00{purpose}\x00{code}".encode("utf-8")
    key = str(settings.SECRET_KEY).encode("utf-8")
    return hmac.new(key, material, hashlib.sha256).hexdigest()


def _purge_expired(db: Session, now: datetime) -> None:
    db.query(models.EmailOtpCode).filter(
        models.EmailOtpCode.expires_at < now
    ).delete(synchronize_session=False)


def issue(db: Session, email: str, purpose: str) -> str:
    """Create a fresh code for ``(email, purpose)`` and return it once.

    Expired rows are cleared first, then the cooldown is enforced. A new code
    replaces any previous one for the same address and purpose, so only the
    most recently delivered code can ever work.

    Raises :class:`OtpCooldown` (and writes nothing new) when a code was issued
    inside the cooldown window.
    """
    email = normalise_email(email)
    if purpose not in KNOWN_PURPOSES:
        raise ValueError("unknown OTP purpose")

    now = datetime.utcnow()
    _purge_expired(db, now)

    current = (
        db.query(models.EmailOtpCode)
        .filter(
            models.EmailOtpCode.email == email,
            models.EmailOtpCode.purpose == purpose,
        )
        .order_by(models.EmailOtpCode.id.desc())
        .first()
    )

    if current is not None:
        age = (now - current.created_at).total_seconds()
        if age < RESEND_COOLDOWN_SECONDS:
            # Keep the purge above; say nothing about the existing code.
            db.commit()
            raise OtpCooldown(int(RESEND_COOLDOWN_SECONDS - age) + 1)

    db.query(models.EmailOtpCode).filter(
        models.EmailOtpCode.email == email,
        models.EmailOtpCode.purpose == purpose,
    ).delete(synchronize_session=False)

    code = f"{secrets.randbelow(1_000_000):06d}"
    db.add(
        models.EmailOtpCode(
            email=email,
            purpose=purpose,
            code_hash=_code_hash(email, purpose, code),
            expires_at=now + timedelta(minutes=TTL_MINUTES),
            attempts=0,
            created_at=now,
        )
    )
    db.commit()
    return code


def consume(db: Session, email: str, purpose: str, code: str) -> None:
    """Verify and destroy the code for ``(email, purpose)``.

    Raises :class:`OtpInvalid` for an unknown, expired, exhausted or wrong code.
    A wrong attempt is counted; the fifth one destroys the row, so the code
    cannot be brute-forced after that even if the right value turns up later.
    """
    email = normalise_email(email)
    submitted = (code or "").strip()
    now = datetime.utcnow()

    row = (
        db.query(models.EmailOtpCode)
        .filter(
            models.EmailOtpCode.email == email,
            models.EmailOtpCode.purpose == purpose,
        )
        .order_by(models.EmailOtpCode.id.desc())
        .first()
    )

    if row is None:
        raise OtpInvalid()

    if row.expires_at <= now or row.attempts >= MAX_ATTEMPTS:
        db.delete(row)
        db.commit()
        raise OtpInvalid()

    expected_hash = _code_hash(email, purpose, submitted)
    if not submitted or not hmac.compare_digest(row.code_hash, expected_hash):
        row.attempts += 1
        if row.attempts >= MAX_ATTEMPTS:
            db.delete(row)
        db.commit()
        raise OtpInvalid()

    # Single use: the row is gone before the caller acts on the success.
    db.delete(row)
    db.commit()
