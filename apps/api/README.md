# apps/api

Spring Boot API (Java, Gradle). Owns all business logic and all database access via Spring `JdbcClient`; Flyway migrations live in `src/main/resources/db/migration` ([ADR-001](../../docs/adr/0001-backend-architecture.md), [ADR-006](../../docs/adr/0006-migrations-data-access.md)).

Scaffolded in the walking skeleton (P2). The schema it will implement is in [`docs/schema`](../../docs/schema).
