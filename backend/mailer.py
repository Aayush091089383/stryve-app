"""Transactional e-mail delivery for Stryve.

One job: hand a plain-text message to the configured SMTP relay. Everything
else (codes, templates, retries) belongs to the caller.

Credentials come from ``config.settings`` (backend/.env) and are treated as
server secrets: nothing here logs the body, the recipient, the code inside it
or any credential. Error messages going out to a caller are passed through
:func:`redact` first, because an SMTP server is free to echo the login name
back in its rejection text.

Usage (smoke test, one recipient):

    python mailer.py test you@example.com
"""

from __future__ import annotations

import smtplib
import ssl
import sys
from email.message import EmailMessage

from config import settings

# A phone-sized SMTP handshake never needs longer than this; refusing to hang
# keeps a request thread from sitting on a dead relay.
TIMEOUT_SECONDS = 15


class MailerError(RuntimeError):
    """Sending failed after configuration was read (relay, auth, network)."""


class MailerNotConfigured(MailerError):
    """Raised when any required SMTP setting is empty."""


_REQUIRED_SETTINGS = (
    "SMTP_HOST",
    "SMTP_USERNAME",
    "SMTP_PASSWORD",
    "SMTP_FROM",
)


def _configuration() -> tuple[str, int, str, str, str]:
    """Return ``(host, port, username, password, sender)`` after validation.

    The error names only the *missing setting names*, never their values.
    """
    missing = [name for name in _REQUIRED_SETTINGS if not getattr(settings, name)]

    if missing:
        raise MailerNotConfigured(
            "SMTP is not configured on the server (missing: " + ", ".join(missing) + ")"
        )

    try:
        port = int(settings.SMTP_PORT)
    except (TypeError, ValueError):
        raise MailerNotConfigured("SMTP_PORT is not a valid port number") from None

    if not 1 <= port <= 65535:
        raise MailerNotConfigured("SMTP_PORT is not a valid port number")

    return (
        settings.SMTP_HOST,
        port,
        settings.SMTP_USERNAME,
        settings.SMTP_PASSWORD,
        settings.SMTP_FROM,
    )


def is_configured() -> bool:
    """Whether every setting needed to send exists. Never connects, never raises.

    A caller uses this to fail uniformly for every request (503) when the whole
    server has no SMTP settings, instead of only failing for the addresses that
    would have received mail - which would leak who has an account.
    """
    try:
        _configuration()
    except MailerNotConfigured:
        return False
    return True


def redact(text: str) -> str:
    """Strip configured credentials out of a message before it is shown.

    Applied to every error string that leaves this module, so a relay that
    quotes the login name (or a traceback that carries it) cannot leak it.
    """
    cleaned = str(text or "")
    for secret in (
        settings.SMTP_PASSWORD,
        settings.SMTP_USERNAME,
        settings.SMTP_FROM,
    ):
        if secret:
            cleaned = cleaned.replace(secret, "<redacted>")
    return cleaned


def send_email(to: str, subject: str, body: str) -> None:
    """Send one plain-text message to ``to``.

    Raises :class:`MailerNotConfigured` when the server lacks SMTP settings and
    :class:`MailerError` when the relay rejects or cannot be reached. Message
    content and credentials are never logged.
    """
    host, port, username, password, sender = _configuration()

    message = EmailMessage()
    message["From"] = sender
    message["To"] = to
    message["Subject"] = subject
    message.set_content(body)

    try:
        with smtplib.SMTP(host, port, timeout=TIMEOUT_SECONDS) as smtp:
            smtp.ehlo()
            smtp.starttls(context=ssl.create_default_context())
            smtp.ehlo()
            smtp.login(username, password)
            smtp.send_message(message)
    except (smtplib.SMTPException, OSError) as exc:
        # The provider's own text (e.g. "535 authentication failed") is useful
        # for the operator; the class name plus redacted text is enough to
        # diagnose it without exposing the body or the credentials.
        raise MailerError(
            f"Could not send e-mail via SMTP ({type(exc).__name__}): {redact(exc)}"
        ) from exc


def _main(argv: list[str]) -> int:
    if len(argv) != 3 or argv[1] != "test":
        print("usage: python mailer.py test <recipient>")
        return 2

    try:
        send_email(argv[2], "Stryve SMTP test", "Stryve SMTP test")
    except MailerNotConfigured as exc:
        print(f"{type(exc).__name__}: {redact(exc)}")
        return 1
    except MailerError as exc:
        print(f"{type(exc).__name__}: {redact(exc)}")
        return 1

    print("SUCCESS")
    return 0


if __name__ == "__main__":
    sys.exit(_main(sys.argv))
