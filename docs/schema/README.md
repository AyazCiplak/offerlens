# Schema v1

Designed bottom-up from the v0 inputs and outputs, then validated on PostgreSQL 16 as the restricted app role.

| File | What it is |
|---|---|
| [`schema-v1-decisions.md`](schema-v1-decisions.md) | Every schema decision and its reasoning (D1–D6a, per table) |
| [`schema-v1.sql`](schema-v1.sql) | Full DDL draft: tables, constraints, `updated_at` trigger, row-level security, privileges |
| [`schema-v1-queries.sql`](schema-v1-queries.sql) | Key queries: dashboard list, timelines, add/reorder events, confirm drafts, sign-in |
| [`test-schema-v1.sql`](test-schema-v1.sql) | The validation script |
| [`schema-v1-test-results.md`](schema-v1-test-results.md) | Results (20/20 checks passed) and open review points |

**Status:** draft under review. In the API it becomes Flyway migrations, added slice by slice.

## Lifecycle: what happens to these files
These are design-phase files. When the schema moves into Flyway migrations (`apps/api/src/main/resources/db/migration`, P2–P3), only the decisions file stays a living document.

| File | Replaced by | Afterwards |
|---|---|---|
| `schema-v1-decisions.md` | — | **Living document:** the reasoning for every schema change, in v1 and later |
| `schema-v1.sql` | Flyway migrations, one per slice: P2 = sections 0–2 (grants, helpers, `users`); P3 = 3 (`resumes`), 4 (`applications`), 5–6 (`event_types`, `application_events`) | Frozen |
| `schema-v1-queries.sql` | Java repository classes (`JdbcClient`, SQL in text blocks) | Frozen |
| `test-schema-v1.sql` | JUnit + Testcontainers integration tests ([ADR-016](../adr/0016-testing-strategy.md)) | Frozen |
| `schema-v1-test-results.md` | — | Frozen once review points R1–R8 are answered in the decisions file |

- **During P2–P3**, `schema-v1.sql` is the blueprint for the slices not migrated yet.
- **Once the last slice is migrated**, the migrations are the source of truth. Add a banner to each frozen file ("Historical design draft; the source of truth is the Flyway migrations") and stop editing it. Don't keep it in step with the migrations: two copies of the schema drift apart.
- **No `schema-v2.sql`.** After v1, every schema change is a new migration plus an entry in `schema-v1-decisions.md`.
- **When the first migration lands**, update the "Read before changing anything" table in `CLAUDE.md` to name the migrations and the decisions file as the sources of truth.
