-- ============================================================================
-- backend/sql/supabase_advisor_fix.sql
--
-- Safe, idempotent remediation for the Supabase Security & Performance Advisor
-- findings on the Stryve project. Run it in: Supabase Dashboard -> SQL Editor.
--
-- NOTHING HERE DELETES DATA OR DROPS AN INDEX. Every statement is safe to run
-- twice. There is no build, no migration and no application-code change tied to
-- this file.
--
-- ----------------------------------------------------------------------------
-- AUDIT RESULT (read-only, checked before writing this script)
-- ----------------------------------------------------------------------------
-- 1. No Flutter code touches Supabase. `lib/` contains no supabase client, no
--    REST call to a Supabase host and no anon/publishable key; the only base
--    URL in the app is Environment.backendUrl (the FastAPI server).
-- 2. No portal code touches Supabase. Every `fetch(...)` in
--    backend/static/upload.html uses a relative path ("/teacher/...",
--    "/assignments/...", ...) against the FastAPI host.
-- 3. The backend talks to Postgres ONLY through SQLAlchemy + psycopg using the
--    server-side DATABASE_URL (see backend/database.py). There is no
--    supabase-js / PostgREST usage anywhere in backend/, and no service_role
--    key is read by the app.
--
-- Consequence: the PostgREST API (`anon` / `authenticated` roles) is not a
-- code path Stryve uses at all. Therefore:
--   * RLS ENABLED + NO POLICY = deny-all for `anon` and `authenticated`.
--     That is the desired state, not a bug. It is what stops a stranger who
--     finds the project URL from reading students, marks or teacher data.
--   * We must NOT "fix" those findings by adding `USING (true)` policies.
--     That would be the actual vulnerability: it would publish the whole
--     database through the public REST API.
--   * FastAPI is unaffected because it connects as the database role in
--     DATABASE_URL - the Supabase `postgres` role, which owns these tables and
--     therefore bypasses RLS. (If DATABASE_URL is ever changed to a
--     non-owner, non-bypass role, the API would see empty tables; see the
--     VERIFY section at the bottom before making such a change.)
--
-- ONE RULE: never run `ALTER TABLE ... FORCE ROW LEVEL SECURITY` on these
-- tables. FORCE makes RLS apply to the table owner too, which would lock the
-- FastAPI connection out of its own database.
-- ============================================================================


-- ============================================================================
-- 1. SECURITY - "RLS Disabled in Public" on public.email_otp_codes
-- ============================================================================
-- This table holds hashed one-time codes (purpose, code_hash, expiry,
-- attempts). It is read and written only by the backend's OTP service; no
-- client ever reads it. RLS on + no policy keeps it deny-all through the Data
-- API, and the REVOKE removes even the schema-level access that Supabase's
-- default privileges grant to `anon`/`authenticated` on new public tables.
--
-- `postgres` (the FastAPI role) is the table owner, so the backend keeps full
-- access and OTP registration/verification keeps working exactly as before.

ALTER TABLE public.email_otp_codes ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE public.email_otp_codes FROM anon, authenticated;

-- Defence in depth for the same table: stop the Data API from advertising it.
-- (Optional; harmless for FastAPI. Uncomment if you want the table to disappear
-- from PostgREST's schema cache entirely - it may take a few seconds for the
-- cache to reload.)
-- REVOKE ALL ON TABLE public.email_otp_codes FROM PUBLIC;


-- ============================================================================
-- 2. SECURITY - "RLS Enabled No Policy" on 18 public tables
-- ============================================================================
-- The advisor reports these tables as enabled-but-policy-less. For Stryve that
-- is intentional and correct: the Data API is unused, RLS blocks `anon` and
-- `authenticated` completely, and FastAPI (table owner) bypasses RLS.
--
-- The statements below are no-ops for tables that already have RLS enabled;
-- they are repeated so a table recreated by a future migration cannot silently
-- regress to "RLS disabled". No policy is created anywhere - by design.
--
--      public.announcements              public.notifications
--      public.announcement_attachments   public.students
--      public.assignments                public.subjects
--      public.assignment_attachments     public.teacher_assignments
--      public.attendance_records         public.teacher_fcm_tokens
--      public.class_roster               public.teacher_notifications
--      public.faculty_directory          public.teachers
--      public.fcm_tokens                 public.timetable_entries
--      public.free_period_claims         public.lab_directory

ALTER TABLE public.announcements             ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.announcement_attachments  ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.assignments               ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.assignment_attachments    ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.attendance_records        ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.class_roster              ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.faculty_directory         ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.fcm_tokens                ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.free_period_claims        ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.lab_directory             ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.notifications             ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.students                  ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.subjects                  ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.teacher_assignments       ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.teacher_fcm_tokens        ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.teacher_notifications     ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.teachers                  ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.timetable_entries         ENABLE ROW LEVEL SECURITY;

-- OPTIONAL defence in depth, commented out on purpose:
-- remove the Data API's table grants on these 18 tables as well. Nothing in
-- Stryve reads them through PostgREST, so this cannot break the app; uncomment
-- only if you want PostgREST to be unable to see them at all.
--
-- DO NOT add permissive policies here. A policy like
--     CREATE POLICY "read all" ON public.students FOR SELECT USING (true);
-- would expose every student row to anyone holding the publishable key.

-- REVOKE ALL ON TABLE
--     public.announcements, public.announcement_attachments,
--     public.assignments, public.assignment_attachments,
--     public.attendance_records, public.class_roster,
--     public.faculty_directory, public.fcm_tokens,
--     public.free_period_claims, public.lab_directory,
--     public.notifications, public.students, public.subjects,
--     public.teacher_assignments, public.teacher_fcm_tokens,
--     public.teacher_notifications, public.teachers,
--     public.timetable_entries
-- FROM anon, authenticated;


-- ============================================================================
-- 3. PERFORMANCE - "Unindexed foreign keys"
-- ============================================================================
-- Exactly the foreign-key columns the advisor flagged, matched against the
-- SQLAlchemy models in backend/models.py:
--
--   assignments.uploaded_by                  -> teachers.id  (nullable)
--   attendance_records.marked_by             -> teachers.id  (NOT NULL)
--   attendance_records.updated_by            -> teachers.id  (nullable)
--   attendance_records.deleted_by            -> teachers.id  (nullable)
--   students.approved_by                     -> teachers.id  (nullable)
--
-- These indexes only make reads faster and FK checks cheaper; they change no
-- behaviour and no row. `IF NOT EXISTS` keeps the script re-runnable.
--
-- Note for a very large production table: CREATE INDEX takes a lock that blocks
-- writes while it builds. If that ever matters, run the statement on its own as
-- CREATE INDEX CONCURRENTLY (outside a transaction block).

CREATE INDEX IF NOT EXISTS ix_assignments_uploaded_by
    ON public.assignments (uploaded_by);

CREATE INDEX IF NOT EXISTS ix_attendance_records_marked_by
    ON public.attendance_records (marked_by);

CREATE INDEX IF NOT EXISTS ix_attendance_records_updated_by
    ON public.attendance_records (updated_by);

CREATE INDEX IF NOT EXISTS ix_attendance_records_deleted_by
    ON public.attendance_records (deleted_by);

CREATE INDEX IF NOT EXISTS ix_students_approved_by
    ON public.students (approved_by);


-- ============================================================================
-- 4. PERFORMANCE - "Unused Index" (INFORMATIONAL ONLY - DROP NOTHING HERE)
-- ============================================================================
-- The advisor listed unused indexes on:
--
--     public.subjects
--     public.lab_directory
--     public.class_roster
--     public.attendance_records
--
-- The likely candidates (names SQLAlchemy's `index=True` produces, verify with
-- the query below before deciding anything):
--
--     ix_subjects_short_name
--     ix_subjects_faculty_code
--     ix_lab_directory_code
--     ix_class_roster_roll_number
--     ix_attendance_records_session_date
--     ix_attendance_records_roll_number
--     ix_attendance_records_deleted_at
--
-- DO NOT drop them from this script. Reasons:
--   * `pg_stat_user_indexes.idx_scan` counts since the last statistics reset
--     (a project pause, a restart or pg_stat_reset sets it back to 0), so
--     "unused" can simply mean "young project / recently restarted".
--   * These indexes back real app reads: the subject finder filters
--     subjects.short_name / faculty_code, the lab finder looks up
--     lab_directory.code, attendance is read by class_roster.roll_number and
--     filtered by attendance_records.session_date / roll_number, and every
--     attendance query filters deleted_at.
--   * A unique index can never be dropped without dropping its constraint.
--
-- Review after a full term of real traffic instead. Read-only query to see the
-- current numbers (run it in the SQL Editor any time):

-- SELECT s.relname       AS table_name,
--        s.indexrelname  AS index_name,
--        s.idx_scan      AS times_used,
--        pg_size_pretty(pg_relation_size(s.indexrelid)) AS index_size
--   FROM pg_stat_user_indexes s
--   JOIN pg_index i ON i.indexrelid = s.indexrelid
--  WHERE s.schemaname = 'public'
--    AND s.idx_scan = 0
--    AND NOT i.indisunique          -- never drop a unique/constraint index
--    AND NOT i.indisprimary
--  ORDER BY s.relname, s.indexrelname;

-- If, after a real review, one of those indexes is genuinely redundant, drop it
-- by hand as its own deliberate change:
--     DROP INDEX IF EXISTS public.<index_name>;
-- and re-run the backend test suites afterwards.


-- ============================================================================
-- 5. VERIFY (read-only - run after the statements above)
-- ============================================================================

-- 5a. Every public table should show rls_enabled = true and rls_forced = false.
--     rls_forced = true would break the FastAPI connection - it must stay false.
SELECT c.relname                            AS table_name,
       c.relrowsecurity                     AS rls_enabled,
       c.relforcerowsecurity                AS rls_forced
  FROM pg_class c
  JOIN pg_namespace n ON n.oid = c.relnamespace
 WHERE n.nspname = 'public'
   AND c.relkind = 'r'
 ORDER BY c.relname;

-- 5b. Public tables that have RLS enabled but zero policies. For this project
--     that is the expected, deny-all state (the Data API is unused).
SELECT p.tablename, count(*) AS policy_count
  FROM pg_policies p
 WHERE p.schemaname = 'public'
 GROUP BY p.tablename
 ORDER BY p.tablename;

-- 5c. The five new indexes exist.
SELECT indexname
  FROM pg_indexes
 WHERE schemaname = 'public'
   AND indexname IN (
       'ix_assignments_uploaded_by',
       'ix_attendance_records_marked_by',
       'ix_attendance_records_updated_by',
       'ix_attendance_records_deleted_by',
       'ix_students_approved_by'
   )
 ORDER BY indexname;

-- 5d. The role FastAPI connects as must own the tables (or bypass RLS).
--     The SQL Editor runs as `postgres`; the backend does too when DATABASE_URL
--     uses the project's `postgres` role. A non-owner role needs
--     rolbypassrls = true, otherwise the API would read empty tables once RLS
--     is on.
-- SELECT rolname, rolbypassrls, rolsuper
--   FROM pg_roles
--  WHERE rolname = current_user;


-- ============================================================================
-- ROLLBACK
-- ============================================================================
-- No data is touched, so rollback is only about the advisor findings:
--   DROP INDEX IF EXISTS public.ix_assignments_uploaded_by;
--   DROP INDEX IF EXISTS public.ix_attendance_records_marked_by;
--   DROP INDEX IF EXISTS public.ix_attendance_records_updated_by;
--   DROP INDEX IF EXISTS public.ix_attendance_records_deleted_by;
--   DROP INDEX IF EXISTS public.ix_students_approved_by;
--   ALTER TABLE public.email_otp_codes DISABLE ROW LEVEL SECURITY;  -- reopens it; avoid
--   GRANT ALL ON TABLE public.email_otp_codes TO anon, authenticated; -- same warning
--
-- Re-enabling RLS later is a single statement; there is never a reason to grant
-- `anon` access to the OTP table.
-- ============================================================================
