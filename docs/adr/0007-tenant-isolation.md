# ADR-007: Tenant isolation — app-level scoping + Postgres row-level security

- **Status:** Accepted
- **Date:** 2026-11-29
- **Deciders:** owner
- **Context:** project planning, decision A7 (full discussion kept in the planning notes)
- **Depends on:** ADR-005 (Neon, transaction-mode pooler), ADR-006 (hand-written SQL via JdbcClient)

## Context
Success criterion 6: an automated test proves user A can't read or change user B's data. The engineering bar requires isolation **at the data layer**. With hand-written SQL (ADR-006) there's no global filter, so a single missing `WHERE user_id = ?` would leak data. Private tables: `applications`, `application_events`, `resumes`, `profiles`. Global tables: `jobs`, `companies`.

## Options considered
1. App-level scoping only.
2. Postgres row-level security (RLS) only.
3. Both.

## Decision
**Option 3: both layers.**

**App layer**
- Every repository method on a private table requires a `UserId`, and every query filters by it explicitly. No unscoped methods exist for private tables.

**Database layer**
- RLS **enabled and forced** (`ENABLE` + `FORCE ROW LEVEL SECURITY`) on every private table, with policies such as:
  ```sql
  CREATE POLICY owner_only ON applications
    USING      (user_id = current_setting('app.user_id', true)::uuid)
    WITH CHECK (user_id = current_setting('app.user_id', true)::uuid);
  ```
- The API connects as `offerlens_app`: not the table owner, no `BYPASSRLS`. Migrations run as the owner role in the pipeline.
- `application_events` carries its own `user_id` so its policy is a simple indexed check, not a join.
- Each request's database work runs in a transaction that begins with `SELECT set_config('app.user_id', ?, true)` (transaction-local). This is compatible with Neon's transaction-mode PgBouncer, where session-level `SET` isn't safe. It's implemented once in a Spring helper used by all repositories.
- **Fail closed:** if the user isn't set, `current_setting(…, true)` is null and policies match no rows.

**Tests (criterion 6)**
- API level: user B calls every endpoint with user A's IDs and gets `404`, never data.
- Database level: with `app.user_id` set to B, selecting A's rows returns nothing, and inserting or updating a row owned by A fails.

## Rationale
- Each layer covers the other's failure modes:
  - forgotten `WHERE` → blocked by RLS;
  - RLS silently bypassed (owner or superuser connection, a new table without a policy) → app scoping still correct.
- Explicit filters keep the SQL readable and behave the same where RLS is bypassed (migrations, `pg_dump`, admin scripts).
- App-level checks produce clean `404`s instead of database errors.
- RLS is a real Postgres security feature and a learning goal.

## Consequences
- A CI check (or migration review rule) that every private table has RLS forced and a policy.
- Background jobs (A9) run on behalf of a user and set `app.user_id` the same way. Any cross-user maintenance job needs a separate, explicitly named role.
- Two database roles to manage (owner for migrations, `offerlens_app` for the API), with credentials kept in managed secrets (A14).
- Slight extra per-transaction overhead (one `set_config` call). Negligible.

## Sources
- Neon connection pooling (transaction mode; `SET LOCAL` guidance): https://neon.com/docs/connect/connection-pooling
- PostgreSQL row security policies: https://www.postgresql.org/docs/current/ddl-rowsecurity.html
