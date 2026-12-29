-- Shared helpers and the users table, with its row-level security and grants.
-- Reasoning: docs/v0/design.md, section "Data".
--
-- Runs as offerlens_owner. The API connects as offerlens_app (not the owner, no BYPASSRLS).
-- Both roles must already exist: docs/runbook.md, section "Neon".


-- -----------------------------------------------------------------------------
-- Schema access for the app role
-- -----------------------------------------------------------------------------
GRANT USAGE ON SCHEMA public TO offerlens_app;

-- The API checks at startup that every migration has run. That only needs reading.
-- Flyway creates this table just before it runs the first migration.
GRANT SELECT ON flyway_schema_history TO offerlens_app;


-- -----------------------------------------------------------------------------
-- Helpers
-- -----------------------------------------------------------------------------

-- One shared trigger keeps updated_at current on every mutable table.
CREATE FUNCTION set_updated_at() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
  NEW.updated_at := now();
  RETURN NEW;
END $$;

-- Tenant isolation: the API starts each transaction with
--   SELECT set_config('app.user_id', '<uuid>', true);
-- current_setting(..., true) returns NULL if never set, but '' after a
-- transaction-local value has been reset; NULLIF turns both into NULL, so
-- policies fail closed instead of erroring on ''::uuid.
CREATE FUNCTION app_user_id() RETURNS uuid
LANGUAGE sql STABLE AS $$
  SELECT NULLIF(current_setting('app.user_id', true), '')::uuid
$$;

-- Sign-in only (see the users policy): the Auth0 subject from the validated JWT.
CREATE FUNCTION app_auth_subject() RETURNS text
LANGUAGE sql STABLE AS $$
  SELECT NULLIF(current_setting('app.auth_subject', true), '')
$$;


-- -----------------------------------------------------------------------------
-- users
-- -----------------------------------------------------------------------------
CREATE TABLE users (
  id                      uuid        PRIMARY KEY DEFAULT uuidv7(),
  auth_subject            text        NOT NULL UNIQUE,        -- Auth0 `sub`; one per sign-in method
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

-- FORCE applies the policy to the table owner too (unless the role has BYPASSRLS).
ALTER TABLE users ENABLE ROW LEVEL SECURITY;
ALTER TABLE users FORCE  ROW LEVEL SECURITY;

-- A row is visible as "me" (app.user_id), or during sign-in by its Auth0
-- subject (app.auth_subject), before our own id is known.
CREATE POLICY users_self ON users
  USING      (id = app_user_id() OR auth_subject = app_auth_subject())
  WITH CHECK (id = app_user_id() OR auth_subject = app_auth_subject());

-- No DELETE (account deletion is not in v0). Identity columns can't change, and
-- display_name is written once at first sign-in (not editable in v0).
GRANT SELECT, INSERT ON users TO offerlens_app;
GRANT UPDATE (email, onboarding_completed_at, target_levels, preferred_locations)
  ON users TO offerlens_app;
