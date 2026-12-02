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
