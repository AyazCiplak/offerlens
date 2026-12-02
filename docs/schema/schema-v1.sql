-- =============================================================================
-- Offerlens · Schema v1 (DRAFT for review) · 2026-12-02
-- Source of truth for decisions: docs/schema/schema-v1-decisions.md (D1–D6a + tables)
-- Target: PostgreSQL 16+ (Neon). Validated locally on PostgreSQL 16.15.
--
-- This is ONE reviewable file. In the repo it is split into Flyway migrations:
--   P2 walking skeleton : section 0 (grants), 1 (helpers), 2 (users)
--   P3 slices           : 3 (resumes), 4 (applications), 5–6 (event_types, events)
-- Runs as the table-owner role (`offerlens_owner`), which the pipeline uses for
-- migrations. The API connects as `offerlens_app` (not owner, no BYPASSRLS).
--
-- Environment setup (runbook, NOT a migration; once per Neon project):
--   CREATE ROLE offerlens_owner LOGIN;  -- owns tables, runs Flyway
--   CREATE ROLE offerlens_app   LOGIN;  -- used by the API; subject to RLS
--   Passwords live in Secret Manager (ADR-014).
-- =============================================================================


-- -----------------------------------------------------------------------------
-- 0. Schema access for the app role
-- -----------------------------------------------------------------------------
GRANT USAGE ON SCHEMA public TO offerlens_app;


-- -----------------------------------------------------------------------------
-- 1. Helpers
-- -----------------------------------------------------------------------------

-- D4: one shared trigger keeps updated_at current on every mutable table.
CREATE FUNCTION set_updated_at() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
  NEW.updated_at := now();
  RETURN NEW;
END $$;

-- ADR-007: the API starts each transaction with
--   SELECT set_config('app.user_id', '<uuid>', true);
-- current_setting(..., true) returns NULL if never set, but '' after a
-- transaction-local value has been reset; NULLIF turns both into NULL, so
-- policies fail closed instead of erroring on ''::uuid.
CREATE FUNCTION app_user_id() RETURNS uuid
LANGUAGE sql STABLE AS $$
  SELECT NULLIF(current_setting('app.user_id', true), '')::uuid
$$;

-- Sign-in only (see users policy): the Auth0 subject from the validated JWT.
CREATE FUNCTION app_auth_subject() RETURNS text
LANGUAGE sql STABLE AS $$
  SELECT NULLIF(current_setting('app.auth_subject', true), '')
$$;


-- -----------------------------------------------------------------------------
-- 2. users  (decided)
-- -----------------------------------------------------------------------------
CREATE TABLE users (
  id                      uuid        PRIMARY KEY,            -- D3: UUIDv7 from the API
  auth_subject            text        NOT NULL UNIQUE,        -- Auth0 `sub` (linked accounts share one)
  email                   text,                               -- copy from Auth0; written only if changed
  display_name            text,
  onboarding_completed_at timestamptz,                        -- NULL = show onboarding
  target_levels           text[],                             -- intern | new_grad_entry | mid | senior | staff_plus (API-checked)
  preferred_locations     text[],
  created_at              timestamptz NOT NULL DEFAULT now(),
  updated_at              timestamptz NOT NULL DEFAULT now()
);

CREATE TRIGGER users_set_updated_at
  BEFORE UPDATE ON users FOR EACH ROW EXECUTE FUNCTION set_updated_at();


-- -----------------------------------------------------------------------------
-- 3. resumes  (decided)
-- -----------------------------------------------------------------------------
CREATE TABLE resumes (
  id           uuid        PRIMARY KEY,
  user_id      uuid        NOT NULL REFERENCES users (id),
  label        text        NOT NULL,                          -- defaults to the file name (set by the API)
  object_key   text        NOT NULL UNIQUE,                   -- R2 key; never reused
  content_type text        NOT NULL,                          -- PDF / DOCX (API-checked)
  size_bytes   integer     NOT NULL,                          -- <= 5 MB (API-checked)
  is_default   boolean     NOT NULL DEFAULT false,
  deleted_at   timestamptz,                                   -- soft delete
  created_at   timestamptz NOT NULL DEFAULT now(),
  updated_at   timestamptz NOT NULL DEFAULT now(),
  UNIQUE (id, user_id),                                       -- D2 target for applications.resume_id
  -- Deleting the default clears it (decided); this makes the database enforce it.
  CONSTRAINT resumes_deleted_not_default CHECK (NOT (is_default AND deleted_at IS NOT NULL))
);

-- At most one default resume per user.
CREATE UNIQUE INDEX resumes_one_default_per_user ON resumes (user_id) WHERE is_default;

CREATE TRIGGER resumes_set_updated_at
  BEFORE UPDATE ON resumes FOR EACH ROW EXECUTE FUNCTION set_updated_at();


-- -----------------------------------------------------------------------------
-- 4. applications  (decided; includes drafts, D6/D6a)
-- -----------------------------------------------------------------------------
CREATE TYPE work_arrangement AS ENUM ('onsite', 'hybrid', 'remote');

CREATE TABLE applications (
  id                 uuid        PRIMARY KEY,
  user_id            uuid        NOT NULL REFERENCES users (id),
  confirmed_at       timestamptz,                             -- NULL = draft (D6)
  title              text,
  company_name       text,
  -- D5: generated, so it can never drift from company_name.
  -- Lowercase, trim, drop a trailing legal suffix (inc, llc, ltd, corp, corporation, co).
  company_normalized text GENERATED ALWAYS AS (
    btrim(regexp_replace(
      lower(btrim(company_name)),
      '[\s,]+(inc|llc|ltd|corp|corporation|co)\.?$', ''))
  ) STORED,
  location           text,
  work_arrangement   work_arrangement,                        -- NULL = unknown / not stated
  job_url            text,                                    -- stored, never fetched
  raw_posting_text   text,                                    -- NULL for manual entries; 20,000-char limit in UI + API
  resume_id          uuid,                                    -- set at "mark applied"
  created_at         timestamptz NOT NULL DEFAULT now(),
  updated_at         timestamptz NOT NULL DEFAULT now(),
  UNIQUE (id, user_id),                                       -- D2 target for application_events
  -- D2: the resume must belong to the same user. (MATCH SIMPLE: no check when resume_id is NULL.)
  FOREIGN KEY (resume_id, user_id) REFERENCES resumes (id, user_id),
  -- D6: a confirmed application must be complete; drafts may be empty.
  CONSTRAINT applications_confirmed_complete
    CHECK (confirmed_at IS NULL OR (title IS NOT NULL AND company_name IS NOT NULL))
);

-- Default dashboard order. (No company index: no company filtering in v0.)
CREATE INDEX applications_user_created_idx ON applications (user_id, created_at);

CREATE TRIGGER applications_set_updated_at
  BEFORE UPDATE ON applications FOR EACH ROW EXECUTE FUNCTION set_updated_at();


-- -----------------------------------------------------------------------------
-- 5. event_types  (decided; global lookup, D1)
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
-- 6. application_events  (decided)
-- -----------------------------------------------------------------------------
CREATE TABLE application_events (
  id             uuid    PRIMARY KEY,
  user_id        uuid    NOT NULL,
  application_id uuid    NOT NULL,
  type           text    NOT NULL REFERENCES event_types (code),
  occurred_on    date    NOT NULL DEFAULT current_date,       -- API sends the user's local date; today or earlier
  day_position   integer NOT NULL,                            -- order within a date
  detail         text,                                        -- <= 250 chars (UI + API)
  -- D2 + hard delete: deleting an application deletes its events.
  FOREIGN KEY (application_id, user_id)
    REFERENCES applications (id, user_id) ON DELETE CASCADE,
  -- No ordering ties; checked at commit so a reorder can swap positions.
  -- Its index also serves the timeline and current-stage queries.
  CONSTRAINT application_events_order_unique
    UNIQUE (application_id, occurred_on, day_position) DEFERRABLE INITIALLY DEFERRED
);


-- -----------------------------------------------------------------------------
-- 7. Row-level security (ADR-007, D2): enabled and FORCED on private tables
-- -----------------------------------------------------------------------------
ALTER TABLE users              ENABLE ROW LEVEL SECURITY;
ALTER TABLE users              FORCE  ROW LEVEL SECURITY;
ALTER TABLE resumes            ENABLE ROW LEVEL SECURITY;
ALTER TABLE resumes            FORCE  ROW LEVEL SECURITY;
ALTER TABLE applications       ENABLE ROW LEVEL SECURITY;
ALTER TABLE applications       FORCE  ROW LEVEL SECURITY;
ALTER TABLE application_events ENABLE ROW LEVEL SECURITY;
ALTER TABLE application_events FORCE  ROW LEVEL SECURITY;

-- users: a row is visible as "me" (app.user_id), or during sign-in by its
-- Auth0 subject (app.auth_subject), before our own id is known.
CREATE POLICY users_self ON users
  USING      (id = app_user_id() OR auth_subject = app_auth_subject())
  WITH CHECK (id = app_user_id() OR auth_subject = app_auth_subject());

CREATE POLICY resumes_owner ON resumes
  USING (user_id = app_user_id()) WITH CHECK (user_id = app_user_id());

CREATE POLICY applications_owner ON applications
  USING (user_id = app_user_id()) WITH CHECK (user_id = app_user_id());

CREATE POLICY application_events_owner ON application_events
  USING (user_id = app_user_id()) WITH CHECK (user_id = app_user_id());


-- -----------------------------------------------------------------------------
-- 8. Privileges for the app role (least privilege)
-- -----------------------------------------------------------------------------
-- users: no DELETE (account deletion is not in v0). Identity columns can't change.
GRANT SELECT, INSERT ON users TO offerlens_app;
GRANT UPDATE (email, display_name, onboarding_completed_at, target_levels, preferred_locations)
  ON users TO offerlens_app;

-- resumes: immutable files. Only metadata is updatable; no DELETE (soft delete).
GRANT SELECT, INSERT ON resumes TO offerlens_app;
GRANT UPDATE (label, is_default, deleted_at) ON resumes TO offerlens_app;

GRANT SELECT, INSERT, UPDATE, DELETE ON applications       TO offerlens_app;
GRANT SELECT, INSERT, UPDATE, DELETE ON application_events TO offerlens_app;

-- Lookup table: read-only.
GRANT SELECT ON event_types TO offerlens_app;
