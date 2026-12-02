# Offerlens

**Your job search, as data.** A personal job-application tracker that keeps a complete, structured history of every application, so patterns in your search can be analysed honestly over time.

> **Status: in development.** Architecture and data model are decided (see [`docs/adr`](docs/adr) and [`docs/schema`](docs/schema)). The walking skeleton (repo setup, CI/CD, auth, first migration, staging deploy) is next.

---

## Why
Keeping a spreadsheet of applications goes stale fast, and rejections or silence don't tell you what's working. Offerlens aims to fix both:
- **Less manual entry:** paste a job posting and an LLM extracts the details; you review and confirm.
- **An honest record:** progress is stored as an **event log** (applied → OA → interviews → offer/rejection), never as a single overwritten status, so the full history is always available for analysis.
- **Honest insights (after v0):** statistics shown with sample sizes and uncertainty, never fake precision.

## v0 scope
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
  API -->|resumes, presigned URLs| R2[(Cloudflare R2)]
  API -->|posting text only| G[Groq LLM]
  GH[GitHub Actions] -->|build once, promote| API
  GH --> W
  GH -->|Flyway migrations| PG
  GH -->|nightly pg_dump| R2
```

| Layer | Choice | Decision |
|---|---|---|
| Frontend | Next.js (App Router) + TypeScript + Tailwind + shadcn/ui, as a thin UI + backend-for-frontend | [ADR-003](docs/adr/0003-frontend-framework.md) |
| API | Spring Boot (Java), code-first OpenAPI with a generated TypeScript client | [ADR-001](docs/adr/0001-backend-architecture.md), [ADR-004](docs/adr/0004-api-contract.md) |
| Database | PostgreSQL on Neon; Flyway migrations; Spring `JdbcClient` | [ADR-005](docs/adr/0005-database-hosting.md), [ADR-006](docs/adr/0006-migrations-data-access.md) |
| Tenant isolation | App-level scoping **and** Postgres row-level security | [ADR-007](docs/adr/0007-tenant-isolation.md) |
| Auth | Auth0 (OIDC), own `users` table | [ADR-008](docs/adr/0008-auth-provider.md), [ADR-009](docs/adr/0009-email-sending.md) |
| LLM | Groq, behind a `PostingParser` interface; never trained on inputs | [ADR-011](docs/adr/0011-llm-provider.md) |
| Files | Cloudflare R2 (resumes, backups) | [ADR-012](docs/adr/0012-file-storage.md) |
| Hosting | Google Cloud Run (staging + production) | [ADR-013](docs/adr/0013-hosting-environments.md) |
| CI/CD | GitHub Actions, keyless deploys, build once and promote, minimal Terraform | [ADR-014](docs/adr/0014-ci-cd.md) |
| Observability / testing | Platform built-ins; Testcontainers integration tests incl. a cross-user isolation suite | [ADR-015](docs/adr/0015-observability.md), [ADR-016](docs/adr/0016-testing-strategy.md) |

## Repository layout
```
apps/web/              Next.js app (UI + BFF)
apps/api/              Spring Boot API (incl. Flyway migrations)
packages/api-client/   TypeScript client generated from the OpenAPI spec
infra/                 Terraform (Google Cloud, Cloudflare R2)
docs/adr/              Architecture decision records
docs/schema/           Schema v1 design, SQL draft, key queries and test run
.github/workflows/     CI/CD pipelines
```

## Data model (v1, draft)
Five tables: `users`, `resumes`, `applications` (including drafts), `event_types` (lookup) and `application_events` (the event log). Current stage, applied date and "no update" are **derived from events at read time**, never stored. Every private row is protected by row-level security. Details: [`docs/schema`](docs/schema).

## Getting started
Local setup instructions arrive with the walking skeleton (target: running locally in under 10 minutes).

## Roadmap (after v0)
1. Insights dashboard: funnel, response timing, stage drop-off, with sample sizes
2. URL capture: paste a link, fetch and extract the posting
3. Response rate by resume
4. Resume parsing and explainable fit analysis
5. Email-driven status updates
