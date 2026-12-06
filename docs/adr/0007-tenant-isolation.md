# ADR-007: Tenant isolation — app-level scoping + Postgres row-level security

- **Status:** Accepted
- **Date:** 2026-11-29
- **Deciders:** owner
- **Context:** project planning, decision A7 (full discussion kept in the planning notes)
- **Depends on:** ADR-005 (Neon, transaction-mode pooler), ADR-006 (hand-written SQL via JdbcClient)

## Context
Success criterion 6: an automated test proves user A can't read or change user B's data. The engineering bar requires isolation **at the data layer**. With hand-written SQL (ADR-006) there's no global filter, so a single missing `WHERE user_id = ?` would leak data.

**Private tables** hold one user's data; **global tables** (lookups such as `event_types`) hold none. Which tables are which is defined in the schema ([`docs/schema`](../schema)), not here.

## Options considered
1. App-level scoping only.
2. Postgres row-level security (RLS) only.
3. Both.

## Decision
**Option 3: both layers.**

**App layer**
- Every repository method on a private table requires a `UserId`, and every query filters by it explicitly. No unscoped methods exist for private tables.

**Database layer**
- RLS **enabled and forced** (`ENABLE` + `FORCE ROW LEVEL SECURITY`) on every private table. Each policy is a per-row check against the current user, in this shape:
  ```sql
  CREATE POLICY applications_owner ON applications
    USING (user_id = app_user_id()) WITH CHECK (user_id = app_user_id());
  ```
  The exact policies and the `app_user_id()` helper are defined in the schema.
- Child private tables carry their own `user_id`, guarded by a composite foreign key to their parent (schema decision D2). Policies therefore stay a simple per-row check, never a join, and the foreign key stops a row from being attached to another user's parent.
- The API connects as `offerlens_app`: not the table owner, no `BYPASSRLS`, least-privilege grants. Migrations run in the pipeline as the owner role, `offerlens_owner`.
- Each request's database work runs in a transaction that begins with `SELECT set_config('app.user_id', ?, true)` (transaction-local). This is compatible with Neon's transaction-mode PgBouncer, where session-level `SET` isn't safe. It's implemented once in a Spring helper used by all repositories.
- **Sign-in is the one exception.** Before our `users.id` is known, the API sets `app.auth_subject` from the validated token instead, and the `users` policy also matches on it.
- **Fail closed:** if no user is set, `app_user_id()` returns NULL and policies match no rows.

**Tests:** criterion 6 is proven at both the API and the database level. The test plan is in ADR-016.

## Rationale
- Each layer covers the other's failure modes:
  - forgotten `WHERE` → blocked by RLS;
  - RLS silently bypassed (owner or superuser connection, a new table without a policy) → app scoping still correct.
- Explicit filters keep the SQL readable and behave the same where RLS is bypassed (migrations, `pg_dump`, admin scripts).
- App-level checks produce clean `404`s instead of database errors.
- RLS is a real Postgres security feature and a learning goal.

## Consequences
- Every new private table needs RLS forced and a policy in the same migration. ADR-016's database-level tests check this for every private table.
- Any job that runs on behalf of a user (e.g. the deferred parse queue, ADR-010) sets `app.user_id` the same way. Any cross-user maintenance job needs a separate, explicitly named role.
- Two database roles to manage (`offerlens_owner` for migrations, `offerlens_app` for the API), with credentials kept in managed secrets (ADR-014).
- Slight extra per-transaction overhead (one `set_config` call). Negligible.

## Sources
- Neon connection pooling (transaction mode; `SET LOCAL` guidance): https://neon.com/docs/connect/connection-pooling
- PostgreSQL row security policies: https://www.postgresql.org/docs/current/ddl-rowsecurity.html

## Revisions
- 2026-12-06: Brought in line with schema v1:
  - the table list (which named `profiles`, `jobs` and `companies`) is replaced by a link to the schema;
  - the policy example uses the `app_user_id()` helper (the old raw `::uuid` cast errors on an empty setting instead of matching no rows);
  - composite foreign keys apply to every child table, per D2 (the old text named only `application_events`, with an "indexed" check that has no index);
  - added the sign-in exception on `users`, the owner role's name and least-privilege grants;
  - the test list moved to ADR-016, and planning IDs were replaced by ADR numbers.
