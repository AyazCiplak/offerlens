# CLAUDE.md — Offerlens

Instructions for Claude Code in this repository. Keep this file short and current: when a rule changes, update it in the same PR.

## What this is
Offerlens is a personal job-application tracker for software engineers. Applications and their progress are stored as an **event log**, so the full history can be analysed later. It's a learning and end-to-end delivery project: visible, hand-built layers are preferred over services that hide them.

**Status:** walking skeleton (P2) in progress. `apps/api` and `apps/web` are scaffolded; `packages/*` and `infra/` are placeholders until scaffolded.

## Read before changing anything
| Topic | Source of truth |
|---|---|
| v0 scope, design decisions and why | [`docs/v0/design.md`](docs/v0/design.md) |
| Database schema and key queries | [`docs/v0/schema.sql`](docs/v0/schema.sql) until every v0 table exists as a Flyway migration; then the migrations |
| Accounts and settings made by hand (Google Cloud, Neon, Auth0, Backblaze) | [`docs/runbook.md`](docs/runbook.md) |

**One source of truth per fact.** Each fact lives in one place (the table above says where); other docs link to it instead of restating it. Short summaries (in this file, the README) must name their source, and the source wins. When two places disagree, fix the copy or replace it with a link.

If a task would contradict the design doc, **stop and say so** instead of working around it. Design changes go in the same PR as the work:
- Edit `docs/vN/design.md` in place and add a dated line under `## Revisions`.
- When code implements a section, shrink the section to its rules plus a pointer to the code (`Implemented in: …`).
- No ADRs. A new version's doc (`docs/v1/design.md`, …) covers only what that version changes.
- Delete `docs/v0/schema.sql` once all v0 tables exist as migrations.

## Layout
```
apps/web/             Next.js (App Router) + TypeScript + Tailwind + shadcn/ui — UI + BFF only
apps/api/             Spring Boot (Java, Gradle Kotlin DSL) — all business logic and data access
packages/api-client/  Generated TS types + client from the API's OpenAPI spec (never hand-edit)
infra/                Terraform: Google Cloud + Backblaze B2
docs/runbook.md       Accounts set up by hand: what exists and how to recreate it
docs/v0/              v0 design doc and schema draft (one folder per product version)
```

## Commands
To be filled in during P2 as each part is scaffolded. Keep this section accurate.
```
# web (from the repo root, needs Node 26 + pnpm): pnpm install · pnpm dev · pnpm lint (Biome, fails on warnings) · pnpm typecheck · pnpm build
# api (from apps/api, needs JDK 25): ./gradlew spotlessApply (format; run before check) · ./gradlew check (format check + tests) · ./gradlew bootRun
# contract: regenerate openapi.json + api-client; CI fails on any diff
# CI: every PR runs web.yml and api.yml (.github/workflows/README.md); web-ok and api-ok must pass
```
Next.js changes often between versions: check the version-matched docs in `apps/web/node_modules/next/dist/docs/` before relying on memory.

## Architecture rules
- **apps/web has no business logic and never touches the database.** It renders pages, holds the session (httpOnly cookie, Auth0 via OIDC), and calls the API only through `packages/api-client`.
- **apps/api owns all logic and data.** Data access uses Spring `JdbcClient`; SQL lives only in repository classes (Java text blocks), mapped to Java records. No JPA/Hibernate.
- **Tenant isolation is enforced twice** ([Tenant isolation](docs/v0/design.md#tenant-isolation)):
  - Every repository method on a private table takes a `UserId` and filters by `user_id` explicitly.
  - Every request's database work runs in a transaction that starts with `SELECT set_config('app.user_id', ?, true)` (one shared helper). Postgres row-level security does the rest.
  - The API connects as `offerlens_app`, never as the table owner.
- **Migrations** ([Migrations](docs/v0/design.md#migrations)): Flyway files in `apps/api/src/main/resources/db/migration`, named `V<n>__<description>.sql`. **Never edit a migration that has been merged**; fix forward with a new one. Breaking changes go expand → migrate → contract. Migrations run in the pipeline, not on app startup.
- **The event log is the source of truth.** No status column. Current stage, applied date and "no update · N days" are derived at read time, never stored.
- **Schema conventions:** UUIDv7 primary keys generated in Java; child private tables repeat `user_id` with a composite foreign key to their parent; `updated_at` is set by the shared trigger (never by app code); applications and events are hard-deleted; resumes are immutable and soft-deleted.
- **Dates:** "today" means the user's local date sent by the client, never the server's UTC date.
- **API contract** ([API and contract](docs/v0/design.md#api-and-contract)): code-first OpenAPI (springdoc); `/api/v1`; additive changes only; errors as RFC 9457 Problem Details. Commit the regenerated `openapi.json` and client with the change.
- **LLM** ([Paste-to-parse](docs/v0/design.md#paste-to-parse)): only pasted posting text goes to the LLM, through the `PostingParser` interface. Never send resumes, emails or profile data. Tests use `FixturePostingParser`; no live LLM calls in tests or CI.

## Testing rules ([Testing](docs/v0/design.md#testing))
- Every repository method has an integration test against a real Postgres (Testcontainers, migrated by Flyway).
- Every endpoint that takes an ID is in the cross-user suite: user B using user A's IDs gets 404 and A's data is unchanged.
- Every bug fix starts with a failing test.
- No coverage-percentage gate. Prefer real dependencies (containers) over mocks; mock only third parties.

## Security and privacy (this repo is public)
- **Never commit secrets:** no keys, tokens, passwords or connection strings. Config comes from environment variables / Secret Manager; `.env*` files are gitignored (only `.env.example` with placeholders).
- **Never log** posting text, resume content, tokens or email addresses. Log user IDs (UUIDs) only.
- No personal data in code, fixtures, docs or commit messages. Test data uses fictional people.

## Cost: v0 runs at $0/month
Don't add paid services, `min-instances`, or anything that pings the API or database on a schedule (it keeps Neon and Cloud Run awake; [Observability](docs/v0/design.md#observability)). Ask before adding any new external service or dependency.

## Sessions and commits
- **Local sessions** (on the owner's machine): edit freely and show diffs. **Commit and push only when the owner asks**; changes persist on the machine, so there's no need to commit every step. Group related edits into meaningful Conventional Commits.
- **Cloud sessions** (on a temporary machine): commit and push to the session's branch as work progresses; never push to `main` directly. The owner reviews everything in the pull request.
- **Cloud sessions are for code-only tasks and never handle credentials.** Anything touching Google Cloud, Terraform, Auth0, Neon, Backblaze or secrets runs in a local session.
- Either way, explain the plan before large changes.

## Git workflow
- **Branches:** `<type>/SCRUM-<n>-<short-description>` when the work has a Jira story (e.g. `feat/SCRUM-30-api-scaffold`), otherwise `<type>/<short-description>` (e.g. `docs/v0-design`).
- **Commits:** Conventional Commits with a scope: `feat(api): …`, `fix(web): …`, `docs: …`, `ci: …`, `chore: …`, `test(api): …`, `refactor(…)`, `build(…)`. Breaking changes use `!`. Documentation changes use `docs:`, not `fix:`.
- **Small, focused PRs:** one coherent change per PR. Story work carries its SCRUM key in the title; misc changes (doc amendments, fixes, cleanups) don't need a Jira story. Don't bundle unrelated changes. `main` deploys to staging; tags `v*` deploy to production. Deploys happen only through the pipeline.
- **Merging:** a merge commit or a rebase (the owner chooses). Each commit stays in history, so keep commits meaningful.

## Scope
Build only what's in v0. Not in v0 (full list: [Deferred to later versions](docs/v0/design.md#deferred-to-later-versions)): insights dashboard; URL capture and fetching; resume parsing and fit analysis; email-driven status updates; browser extension; data export; the background parse queue (`parse_jobs`); account deletion; application archive, deadline and notes; season preference; a companies table; source, referral, level and track fields; event occurrence dates and upcoming events; editing the display name; landing page; DOCX resumes and a per-user resume limit; 2FA; mobile and responsive layouts; a custom domain and Resend email; JSON logs, request IDs, Sentry and health endpoints; Playwright E2E, web component tests, Groq adapter tests and a live LLM eval. If a request touches these, flag it rather than building it.

## Jira tickets
- Tickets (`SCRUM-<n>`) are the owner's working notes, not a source of truth: the design doc and the code win, and a ticket can go stale.
- Don't let a ticket's wording block better work. When a finding contradicts the current ticket or a later one (a version, a tool choice, a step that's no longer needed or now missing), say so and propose the exact edit to each affected ticket. Update the tickets in Jira once the owner agrees.

## Working style
- Keep diffs focused on the task.
- When unsure about a product or design decision, ask rather than guess.
- Prefer readable, explicit code over clever abstractions; this codebase is also a learning project.
