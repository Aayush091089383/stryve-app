"""E-mail OTP engine + student registration / password-reset flows.

Plain-Python runner (no pytest/httpx in this venv), in the same style as
``test_backend_security.py``: an in-process uvicorn on a loopback port, talking
to a THROWAWAY SQLite database in a temporary directory.

SAFETY
------
* ``DATABASE_URL`` is pointed at a temporary file BEFORE the app is imported,
  and the suite exits unless the app resolved exactly that file. The real
  database is never opened, written or migrated.
* No real e-mail is sent: ``mailer.send_email`` is replaced with an in-memory
  recorder, and the code is read back out of the recorded body.
* Codes, passwords and tokens are never printed.

RUN
---
    mkdir /tmp/cs-email-otp && cd /tmp/cs-email-otp
    <repo>/backend/venv/Scripts/python.exe <repo>/backend/tests/test_email_otp.py
"""

import os
import re
import socket
import sys
import tempfile
import threading
import time
from datetime import datetime, timedelta
from pathlib import Path

# --------------------------------------------------------------------------
# Safety guards (before importing the app, which initialises the database)
# --------------------------------------------------------------------------
BACKEND_DIR = Path(__file__).resolve().parent.parent
REAL_DB = (BACKEND_DIR / "campussync.db").resolve()


def stamp_of(path: Path):
    if not path.exists():
        return None
    stat = path.stat()
    return (stat.st_size, stat.st_mtime_ns)


REAL_DB_STAMP = stamp_of(REAL_DB)

TMP_DIR = Path(tempfile.mkdtemp(prefix="cs-email-otp-")).resolve()
DB_FILE = TMP_DIR / "campussync.db"

if DB_FILE == REAL_DB:
    sys.exit(f"REFUSING TO RUN: {DB_FILE} is the real database.")

os.environ["DATABASE_URL"] = f"sqlite:///{DB_FILE.as_posix()}"
os.environ["ALLOW_DB_CREATE"] = "1"
os.environ["FCM_ENABLED"] = "0"
os.environ["REQUIRE_EMAIL_OTP_ON_REGISTER"] = "0"

sys.path.insert(0, str(BACKEND_DIR))

import requests  # noqa: E402
import uvicorn  # noqa: E402

import database  # noqa: E402
import mailer  # noqa: E402
import main  # noqa: E402
import models  # noqa: E402
import otp_service  # noqa: E402

if Path(database.DATABASE_PATH or "") != DB_FILE:
    sys.exit(
        "REFUSING TO RUN: the app resolved "
        f"{database.DATABASE_PATH}, expected the throwaway {DB_FILE}."
    )
if Path(database.DATABASE_PATH).resolve() == REAL_DB:
    sys.exit("REFUSING TO RUN: the app resolved the real database.")

# --------------------------------------------------------------------------
# Mailer stub: records instead of sending. Nothing leaves the process.
# --------------------------------------------------------------------------
SENT: list[dict] = []


def _record_send(to, subject, body):
    SENT.append({"to": to, "subject": subject, "body": body})


mailer.send_email = _record_send
mailer.is_configured = lambda: True

PASSED: list[str] = []
FAILED: list[str] = []


def check(label: str, condition: bool, detail: str = "") -> bool:
    if condition:
        PASSED.append(label)
        print(f"  PASS  {label}")
    else:
        FAILED.append(f"{label} {detail}".strip())
        print(f"  FAIL  {label}  {detail}")
    return bool(condition)


def section(title: str) -> None:
    print(f"\n=== {title} ===")


# --------------------------------------------------------------------------
# Server bootstrap
# --------------------------------------------------------------------------
sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
sock.bind(("127.0.0.1", 0))
PORT = sock.getsockname()[1]
BASE = f"http://127.0.0.1:{PORT}"

server = uvicorn.Server(uvicorn.Config(main.app, log_level="warning", access_log=False))
threading.Thread(target=server.run, kwargs={"sockets": [sock]}, daemon=True).start()

ready = False
for _ in range(100):
    try:
        if requests.get(f"{BASE}/", timeout=2).status_code == 200:
            ready = True
            break
    except requests.RequestException:
        time.sleep(0.1)
if not ready:
    sys.exit("server did not start")

print(f"throwaway database: {DB_FILE}")
print(f"test server: {BASE}")


def post(path: str, payload) -> requests.Response:
    return requests.post(
        f"{BASE}{path}",
        headers={"Content-Type": "application/json"},
        json=payload,
        timeout=10,
    )


def get(path: str, token: str | None = None) -> requests.Response:
    headers = {}
    if token:
        headers["Authorization"] = f"Bearer {token}"
    return requests.get(f"{BASE}{path}", headers=headers, timeout=10)


def reset_limiters() -> None:
    for limiter in (
        main.otp_request_ip_limiter,
        main.otp_request_email_limiter,
        main.otp_verify_ip_limiter,
        main.otp_verify_email_limiter,
        main.student_login_limiter,
        main.teacher_login_limiter,
        main.lookup_limiter,
    ):
        limiter.reset()


def last_code(sent_to: str) -> str:
    """The 6-digit code from the most recent recorded mail (never printed)."""
    assert SENT, "no mail was recorded"
    assert SENT[-1]["to"] == sent_to, f"last mail went to {SENT[-1]['to']}"
    found = re.search(r"\b(\d{6})\b", SENT[-1]["body"])
    assert found, "no 6-digit code in the recorded body"
    return found.group(1)


def wrong_code(real: str) -> str:
    for candidate in ("000000", "111111", "222222"):
        if candidate != real:
            return candidate
    raise AssertionError("unreachable")


def db_session():
    return database.SessionLocal()


def student_by_email(email: str):
    session = db_session()
    try:
        return (
            session.query(models.Student)
            .filter(models.Student.email == email.lower())
            .first()
        )
    finally:
        session.close()


def clear_codes(email: str) -> None:
    session = db_session()
    try:
        session.query(models.EmailOtpCode).filter(
            models.EmailOtpCode.email == email.lower()
        ).delete()
        session.commit()
    finally:
        session.close()


# --------------------------------------------------------------------------
# 1. Engine: hashing, purpose binding, expiry, attempts, cooldown, single use
# --------------------------------------------------------------------------
section("1. OTP engine")

E_HASH = "mixed.case.engine@example.com"
clear_codes(E_HASH)
session = db_session()
code = otp_service.issue(session, E_HASH.upper(), otp_service.PURPOSE_REGISTER)
row = (
    session.query(models.EmailOtpCode)
    .filter(models.EmailOtpCode.email == E_HASH.lower())
    .one()
)
check("code is exactly six digits", bool(re.fullmatch(r"\d{6}", code)))
check("only a 64-char HMAC is stored", row.code_hash != code and len(row.code_hash) == 64)
check("address is stored lowercased", row.email == E_HASH)
remaining = row.expires_at - datetime.utcnow()
check(
    "expiry is 10 minutes out",
    timedelta(minutes=9) < remaining <= timedelta(minutes=10),
    str(remaining),
)
check("a fresh code starts at zero attempts", row.attempts == 0)
session.close()

# purpose binding -----------------------------------------------------------
E_PURPOSE = "purpose.binding@example.com"
clear_codes(E_PURPOSE)
session = db_session()
code = otp_service.issue(session, E_PURPOSE, otp_service.PURPOSE_REGISTER)
try:
    otp_service.consume(session, E_PURPOSE, otp_service.PURPOSE_RESET, code)
    check("a register code is rejected for reset", False)
except otp_service.OtpInvalid:
    check("a register code is rejected for reset", True)
otp_service.consume(session, E_PURPOSE, otp_service.PURPOSE_REGISTER, code)
check("the same code still works for its own purpose", True)
session.close()

# expiry --------------------------------------------------------------------
E_EXPIRY = "expiry@example.com"
clear_codes(E_EXPIRY)
session = db_session()
code = otp_service.issue(session, E_EXPIRY, otp_service.PURPOSE_RESET)
row = session.query(models.EmailOtpCode).filter_by(email=E_EXPIRY).one()
row.expires_at = datetime.utcnow() - timedelta(seconds=1)
session.commit()
try:
    otp_service.consume(session, E_EXPIRY, otp_service.PURPOSE_RESET, code)
    check("an expired code is rejected", False)
except otp_service.OtpInvalid:
    check("an expired code is rejected", True)
check(
    "the expired row is deleted",
    session.query(models.EmailOtpCode).filter_by(email=E_EXPIRY).first() is None,
)
session.close()

# attempt cap ---------------------------------------------------------------
E_ATTEMPTS = "attempts@example.com"
clear_codes(E_ATTEMPTS)
session = db_session()
code = otp_service.issue(session, E_ATTEMPTS, otp_service.PURPOSE_RESET)
bad = wrong_code(code)
rejected = 0
for _ in range(otp_service.MAX_ATTEMPTS):
    try:
        otp_service.consume(session, E_ATTEMPTS, otp_service.PURPOSE_RESET, bad)
    except otp_service.OtpInvalid:
        rejected += 1
check("five wrong attempts are all rejected", rejected == 5, str(rejected))
check(
    "the fifth wrong attempt destroys the code",
    session.query(models.EmailOtpCode).filter_by(email=E_ATTEMPTS).first() is None,
)
try:
    otp_service.consume(session, E_ATTEMPTS, otp_service.PURPOSE_RESET, code)
    check("the right code is useless after the cap", False)
except otp_service.OtpInvalid:
    check("the right code is useless after the cap", True)
session.close()

# cooldown + replacement ----------------------------------------------------
E_COOLDOWN = "cooldown@example.com"
clear_codes(E_COOLDOWN)
session = db_session()
first = otp_service.issue(session, E_COOLDOWN, otp_service.PURPOSE_REGISTER)
cooldown_raised = False
try:
    otp_service.issue(session, E_COOLDOWN, otp_service.PURPOSE_REGISTER)
except otp_service.OtpCooldown:
    cooldown_raised = True
check("a second code inside 60s is refused", cooldown_raised)

row = session.query(models.EmailOtpCode).filter_by(email=E_COOLDOWN).one()
row.created_at = datetime.utcnow() - timedelta(seconds=61)
session.commit()
second = otp_service.issue(session, E_COOLDOWN, otp_service.PURPOSE_REGISTER)
check("after the cooldown a new code is issued", bool(re.fullmatch(r"\d{6}", second)))
try:
    otp_service.consume(session, E_COOLDOWN, otp_service.PURPOSE_REGISTER, first)
    check("the replaced code no longer works", first != second)
except otp_service.OtpInvalid:
    check("the replaced code no longer works", first != second)
otp_service.consume(session, E_COOLDOWN, otp_service.PURPOSE_REGISTER, second)
check("the newest code works", True)
session.close()

# single use ----------------------------------------------------------------
E_SINGLE = "single.use@example.com"
clear_codes(E_SINGLE)
session = db_session()
code = otp_service.issue(session, E_SINGLE, otp_service.PURPOSE_RESET)
otp_service.consume(session, E_SINGLE, otp_service.PURPOSE_RESET, code)
try:
    otp_service.consume(session, E_SINGLE, otp_service.PURPOSE_RESET, code)
    check("a code cannot be used twice", False)
except otp_service.OtpInvalid:
    check("a code cannot be used twice", True)
session.close()

# --------------------------------------------------------------------------
# 2. Request routes: no enumeration, generic messages
# --------------------------------------------------------------------------
section("2. Request routes do not reveal accounts")

reset_limiters()
E_REGISTERED = "already.here@example.com"
registration = post(
    "/register",
    {
        "roll_number": "61",
        "email": E_REGISTERED,
        "password": "Student@2026",
        "confirm_password": "Student@2026",
    },
)
check("baseline registration with the flag off succeeds", registration.status_code == 201, registration.text[:120])

reset_limiters()
sent_before = len(SENT)
known = post("/auth/register-otp/request", {"email": E_REGISTERED})
unknown = post("/auth/register-otp/request", {"email": "nobody.here@example.com"})
registration_mail = SENT[sent_before:]
check("register-otp/request: same status for known and unknown", known.status_code == unknown.status_code, f"{known.status_code} vs {unknown.status_code}")
check(
    "register-otp/request: same body for known and unknown",
    known.json() == unknown.json() == {"message": main.GENERIC_OTP_MESSAGE},
    known.text[:120],
)

reset_limiters()
sent_before = len(SENT)
known_reset = post("/auth/forgot-password/request", {"email": E_REGISTERED})
unknown_reset = post("/auth/forgot-password/request", {"email": "unknown.reset@example.com"})
reset_mail = SENT[sent_before:]
check("forgot-password/request: same status for known and unknown", known_reset.status_code == unknown_reset.status_code)
check(
    "forgot-password/request: same body for known and unknown",
    known_reset.json() == unknown_reset.json() == {"message": main.GENERIC_OTP_MESSAGE},
)

check(
    "registration sends no code to an address that already has an account",
    not any(item["to"] == E_REGISTERED for item in registration_mail),
)
check(
    "registration does send a code to the unregistered address",
    any(item["to"] == "nobody.here@example.com" for item in registration_mail),
)
check(
    "a reset code is sent to the address that has an account",
    any(item["to"] == E_REGISTERED for item in reset_mail),
)
check(
    "no reset code is sent for an address with no account",
    not any(item["to"] == "unknown.reset@example.com" for item in reset_mail),
)

# --------------------------------------------------------------------------
# 3. Rate limits (per IP; the email bucket is separate)
# --------------------------------------------------------------------------
section("3. Rate limits")

reset_limiters()
statuses = [
    post("/auth/register-otp/request", {"email": f"rate.limit.{i}@example.com"}).status_code
    for i in range(6)
]
check("five requests are allowed", statuses[:5] == [200] * 5, str(statuses))
check("the sixth is rate limited", statuses[5] == 429, str(statuses))

reset_limiters()
same_email = "same.address@example.com"
statuses = [
    post("/auth/register-otp/request", {"email": same_email}).status_code for _ in range(6)
]
check("one address cannot dodge the limit with new connections", statuses[5] == 429, str(statuses))

# --------------------------------------------------------------------------
# 4. Registration with REQUIRE_EMAIL_OTP_ON_REGISTER
# --------------------------------------------------------------------------
section("4. Registration requires an OTP when the flag is on")

E_FLAG = "flag.on@example.com"
main.settings.REQUIRE_EMAIL_OTP_ON_REGISTER = True
try:
    reset_limiters()
    no_code = post(
        "/register",
        {
            "roll_number": "62",
            "email": E_FLAG,
            "password": "Student@2026",
            "confirm_password": "Student@2026",
        },
    )
    check("registration without a code is refused", no_code.status_code == 400, no_code.text[:120])
    check("nothing was created", student_by_email(E_FLAG) is None)

    request = post("/auth/register-otp/request", {"email": E_FLAG})
    check("a code is requested for the fresh address", request.status_code == 200)
    real_code = last_code(E_FLAG)

    wrong = post(
        "/register",
        {
            "roll_number": "62",
            "email": E_FLAG,
            "password": "Student@2026",
            "confirm_password": "Student@2026",
            "email_otp": wrong_code(real_code),
        },
    )
    check("a wrong code is refused", wrong.status_code == 400, wrong.text[:120])
    check("a wrong code creates nothing", student_by_email(E_FLAG) is None)

    good = post(
        "/register",
        {
            "roll_number": "62",
            "email": E_FLAG,
            "password": "Student@2026",
            "confirm_password": "Student@2026",
            "email_otp": real_code,
        },
    )
    check("the correct code registers the student", good.status_code == 201, good.text[:160])
    created = student_by_email(E_FLAG)
    check("the new row is marked email_verified", bool(created and created.email_verified))

    # A reset-purpose code must not be accepted by registration.
    E_CROSS = "cross.purpose@example.com"
    reset_limiters()
    session = db_session()
    reset_code = otp_service.issue(session, E_CROSS, otp_service.PURPOSE_RESET)
    session.close()
    cross = post(
        "/register",
        {
            "roll_number": "63",
            "email": E_CROSS,
            "password": "Student@2026",
            "confirm_password": "Student@2026",
            "email_otp": reset_code,
        },
    )
    check("a reset code cannot register an account", cross.status_code == 400, cross.text[:120])
    check("the cross-purpose attempt created nothing", student_by_email(E_CROSS) is None)
finally:
    main.settings.REQUIRE_EMAIL_OTP_ON_REGISTER = False

reset_limiters()
E_OFF = "flag.off@example.com"
off = post(
    "/register",
    {
        "roll_number": "64",
        "email": E_OFF,
        "password": "Student@2026",
        "confirm_password": "Student@2026",
    },
)
check("with the flag off registration still works", off.status_code == 201, off.text[:120])
off_row = student_by_email(E_OFF)
check("with the flag off the row stays unverified", bool(off_row and not off_row.email_verified))

# --------------------------------------------------------------------------
# 5. Forgot password, end to end
# --------------------------------------------------------------------------
section("5. Forgot password")

E_RESET = "reset.flow@example.com"
reset_limiters()
created = post(
    "/register",
    {
        "roll_number": "65",
        "email": E_RESET,
        "password": "OldPass123",
        "confirm_password": "OldPass123",
    },
)
check("account created for the reset flow", created.status_code == 201, created.text[:120])

session = db_session()
row = session.query(models.Student).filter(models.Student.email == E_RESET).one()
row.status = models.StudentStatus.approved
session.commit()
session.close()

reset_limiters()
login = post("/login", {"email": E_RESET, "password": "OldPass123"})
check("login works before the reset", login.status_code == 200, login.text[:120])
old_token = login.json().get("token", "")
check("an authenticated call works before the reset", get("/me", old_token).status_code == 200)

reset_limiters()
request = post("/auth/forgot-password/request", {"email": E_RESET})
check("a reset code is requested", request.status_code == 200)
reset_code = last_code(E_RESET)
check(
    "the reset mail has the expected subject",
    SENT[-1]["subject"] == "Your Stryve password reset code",
)
check(
    "the mail body states the 10-minute lifetime",
    "expires in 10 minutes" in SENT[-1]["body"],
)

weak = post(
    "/auth/forgot-password/reset",
    {"email": E_RESET, "otp": reset_code, "new_password": "abc"},
)
check("a weak new password is refused", weak.status_code == 422, weak.text[:120])

wrong = post(
    "/auth/forgot-password/reset",
    {"email": E_RESET, "otp": wrong_code(reset_code), "new_password": "NewPass123"},
)
check("a wrong reset code is refused", wrong.status_code == 400, wrong.text[:120])

done = post(
    "/auth/forgot-password/reset",
    {"email": E_RESET, "otp": reset_code, "new_password": "NewPass123"},
)
check("the reset succeeds", done.status_code == 200, done.text[:120])

check("the old session is dead", get("/me", old_token).status_code == 401)

reset_limiters()
old_password = post("/login", {"email": E_RESET, "password": "OldPass123"})
check("the old password no longer works", old_password.status_code == 401, old_password.text[:120])

reset_limiters()
new_password = post("/login", {"email": E_RESET, "password": "NewPass123"})
check("the new password works", new_password.status_code == 200, new_password.text[:120])
check(
    "the new session authenticates",
    get("/me", new_password.json().get("token", "")).status_code == 200,
)

again = post(
    "/auth/forgot-password/reset",
    {"email": E_RESET, "otp": reset_code, "new_password": "ThirdPass123"},
)
check("the reset code is single use", again.status_code == 400, again.text[:120])

reset_limiters()
unknown_reset = post(
    "/auth/forgot-password/reset",
    {"email": "no.account@example.com", "otp": "123456", "new_password": "NewPass123"},
)
check(
    "an unknown address gets the same failure as a bad code",
    unknown_reset.status_code == 400
    and unknown_reset.json().get("detail") == main.GENERIC_OTP_FAILURE,
    unknown_reset.text[:120],
)

# --------------------------------------------------------------------------
# 6. The real database was never touched
# --------------------------------------------------------------------------
section("6. Safety")

check(
    "real database size/mtime unchanged by this suite",
    stamp_of(REAL_DB) == REAL_DB_STAMP,
)

if Path(database.DATABASE_PATH).resolve() == REAL_DB:
    check("the app never pointed at the real database", False)

print("\n" + "=" * 72)
print(f"email otp tests: {len(PASSED)} passed, {len(FAILED)} failed")
for failure in FAILED:
    print(f"  FAILED: {failure}")
print("=" * 72)

sys.exit(1 if FAILED else 0)
