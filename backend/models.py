from sqlalchemy import (
    Boolean,
    Column,
    DateTime,
    Enum,
    ForeignKey,
    Index,
    Integer,
    String,
    Text,
    UniqueConstraint,
)
from sqlalchemy.orm import relationship

from database import Base

import enum
from datetime import datetime
from pathlib import Path


class StudentStatus(str, enum.Enum):
    pending = "pending"
    approved = "approved"
    rejected = "rejected"


class TeacherRole(str, enum.Enum):
    teacher = "teacher"
    admin = "admin"


class Student(Base):
    __tablename__ = "students"

    id = Column(Integer, primary_key=True, index=True)

    name = Column(String, nullable=False)

    email = Column(String, unique=True, index=True, nullable=False)

    roll_number = Column(String, unique=True, index=True, nullable=False)

    branch = Column(String, nullable=False)

    year = Column(Integer, nullable=False)

    division = Column(String, nullable=False)

    batch = Column(String, nullable=False)

    password = Column(String, nullable=False)

    # Registration approval status
    status = Column(Enum(StudentStatus), default=StudentStatus.pending, nullable=False)

    # Approval metadata
    approved_by = Column(Integer, ForeignKey("teachers.id"), nullable=True)
    approved_at = Column(DateTime, nullable=True)
    rejection_reason = Column(Text, nullable=True)

    # Simple auth token. Regenerated every time the student logs in.
    # Not a JWT - just a random string the app sends back on later
    # requests so the backend knows which student is asking.
    token = Column(String, unique=True, index=True, nullable=True)

    # Token expiration timestamp. When the token expires, the student
    # must log in again to get a new token.
    token_expires_at = Column(DateTime, nullable=True)

    # Phone number used for OTP sign-in, and whether an OTP has proven the
    # student owns it. NULL phone_number = no phone on the account yet.
    phone_number = Column(String, nullable=True)
    is_phone_verified = Column(Boolean, default=False)

    # Whether an e-mail OTP has proven the student owns this address. Stays
    # False while REQUIRE_EMAIL_OTP_ON_REGISTER is off, so the column is
    # additive and older accounts are simply unverified.
    email_verified = Column(Boolean, default=False)

    # Relationship to teacher who approved/rejected
    approver = relationship("Teacher", back_populates="approved_students")


class EmailOtpCode(Base):
    """One live e-mail code for one (address, purpose) pair.

    ``code_hash`` is an HMAC-SHA256 of the code keyed with ``SECRET_KEY`` - the
    code itself is never stored, so a database dump cannot be typed back in.
    The purpose is part of the hash and of the lookup, so a code issued to
    verify an address can never be replayed to reset a password.

    A row exists only while a code is pending: ``otp_service`` deletes it on
    success, on the fifth wrong attempt, when it expires, and when a newer code
    replaces it. There is at most one live row per (email, purpose).
    """

    __tablename__ = "email_otp_codes"

    id = Column(Integer, primary_key=True, index=True)

    # Lowercased by otp_service, so one address has exactly one identity.
    email = Column(String, nullable=False)

    # "register" | "reset" | ... - never used across purposes.
    purpose = Column(String, nullable=False)

    code_hash = Column(String, nullable=False)

    expires_at = Column(DateTime, nullable=False)
    attempts = Column(Integer, nullable=False, default=0)
    created_at = Column(DateTime, nullable=False)

    __table_args__ = (
        Index("ix_email_otp_codes_email_purpose", "email", "purpose"),
    )


class Teacher(Base):
    __tablename__ = "teachers"

    id = Column(Integer, primary_key=True, index=True)

    name = Column(String, nullable=False)

    email = Column(String, unique=True, index=True, nullable=False)

    password = Column(String, nullable=False)

    # The password exactly as the admin provisioned it, so the Admin panel can
    # read it back to the teacher (there is no e-mail delivery in this app).
    # It exists ONLY for the admin-only account list - `TeacherOut` (everything
    # a teacher or student can receive) deliberately has no such field.
    plain_password = Column(String, nullable=True)

    role = Column(Enum(TeacherRole), default=TeacherRole.teacher, nullable=False)

    is_active = Column(Boolean, default=True, nullable=False)

    # Simple auth token for teacher/admin
    token = Column(String, unique=True, index=True, nullable=True)

    token_expires_at = Column(DateTime, nullable=True)

    # Phone number used for OTP sign-in, and whether an OTP has proven the
    # account owns it. Kept apart from the admin-editable ``phone`` contact
    # column above: that one is directory data, this one is a login identity.
    phone_number = Column(String, nullable=True)
    is_phone_verified = Column(Boolean, default=False)

    # Personal address a teacher proved they own with a "teacher_bind" e-mail
    # code. The account's login address (teacherN@stryve.edu) is not a real
    # mailbox, so password changes use this one instead. While a bind is
    # pending it holds the requested address with ``email_verified`` False;
    # nothing may treat it as usable until the code has been confirmed.
    personal_email = Column(String, nullable=True)
    email_verified = Column(Boolean, default=False)

    created_at = Column(DateTime, nullable=False)

    # Optional link to the faculty short code used on the official timetable
    # ("SMG", "SPG", ...). It is what lets the backend tell which periods a
    # teacher actually teaches. NULL means "not linked yet" - the backend then
    # refuses timetable-derived features instead of guessing.
    short_code = Column(String, unique=True, index=True, nullable=True)

    # Where the teacher is right now, as they typed it ("B-204", "Block-11
    # M308"). Free text on purpose: the app never guesses a room, the teacher
    # states it. ``show_location`` is the student-facing switch: clearing or
    # hiding it removes the location from the Faculty Finder immediately.
    manual_location = Column(String, nullable=True)
    show_location = Column(
        Boolean, default=True, nullable=False, server_default="1"
    )

    # Configurable permission: may this teacher review student registrations?
    # Admins always may (role == "admin"); a regular teacher only when this is
    # true. Default is False so a new account is never silently given approval
    # rights.
    can_approve_registrations = Column(Boolean, default=False, nullable=False)

    @property
    def can_review_registrations(self) -> bool:
        """Effective approval permission: admins always, teachers only if granted.

        This is the single rule the API and the app both read, so the button a
        teacher sees and what the server allows can never drift apart.
        """
        return self.role == "admin" or bool(self.can_approve_registrations)

    # Relationship to students they approved
    approved_students = relationship("Student", back_populates="approver")

    # Periods this teacher is verified to teach (attendance + free periods)
    assignments = relationship(
        "TeacherAssignment",
        back_populates="teacher",
        cascade="all, delete-orphan",
    )


class TimetableEntry(Base):
    __tablename__ = "timetable_entries"

    id = Column(Integer, primary_key=True, index=True)

    # Monday, Tuesday, ... Saturday
    day = Column(String, nullable=False)

    start_time = Column(String, nullable=False)  # e.g. "10:15"
    end_time = Column(String, nullable=False)    # e.g. "11:15"

    subject = Column(String, nullable=False)
    faculty = Column(String, nullable=True)
    room = Column(String, nullable=True)

    division = Column(String, nullable=False)

    # null batch = common lecture, applies to every batch in that division
    batch = Column(String, nullable=True)

    is_break = Column(Boolean, default=False)

    # A period the department's sheet prints as "RELM": a FREE PERIOD - free for
    # every class group of the division and claimable by a teacher. It is
    # deliberately its own flag rather than a lecture or a break, so nothing can
    # label it as either by accident (see official_data.FREE_PERIOD_SLOTS).
    is_free_period = Column(
        Boolean, default=False, nullable=False, server_default="0"
    )

    @property
    def entry_type(self) -> str:
        """Lecture / Practical / Free period / Break - derived from the columns.

        The rule comes straight from the timetable: an entry naming a batch
        (D1/D2/D3) is that batch's practical, an entry with no batch is a common
        lecture for the whole division, "RELM" is a free period, and the
        lunch/short breaks are breaks. Deriving it here keeps the label and the
        filtering from ever disagreeing.
        """
        if self.is_free_period:
            return "free_period"
        if self.is_break:
            return "break"
        return "practical" if self.batch else "lecture"


class Assignment(Base):
    __tablename__ = "assignments"

    id = Column(Integer, primary_key=True, index=True)

    subject = Column(String, nullable=False)

    title = Column(String, nullable=False)

    description = Column(String, nullable=True)

    due_date = Column(String, nullable=False)

    year = Column(Integer, nullable=False)

    division = Column(String, nullable=False)

    # null batch = assignment applies to the whole division
    batch = Column(String, nullable=True)

    # ---- optional PDF attachment -------------------------------------------
    # `stored_name` is a server-generated safe filename inside the upload
    # directory (never anything the client sent); `original_name` is kept only
    # for display. Everything below is NULL for text-only assignments, which is
    # what every pre-existing row is.
    stored_name = Column(String, nullable=True)
    original_name = Column(String, nullable=True)
    file_size = Column(Integer, nullable=True)

    uploaded_by = Column(Integer, ForeignKey("teachers.id"), nullable=True)
    created_at = Column(DateTime, nullable=True)

    uploader = relationship("Teacher", foreign_keys=[uploaded_by])

    # Every file posted with this assignment (one row per PDF/video). The legacy
    # ``stored_name``/``original_name``/``file_size`` columns above still mirror
    # the FIRST attachment: they keep the pre-multi-file download endpoint and
    # every older client working, and a migrated database already has one row
    # here per existing file.
    attachments = relationship(
        "AssignmentAttachment",
        backref="assignment",
        cascade="all, delete-orphan",
        order_by="AssignmentAttachment.id",
        lazy="selectin",
    )

    @property
    def has_attachment(self) -> bool:
        return bool(self.stored_name)


class AssignmentAttachment(Base):
    """One file attached to an assignment (a PDF or a video).

    ``stored_name`` is the server-generated name inside the upload directory;
    ``original_name`` is the uploader's own label, kept for display only. Files
    are served through the authorized download routes, never statically.
    """

    __tablename__ = "assignment_attachments"

    id = Column(Integer, primary_key=True, index=True)

    assignment_id = Column(
        Integer,
        ForeignKey("assignments.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )

    stored_name = Column(String, nullable=False)
    original_name = Column(String, nullable=False)
    file_size = Column(Integer, nullable=False)

    @property
    def is_video(self) -> bool:
        return Path(self.stored_name or "").suffix.lower() in {
            ".mp4",
            ".mov",
            ".mkv",
        }


class Subject(Base):
    """Official subject catalogue (name / short / code / faculty).

    Filled from the official timetable ONLY - see ``official_data.SUBJECTS``.
    """

    __tablename__ = "subjects"

    id = Column(Integer, primary_key=True, index=True)

    name = Column(String, nullable=False)
    short_name = Column(String, nullable=False, index=True)
    code = Column(String, nullable=True)
    faculty_code = Column(String, nullable=True, index=True)

    # theory | tutorial | practical
    kind = Column(String, nullable=False, default="theory")

    source = Column(String, nullable=False, default="official_timetable")

    __table_args__ = (
        UniqueConstraint("name", "kind", name="uq_subject_name_kind"),
    )


class FacultyMember(Base):
    """Faculty directory.

    Only values that exist in an official document are stored; every unknown
    field stays NULL and is rendered as "Not available" rather than guessed.
    """

    __tablename__ = "faculty_directory"

    id = Column(Integer, primary_key=True, index=True)

    short_code = Column(String, unique=True, index=True, nullable=False)
    full_name = Column(String, nullable=True)
    department = Column(String, nullable=True)
    email = Column(String, nullable=True)
    office = Column(String, nullable=True)
    phone = Column(String, nullable=True)
    role_note = Column(String, nullable=True)

    is_verified = Column(Boolean, default=False, nullable=False)
    source = Column(String, nullable=False, default="official_timetable")

    @property
    def display_name(self) -> str:
        """Never invent a name: fall back to the code printed on the sheet."""
        return self.full_name or self.short_code


class LabRoom(Base):
    """Room / laboratory directory (classroom and lab locations)."""

    __tablename__ = "lab_directory"

    id = Column(Integer, primary_key=True, index=True)

    name = Column(String, nullable=False)
    code = Column(String, nullable=True, index=True)
    room = Column(String, nullable=True)
    building = Column(String, nullable=True)
    floor = Column(String, nullable=True)
    subject = Column(String, nullable=True)

    # classroom | laboratory
    kind = Column(String, nullable=False, default="classroom")

    source = Column(String, nullable=False, default="official_timetable")
    is_verified = Column(Boolean, default=False, nullable=False)


class TeacherAssignment(Base):
    """A period a teacher is verified to teach.

    Rows are created by an admin (or seeded from the official timetable when a
    teacher's ``short_code`` matches a faculty code). Nothing is ever inferred
    from a name.
    """

    __tablename__ = "teacher_assignments"

    id = Column(Integer, primary_key=True, index=True)

    teacher_id = Column(Integer, ForeignKey("teachers.id"), nullable=False, index=True)

    subject = Column(String, nullable=False)
    subject_code = Column(String, nullable=True)

    division = Column(String, nullable=False, default="D")
    # "" = the whole division; "D-1"/"D-2"/"D-3" = one batch
    batch = Column(String, nullable=False, default="")

    # Optional period scope. Empty day = applies to every day the subject runs.
    day = Column(String, nullable=False, default="")
    start_time = Column(String, nullable=False, default="")
    end_time = Column(String, nullable=False, default="")

    # manual | timetable
    source = Column(String, nullable=False, default="manual")
    created_at = Column(DateTime, nullable=True)

    teacher = relationship("Teacher", back_populates="assignments")

    __table_args__ = (
        UniqueConstraint(
            "teacher_id",
            "subject",
            "division",
            "batch",
            "day",
            "start_time",
            "end_time",
            name="uq_teacher_assignment_slot",
        ),
    )


class ClassRoster(Base):
    """The official class list, independent of who has registered yet.

    A teacher marks attendance against this list, so a student who has not
    created an account is still on the sheet. ``roll_number`` is the identity
    that joins the roster to ``students`` and to ``attendance_records``: when
    somebody registers with that roll number, the lectures already marked for
    it are theirs, with no re-entry and no migration.

    A roll number identifies one person inside one class group, so the unique
    key is (year, division, roll_number) - not the batch, because a student
    does not change identity when they move between practical batches.
    """

    __tablename__ = "class_roster"

    id = Column(Integer, primary_key=True, index=True)

    roll_number = Column(String, nullable=False, index=True)
    name = Column(String, nullable=False)

    year = Column(Integer, nullable=False, default=1)
    division = Column(String, nullable=False, default="D")

    # "" means the whole division (no batch split), never NULL: an empty string
    # keeps the unique key deterministic in SQLite.
    batch = Column(String, nullable=False, default="")

    created_at = Column(DateTime, nullable=True)
    updated_at = Column(DateTime, nullable=True)

    __table_args__ = (
        UniqueConstraint(
            "year",
            "division",
            "roll_number",
            name="uq_class_roster_roll",
        ),
    )


class AttendanceRecord(Base):
    """One student's attendance for ONE lecture/session.

    Attendance is keyed on the ROLL NUMBER, not on the account: a lecture can be
    marked for a student who is on the class roster but has not registered yet.
    ``student_id`` is filled in when that roll number belongs to an approved
    account and stays NULL until then - so the same row becomes the student's
    own history the moment they register, without copying anything.

    The unique constraint is what makes "no duplicate attendance for the same
    student and lecture" true at the database level, not just in the endpoint.
    """

    __tablename__ = "attendance_records"

    id = Column(Integer, primary_key=True, index=True)

    # Nullable on purpose: a roster entry with no account yet is still marked.
    student_id = Column(Integer, ForeignKey("students.id"), nullable=True, index=True)

    # The stable identity of the person marked (see ClassRoster).
    roll_number = Column(String, nullable=False, index=True)

    subject = Column(String, nullable=False)
    division = Column(String, nullable=False, default="D")
    batch = Column(String, nullable=False, default="")

    # "YYYY-MM-DD"
    session_date = Column(String, nullable=False, index=True)
    slot_start = Column(String, nullable=False)
    slot_end = Column(String, nullable=False)

    # present | absent
    status = Column(String, nullable=False, default="present")

    marked_by = Column(Integer, ForeignKey("teachers.id"), nullable=False)
    marked_at = Column(DateTime, nullable=True)

    # Audit: who corrected the record last, and when. NULL while the record is
    # exactly as first saved.
    updated_by = Column(Integer, ForeignKey("teachers.id"), nullable=True)
    updated_at = Column(DateTime, nullable=True)

    # Soft delete: a deleted session keeps its rows so the audit trail survives.
    # Every read filters these out; the row is only revived when the same
    # lecture is marked again (the unique constraint forbids a second copy).
    deleted_at = Column(DateTime, nullable=True, index=True)
    deleted_by = Column(Integer, ForeignKey("teachers.id"), nullable=True)

    student = relationship("Student", foreign_keys=[student_id])
    marker = relationship("Teacher", foreign_keys=[marked_by])
    updater = relationship("Teacher", foreign_keys=[updated_by])
    deleter = relationship("Teacher", foreign_keys=[deleted_by])

    __table_args__ = (
        UniqueConstraint(
            "roll_number",
            "session_date",
            "slot_start",
            "subject",
            name="uq_attendance_roll_session",
        ),
    )


class Notification(Base):
    """One in-app message for one student.

    Rows are created by the backend when a teacher uploads an assignment, one
    per student who can see that assignment. ``is_read`` is the only mutable
    field: the message itself is a record of what was announced and is never
    edited afterwards.
    """

    __tablename__ = "notifications"

    id = Column(Integer, primary_key=True, index=True)

    student_id = Column(Integer, ForeignKey("students.id"), nullable=False, index=True)

    title = Column(String, nullable=False)
    message = Column(Text, nullable=False)

    is_read = Column(Boolean, default=False, nullable=False)

    created_at = Column(DateTime, nullable=False)

    student = relationship("Student", foreign_keys=[student_id])


class FcmToken(Base):
    """One Firebase Cloud Messaging device token, owned by one student.

    Push is a delivery channel, not a source of truth: the in-app
    ``notifications`` rows are still what the bell and the Notifications screen
    read. A row here only says "this phone belongs to this student right now".

    ``token`` is UNIQUE because FCM issues one token per app install and a
    token can only ever ring one phone. When the same phone is signed in as a
    different student, the row is re-pointed instead of duplicated (see the
    ``/notifications/device-token`` endpoint), so a handed-over phone never
    keeps receiving the previous student's alerts.

    Tokens die silently (reinstall, app data cleared, Play Services reset). A
    send that FCM rejects permanently deletes the row.
    """

    __tablename__ = "fcm_tokens"

    id = Column(Integer, primary_key=True, index=True)

    student_id = Column(Integer, ForeignKey("students.id"), nullable=False, index=True)

    token = Column(String, unique=True, index=True, nullable=False)

    created_at = Column(DateTime, default=datetime.utcnow, nullable=False)


class TeacherFcmToken(Base):
    """One Firebase Cloud Messaging token owned by one teacher/admin account.

    Kept separate from ``fcm_tokens`` (students) so the two audiences never
    share a delivery list: a student's phone must not receive staff alerts and
    a teacher's phone must not receive another class's attendance warnings.

    The same physical device may legitimately appear in both tables - both
    accounts are signed in on it - so registering a teacher token never deletes
    a student row. A token is UNIQUE here for the same reason as the student
    table: one FCM token rings exactly one install, so signing a different
    teacher in on it re-points the row instead of duplicating it.
    """

    __tablename__ = "teacher_fcm_tokens"

    id = Column(Integer, primary_key=True, index=True)

    teacher_id = Column(Integer, ForeignKey("teachers.id"), nullable=False, index=True)

    token = Column(String, unique=True, index=True, nullable=False)

    created_at = Column(DateTime, default=datetime.utcnow, nullable=False)


class TeacherNotification(Base):
    """One in-app message for one teacher/admin (the panel's bell feed).

    Mirrors the student ``notifications`` table plus ``kind``/``ref_id``, which
    let the panel distinguish a pending registration from a system note without
    parsing the title. ``ref_id`` is the id of the thing that happened (the
    student, the claim, ...) and is not a foreign key: the row is a historical
    record and must survive the source being deleted.
    """

    __tablename__ = "teacher_notifications"

    id = Column(Integer, primary_key=True, index=True)

    teacher_id = Column(Integer, ForeignKey("teachers.id"), nullable=False, index=True)

    title = Column(String, nullable=False)
    message = Column(Text, nullable=False)

    is_read = Column(Boolean, default=False, nullable=False)

    # "registration", "general", ... - a client hint, never authorization.
    kind = Column(String, nullable=False, default="general")
    ref_id = Column(Integer, nullable=True)

    created_at = Column(DateTime, default=datetime.utcnow, nullable=False)

    teacher = relationship("Teacher", foreign_keys=[teacher_id])


class FreePeriodClaim(Base):
    """A period a teacher has claimed as free (no class of their own in it)."""

    __tablename__ = "free_period_claims"

    id = Column(Integer, primary_key=True, index=True)

    teacher_id = Column(Integer, ForeignKey("teachers.id"), nullable=False, index=True)

    # "YYYY-MM-DD"
    claim_date = Column(String, nullable=False, index=True)
    day = Column(String, nullable=False)
    start_time = Column(String, nullable=False)
    end_time = Column(String, nullable=False)

    division = Column(String, nullable=False, default="D")
    # "" = the whole division (never used for a batch practical)
    batch = Column(String, nullable=False, default="")
    subject = Column(String, nullable=True)

    created_at = Column(DateTime, nullable=True)

    teacher = relationship("Teacher", foreign_keys=[teacher_id])

    __table_args__ = (
        # One claim per teacher per date+slot: the same teacher cannot hold two
        # overlapping periods.
        UniqueConstraint(
            "teacher_id",
            "claim_date",
            "start_time",
            name="uq_claim_teacher_slot",
        ),
        # One claim per class group per date+slot: two teachers cannot claim the
        # same class and period.
        UniqueConstraint(
            "division",
            "batch",
            "claim_date",
            "start_time",            name="uq_claim_class_slot",
        ),
    )


class Announcement(Base):
    """One announcement a teacher or admin posted to the student feed.

    ``year`` and ``division`` are both optional: a NULL means "no restriction on
    this field", so a row with neither set is read by every student. That is
    how a college-wide notice is posted - there is no special "everyone" value,
    just an unrestricted row.

    An announcement is never edited. Its author, or an admin, may withdraw it,
    which deletes the row and removes it from every feed. ``author_id`` points
    at the teacher account that posted it and is never taken from the client.
    """

    __tablename__ = "announcements"

    id = Column(Integer, primary_key=True, index=True)

    title = Column(String, nullable=False)
    message = Column(Text, nullable=False)

    author_id = Column(Integer, ForeignKey("teachers.id"), nullable=False, index=True)
    created_at = Column(DateTime, nullable=False)

    # NULL = not restricted to one year / one division.
    year = Column(Integer, nullable=True, index=True)
    division = Column(String, nullable=True)

    # The official subject this notice is filed under; NULL means "Common"
    # (a general notice that is not tied to one subject).
    subject = Column(String, nullable=True)

    author = relationship("Teacher", foreign_keys=[author_id])

    # Files posted with this announcement (PDF or video). They live in the same
    # upload directory as assignment files and are only served through the
    # authorized download route, never statically. Deleting the announcement
    # removes its rows; the delete route also removes the files on disk.
    attachments = relationship(
        "AnnouncementAttachment",
        backref="announcement",
        cascade="all, delete-orphan",
        order_by="AnnouncementAttachment.id",
        lazy="selectin",
    )

    @property
    def author_name(self) -> str:
        """The poster's name, or a neutral fallback if the account is gone."""
        return self.author.name if self.author is not None else "CampusSync"


class AnnouncementAttachment(Base):
    """One file attached to an announcement (a PDF or a video).

    ``stored_name`` is the server-generated name inside the upload directory;
    ``original_name`` is the uploader's own label, kept for display only. The
    file is validated by the same magic-byte and size rules as an assignment
    attachment.
    """

    __tablename__ = "announcement_attachments"

    id = Column(Integer, primary_key=True, index=True)

    announcement_id = Column(
        Integer,
        ForeignKey("announcements.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )

    stored_name = Column(String, nullable=False)
    original_name = Column(String, nullable=False)
    file_size = Column(Integer, nullable=False)

    @property
    def is_video(self) -> bool:
        return Path(self.stored_name or "").suffix.lower() in {
            ".mp4",
            ".mov",
            ".mkv",
        }
