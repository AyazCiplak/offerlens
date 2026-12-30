-- =============================================================================
-- Offerlens · v0 schema draft: what has no Flyway migration yet
-- DDL (sections 3–8), then key queries (appendix).
-- Decisions and reasoning: docs/v0/design.md, section "Data".
--
-- Already migrated, so no longer here: the schema grants, the helper functions
-- and users (sections 0–2, with their RLS, privileges and Q7) are in
--   apps/api/src/main/resources/db/migration/V1__helpers_and_users.sql
--   apps/api/src/main/java/com/offerlens/api/user/UserRepository.java
--
-- Blueprint for the P3 migrations: 3 (resumes), 4 (applications), 5–6
-- (event_types, events). Each carries its own tables' RLS (section 7) and
-- privileges (section 8), and leaves this file when its migration is written.
-- This file is deleted once every v0 table exists as a migration.
--
-- Target: PostgreSQL 18 (Neon). Builds on V1; applied on top of it on
-- PostgreSQL 18.7 on 2026-12-30. The behaviour checks ran on 16.15 on
-- 2026-12-02 (docs/v0/design.md, section "Testing").
--
-- Runs as the table-owner role (`offerlens_owner`), which the pipeline uses for
-- migrations. The API connects as `offerlens_app` (not owner, no BYPASSRLS).
-- =============================================================================


-- -----------------------------------------------------------------------------
-- 3. resumes
-- -----------------------------------------------------------------------------
CREATE TABLE resumes (
  id           uuid        PRIMARY KEY DEFAULT uuidv7(),
  user_id      uuid        NOT NULL REFERENCES users (id),
  label        text        NOT NULL,                          -- defaults to the file name (set by the API)
  object_key   text        NOT NULL UNIQUE,                   -- B2 object key; never reused
  content_type text        NOT NULL,                          -- application/pdf only in v0 (API-checked)
  size_bytes   integer     NOT NULL,                          -- <= 5 MB (API-checked)
  is_default   boolean     NOT NULL DEFAULT false,
  deleted_at   timestamptz,                                   -- soft delete
  created_at   timestamptz NOT NULL DEFAULT now(),
  updated_at   timestamptz NOT NULL DEFAULT now(),
  UNIQUE (id, user_id),                                       -- composite-FK target for applications.resume_id
  -- Deleting the default clears it; this makes the database enforce it.
  CONSTRAINT resumes_deleted_not_default CHECK (NOT (is_default AND deleted_at IS NOT NULL))
);

-- At most one default resume per user.
CREATE UNIQUE INDEX resumes_one_default_per_user ON resumes (user_id) WHERE is_default;

CREATE TRIGGER resumes_set_updated_at
  BEFORE UPDATE ON resumes FOR EACH ROW EXECUTE FUNCTION set_updated_at();


-- -----------------------------------------------------------------------------
-- 4. applications  (includes drafts)
-- -----------------------------------------------------------------------------
CREATE TYPE work_arrangement AS ENUM ('onsite', 'hybrid', 'remote');

CREATE TABLE applications (
  id                 uuid        PRIMARY KEY DEFAULT uuidv7(),
  user_id            uuid        NOT NULL REFERENCES users (id),
  confirmed_at       timestamptz,                             -- NULL = draft
  title              text,
  company_name       text,                                    -- as entered or parsed; no normalised copy in v0
  location           text,
  work_arrangement   work_arrangement,                        -- NULL = unknown / not stated
  job_url            text,                                    -- stored, never fetched
  raw_posting_text   text,                                    -- NULL for manual entries; 20,000-char limit in UI + API
  resume_id          uuid,                                    -- set at "mark applied"
  created_at         timestamptz NOT NULL DEFAULT now(),
  updated_at         timestamptz NOT NULL DEFAULT now(),
  UNIQUE (id, user_id),                                       -- composite-FK target for application_events
  -- Composite FK: the resume must belong to the same user. (MATCH SIMPLE: no check when resume_id is NULL.)
  FOREIGN KEY (resume_id, user_id) REFERENCES resumes (id, user_id),
  -- A confirmed application must be complete; drafts may be empty.
  CONSTRAINT applications_confirmed_complete
    CHECK (confirmed_at IS NULL OR (title IS NOT NULL AND company_name IS NOT NULL))
);

-- Default dashboard order. (No company index: no company filtering in v0.)
CREATE INDEX applications_user_created_idx ON applications (user_id, created_at);

CREATE TRIGGER applications_set_updated_at
  BEFORE UPDATE ON applications FOR EACH ROW EXECUTE FUNCTION set_updated_at();


-- -----------------------------------------------------------------------------
-- 5. event_types  (global lookup, no user data)
-- -----------------------------------------------------------------------------
CREATE TABLE event_types (
  code          text    PRIMARY KEY,
  label         text    NOT NULL,
  phase         text    NOT NULL CHECK (phase IN ('not_applied', 'in_progress', 'closed')),
  display_order integer NOT NULL UNIQUE                       -- type picker order only
);

INSERT INTO event_types (code, label, phase, display_order) VALUES
  ('saved',           'Saved',           'not_applied',  1),
  ('applied',         'Applied',         'in_progress',  2),
  ('oa',              'OA',              'in_progress',  3),
  ('screening',       'Screening',       'in_progress',  4),
  ('technical',       'Technical',       'in_progress',  5),
  ('behavioural',     'Behavioural',     'in_progress',  6),
  ('final',           'Final',           'in_progress',  7),
  ('other_interview', 'Other interview', 'in_progress',  8),
  ('offer',           'Offer',           'closed',       9),
  ('rejected',        'Rejected',        'closed',      10),
  ('withdrawn',       'Withdrawn',       'closed',      11);


-- -----------------------------------------------------------------------------
-- 6. application_events  (the event log)
-- -----------------------------------------------------------------------------
CREATE TABLE application_events (
  id             uuid    PRIMARY KEY DEFAULT uuidv7(),
  user_id        uuid    NOT NULL,
  application_id uuid    NOT NULL,
  type           text    NOT NULL REFERENCES event_types (code),
  occurred_on    date    NOT NULL DEFAULT current_date,       -- API sends the user's local date; today or earlier
  day_position   integer NOT NULL,                            -- order within a date
  detail         text,                                        -- <= 250 chars (UI + API)
  -- Composite FK + hard delete: deleting an application deletes its events.
  FOREIGN KEY (application_id, user_id)
    REFERENCES applications (id, user_id) ON DELETE CASCADE,
  -- No ordering ties; checked at commit so a reorder can swap positions.
  -- Its index also serves the timeline and current-stage queries.
  CONSTRAINT application_events_order_unique
    UNIQUE (application_id, occurred_on, day_position) DEFERRABLE INITIALLY DEFERRED
);


-- -----------------------------------------------------------------------------
-- 7. Row-level security: enabled and FORCED on private tables
-- -----------------------------------------------------------------------------
ALTER TABLE resumes            ENABLE ROW LEVEL SECURITY;
ALTER TABLE resumes            FORCE  ROW LEVEL SECURITY;
ALTER TABLE applications       ENABLE ROW LEVEL SECURITY;
ALTER TABLE applications       FORCE  ROW LEVEL SECURITY;
ALTER TABLE application_events ENABLE ROW LEVEL SECURITY;
ALTER TABLE application_events FORCE  ROW LEVEL SECURITY;

CREATE POLICY resumes_owner ON resumes
  USING (user_id = app_user_id()) WITH CHECK (user_id = app_user_id());

CREATE POLICY applications_owner ON applications
  USING (user_id = app_user_id()) WITH CHECK (user_id = app_user_id());

CREATE POLICY application_events_owner ON application_events
  USING (user_id = app_user_id()) WITH CHECK (user_id = app_user_id());


-- -----------------------------------------------------------------------------
-- 8. Privileges for the app role (least privilege)
-- -----------------------------------------------------------------------------
-- resumes: immutable files. Only metadata is updatable; no DELETE (soft delete).
GRANT SELECT, INSERT ON resumes TO offerlens_app;
GRANT UPDATE (label, is_default, deleted_at) ON resumes TO offerlens_app;

GRANT SELECT, INSERT, UPDATE, DELETE ON applications       TO offerlens_app;
GRANT SELECT, INSERT, UPDATE, DELETE ON application_events TO offerlens_app;

-- Lookup table: read-only.
GRANT SELECT ON event_types TO offerlens_app;


-- =============================================================================
-- APPENDIX · Key queries (not executable as-is; moves into Java repositories)
-- Run by the API as `offerlens_app`, inside a transaction that first runs
--   SELECT set_config('app.user_id', :user_id, true);
-- Every query also filters by user_id explicitly (app scoping + RLS).
-- Parameters are shown as :name (JdbcClient named parameters).
-- :today = the user's local date, sent by the client (not the server's UTC date).
-- =============================================================================


-- Q1 · Dashboard list: confirmed applications and drafts, newest first ---------
-- current stage = latest event by (occurred_on, day_position)
-- applied date  = earliest Applied event
-- no update     = current phase is in_progress and 30+ days old
-- draft state   = derived from the draft's fields
SELECT
  a.id,
  (a.confirmed_at IS NULL)                                   AS is_draft,
  CASE
    WHEN a.confirmed_at IS NOT NULL THEN NULL
    WHEN a.title IS NOT NULL        THEN 'ready_to_review'
    ELSE                                 'parse_incomplete'  -- retry, fill in by hand, or delete
  END                                                        AS draft_state,
  a.title,
  a.company_name,
  a.location,
  a.work_arrangement,
  cur.type                                                   AS current_type,
  et.label                                                   AS current_label,
  et.phase                                                   AS current_phase,
  cur.occurred_on                                            AS last_update_on,
  applied.applied_on,
  CASE
    WHEN et.phase = 'in_progress' AND :today - cur.occurred_on >= 30
    THEN :today - cur.occurred_on
  END                                                        AS no_update_days,
  a.created_at
FROM applications a
LEFT JOIN LATERAL (
  SELECT e.type, e.occurred_on
  FROM application_events e
  WHERE e.application_id = a.id
  ORDER BY e.occurred_on DESC, e.day_position DESC
  LIMIT 1
) cur ON true
LEFT JOIN event_types et ON et.code = cur.type
LEFT JOIN LATERAL (
  SELECT min(e.occurred_on) AS applied_on
  FROM application_events e
  WHERE e.application_id = a.id AND e.type = 'applied'
) applied ON true
WHERE a.user_id = :user_id
ORDER BY a.created_at DESC;


-- Q2 · Timeline of one application (success criterion 5) ----------------------
SELECT e.id, e.type, et.label, et.phase, e.occurred_on, e.day_position, e.detail
FROM application_events e
JOIN event_types et ON et.code = e.type
WHERE e.application_id = :application_id
  AND e.user_id = :user_id
ORDER BY e.occurred_on, e.day_position;


-- Q2b · Every application's ordered timeline in one query (also criterion 5) --
SELECT
  a.id,
  a.title,
  coalesce(
    json_agg(json_build_object(
      'type', e.type, 'occurred_on', e.occurred_on, 'detail', e.detail)
      ORDER BY e.occurred_on, e.day_position)
    FILTER (WHERE e.id IS NOT NULL),
    '[]') AS timeline
FROM applications a
LEFT JOIN application_events e ON e.application_id = a.id
WHERE a.user_id = :user_id
GROUP BY a.id, a.title
ORDER BY a.created_at DESC;


-- Q3 · Add an event: appended last within its date -----------------------------
INSERT INTO application_events (user_id, application_id, type, occurred_on, day_position, detail)
SELECT :user_id, :application_id, :type, :occurred_on,
       coalesce(max(day_position), 0) + 1, :detail
FROM application_events
WHERE application_id = :application_id AND occurred_on = :occurred_on;


-- Q4 · Reorder the events of one date (one transaction) ------------------------
-- :ordered_ids = that date's event ids in their new order. The API first checks
-- the count matches the date's events; the deferred unique constraint allows
-- the swap and is verified at COMMIT.
UPDATE application_events e
SET day_position = o.pos
FROM unnest(CAST(:ordered_ids AS uuid[])) WITH ORDINALITY AS o(id, pos)
WHERE e.id = o.id
  AND e.application_id = :application_id
  AND e.occurred_on = :occurred_on
  AND e.user_id = :user_id;


-- Q5 · Change an event's date: moves to the end of its new date ----------------
UPDATE application_events
SET occurred_on  = :new_date,
    day_position = (SELECT coalesce(max(day_position), 0) + 1
                    FROM application_events
                    WHERE application_id = :application_id AND occurred_on = :new_date)
WHERE id = :event_id AND user_id = :user_id;


-- Q6 · Confirm a draft (one transaction with Q3 for the first event) ----------
-- Fails applications_confirmed_complete if title or company is missing.
UPDATE applications
SET confirmed_at = now(), resume_id = :resume_id   -- resume set when marking applied
WHERE id = :application_id AND user_id = :user_id AND confirmed_at IS NULL;
-- then Q3 with type 'saved' or 'applied'


-- Q8 · Delete a resume (soft) — clears default in the same statement ----------
UPDATE resumes
SET deleted_at = now(), is_default = false
WHERE id = :resume_id AND user_id = :user_id AND deleted_at IS NULL;


-- Q9 · Set the default resume (one transaction) -------------------------------
UPDATE resumes SET is_default = false WHERE user_id = :user_id AND is_default;
UPDATE resumes SET is_default = true
WHERE id = :resume_id AND user_id = :user_id AND deleted_at IS NULL;
