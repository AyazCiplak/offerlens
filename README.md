# Offerlens

**Your job search, as data.** A personal job-application tracker that keeps a complete, structured history of every application, so patterns in your search can be analysed honestly over time.

> **Status: in development.** Architecture and data model are decided (see the [v0 design document](docs/v0/design.md)). The walking skeleton (repo setup, CI/CD, auth, first migration, staging deploy) is in progress.

---

## Why
Keeping a spreadsheet of applications goes stale fast, and rejections or silence don't tell you what's working. Offerlens aims to fix both:
- **Less manual entry:** paste a job posting and an LLM extracts the details; you review and confirm.
- **An honest record:** progress is stored as an **event log** (applied → OA → interviews → offer/rejection), never as a single overwritten status, so the full history is always available for analysis.
- **Honest insights (after v0):** statistics shown with sample sizes and uncertainty, never fake precision.

## v0 scope
A summary; the full scope and success criteria are in [the design document](docs/v0/design.md#v0-scope).
- Sign in with email + password (verified) or Google
- Preferences (target levels, locations) and **multiple resumes** with a default
- Applications: paste a posting (parsed by an LLM into a reviewable **draft**) or add manually; dashboard with current stage and a "no update · N days" indicator
- Per-application **timeline** of events, editable and reorderable within a day
- CI/CD from day one; deploys to staging and production only through the pipeline
- Runs at **$0/month** on free tiers

Desktop web only. Insights dashboard, URL capture and more are on the roadmap after v0.

## Architecture
```mermaid
flowchart LR
  B[Browser] -->|session cookie| W[Next.js BFF<br/>Cloud Run]
  W -->|OIDC sign-in| A0[Auth0]
  W -->|typed client, JWT| API[Spring Boot API<br/>Cloud Run]
  API -->|JWT validation| A0
  API -->|SQL + row-level security| PG[(Postgres<br/>Neon)]
  API -->|resumes, presigned URLs| B2[(Backblaze B2)]
  API -->|posting text only| G[Groq LLM]
  GH[GitHub Actions] -->|build once, promote| API
  GH --> W
  GH -->|Flyway migrations| PG
  GH -->|nightly pg_dump| B2
```

| Layer | Choice | Design |
|---|---|---|
| Frontend | Next.js (App Router) + TypeScript + Tailwind + shadcn/ui, as a thin UI + backend-for-frontend | [Web app](docs/v0/design.md#web-app) |
| API | Spring Boot (Java), code-first OpenAPI with a generated TypeScript client | [API and contract](docs/v0/design.md#api-and-contract) |
| Database | PostgreSQL on Neon; Flyway migrations; Spring `JdbcClient` | [Data](docs/v0/design.md#data) |
| Tenant isolation | App-level scoping **and** Postgres row-level security | [Tenant isolation](docs/v0/design.md#tenant-isolation) |
| Auth | Auth0 (OIDC), own `users` table | [Auth and email](docs/v0/design.md#auth-and-email) |
| LLM | Groq, behind a `PostingParser` interface; never trained on inputs | [Paste-to-parse](docs/v0/design.md#paste-to-parse) |
| Files | Backblaze B2 (resumes, backups) | [File storage](docs/v0/design.md#file-storage) |
| Hosting | Google Cloud Run (staging + production) | [Hosting and environments](docs/v0/design.md#hosting-and-environments) |
| CI/CD | GitHub Actions, keyless deploys, build once and promote, minimal Terraform | [CI/CD and infrastructure](docs/v0/design.md#cicd-and-infrastructure) |
| Observability / testing | Platform built-ins; Testcontainers integration tests incl. a cross-user isolation suite | [Observability](docs/v0/design.md#observability), [Testing](docs/v0/design.md#testing) |

## Repository layout
```
apps/web/              Next.js app (UI + BFF)
apps/api/              Spring Boot API (incl. Flyway migrations)
packages/api-client/   TypeScript client generated from the OpenAPI spec
infra/                 Terraform (Google Cloud, Backblaze B2)
docs/runbook.md        Accounts set up by hand and how to recreate them
docs/v0/               v0 design document and schema draft
.github/workflows/     CI/CD pipelines
```

## Data model (v0, draft)
Five tables: `users`, `resumes`, `applications` (including drafts), `event_types` (lookup) and `application_events` (the event log). Current stage, applied date and "no update" are **derived from events at read time**, never stored. Every private row is protected by row-level security. Details: [Data model](docs/v0/design.md#data-model), the [migrations](apps/api/src/main/resources/db/migration) (`users` so far) and the SQL draft for the rest, [`docs/v0/schema.sql`](docs/v0/schema.sql).

## Getting started
Local setup instructions arrive with the walking skeleton (target: running locally in under 10 minutes).

## Roadmap (after v0)
1. Insights dashboard: funnel, response timing, stage drop-off, with sample sizes
2. URL capture: paste a link, fetch and extract the posting
3. Response rate by resume
4. Resume parsing and explainable fit analysis
5. Email-driven status updates

Everything else deferred from v0 is listed in [the design document](docs/v0/design.md#deferred-to-later-versions).
