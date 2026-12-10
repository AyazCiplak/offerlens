# apps/api

Spring Boot API (Java, Gradle Kotlin DSL). It will own all business logic and all database access via Spring `JdbcClient`, with Flyway migrations in `src/main/resources/db/migration` ([API and contract](../../docs/v0/design.md#api-and-contract), [Data](../../docs/v0/design.md#data)). The schema it will implement is drafted in [`docs/v0/schema.sql`](../../docs/v0/schema.sql).

## What's here
A minimal scaffold (SCRUM-30): Spring Web (Spring MVC on Tomcat), one test that the application context loads, and a format check. No database, auth, Flyway or OpenAPI yet; those arrive in later P2 stories.

- `build.gradle.kts`: plugins, the Java toolchain, dependencies and the formatter. Versions are pinned here.
- `gradle/wrapper/gradle-wrapper.properties`: the pinned Gradle version, with its checksum.
- `src/main/java/com/offerlens/api/ApiApplication.java`: the entry point.
- `src/test/java/com/offerlens/api/ApiApplicationTests.java`: the context-loads test.

## Prerequisites
- **JDK 25** installed locally (for example `brew install openjdk@25`). Gradle finds it through its toolchain support; nothing downloads a JDK automatically.
- Nothing else: the Gradle wrapper (`./gradlew`) downloads the pinned Gradle version, and Gradle downloads the dependencies.

Gradle itself runs on the shell's Java (`JAVA_HOME`, or `java` on `PATH`). It needs Java 17+ to start, and the formatter runs inside it, so use JDK 25 there too to format all current Java syntax. Compiling and testing always use JDK 25 through the toolchain, whatever the shell's Java is.

## Commands
Run from `apps/api`:

| Command | Does |
|---|---|
| `./gradlew check` | Format check (Spotless), compile and tests. CI runs this. |
| `./gradlew spotlessApply` | Rewrites Java sources into google-java-format style. Run it before `check`. |
| `./gradlew bootRun` | Starts the API on http://localhost:8080 (no endpoints yet, so every path returns 404). |
| `./gradlew -q javaToolchains` | Lists the JDKs Gradle detected. |

Formatting follows [google-java-format](https://github.com/google/google-java-format) (2-space indent, 100 columns). Its IntelliJ plugin gives the same result as `spotlessApply`.
