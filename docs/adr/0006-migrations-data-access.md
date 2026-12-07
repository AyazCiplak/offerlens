# ADR-006: Migrations and data access — Flyway + Spring JdbcClient

- **Status:** Accepted
- **Date:** 2026-11-29
- **Deciders:** owner
- **Context:** project planning, decision A6 (full discussion kept in the planning notes)
- **Depends on:** ADR-001 (Spring Boot + Postgres), ADR-005 (Neon)

## Context
The schema must evolve safely and identically across local, CI, staging and production, with migrations applied by the pipeline (criterion 2). The API's main workload is reading an event log: current stage per application, ordered timelines (criterion 5), and later analytics (funnels, time between stages). Writes are simple appends and edits.

## Options considered
- **Migrations:** Flyway (plain versioned SQL) vs. Liquibase (changelog model, multi-database, rollback metadata).
- **Data access:**
  - **JPA / Hibernate (Spring Data JPA):** an ORM; SQL generated at runtime; strong for object-graph CRUD.
  - **Spring `JdbcClient`:** hand-written SQL, thin mapping to Java records.
  - **jOOQ:** typesafe SQL DSL generated from the schema; compile-time checks.
  - Hybrid (JPA for writes + SQL for reads).

## Decision
**Flyway + Spring `JdbcClient`.**
- Migrations are plain SQL files in `apps/api/src/main/resources/db/migration`. In staging and production they're applied by a **pipeline step before the deploy**. The app validates the schema version on startup but doesn't migrate.
- Data access goes through one repository class per aggregate. SQL is in Java text blocks, results map to Java records, and no SQL lives outside repositories.
- Every repository query has an **integration test** against a real Postgres (Testcontainers, migrated by Flyway) in CI.

## Rationale
- Flyway: Postgres-only, so plain SQL is the clearest, most reviewable format. Liquibase's strengths aren't needed.
- JPA ruled out **on fit**: its strengths (object graphs, cascading saves, dirty checking) barely matter for an append-mostly event log, and its costs (hidden SQL, N+1 traps, native SQL for the important queries) land exactly where this app spends its time.
- `JdbcClient` over jOOQ: it's the more widely used style, with zero magic and no build-time codegen, and any Postgres feature (CTEs, window functions, `DISTINCT ON`) is written directly. The owner chose it.

## Consequences
- **No compile-time SQL checks.** A renamed column surfaces when a query runs, so integration tests per query are mandatory. A repository method without a test doesn't merge (CLAUDE.md rule + review).
- Repositories are the single place for SQL, which also makes tenant scoping (ADR-007) enforceable and reviewable.
- Typed chain: migration → *(SQL, guarded by tests)* → Java records → OpenAPI → TS client.
- Destructive schema changes follow **expand → migrate → contract** across releases.
- **Revisit:** jOOQ can be adopted later one repository at a time if SQL-string bugs get past the tests.

## Sources
- jOOQ licensing (considered): https://www.jooq.org/licensing
- Java data-access usage (Hibernate-advocate survey, directional): https://vladmihalcea.com/java-data-access-technology/
