# Offerlens v0 design

**Status:** Living document for v0 · **Last revised:** 2026-12-30

How this document works:
- It records what is decided for v0 and why. Change it by editing in place and adding a dated line under [Revisions](#revisions).
- Code is the source of truth for *what* and *how*. When code implements a section, shrink that section to its rules and fill in its `Implemented in:` line.
- [`schema.sql`](schema.sql) is the DDL draft for the tables that have no Flyway migration yet; each part leaves it when its migration is written, and it is deleted once every v0 table exists as a migration. A later version's doc (`docs/v1/design.md`, …) covers only what that version changes.

**Phases:** **P2** walking skeleton (repo setup, CI/CD, auth, first migration, staging deploy) · **P3** feature slices (resumes, applications, timeline) · **P4** harden and ship: all [success criteria](#success-criteria) pass, then tag `v0.1.0`.

## v0 scope
Offerlens is a personal job-application tracker for software engineers. Progress is stored as an **event log**, so the full history can be analysed later. It is a learning and end-to-end delivery project: visible, hand-built layers are preferred over services that hide them.

- **Platform:** desktop-only web app.
- **Cost:** $0/month on free tiers.
- **Non-goals:** everything in [Deferred to later versions](#deferred-to-later-versions).

### Features
1. **Sign-in and profile**
   - Email + password with verified email, and Google sign-in.
   - Optional, skippable onboarding that sets preferences: target levels (multi-select: intern, new grad / entry, mid, senior, staff+) and preferred locations (a list).
2. **Resumes**
   - A list of resumes per user, with at most one **default** (shown on the dashboard).
   - Upload, view, rename, set default, delete (hidden, not destroyed).
   - Files are immutable: a new version is a new upload.
   - When marking an application applied, the user picks the resume used (default preselected) or uploads a new one inline, which also adds it to their resumes.
3. **Applications**
   - A dashboard table showing each application's current stage, applied date and a "no update · N days" indicator.
   - Two ways to add one: **paste the posting text** (parsed into a reviewable **draft**) or fill in a **manual form**.
   - Fields: title, company, location (free text), work arrangement (onsite / hybrid / remote, optional), job URL (stored, never fetched).
   - Drafts appear in the table as *ready to review* or *parse incomplete*, and can be re-parsed, filled in by hand or deleted.
   - A draft is confirmed with **Save for later** (adds a Saved event) or **Mark applied** (adds an Applied event).
   - Deleting an application is a hard delete after a confirmation dialog.
4. **Timeline per application**
   - Events of 11 types: Saved, Applied, Withdrawn, OA, Screening, Technical, Behavioural, Final, Other interview, Offer, Rejected.
   - Each event has the date it was received (today or earlier, in the user's local date; default today) and one optional short `detail` (≤ 250 characters).
   - Type, date and detail are editable. The user can reorder events that share a date. Deleting an event is a hard delete after a confirmation dialog.
   - An application detail view shows the application's fields and its ordered timeline.
5. **CI/CD** from day one: deploys to staging and production happen only through the pipeline.

### Success criteria
v0 is done when all of these pass (checked in P4):
1. Live at a production URL; every deploy goes through CI/CD.
2. Every PR runs lint, type-check, tests and build; `main` → staging; tagged release → production; migrations run in the pipeline.
3. The owner logs ≥ 20 real or realistic applications over ≥ 2 weeks with no spreadsheet on the side.
4. On 10 pasted postings from different applicant tracking systems, ≥ 8 get title, company and location right with no edits; the rest fall back cleanly to manual entry.
5. One SQL query rebuilds each application's ordered timeline.
6. An automated test proves user A can't read or change user B's data.
7. README with an architecture diagram, design docs, and local setup in under 10 minutes.
8. Runs at $0/month.

## Architecture overview
The diagram is in the [README](../../README.md#architecture).

- **Browser → web app** ([Next.js BFF](#web-app) on Cloud Run). The browser holds only a session cookie.
- **Web app → Auth0** for sign-in, and **→ API** server-to-server with the user's access token, through the generated client.
- **API** ([Spring Boot](#api-and-contract) on Cloud Run) owns all business logic and data. It validates tokens against [Auth0](#auth-and-email), reads and writes [Postgres on Neon](#data) under row-level security, stores resumes in [Backblaze B2](#file-storage), and sends posting text to [Groq](#paste-to-parse).
- **GitHub Actions** builds each image once and promotes it from staging to production, runs the Flyway migrations, and writes the nightly database backup to B2 ([CI/CD](#cicd-and-infrastructure)).

**Why this split:** Spring Boot is the owner's strongest stack, so the hardest layer (event log, tenant isolation) carries little delivery risk, and the learning time goes to Next.js, Postgres operations, cloud hosting, CI/CD and infrastructure as code. A backend-as-a-service was rejected because it hides the layers this project exists to build.

## Repository and tooling
- **One monorepo:** `apps/web` (Next.js), `apps/api` (Spring Boot), `packages/api-client` (generated TypeScript client), `infra/` (Terraform), `docs/` (one design doc per version, and the [runbook](../runbook.md) for accounts set up by hand).
- **Native tooling:** pnpm workspaces + Gradle (Kotlin DSL); no Nx or Turborepo. Each app's CI workflow runs on every PR and skips its work when none of the app's files changed.
- **Why:** a contract change (API → spec → client → UI) lands and is tested in one PR, with no client package to publish. A build orchestrator only pays off with many packages.
- **Public GitHub repository:** secret scanning and push protection on; Dependabot alerts and security updates on, plus weekly version updates for npm, Gradle and GitHub Actions.
- **Why public:** on GitHub Free, unlimited Actions minutes and the production approval gate are available only to public repositories.

Implemented in: root `package.json` (pinned pnpm and Node, root scripts) and `pnpm-workspace.yaml` (pnpm workspace); `apps/api` (Gradle); `.github/dependabot.yml`; change detection in `.github/workflows/web.yml` and `api.yml`.

## Web app
- Next.js (App Router) + TypeScript + Tailwind + shadcn/ui, as a **thin UI + backend-for-frontend (BFF)**: it renders pages, holds the session and forwards calls. **No business logic and no database access**; server actions and route handlers never do domain work.
- Runs the Auth0 OIDC sign-in (authorization code + PKCE) and keeps the session in an **httpOnly cookie**. Access tokens never reach browser JavaScript.
- Calls the API server-to-server, only through `packages/api-client`.
- Built as a Next.js standalone container.
- **Lint:** Biome (recommended rules plus its Next.js and React rules), failing on warnings. No web formatter for now.
- **Why:** a cookie-held session keeps tokens out of the browser, server components fetch from the API close to it, and all logic stays in one place (the API).
- **Why Biome:** one fast tool with Next.js and React rules; the trade-off is losing `eslint-config-next`'s official rule set.

Implemented in: [`apps/web`](../../apps/web) (scaffold, standalone output, shadcn/ui; sign-in and API calls are not built yet)

## API and contract
- **Stack:** Spring Boot 4.x on Java 25 (LTS), built with Gradle (Kotlin DSL) through the committed wrapper. Base package: `com.offerlens.api`. Versions are pinned in `apps/api/build.gradle.kts` and `apps/api/gradle/wrapper/gradle-wrapper.properties`; the JDK is pinned by a Gradle toolchain.
- **Formatting:** google-java-format (standard Google style) through Spotless. `./gradlew check` fails on unformatted code; `./gradlew spotlessApply` fixes it.
- **Why google-java-format:** no configuration to maintain, and the most widely used Java formatter, so every file looks the same whoever wrote it.
- The API owns all business logic and all data access ([Data](#data)).
- **Code-first OpenAPI:**
  - springdoc generates `apps/api/openapi.json` from controllers and DTOs; it is committed. Nullability and required fields are annotated in Java so the generated types are accurate.
  - `packages/api-client` uses `openapi-typescript` (generated `schema.d.ts`, committed, never hand-edited) and `openapi-fetch` for typed calls.
- **Contract checks in CI:** regenerate the spec and the client and fail on any diff; lint the spec with Spectral; run a breaking-change check (oasdiff) against `main`. The PR label `api-breaking-ok` overrides the breaking-change check.
- **Versioning:** `/api/v1` prefix; additive changes only; a breaking change needs `/api/v2`. The API deploys before the web app.
- **Errors:** RFC 9457 Problem Details (`application/problem+json`).
- **Why code-first:** Java is the one hand-written source and everything else is generated, so the web app and API can't drift silently. Spec-first pays off when many consumer teams agree on a contract; this API has one consumer.

Implemented in: [`apps/api`](../../apps/api) (stack and format check; the OpenAPI contract is not built yet)

## Data

### Hosting and backups
- **Neon Free Postgres**, one project per environment (`offerlens-staging`, `offerlens-prod`) in AWS `us-west-2`, running **Postgres 18**. CI never uses Neon.
- **Scale to zero:** the HikariCP pool must let Neon suspend when idle: no idle connections kept, a short idle timeout, and no keepalive pings (HikariCP sends them every 2 minutes by default; Neon suspends after 5 idle minutes). Confirming that Neon really sleeps needs the deployed API ([open item](#open-items)).
- **Pooler:** the API uses Neon's pooled connection string, which runs in transaction mode. It supports the Postgres driver's prepared statements, so they need no setting, but not session state such as a plain `SET`.
- **Backups, three layers:**
  1. Neon's built-in point-in-time restore covers the last 6 hours.
  2. A nightly `pg_dump` of prod (read-only role) goes to B2 `offerlens-backups`; about 30 daily and 12 monthly copies are kept.
  3. A monthly automated restore test loads the latest dump into a throwaway Postgres and runs sanity queries.

  A mistake noticed after 6 hours is restored from the latest dump, losing up to a day of changes.
- **Why Neon:** managed, no expiry, no manual-resume pause, and it wakes from scale-to-zero in a few hundred milliseconds.

### Migrations
- Flyway, plain SQL, in `apps/api/src/main/resources/db/migration`, named `V<n>__<description>.sql`.
- The pipeline applies them as the owner role `offerlens_owner` **before** the new API deploys.
- **The API never migrates.** At every startup it runs Flyway's `validate` as `offerlens_app` and refuses to start if a migration is missing or was edited. A database that is *newer* than the API is accepted, so a rollback still starts. The app role can only read Flyway's history table. *Why not our own version query:* it needs the same access and wouldn't notice an edited migration.
- Never edit a merged migration: forward-only, and breaking changes go expand → migrate → contract.
- Tables arrive slice by slice: P2 = helpers, grants and `users`; P3 = `resumes`, `applications`, `event_types` + `application_events`. Each slice carries its own tables' row-level security and grants.
- The roles `offerlens_owner` and `offerlens_app` are created once per Neon project from the [runbook](../runbook.md#neon), not by a migration.

### Data access
- Spring `JdbcClient`, one repository class per aggregate. SQL lives only in repositories (Java text blocks) and maps to Java records. No JPA/Hibernate.
- There are no compile-time SQL checks, so every repository method is integration-tested ([Testing](#testing)).
- Driver errors leave out SQL values (`logServerErrorDetail=false`), so a failed statement can't put an email in the logs.
- **Why:** JPA's strengths (object graphs, cascading saves) barely matter for an append-mostly event log, and its generated SQL sits exactly on the queries this app depends on. With `JdbcClient` any Postgres feature is written directly.

### Tenant isolation
Private tables hold one user's data: `users`, `resumes`, `applications`, `application_events`. `event_types` is global. Isolation is enforced twice:
- **App level:** every repository method on a private table takes a `UserId` and filters by `user_id`. The only exception is sign-in: finding, creating and refreshing the email of a user take the Auth0 subject (`AuthSubject`) and filter by it, because our own id isn't known yet.
- **Database level:** row-level security is **enabled and forced** on every private table, with policies of the form `user_id = app_user_id()` for reads and writes. A new private table gets its policy in the same migration.
- **Per request:** each request's transaction starts with `SELECT set_config('app.user_id', ?, true)`, through one shared helper (`UserTransaction`). The setting is transaction-local, so it works with Neon's transaction-mode pooler. The helper refuses to run inside another transaction, which would change the user halfway through.
- **Fail closed:** `app_user_id()` uses `NULLIF(current_setting('app.user_id', true), '')`, so an unset or reset value matches no rows instead of erroring. (After a transaction-local value ends, a pooled connection reads it as `''`, which would fail a `uuid` cast.)
- **Roles:** the API connects as `offerlens_app`: not the owner, no `BYPASSRLS`, least-privilege grants (in each table's migration). It **must be created with SQL**: roles created in Neon's console, API or CLI join `neon_superuser`, which includes `BYPASSRLS` ([runbook](../runbook.md#neon)). `offerlens_owner` was created in the console, so it does bypass row-level security. A job that works across users would need its own, explicitly named role.
- **Sign-in exception:** before our `users.id` is known, the API sets `app.auth_subject` from the validated token (read by `app_auth_subject()`), and the `users` policy also matches on `auth_subject`. Only the sign-in helper (`SignInTransaction`) sets `app.auth_subject`, and only code in its own package can use it.
- **Why both layers:** each covers the other's failures. A forgotten `WHERE` is blocked by RLS; a connection that bypasses RLS (the owner, `pg_dump`) or a table missing its policy is still scoped by the app. App-level checks also give clean 404s.

### Data model
Exact DDL, policies and grants are in the migrations for tables that exist (`users`), and in [`schema.sql`](schema.sql) for the rest. The appendix of `schema.sql` holds the key queries that aren't in a repository yet, including the timeline queries for success criterion 5.

**Conventions**
- Primary keys are UUIDv7, generated by Postgres (`DEFAULT uuidv7()`, built in since Postgres 18); Java reads a new id with `RETURNING id`. Exception: `event_types` is keyed by its text `code`. *Why Postgres:* Java 25 has no UUIDv7 generator, so generating them there would need our own code or a library.
- Child private tables repeat `user_id`, guarded by a composite foreign key to the parent's `UNIQUE (id, user_id)`. Policies stay a per-row check, and a row can't be attached to another user's parent.
- `updated_at` is kept by one shared `BEFORE UPDATE` trigger on mutable tables, never by app code; writes that would change nothing are skipped. `application_events` has no `updated_at`.
- No stored derived values and no status column.

#### `users`
- Columns, policy and grants: [`V1__helpers_and_users.sql`](../../apps/api/src/main/resources/db/migration/V1__helpers_and_users.sql). Queries: `UserRepository`.
- `email` is a copy from Auth0 for display, written only when it changed; a sign-in without an email keeps the stored one. `display_name` comes from Auth0/Google at the first sign-in and isn't editable in v0. `onboarding_completed_at` is set when onboarding is completed or skipped; NULL means show it. The API checks `target_levels` (`TargetLevel`).
- A row is created on first sign-in. Two simultaneous first sign-ins give one row: the insert does nothing on conflict, and the row is read again.
- Each sign-in method has its own `auth_subject`, so using both creates two users, even with the same email ([Auth and email](#auth-and-email)); there is no `user_identities` table.
- The app role can't delete users or change `id`, `auth_subject` or `display_name`.

#### `resumes`
- `id`, `user_id`, `label` (defaults to the file name; shown in lists and used as the download name), `object_key` (unique B2 object key), `content_type`, `size_bytes`, `is_default`, `deleted_at`, `created_at`, `updated_at`. No `original_filename`.
- At most one default per user (partial unique index). A deleted resume can't be default: deleting the default clears `is_default` in the same statement, and the user has no default until they pick one.
- The file is immutable: the app role may update only `label`, `is_default` and `deleted_at` (column-level grants), and there is no replace-file endpoint.
- Soft delete only: a deleted resume is hidden from the list and picker, applications keep their link, and the B2 object stays. No permanent delete in v0.

#### `applications`
- `id`, `user_id`, `confirmed_at` (NULL = draft), `title`, `company_name` (as entered or parsed), `location`, `work_arrangement` (enum `onsite` / `hybrid` / `remote`; NULL = not stated), `job_url`, `raw_posting_text` (kept after confirming, for re-parsing; NULL for manual entries), `resume_id` (composite FK to `resumes`; set when marking applied), `created_at`, `updated_at`.
- `CHECK (confirmed_at IS NULL OR (title IS NOT NULL AND company_name IS NOT NULL))`: drafts may be empty, confirmed applications can't.
- Index `(user_id, created_at)` for the dashboard order.
- Deliberately absent: a normalised company name and a company index (no v0 feature groups or filters by company; they arrive with the companies table), `deadline`, `notes`, `deleted_at` (hard delete) and `entry_method` (derivable from `raw_posting_text IS NOT NULL`).

#### `event_types`
- Global lookup; the app role can only read it. Rows are inserted and changed by migrations.
- `code` (PK), `label`, `phase` (`not_applied` / `in_progress` / `closed`), `display_order` (unique; order in the type picker only, never timeline order).
- Rows: `saved` (not_applied); `applied`, `oa`, `screening`, `technical`, `behavioural`, `final`, `other_interview` (in_progress); `offer`, `rejected`, `withdrawn` (closed).

#### `application_events`
- `id`, `user_id`, `application_id` (composite FK, `ON DELETE CASCADE`), `type` (FK → `event_types.code`), `occurred_on` (the date received), `day_position`, `detail`.
- `UNIQUE (application_id, occurred_on, day_position) DEFERRABLE INITIALLY DEFERRED`: no ordering ties, checked at commit so a reorder can swap positions. It is also the timeline index.
- Not stored: `created_at`, `updated_at`, `recorded_at`, `origin` (added later with email-driven updates), `deleted_at`.

#### Rules
- **Drafts:** pasting creates an application with `confirmed_at` NULL; parsed fields are written into its own columns, and the user edits that row. Confirming sets `confirmed_at` and inserts the first event (Saved or Applied) in one transaction. The manual form creates a confirmed application and its first event in one transaction. A draft is *ready to review* if `title` is filled, otherwise *parse incomplete*. Drafts are left out wherever real applications are counted (applied counts, "no update").
- **Event order:** a timeline is ordered by `(occurred_on, day_position)`. A new event, or one whose date changes, goes last within its date. A reorder endpoint receives one date's event IDs in their new order, checks they all belong to that application and date, and renumbers them in one transaction; gaps are harmless. *Why:* ordering by time logged breaks back-filled events, and ordering by type assumes a typical process.
- **Derived at read time:**
  - current stage = the last event by `(occurred_on, day_position)`;
  - applied date = the earliest Applied event;
  - "no update · N days" = the current event's phase is `in_progress` and it is ≥ 30 days old, by the user's local date;
  - the "Mark applied" shortcut shows while the current phase is `not_applied`.
- **Dates:** "today" is always the user's local date, sent by the client, never the server's UTC date. `occurred_on` must be today or earlier, checked in the UI and API. The API always sets `occurred_on`; the database default `current_date` is only a fallback.
- **Length limits** are enforced in the UI and API, not the database: `detail` ≤ 250 characters; for pasted text see [Paste-to-parse](#paste-to-parse).
- **Deletes:** applications and events are hard-deleted (an application's events go with it); resumes are soft-deleted.
- Not in the v0 schema: `parse_jobs`, a companies table, anything for account deletion ([Deferred](#deferred-to-later-versions)).

Implemented in: [`db/migration`](../../apps/api/src/main/resources/db/migration) (helpers and `users`), [`database/FlywayConfiguration`](../../apps/api/src/main/java/com/offerlens/api/database/FlywayConfiguration.java) (startup validation), [`user`](../../apps/api/src/main/java/com/offerlens/api/user) (transaction helpers, `UserRepository`, sign-in) and [`application.properties`](../../apps/api/src/main/resources/application.properties) (connection pool). The other tables, backups and the pipeline's migration step are not built yet.

## Auth and email
- **Auth0 Free**, with a database connection (email + password, verified email required) and a Google connection. Set up by hand from the [runbook](../runbook.md#auth0).
- **One tenant for both environments**, separated by application and API: staging and production each have their own web application and their own API with its own audience, so the production API rejects a staging token. Users, connections and Actions are shared. *Why:* Auth0 Free includes one tenant.
- **Known limitation, no account linking:** signing in with email + password and with Google creates two separate Offerlens users, even with the same email. Auth0 Free doesn't offer linking, and avoiding this costs nothing with one user. Linking in the API is [deferred](#deferred-to-later-versions).
- **Google sign-in is open to any Google account.** The OAuth client's "Testing" status doesn't limit it, because apps that request only basic scopes are exempt from the test-user list. Limiting sign-up would have to happen in Auth0 or the API.
- The [web app](#web-app) runs the sign-in flow. The API is an OAuth2 resource server: it validates the JWT's issuer, audience and signature (via Auth0's JWKS), then maps `auth_subject` to `users.id` ([`users`](#users)).
- 2FA would need a paid Auth0 plan or a provider switch (e.g. WorkOS).
- **Why Auth0:** the best-documented managed provider, and its free tier covers v0. Auth is where a managed provider beats hand-rolling, and standard OIDC keeps a later switch mostly configuration.

**Email:** v0 uses Auth0's **built-in email provider** for its system emails (verification, password reset). Known limitations, accepted for v0:
- not supported for production use;
- about 10 emails a minute, with the excess silently dropped;
- no custom templates;
- bounces can block sending;
- weaker deliverability.

Switch to Resend with our own domain (configuration only, no code change) when any of these happens: an email fails to arrive; anyone else uses the app; branded templates are wanted; the app needs its own emails.

Implemented in: — (not yet)

## Paste-to-parse
- **Provider:** Groq Free, through its OpenAI-compatible endpoint with `response_format: json_schema` and `strict: true`.
- **Interface:** `PostingParser.parse(rawText) → ParsedPosting { title, company, location?, workArrangement? }`, with two implementations:
  - `GroqPostingParser`: a hand-built Spring `RestClient` call;
  - `FixturePostingParser`: canned responses for tests and CI, so no test calls a live LLM.
- **Fields:** title, company, location and work arrangement only.
- **Model:** a strict-mode-capable model (e.g. `openai/gpt-oss-20b` or `-120b`), chosen in P2 by trying real postings by hand. The model ID lives in config.
- **Validation (Java):** title and company must be non-empty; location is normalised. A schema or validation failure counts as a failed attempt.
- **Privacy:** Groq zero-data-retention is on. Only posting text is ever sent: never resumes, emails or profile data.
- **Limits:** a per-user daily parse limit (e.g. 20 a day). Pasted text is at most **20,000 characters**, enforced in the UI and API (a config value).
- **Flow (synchronous in v0):**
  1. Save the draft (short transaction).
  2. Call Groq outside any transaction, with at most one quick in-request retry. "Parsing…" is only a spinner on the requesting page.
  3. Write the parsed fields into the draft (short transaction).

  On failure the draft stays without parsed fields, and the reason is returned in the response, not stored.
- **Why Groq:** it doesn't train on inputs, its free limits are far above our needs, and strict JSON output cuts parse failures. The OpenAI-compatible API makes a switch a base-URL and model change behind the same interface.

Implemented in: — (not yet)

## File storage
- **Backblaze B2** (region US West) buckets:
  - `offerlens-files-staging` and `offerlens-files-prod`: private; object keys `users/{userId}/resume/{uuid}.pdf`.
  - `offerlens-backups`: CI writes to it with write-only credentials; lifecycle rules apply the [backup retention](#hosting-and-backups).
- **Upload:** multipart through the API, which checks the type (PDF only in v0), the size (≤ 5 MB) and ownership, then writes with the AWS SDK for Java v2 (endpoint override). Versions after 2.29.52 send checksum headers that B2's guide says it doesn't accept, so set the SDK to send checksums only when required (or pin the version). The key is recorded on the resume's row.
- **View:** a presigned GET URL valid for about 5 minutes, issued after ownership checks.
- **Objects are immutable** and keys are never reused. Deleting a resume keeps its object.
- **Limits:** no payment method is on file, which fixes every daily cap at $0: 10 GB stored, 1 GB of downloads a day and 2,500 Class B calls a day. At a cap, requests fail instead of costing money.
- **Why B2:** sign-up without a card, hard daily caps, S3 compatibility (standard SDK, presigned URLs, lifecycle rules), and a different provider from Neon, so backups survive a Neon problem. Cloudflare R2 was the first choice, but enabling it goes through a checkout and it has only usage alerts, no hard limit.

Implemented in: — (not yet)

## Hosting and environments
- **Google Cloud Run** in `us-west1` hosts both apps:

  | Environment | Cloud Run services | Deployed on |
  |---|---|---|
  | staging | `offerlens-web-staging`, `offerlens-api-staging` | every merge to `main` |
  | production | `offerlens-web-prod`, `offerlens-api-prod` | tag `v*` |

  Each environment has its own Neon project, Auth0 application and API (in [one shared tenant](#auth-and-email)), and B2 files bucket.
- **Scaling and billing:** no `min-instances` anywhere (an always-on instance exceeds the free tier). The web services use request-based billing. The API's billing mode is decided in P2: request-based works because parsing is synchronous; instance-based would only be needed if the parse queue returns.
- **Cold starts:** Spring CDS and Cloud Run startup CPU boost; a GraalVM native image later.
- **No custom domain** in v0: the apps use `*.run.app` URLs. The BFF calls the API server-to-server, so there are no cross-site cookie issues.
- **Google Cloud billing:** on the Free Trial until 2027-03-26, so nothing can be charged. To keep Offerlens running, upgrade to a paid account before then; the always-free tier continues after the upgrade.
- **Two budgets**, set by hand (settings in the [runbook](../runbook.md#budgets)): a **$1 monthly alert** that shows real spend early, and a **spend cap of 40 a month on Cloud Run** (billing-account currency) that pauses it. The cap covers all four services and counts gross list-price cost, before the free tier, so it sits far above normal usage: it's a disaster stop, not a budget.
- **Verify in P2:** Artifact Registry's free 0.5 GB against image sizes (with cleanup policies), and how long idle instances stay up.
- **Why Cloud Run:** one platform and one deploy mechanism (a container image) for both apps, with scale to zero. The JVM API doesn't fit the 512 MB free tiers of simpler hosts.
- **Why not AWS:** App Runner, its closest match to Cloud Run, closed to new customers on 2026-04-30. ECS/Fargate has no always-free compute. Lambda's always-free allowance would work, but Spring and Next.js need adapters there, so the apps would stop being plain containers. New accounts get a credit-based Free Plan that ends after 6 months or when the credits run out. The owner also already gets AWS experience elsewhere, so Google Cloud adds more learning. (Neon itself runs on AWS.)

Implemented in: — (not yet)

## CI/CD and infrastructure
- **GitHub Actions** workflows:

  | Workflow | Runs on | Does |
  |---|---|---|
  | `web.yml` | Every PR; skips the work when no web file changed | Lint, type-check, build |
  | `api.yml` | Every PR; skips the work when no API file changed | Format check, compile, unit + integration tests |
  | `contract.yml` | PRs | The [contract checks](#api-and-contract) |
  | `deploy-staging.yml` | Merge to `main` | Build images tagged with the git SHA → push → Flyway migrate → deploy API → deploy web → [smoke test](#observability) |
  | `deploy-prod.yml` | Tag `v*` | The **same image digests**, an approval gate on the `production` environment, then the same steps |
  | `backup.yml` | Nightly and monthly | The nightly backup and the monthly restore test ([backups](#hosting-and-backups)) |
  | `infra.yml` | PRs and `main` | Terraform plan on PRs, apply on `main` |

- **Keyless deploys** through Workload Identity Federation: no stored service-account keys.
- **Secrets:** deploy-time secrets in GitHub Environments (`staging`, `production`); runtime secrets in Secret Manager as one JSON bundle per service per environment, which stays within the 6 free secret versions.
- **Rollback:** shift Cloud Run traffic to the previous revision. Migrations are forward-only.
- **Images:** small (JRE-only or distroless for the API, Next.js standalone for web), with cleanup policies.
- **Terraform**, minimal: Google Cloud (Cloud Run, Artifact Registry, Secret Manager, Workload Identity, IAM) and the B2 buckets with their lifecycle rules. State lives in B2, provided its state locking works with Terraform ([open item](#open-items)). The Neon, Auth0 and Backblaze accounts and the Google Cloud project, billing, budgets and OAuth client are set up by hand from the [runbook](../runbook.md).
- **Required checks:** each PR workflow ends with an always-running summary job (`web-ok`, `api-ok`) that passes when its jobs succeeded or were skipped. Branch protection on `main` requires those two, so a PR that touches only one app, or only docs, can still merge.
- **Why:** building once and promoting means production runs exactly what staging tested, and keyless auth removes the most common CI credential leak.

Implemented in: `.github/workflows/web.yml` and `api.yml` (PR checks; how they work: `.github/workflows/README.md`). The other workflows are not built yet.

## Observability
- **Platform built-ins only:** Cloud Logging, Cloud Run metrics, Error Reporting with new-error emails, the providers' dashboards (Neon, Auth0, Groq, Backblaze), and GitHub workflow-failure emails.
- No monitoring SDKs, no Actuator, no request IDs, no JSON logs, and no Cloud Monitoring alert policies (they're billed per condition).
- **Nothing pings the API or database on a schedule:** it would keep Neon and Cloud Run awake.
- **Smoke test** after each deploy:
  - the web sign-in page returns 200;
  - the API's OpenAPI spec endpoint returns 200;
  - one authenticated call against staging touches the database, using a fictional Auth0 test user.
- **Known gaps**, closed later in this order: JSON logs → request IDs → Sentry → health endpoints.

Implemented in: — (not yet)

## Testing
**API, on every PR:**
- **Unit:** JUnit 6 (the version Spring Boot manages) and AssertJ, for logic such as current-stage derivation, "no update · N days" and parse validation.
- **Integration:** Testcontainers with Postgres 18 (the version Neon runs; migrated by Flyway) and MinIO, never Neon or real B2. Covers every repository query, row-level security, the timeline query and migrations from scratch.
- **API slice and security:** MockMvc with Spring Security test JWTs, covering validation, Problem Details, auth required and the **cross-user suite**: user B using A's IDs gets 404 and A's data is unchanged. A route-listing check makes sure new endpoints can't be missed.
- **Contract checks** ([API and contract](#api-and-contract)).

**Shared test database:** all test classes share one Postgres container with the same two roles as Neon, created before Flyway runs. Migrations run as `offerlens_owner`; the application and the isolation tests connect as `offerlens_app`. `./gradlew bootTestRun` uses the same setup to run the API locally.

**Database-level isolation tests** connect as `offerlens_app`, created without `BYPASSRLS`; as the owner they would pass or fail for the wrong reason:
- user B sees and changes none of A's rows;
- with no user set, queries return zero rows;
- every table has row-level security enabled, forced and a policy, unless it is on a short list of global tables. The check reads the database catalog, so a new table can't be forgotten.

**File storage on staging:** MinIO accepts the checksum headers that B2 may reject, so uploads and presigned downloads are also checked by hand on staging, against real B2, when file storage is built and after AWS SDK upgrades.

**Web PRs** run lint, type-check and build only.

**Rules:** every repository method has an integration test; every endpoint that takes an ID is in the cross-user suite; every bug fix starts with a failing test; no coverage gate. Prefer real dependencies (containers) over mocks; mock only third parties.

**Success criterion 4** is checked by hand in P4 on staging, and the result is recorded in the README.

**Schema draft validation (2026-12-02):** [`schema.sql`](schema.sql) passed 20/20 checks on PostgreSQL 16, run as `offerlens_app`. What it verified is the integration-test checklist for P2 and P3 (the `users` items are now covered by tests):
- sign-in creates a user from the Auth0 subject alone; an unchanged email refresh writes nothing;
- the dashboard query returns draft states, current stage, applied date and "no update";
- a same-date reorder swaps positions (deferred unique constraint), and two events can't share a date and position;
- one query returns every application's ordered timeline, and the timeline query uses the `(application_id, occurred_on, day_position)` index;
- user B can't see, update or delete user A's rows, insert rows as A, or attach an event to A's application; with no user set, every table returns zero rows without an error;
- a draft can't be confirmed without title and company; an application can't point at another user's resume; unknown event types are rejected;
- one default resume per user; resume file columns can't change; resumes can't be hard-deleted; a deleted resume can't stay default, and soft delete clears it;
- `event_types` is read-only, and `users.id` / `auth_subject` can't change, for the app role;
- the `updated_at` trigger fires; deleting an application deletes its events.

Implemented in: [`apps/api/src/test`](../../apps/api/src/test/java/com/offerlens/api) (shared test database, migration, app role, row-level security, `users` and sign-in tests). MockMvc, the cross-user API suite, MinIO and the contract checks are not built yet.

## Deferred to later versions
Not in v0:
- **Product:** insights dashboard; URL capture and fetching; resume parsing and fit analysis; email-driven status updates (they add `origin` to events); browser extension; data export; account deletion; archiving applications; application deadline; application-level notes; season preference; a companies table; source, referral, level and track fields; event occurrence dates and upcoming events; editing the display name; landing page.
- **Resumes:** DOCX uploads; a per-user resume limit with file purge. Account deletion and the resume limit must also delete the user's B2 objects.
- **Platform:** 2FA; account linking in the API (one user with several sign-in identities, matched by verified email, e.g. a `user_identities` table); mobile and responsive layouts; a custom domain and Resend email ([switch triggers](#auth-and-email)); JSON logs, request IDs, Sentry and health endpoints ([order](#observability)).
- **Testing:** Playwright E2E, web component tests, Groq adapter tests and a live LLM eval.
- **Background parse queue** (designed, not built), for moving parsing off the request:
  - a `parse_jobs` table, one row per draft, private like the other tables;
  - an `available_at` column serves as both lease and backoff: the time a job can next be claimed;
  - "retry parse" resets the same row, and the row is deleted when the draft is confirmed;
  - due jobs are swept on incoming requests; there is no polling worker, which would keep Neon awake;
  - the API then needs instance-based billing ([Hosting](#hosting-and-environments)).

## Open items
| ID | Item |
|---|---|
| P2 | Decide the API's Cloud Run billing mode; choose the Groq model; confirm on the deployed API that Neon scales to zero (the pool settings are in place) and that Flyway's startup `validate` works through Neon's pooler (it sends a `SET ROLE`); check Artifact Registry size and idle instance lifetime; confirm that B2 supports Terraform's state locking, before the state bucket is created; check which error B2 returns at a cap; confirm springdoc and other tools Spring Boot doesn't manage against Spring Boot 4.2 as they're added (Spring Boot 4.2.0, Gradle 9.9.3 and Java 25 were confirmed at the API scaffold). |

## Revisions
- 2026-12-07: Created from ADR-001…016 and the schema v1 design, which it replaces.
- 2026-12-09: API scaffolded (SCRUM-30) on Spring Boot 4.2.0, Gradle 9.9.3 and Java 25. Java formatter chosen: google-java-format through Spotless, so `.editorconfig` now uses 2 spaces for Java. Unit tests use JUnit 6, which Spring Boot 4 manages, instead of JUnit 5.
- 2026-12-14: Web app scaffolded (SCRUM-31) in a pnpm 12 workspace on Node 26, with Next.js 16.5 and shadcn/ui on Radix. Lint is Biome, not ESLint; no web formatter for now. TypeScript stays on 6.0, not 7: 7.0 has no compiler API, which Next.js's error reporting and tools such as `openapi-typescript` use.
- 2026-12-19: PR checks built (SCRUM-32). `web.yml` and `api.yml` run on every PR instead of being path-filtered, skip their work when the app didn't change, and report through the required `web-ok` and `api-ok` checks. The API image build moved from `api.yml` to the staging deploy, where the images are built anyway. Dependabot version updates added.
- 2026-12-25: Accounts set up by hand and recorded in the new [runbook](../runbook.md) (SCRUM-34).
- 2026-12-25: One Auth0 tenant for both environments, separated by application and API audience, instead of a tenant each: Auth0 Free includes one.
- 2026-12-25: No account linking in v0: Auth0 Free doesn't offer it, so email and Google sign-ins create separate users. Linking in the API added to Deferred.
- 2026-12-25: Google Cloud stays on the Free Trial until March 2027, then needs an upgrade to a paid account.
- 2026-12-25: Budgets are set by hand, not by Terraform, and a Cloud Run spend cap joins the $1 alert.
- 2026-12-25: Recorded why not AWS for hosting.
- 2026-12-25: Backblaze B2 replaces Cloudflare R2 for resumes and backups: no card needed and hard daily caps. Added the SDK checksum setting and a storage check on staging.
- 2026-12-25: `offerlens_app` must be created with SQL, because Neon's console roles bypass row-level security.
- 2026-12-25: Neon runs Postgres 18, so tests use a Postgres 18 container; isolation tests connect as `offerlens_app`.
- 2026-12-25: Recorded that Google sign-in is open to any Google account, whatever the OAuth client's "Testing" status.
- 2026-12-30: First migration and tenant isolation built (SCRUM-36): shared helpers, `users`, the transaction helpers, sign-in and their tests. `schema.sql` now holds only what has no migration yet.
- 2026-12-30: Postgres generates the UUIDv7 keys, not Java: Postgres 18 has `uuidv7()` built in, and Java 25 has no equivalent.
- 2026-12-30: The API checks the schema at startup with Flyway's `validate`, as the app role with read-only access to the history table.
- 2026-12-30: Sign-in methods take the Auth0 subject instead of a `UserId`, the one exception to app-level scoping. Sign-in handles two simultaneous first sign-ins, which the drafted query didn't.
- 2026-12-30: The API runs locally with `./gradlew bootTestRun` on a throwaway Postgres container; the full local setup is SCRUM-40.
