# apps/api

Spring Boot API (Java, Gradle Kotlin DSL). It owns all business logic and all database access via Spring `JdbcClient`, with Flyway migrations in `src/main/resources/db/migration` ([API and contract](../../docs/v0/design.md#api-and-contract), [Data](../../docs/v0/design.md#data)). Tables without a migration yet are drafted in [`docs/v0/schema.sql`](../../docs/v0/schema.sql).

## What's here
The `users` table, the transaction helpers that isolate each user's data, and the sign-in logic, on Spring MVC and Tomcat. No endpoints, token validation or OpenAPI yet; those arrive in later P2 stories. How the pieces fit together: [Tenant isolation](../../docs/v0/design.md#tenant-isolation).

- `build.gradle.kts`: plugins, the Java toolchain, dependencies and the formatter. Versions are pinned here.
- `gradle/wrapper/gradle-wrapper.properties`: the pinned Gradle version, with its checksum.
- `src/main/java/com/offerlens/api/ApiApplication.java`: the entry point.
- `src/main/java/com/offerlens/api/database`: the startup check that every migration has run.
- `src/main/java/com/offerlens/api/user`: `UserTransaction`, `SignInTransaction`, `UserRepository` and `SignIn`.
- `src/main/resources/db/migration`: the Flyway migrations.
- `src/test/java/com/offerlens/api/database/TestDatabase.java`: the Postgres container shared by all tests and by `bootTestRun`. Its image version is pinned there; Dependabot can't see it, so update it by hand.

## Prerequisites
- **JDK 25** installed locally (for example `brew install openjdk@25`). Gradle finds it through its toolchain support; nothing downloads a JDK automatically.
- **Docker**, running: the tests and `bootTestRun` start a Postgres container and remove it afterwards.
- Nothing else: the Gradle wrapper (`./gradlew`) downloads the pinned Gradle version, and Gradle downloads the dependencies.

Gradle itself runs on the shell's Java (`JAVA_HOME`, or `java` on `PATH`). It needs Java 17+ to start, and the formatter runs inside it, so use JDK 25 there too to format all current Java syntax. Compiling and testing always use JDK 25 through the toolchain, whatever the shell's Java is.

## Commands
Run from `apps/api`:

| Command | Does |
|---|---|
| `./gradlew check` | Format check (Spotless), compile and tests, including integration tests against Postgres in Docker. CI runs this. |
| `./gradlew spotlessApply` | Rewrites Java sources into google-java-format style. Run it before `check`. |
| `./gradlew bootTestRun` | Starts the API on http://localhost:8080 with a throwaway Postgres, migrated from scratch (no endpoints yet, so every path returns 404). Gradle's progress stays below 100% while it runs. Ctrl+C stops the API and deletes the data. |
| `./gradlew bootRun` | Starts the API without a database of its own. It needs an already migrated one, through `SPRING_DATASOURCE_URL`, `SPRING_DATASOURCE_USERNAME` and `SPRING_DATASOURCE_PASSWORD`. |
| `./gradlew -q javaToolchains` | Lists the JDKs Gradle detected. |

Formatting follows [google-java-format](https://github.com/google/google-java-format) (2-space indent, 100 columns). Its IntelliJ plugin gives the same result as `spotlessApply`.
