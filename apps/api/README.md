# apps/api

Spring Boot API (Java, Gradle). Owns all business logic and all database access via Spring `JdbcClient`; Flyway migrations live in `src/main/resources/db/migration` ([API and contract](../../docs/v0/design.md#api-and-contract), [Data](../../docs/v0/design.md#data)).

Scaffolded in the walking skeleton (P2). The schema it will implement is drafted in [`docs/v0/schema.sql`](../../docs/v0/schema.sql).
