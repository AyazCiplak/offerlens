# CLAUDE.md — Offerlens

Instructions for Claude Code in this repository. Keep this file short and current: when a rule changes, update it in the same PR.

## What this is
Offerlens is a personal job-application tracker for software engineers. Applications and their progress are stored as an **event log**, so the full history can be analysed later. It's a learning and end-to-end delivery project: visible, hand-built layers are preferred over services that hide them.

**Status:** planning done; the walking skeleton (P2) is next. `apps/*`, `packages/*` and `infra/` are placeholders until scaffolded.

## Read before changing anything
| Topic | Source of truth |
|---|---|
| Architecture decisions | `docs/adr/` (ADR-001 … ADR-016; how they change: `docs/adr/README.md`) |
| Database design | `docs/schema/schema-v1-decisions.md`, `docs/schema/schema-v1.sql` |
| Key SQL queries | `docs/schema/schema-v1-queries.sql` |

**One source of truth per fact.** Each fact lives in one place (the table above says where); other docs link to it instead of restating it. Short summaries (in this file, the README, ADR context) must name their source, and the source wins. When two places disagree, fix the copy or replace it with a link.

If a task would contradict an ADR or the schema decisions, **stop and say so** instead of working around it. Architectural changes need a new or updated ADR in the same PR:
- **A detail is stale, the decision stands:** edit the ADR in place and add a dated line under `## Revisions` at the bottom.
- **The decision changes:** write a new ADR; mark the old one `Superseded by ADR-0xx` and leave its body as written.
- **The decision is postponed:** set its status to `Deferred`, with one line of why.
- **Editorial only** (typo, link, cross-reference): edit in place; no revision line needed.
- ADRs link to `docs/schema/` for data-model details instead of repeating them.

## Layout
```
apps/web/             Next.js (App Router) + TypeScript + Tailwind + shadcn/ui — UI + BFF only
apps/api/             Spring Boot (Java, Gradle Kotlin DSL) — all business logic and data access
packages/api-client/  Generated TS types + client from the API's OpenAPI spec (never hand-edit)
infra/                Terraform: Google Cloud + Cloudflare R2
docs/                 ADRs and schema
```

## Commands
To be filled in during P2 as each part is scaffolded. Keep this section accurate.
```
# web:  pnpm install · pnpm lint · pnpm typecheck · pnpm test · pnpm build
# api:  ./gradlew check (unit + integration tests, needs Docker) · ./gradlew bootRun
# contract: regenerate openapi.json + api-client; CI fails on any diff
```

## Architecture rules
- **apps/web has no business logic and never touches the database.** It renders pages, holds the session (httpOnly cookie, Auth0 via OIDC), and calls the API only through `packages/api-client`.
- **apps/api owns all logic and data.** Data access uses Spring `JdbcClient`; SQL lives only in repository classes (Java text blocks), mapped to Java records. No JPA/Hibernate.
- **Tenant isolation is enforced twice (ADR-007):**
  - Every repository method on a private table takes a `UserId` and filters by `user_id` explicitly.
  - Every request's database work runs in a transaction that starts with `SELECT set_config('app.user_id', ?, true)` (one shared helper). Postgres row-level security does the rest.
  - The API connects as `offerlens_app`, never as the table owner.
- **Migrations (ADR-006):** Flyway files in `apps/api/src/main/resources/db/migration`, named `V<n>__<description>.sql`. **Never edit a migration that has been merged**; fix forward with a new one. Breaking changes go expand → migrate → contract. Migrations run in the pipeline, not on app startup.
- **The event log is the source of truth.** No status column. Current stage, applied date and "no update · N days" are derived at read time, never stored.
- **Schema conventions:** UUIDv7 primary keys generated in Java; child private tables repeat `user_id` with a composite foreign key to their parent; `updated_at` is set by the shared trigger (never by app code); applications and events are hard-deleted; resumes are immutable and soft-deleted.
- **Dates:** "today" means the user's local date sent by the client, never the server's UTC date.
- **API contract (ADR-004):** code-first OpenAPI (springdoc); `/api/v1`; additive changes only; errors as RFC 9457 Problem Details. Commit the regenerated `openapi.json` and client with the change.
- **LLM (ADR-011):** only pasted posting text goes to the LLM, through the `PostingParser` interface. Never send resumes, emails or profile data. Tests use `FixturePostingParser`; no live LLM calls in tests or CI.

## Testing rules (ADR-016)
- Every repository method has an integration test against a real Postgres (Testcontainers, migrated by Flyway).
- Every endpoint that takes an ID is in the cross-user suite: user B using user A's IDs gets 404 and A's data is unchanged.
- Every bug fix starts with a failing test.
- No coverage-percentage gate. Prefer real dependencies (containers) over mocks; mock only third parties.

## Security and privacy (this repo is public)
- **Never commit secrets:** no keys, tokens, passwords or connection strings. Config comes from environment variables / Secret Manager; `.env*` files are gitignored (only `.env.example` with placeholders).
- **Never log** posting text, resume content, tokens or email addresses. Log user IDs (UUIDs) only.
- No personal data in code, fixtures, docs or commit messages. Test data uses fictional people.

## Cost: v0 runs at $0/month
Don't add paid services, `min-instances`, or anything that pings the API or database on a schedule (it keeps Neon and Cloud Run awake; ADR-015). Ask before adding any new external service or dependency.

## Git workflow
- **Branches:** `<type>/SCRUM-<n>-<short-description>` when the work has a Jira story (e.g. `feat/SCRUM-31-api-scaffold`), otherwise `<type>/<short-description>` (e.g. `docs/adr-amendments`).
- **Commits:** Conventional Commits with a scope: `feat(api): …`, `fix(web): …`, `docs: …`, `ci: …`, `chore: …`, `test(api): …`, `refactor(…)`, `build(…)`. Breaking changes use `!`.
- **Small, focused PRs:** one coherent change per PR. Story work carries its SCRUM key in the title; misc changes (doc amendments, fixes, cleanups) don't need a Jira story. Don't bundle unrelated changes. `main` deploys to staging; tags `v*` deploy to production. Deploys happen only through the pipeline.

## Scope
Build only what's in v0. Not in v0 (roadmap): insights dashboard, URL fetching, resume parsing, fit analysis, email-driven updates, background job queue (`parse_jobs`, designed in ADR-010), account deletion, application archive/deadline/notes, companies table, 2FA, mobile layouts. If a request touches these, flag it rather than building it.

## Working style
- Never edit, commit or push without the owner's explicit confirmation of that specific change; agreeing with a plan is not approval to apply it.
- Explain the plan before large changes; keep diffs focused on the task.
- When unsure about a product or design decision, ask rather than guess.
- Prefer readable, explicit code over clever abstractions; this codebase is also a learning project.
