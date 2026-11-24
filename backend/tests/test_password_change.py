"""Logged-in password change (student + teacher), teacher e-mail binding.

Plain-Python runner (no pytest/httpx in this venv), in the same style as
``test_email_otp.py``: an in-process uvicorn on a loopback port, talking to a
THROWAWAY SQLite database in a temporary directory.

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
    mkdir /tmp/cs-pwd-change && cd /tmp/cs-pwd-change
    <repo>/backend/venv/Scripts/python.exe <repo>/backend/tests/test_password_change.py
"""

import os
import re
import socket
import subprocess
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

TMP_DIR = Path(tempfile.mkdtemp(prefix="cs-pwd-change-")).resolve()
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


# --------------------------------------------------------------------------
# Helpers
# --------------------------------------------------------------------------
def post(path, payload, token=None, forwarded_for=None):
    headers = {"Content-Type": "application/json"}
    if token:
        headers["Authorization"] = f"Bearer {token}"
    if forwarded_for:
        headers["X-Forwarded-For"] = forwarded_for
    return requests.post(f"{BASE}{path}", headers=headers, json=payload, timeout=10)


def get(path, token=None):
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
        main.account_request_ip_limiter,
        main.account_request_account_limiter,
        main.account_verify_ip_limiter,
        main.account_verify_account_limiter,
        main.student_login_limiter,
        main.teacher_login_limiter,
        main.lookup_limiter,
    ):
        limiter.reset()


def db_session():
    return database.SessionLocal()


def latest_mail_to(address: str):
    for item in reversed(SENT):
        if item["to"] == address.lower():
            return item
    return None


def code_in(mail: dict) -> str:
    """The 6-digit code from a recorded mail (never printed)."""
    found = re.search(r"\b(\d{6})\b", mail["body"])
    assert found, "no 6-digit code in the recorded body"
    return found.group(1)


def wrong_code(real: str) -> str:
    for candidate in ("000000", "111111", "222222"):
        if candidate != real:
            return candidate
    raise AssertionError("unreachable")


def clear_codes(email: str) -> None:
    session = db_session()
    try:
        session.query(models.EmailOtpCode).filter(
            models.EmailOtpCode.email == email.lower()
        ).delete()
        session.commit()
    finally:
        session.close()


def issue_code(email: str, purpose: str) -> str:
    """Issue a code straight through the service (no HTTP, no rate limit)."""
    clear_codes(email)
    session = db_session()
    try:
        return otp_service.issue(session, email, purpose)
    finally:
        session.close()


def expire_code(email: str, purpose: str) -> None:
    session = db_session()
    try:
        row = (
            session.query(models.EmailOtpCode)
            .filter(
                models.EmailOtpCode.email == email.lower(),
                models.EmailOtpCode.purpose == purpose,
            )
            .order_by(models.EmailOtpCode.id.desc())
            .first()
        )
        if row is not None:
            row.expires_at = datetime.utcnow() - timedelta(seconds=1)
            session.commit()
    finally:
        session.close()


def code_rows(email: str, purpose: str) -> int:
    session = db_session()
    try:
        return (
            session.query(models.EmailOtpCode)
            .filter(
                models.EmailOtpCode.email == email.lower(),
                models.EmailOtpCode.purpose == purpose,
            )
            .count()
        )
    finally:
        session.close()


def approve_student(email: str) -> None:
    session = db_session()
    try:
        row = session.query(models.Student).filter(models.Student.email == email).one()
        row.status = models.StudentStatus.approved
        session.commit()
    finally:
        session.close()


def create_teacher(name: str, email: str, password: str, role=models.TeacherRole.teacher) -> int:
    session = db_session()
    try:
        teacher = models.Teacher(
            name=name,
            email=email,
            password=main.password_hash.hash(password),
            plain_password=password,
            role=role,
            is_active=True,
            created_at=datetime.utcnow(),
        )
        session.add(teacher)
        session.commit()
        return teacher.id
    finally:
        session.close()


def teacher_state(teacher_id: int) -> dict:
    session = db_session()
    try:
        row = session.query(models.Teacher).filter(models.Teacher.id == teacher_id).one()
        return {
            "email": row.email,
            "personal_email": row.personal_email,
            "email_verified": row.email_verified,
            "plain_password": row.plain_password,
            "password": row.password,
            "token": row.token,
            "token_expires_at": row.token_expires_at,
        }
    finally:
        session.close()


# --------------------------------------------------------------------------
# Fixtures: two students, two teachers, one admin
# --------------------------------------------------------------------------
STUDENT_EMAIL = "pwd.student@example.com"
OTHER_STUDENT_EMAIL = "pwd.other@example.com"
STUDENT_PASSWORD = "OldPass123"
TEACHER_EMAIL = "teacher1@stryve.edu"
OTHER_TEACHER_EMAIL = "teacher2@stryve.edu"
TEACHER_PASSWORD = "TeacherOld123"
OTHER_TEACHER_PASSWORD = "Teacher2Pass123"
TEACHER_PERSONAL = "pwd.teacher@example.com"
ADMIN_EMAIL = "admin@campusync.edu"
ADMIN_PASSWORD = "AdminPass123"
NEW_ADMIN_PASSWORD = "BrandNewAdmin456"

reset_limiters()
for roll, address in (("1", STUDENT_EMAIL), ("2", OTHER_STUDENT_EMAIL)):
    created = post(
        "/register",
        {
            "roll_number": roll,
            "email": address,
            "password": STUDENT_PASSWORD,
            "confirm_password": STUDENT_PASSWORD,
        },
    )
    assert created.status_code == 201, created.text[:160]
    approve_student(address)

TEACHER_ID = create_teacher("Pwd Teacher", TEACHER_EMAIL, TEACHER_PASSWORD)
OTHER_TEACHER_ID = create_teacher(
    "Other Teacher", OTHER_TEACHER_EMAIL, OTHER_TEACHER_PASSWORD
)
create_teacher("Admin", ADMIN_EMAIL, ADMIN_PASSWORD, models.TeacherRole.admin)

reset_limiters()
student_login = post("/login", {"email": STUDENT_EMAIL, "password": STUDENT_PASSWORD})
student_token = student_login.json().get("token", "")
teacher_login = post("/teacher/login", {"email": TEACHER_EMAIL, "password": TEACHER_PASSWORD})
teacher_token = teacher_login.json().get("token", "")
other_teacher_login = post(
    "/teacher/login", {"email": OTHER_TEACHER_EMAIL, "password": OTHER_TEACHER_PASSWORD}
)
other_teacher_token = other_teacher_login.json().get("token", "")
admin_login = post("/teacher/login", {"email": ADMIN_EMAIL, "password": ADMIN_PASSWORD})
admin_token = admin_login.json().get("token", "")

check(
    "fixtures: student, teachers and admin can sign in",
    all(
        response.status_code == 200
        for response in (student_login, teacher_login, other_teacher_login, admin_login)
    ),
    f"{student_login.status_code}/{teacher_login.status_code}/{other_teacher_login.status_code}/{admin_login.status_code}",
)

# --------------------------------------------------------------------------
# 1. Student change password: request route
# --------------------------------------------------------------------------
section("1. Student change-password request")

reset_limiters()
check(
    "request without a session -> 401",
    post("/student/change-password/request", {}).status_code == 401,
)

# Mailer not configured -> uniform 503, before any code is issued.
mailer.is_configured = lambda: False
try:
    unavailable = post("/student/change-password/request", {}, token=student_token)
finally:
    mailer.is_configured = lambda: True
check(
    "request with no SMTP settings -> 503",
    unavailable.status_code == 503,
    unavailable.text[:120],
)

# A relay failure -> generic 502 (the caller already knows this account).
clear_codes(STUDENT_EMAIL)
reset_limiters()
mailer.send_email = lambda to, subject, body: (_ for _ in ()).throw(
    mailer.MailerError("relay down")
)
try:
    relay_down = post("/student/change-password/request", {}, token=student_token)
finally:
    mailer.send_email = _record_send
check(
    "request when the relay fails -> generic 502",
    relay_down.status_code == 502,
    relay_down.text[:120],
)
check(
    "the 502 body leaks no relay text",
    "relay down" not in relay_down.text,
    relay_down.text[:120],
)

# Normal request.
reset_limiters()
clear_codes(STUDENT_EMAIL)
before = len(SENT)
requested = post("/student/change-password/request", {}, token=student_token)
mails_after = SENT[before:]
check("request with a session -> 200", requested.status_code == 200, requested.text[:120])
check(
    "request answers the generic message",
    requested.json() == {"message": main.GENERIC_OTP_MESSAGE},
    requested.text[:120],
)
check("exactly one mail was sent", len(mails_after) == 1, str(len(mails_after)))
mail = latest_mail_to(STUDENT_EMAIL)
check("the mail goes to the account address", mail is not None)
check(
    "the mail has the password-change subject",
    mail and mail["subject"] == "Your Stryve password change code",
    mail["subject"] if mail else "",
)
check(
    "the body states the 10-minute lifetime",
    mail and "expires in 10 minutes" in mail["body"],
)
check(
    "the body tells a stranger to ignore it",
    mail and "If you did not request this, ignore this email" in mail["body"],
)
check("the body has no link", mail and "http" not in mail["body"].lower())
student_change_code = code_in(mail)

# Cooldown: a second tap must not send a second mail and still says success.
before = len(SENT)
again = post("/student/change-password/request", {}, token=student_token)
check("a second request inside the cooldown -> 200", again.status_code == 200)
check("the cooldown sends no second mail", len(SENT) == before, str(len(SENT) - before))

# --------------------------------------------------------------------------
# 2. Student change password: confirm route (happy path and failures)
# --------------------------------------------------------------------------
section("2. Student change-password confirm")

reset_limiters()
weak = post(
    "/student/change-password/confirm",
    {"current_password": STUDENT_PASSWORD, "otp": student_change_code, "new_password": "abc"},
    token=student_token,
)
check("a weak new password -> 422", weak.status_code == 422, weak.text[:120])

wrong_current = post(
    "/student/change-password/confirm",
    {
        "current_password": "NotThePassword1",
        "otp": student_change_code,
        "new_password": "NewPass456",
    },
    token=student_token,
)
check(
    "a wrong current password -> 400",
    wrong_current.status_code == 400,
    wrong_current.text[:120],
)
check(
    "a wrong current password uses the generic detail",
    wrong_current.json().get("detail") == main.GENERIC_PASSWORD_CHANGE_FAILURE,
    wrong_current.text[:120],
)
check(
    "a wrong current password does not spend the code",
    code_rows(STUDENT_EMAIL, otp_service.PURPOSE_CHANGE_PASSWORD) == 1,
)

wrong_otp = post(
    "/student/change-password/confirm",
    {
        "current_password": STUDENT_PASSWORD,
        "otp": wrong_code(student_change_code),
        "new_password": "NewPass456",
    },
    token=student_token,
)
check("a wrong code -> 400", wrong_otp.status_code == 400, wrong_otp.text[:120])
check(
    "a wrong code and a wrong password answer identically",
    wrong_otp.json() == wrong_current.json(),
    wrong_otp.text[:120],
)

reset_limiters()
done = post(
    "/student/change-password/confirm",
    {
        "current_password": STUDENT_PASSWORD,
        "otp": student_change_code,
        "new_password": "NewPass456",
    },
    token=student_token,
)
check("the correct password + code -> 200", done.status_code == 200, done.text[:120])
STUDENT_PASSWORD = "NewPass456"

check("the old session token is dead", get("/me", student_token).status_code == 401)

reset_limiters()
old_login = post("/login", {"email": STUDENT_EMAIL, "password": "OldPass123"})
check("the old password no longer signs in", old_login.status_code == 401, old_login.text[:120])

reset_limiters()
new_login = post("/login", {"email": STUDENT_EMAIL, "password": STUDENT_PASSWORD})
check("the new password signs in", new_login.status_code == 200, new_login.text[:120])
new_student_token = new_login.json().get("token", "")
check(
    "the new session authenticates",
    get("/me", new_student_token).status_code == 200,
)

reused = post(
    "/student/change-password/confirm",
    {
        "current_password": STUDENT_PASSWORD,
        "otp": student_change_code,
        "new_password": "ThirdPass789",
    },
    token=new_student_token,
)
check("the code cannot be used twice", reused.status_code == 400, reused.text[:120])

# --------------------------------------------------------------------------
# 3. OTP negative paths on the change-password confirm route
# --------------------------------------------------------------------------
section("3. Change-password codes: expired, exhausted, cross-purpose")

reset_limiters()
code = issue_code(STUDENT_EMAIL, otp_service.PURPOSE_CHANGE_PASSWORD)
expire_code(STUDENT_EMAIL, otp_service.PURPOSE_CHANGE_PASSWORD)
expired = post(
    "/student/change-password/confirm",
    {"current_password": STUDENT_PASSWORD, "otp": code, "new_password": "AnotherPass1"},
    token=new_student_token,
)
check("an expired code -> 400", expired.status_code == 400, expired.text[:120])
check(
    "the expired code uses the generic detail",
    expired.json().get("detail") == main.GENERIC_PASSWORD_CHANGE_FAILURE,
)

reset_limiters()
code = issue_code(STUDENT_EMAIL, otp_service.PURPOSE_CHANGE_PASSWORD)
rejections = []
for _ in range(otp_service.MAX_ATTEMPTS):
    rejections.append(
        post(
            "/student/change-password/confirm",
            {
                "current_password": STUDENT_PASSWORD,
                "otp": wrong_code(code),
                "new_password": "AnotherPass1",
            },
            token=new_student_token,
        ).status_code
    )
check("five wrong codes are all rejected", rejections == [400] * 5, str(rejections))
reset_limiters()
exhausted = post(
    "/student/change-password/confirm",
    {"current_password": STUDENT_PASSWORD, "otp": code, "new_password": "AnotherPass1"},
    token=new_student_token,
)
check(
    "the right code is useless after five wrong ones",
    exhausted.status_code == 400,
    exhausted.text[:120],
)

reset_limiters()
reset_code = issue_code(STUDENT_EMAIL, otp_service.PURPOSE_RESET)
cross = post(
    "/student/change-password/confirm",
    {"current_password": STUDENT_PASSWORD, "otp": reset_code, "new_password": "AnotherPass1"},
    token=new_student_token,
)
check("a reset code cannot change the password", cross.status_code == 400, cross.text[:120])
check(
    "the cross-purpose attempt leaves the reset code alone",
    code_rows(STUDENT_EMAIL, otp_service.PURPOSE_RESET) == 1,
)

change_code = issue_code(STUDENT_EMAIL, otp_service.PURPOSE_CHANGE_PASSWORD)
wrong_route = post(
    "/auth/forgot-password/reset",
    {"email": STUDENT_EMAIL, "otp": change_code, "new_password": "AnotherPass1"},
)
check(
    "a change-password code cannot reset the password",
    wrong_route.status_code == 400,
    wrong_route.text[:120],
)

# --------------------------------------------------------------------------
# 4. Rate limits: per caller and per account
# --------------------------------------------------------------------------
section("4. Rate limits")

reset_limiters()
clear_codes(STUDENT_EMAIL)
statuses = [
    post(
        "/student/change-password/request",
        {},
        token=new_student_token,
        forwarded_for=f"203.0.113.{i}",
    ).status_code
    for i in range(6)
]
check("five requests from five callers are allowed", statuses[:5] == [200] * 5, str(statuses))
check("the sixth request for the same ACCOUNT is 429", statuses[5] == 429, str(statuses))

reset_limiters()
clear_codes(STUDENT_EMAIL)
statuses = [
    post("/student/change-password/request", {}, token=new_student_token).status_code
    for _ in range(6)
]
check("the sixth request from the same CALLER is 429", statuses[5] == 429, str(statuses))

# --------------------------------------------------------------------------
# 5. Teacher e-mail binding
# --------------------------------------------------------------------------
section("5. Teacher e-mail binding")

reset_limiters()
no_email = post("/teacher/change-password/request", {}, token=teacher_token)
check("a teacher with no verified address -> 409", no_email.status_code == 409, no_email.text[:120])
check(
    "the 409 tells the app to bind an address first",
    no_email.json().get("detail") == main.BIND_EMAIL_FIRST_MESSAGE,
    no_email.text[:120],
)

reset_limiters()
taken_by_student = post(
    "/teacher/email/bind-request",
    {"personal_email": OTHER_STUDENT_EMAIL},
    token=teacher_token,
)
check(
    "an address a student already uses -> 409",
    taken_by_student.status_code == 409,
    taken_by_student.text[:120],
)

reset_limiters()
taken_by_teacher = post(
    "/teacher/email/bind-request",
    {"personal_email": OTHER_TEACHER_EMAIL},
    token=teacher_token,
)
check(
    "an address another teacher signs in with -> 409",
    taken_by_teacher.status_code == 409,
    taken_by_teacher.text[:120],
)

reset_limiters()
own_login_address = post(
    "/teacher/email/bind-request",
    {"personal_email": TEACHER_EMAIL},
    token=teacher_token,
)
check(
    "the account's own login address -> 409",
    own_login_address.status_code == 409,
    own_login_address.text[:120],
)

# A real bind: the address is stored PENDING, so nothing usable changes yet.
reset_limiters()
before = len(SENT)
bind = post(
    "/teacher/email/bind-request",
    {"personal_email": TEACHER_PERSONAL},
    token=teacher_token,
)
check("binding a fresh address -> 200", bind.status_code == 200, bind.text[:120])
check(
    "binding answers the generic message",
    bind.json() == {"message": main.GENERIC_OTP_MESSAGE},
)
bind_mail = latest_mail_to(TEACHER_PERSONAL)
check("the bind code goes to the new address", bind_mail is not None)
check(
    "the bind mail has the expected subject",
    bind_mail and bind_mail["subject"] == "Verify your email for Stryve",
    bind_mail["subject"] if bind_mail else "",
)
check(
    "the bind mail has no link",
    bind_mail and "http" not in bind_mail["body"].lower(),
)
state = teacher_state(TEACHER_ID)
check(
    "the address is stored but still unverified",
    state["personal_email"] == TEACHER_PERSONAL and state["email_verified"] is False,
    str(state["email_verified"]),
)
bind_code = code_in(bind_mail)

still_pending = post("/teacher/change-password/request", {}, token=teacher_token)
check(
    "a PENDING address is not enough to change the password",
    still_pending.status_code == 409,
    still_pending.text[:120],
)

# Cooldown on the bind request.
before = len(SENT)
again = post(
    "/teacher/email/bind-request",
    {"personal_email": TEACHER_PERSONAL},
    token=teacher_token,
)
check("a repeated bind request inside the cooldown -> 200", again.status_code == 200)
check("the bind cooldown sends no second mail", len(SENT) == before)

# Other teacher: no pending address at all.
bad_verify = post(
    "/teacher/email/bind-verify", {"otp": bind_code}, token=other_teacher_token
)
check(
    "verify with no pending address -> 400",
    bad_verify.status_code == 400,
    bad_verify.text[:120],
)

reset_limiters()
wrong_bind = post(
    "/teacher/email/bind-verify",
    {"otp": wrong_code(bind_code)},
    token=teacher_token,
)
check("a wrong bind code -> 400", wrong_bind.status_code == 400, wrong_bind.text[:120])
check(
    "a wrong bind code does not verify the address",
    teacher_state(TEACHER_ID)["email_verified"] is False,
)

reset_limiters()
verified = post(
    "/teacher/email/bind-verify", {"otp": bind_code}, token=teacher_token
)
check("the correct bind code -> 200", verified.status_code == 200, verified.text[:120])
state = teacher_state(TEACHER_ID)
check(
    "the address is now verified",
    state["personal_email"] == TEACHER_PERSONAL and state["email_verified"] is True,
)

# A code sent to a different inbox must not verify this account.
other_inbox_code = issue_code("someone.else@example.com", otp_service.PURPOSE_TEACHER_BIND)
reset_limiters()
wrong_inbox = post(
    "/teacher/email/bind-verify", {"otp": other_inbox_code}, token=teacher_token
)
check(
    "a code sent to another address cannot verify this account",
    wrong_inbox.status_code == 400,
    wrong_inbox.text[:120],
)

# A change-password code must not bind an address.
clear_codes(TEACHER_PERSONAL)
change_purpose_code = issue_code(TEACHER_PERSONAL, otp_service.PURPOSE_CHANGE_PASSWORD)
reset_limiters()
cross_bind = post(
    "/teacher/email/bind-verify", {"otp": change_purpose_code}, token=teacher_token
)
check(
    "a change-password code cannot verify an address",
    cross_bind.status_code == 400,
    cross_bind.text[:120],
)

# --------------------------------------------------------------------------
# 6. Teacher change password
# --------------------------------------------------------------------------
section("6. Teacher change password")

reset_limiters()
clear_codes(TEACHER_PERSONAL)
requested = post("/teacher/change-password/request", {}, token=teacher_token)
check("teacher request -> 200", requested.status_code == 200, requested.text[:120])
check(
    "teacher request answers the generic message",
    requested.json() == {"message": main.GENERIC_OTP_MESSAGE},
)
teacher_mail = latest_mail_to(TEACHER_PERSONAL)
check("the code goes to the verified personal address", teacher_mail is not None)
check(
    "the teacher mail has the password-change subject",
    teacher_mail and teacher_mail["subject"] == "Your Stryve password change code",
    teacher_mail["subject"] if teacher_mail else "",
)
check(
    "the teacher mail states the 10-minute lifetime",
    teacher_mail and "expires in 10 minutes" in teacher_mail["body"],
)
teacher_code = code_in(teacher_mail)

reset_limiters()
t_wrong_current = post(
    "/teacher/change-password/confirm",
    {
        "current_password": "NotThePassword1",
        "otp": teacher_code,
        "new_password": "TeacherNew456",
    },
    token=teacher_token,
)
check(
    "teacher: a wrong current password -> 400",
    t_wrong_current.status_code == 400,
    t_wrong_current.text[:120],
)
check(
    "teacher: the generic detail is used",
    t_wrong_current.json().get("detail") == main.GENERIC_PASSWORD_CHANGE_FAILURE,
)

reset_limiters()
t_wrong_otp = post(
    "/teacher/change-password/confirm",
    {
        "current_password": TEACHER_PASSWORD,
        "otp": wrong_code(teacher_code),
        "new_password": "TeacherNew456",
    },
    token=teacher_token,
)
check("teacher: a wrong code -> 400", t_wrong_otp.status_code == 400, t_wrong_otp.text[:120])
check(
    "teacher: wrong code and wrong password answer identically",
    t_wrong_otp.json() == t_wrong_current.json(),
)

reset_limiters()
t_done = post(
    "/teacher/change-password/confirm",
    {
        "current_password": TEACHER_PASSWORD,
        "otp": teacher_code,
        "new_password": "TeacherNew456",
    },
    token=teacher_token,
)
check("teacher: the correct password + code -> 200", t_done.status_code == 200, t_done.text[:120])
TEACHER_PASSWORD = "TeacherNew456"

state = teacher_state(TEACHER_ID)
check(
    "the admin vault no longer holds the teacher's password",
    state["plain_password"] is None,
    "still set" if state["plain_password"] is not None else "",
)
check(
    "the teacher's session token is cleared",
    state["token"] is None and state["token_expires_at"] is None,
)

check("the old teacher token is dead", get("/teacher/me", teacher_token).status_code == 401)

reset_limiters()
t_old_login = post("/teacher/login", {"email": TEACHER_EMAIL, "password": "TeacherOld123"})
check("teacher: the old password no longer signs in", t_old_login.status_code == 401, t_old_login.text[:120])

reset_limiters()
t_new_login = post("/teacher/login", {"email": TEACHER_EMAIL, "password": TEACHER_PASSWORD})
check("teacher: the new password signs in", t_new_login.status_code == 200, t_new_login.text[:120])
teacher_token = t_new_login.json().get("token", "")

# The admin vault: NULL renders as an instruction, never as an empty password.
reset_limiters()
teacher_list = get("/teacher/list", admin_token)
check("admin can still list accounts", teacher_list.status_code == 200, teacher_list.text[:120])
rows = teacher_list.json() if teacher_list.status_code == 200 else []
changed_row = next((r for r in rows if r["id"] == TEACHER_ID), None)
untouched_row = next((r for r in rows if r["id"] == OTHER_TEACHER_ID), None)
check(
    "the changed teacher's vault entry is NULL",
    changed_row is not None and changed_row.get("plain_password") is None,
    "row missing" if changed_row is None else "value still set",
)
check(
    "an untouched teacher's vault entry is unchanged",
    untouched_row is not None
    and untouched_row.get("plain_password") == OTHER_TEACHER_PASSWORD,
    "row missing" if untouched_row is None else "value differs",
)

portal = get("/portal")
check(
    "the admin portal explains a NULL vault entry",
    portal.status_code == 200 and "Changed by teacher, use admin reset" in portal.text,
    str(portal.status_code),
)

# --------------------------------------------------------------------------
# 7. Admin reset (the offline script) still works
# --------------------------------------------------------------------------
section("7. Admin password reset still works")

env = dict(os.environ)
env["NEW_ADMIN_PASSWORD"] = NEW_ADMIN_PASSWORD
reset_result = subprocess.run(
    [
        sys.executable,
        str(BACKEND_DIR / "reset_admin_password.py"),
        "--db",
        str(DB_FILE),
        "--no-backup",
    ],
    cwd=str(TMP_DIR),
    env=env,
    capture_output=True,
    text=True,
    timeout=180,
)
check("reset_admin_password.py exits 0", reset_result.returncode == 0, reset_result.stderr[-300:])
check(
    "the script reports success without the password",
    "SUCCESS" in reset_result.stdout
    and NEW_ADMIN_PASSWORD not in reset_result.stdout
    and NEW_ADMIN_PASSWORD not in reset_result.stderr,
)

# Checked BEFORE signing in again: a fresh login rotates the token on purpose.
check(
    "the reset leaves the admin's existing session working",
    get("/teacher/list", admin_token).status_code == 200,
)

reset_limiters()
admin_new_login = post(
    "/teacher/login", {"email": ADMIN_EMAIL, "password": NEW_ADMIN_PASSWORD}
)
check(
    "the admin signs in with the reset password",
    admin_new_login.status_code == 200,
    admin_new_login.text[:120],
)

# --------------------------------------------------------------------------
# 8. The real database was never touched
# --------------------------------------------------------------------------
section("8. Safety")

check(
    "real database size/mtime unchanged by this suite",
    stamp_of(REAL_DB) == REAL_DB_STAMP,
)
check(
    "the app never pointed at the real database",
    Path(database.DATABASE_PATH).resolve() != REAL_DB,
)

print("\n" + "=" * 72)
print(f"password change tests: {len(PASSED)} passed, {len(FAILED)} failed")
for failure in FAILED:
    print(f"  FAILED: {failure}")
print("=" * 72)

sys.exit(1 if FAILED else 0)
