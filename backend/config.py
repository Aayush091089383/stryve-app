"""
Configuration management for Stryve backend.

Loads environment variables from .env file and provides
configuration settings for the application.
"""

from pydantic_settings import BaseSettings, SettingsConfigDict
from pathlib import Path
from typing import List

# backend/ directory - used to pin the .env lookup so configuration never
# depends on the working directory uvicorn was started from. (A relative
# ".env" was previously resolved against the CWD, so starting the backend from
# the repository root loaded the Flutter .env there and failed on its
# BACKEND_URL key.)
BACKEND_DIR = Path(__file__).resolve().parent
ENV_FILE = BACKEND_DIR / ".env"

# Cloud hosts (Render, Railway, Fly.io) mount a persistent disk at /data.
# Everything outside that mount is ephemeral: a container restart or redeploy
# would silently replace a database stored under backend/ with an empty one.
DATA_DIR = Path("/data")


def default_database_url(data_dir: Path = DATA_DIR) -> str:
    """Database URL used when DATABASE_URL is not configured.

    A /data mount (cloud persistent disk) wins, so the database survives
    restarts; without it the historical ``backend/campussync.db`` is used.
    ``database.py`` anchors that relative path to backend/, never the CWD.
    An explicit ``DATABASE_URL`` (environment or .env) always takes precedence.
    """
    if data_dir.is_dir():
        return f"sqlite:///{(data_dir / 'campussync.db').as_posix()}"
    return "sqlite:///./campussync.db"


class Settings(BaseSettings):
    """Application settings loaded from environment variables."""

    # Security
    SECRET_KEY: str = "campussync-dev-secret-key-change-in-production"
    DEBUG: bool = True

    # Database
    # A relative path in this URL is anchored to backend/ (not the working
    # directory); an absolute one is used as-is. See database.py. On a cloud
    # host with a disk mounted at /data this defaults to
    # sqlite:////data/campussync.db (see default_database_url).
    DATABASE_URL: str = default_database_url()

    # Create the database file/tables when it does not exist yet.
    # Off by default: the backend must never silently boot against a newly
    # created empty database. Set ALLOW_DB_CREATE=1 for a first-time setup.
    ALLOW_DB_CREATE: bool = False

    # Public roll-number lookup: requests allowed per minute per client IP.
    # 0 disables the limit. The lookup is unauthenticated (first-time
    # registration needs it), so it is rate limited and returns a masked name.
    LOOKUP_RATE_LIMIT_PER_MINUTE: int = 120

    # Teacher sign-in: FAILED attempts allowed per minute per client IP before
    # the caller is told to wait. Successful sign-ins are never counted, so a
    # teacher cannot lock themselves out by using the portal normally. 0
    # disables the limit.
    TEACHER_LOGIN_RATE_LIMIT_PER_MINUTE: int = 5

    # Student sign-in: the same failing-attempt brake. POST /login accepts a
    # password from anyone, so an unthrottled route lets a caller guess
    # endlessly against one account. Only failures are counted and a success
    # clears the counter. 0 disables the limit.
    STUDENT_LOGIN_RATE_LIMIT_PER_MINUTE: int = 5

    # Token Settings
    TOKEN_EXPIRATION_DAYS: int = 7

    # Assignment uploads (PDF, or an MP4/MOV/MKV video).
    # Files are written to this directory (relative paths are anchored to
    # backend/, like the database) under a server-generated name; the client's
    # filename is never used on disk. Nothing in this directory is served
    # statically - downloads go through the authorized endpoint, which is also
    # what lets the app stream a video with the caller's bearer token.
    UPLOAD_DIR: str = "uploads/assignments"
    # 100 MB: a 10-minute phone video is routinely larger than the old 10 MB
    # PDF limit, and a teacher should not have to compress it to hand in a
    # recording.
    MAX_ASSIGNMENT_FILE_MB: int = 100

    # Firebase Cloud Messaging (push notifications).
    # The service-account JSON is a server credential: it is gitignored and is
    # never logged or returned by any endpoint. FCM_ENABLED=0 turns push off
    # without deleting the file (useful for local runs and the test suites).
    FCM_ENABLED: bool = True
    FCM_CREDENTIALS_FILE: str = "firebase-service-account.json"
    # Android channel the app creates for assignment alerts. The pushed
    # notification names it so it lands in the same category the in-app alert
    # uses; a missing channel simply falls back to the app's default.
    FCM_ANDROID_CHANNEL_ID: str = "stryve_assignments"

    # SMTP for e-mail delivery (OTP codes and other transactional mail).
    # Credentials are server-side and live in .env only: they are never logged
    # and never returned by an endpoint. Every field defaults to empty so the
    # app still starts without them - mailer.py raises MailerNotConfigured at
    # send time instead of failing at import.
    SMTP_HOST: str = ""
    SMTP_PORT: int = 587
    SMTP_USERNAME: str = ""
    SMTP_PASSWORD: str = ""
    SMTP_FROM: str = ""

    # E-mail OTP rollout switch. Off by default so the current Flutter client
    # (which sends no code) keeps registering exactly as it does today. Turning
    # it on makes POST /register require a valid "register" OTP for the address.
    REQUIRE_EMAIL_OTP_ON_REGISTER: bool = False

    # CORS Settings
    ALLOWED_ORIGINS: str = "*"  # Comma-separated in production

    # Frontend URL
    FRONTEND_URL: str = "http://localhost:*"

    # ``extra="ignore"``: an unknown key in .env must never stop the app from
    # starting. pydantic-settings defaults to forbidding extras, which made any
    # newly added .env key (the SMTP_* block above) a hard import-time failure.
    model_config = SettingsConfigDict(
        env_file=str(ENV_FILE),  # pinned to backend/.env, never CWD-relative
        env_file_encoding="utf-8",
        case_sensitive=False,
        extra="ignore",
    )

    @property
    def allow_db_create(self) -> bool:
        """Whether a missing database file may be created."""
        return bool(self.ALLOW_DB_CREATE)

    @property
    def upload_path(self) -> Path:
        """Absolute directory for uploaded assignment PDFs (anchored to backend/)."""
        path = Path(self.UPLOAD_DIR)
        if not path.is_absolute():
            path = BACKEND_DIR / path
        return path

    @property
    def fcm_credentials_path(self) -> Path:
        """Absolute path of the FCM service-account JSON (anchored to backend/)."""
        path = Path(self.FCM_CREDENTIALS_FILE)
        if not path.is_absolute():
            path = BACKEND_DIR / path
        return path

    def get_allowed_origins(self) -> List[str]:
        """Parse ALLOWED_ORIGINS into a list."""
        if self.ALLOWED_ORIGINS == "*":
            return ["*"]
        return [origin.strip() for origin in self.ALLOWED_ORIGINS.split(",")]


# Global settings instance
settings = Settings()
