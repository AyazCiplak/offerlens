# Architecture decision records

Each file records one decision: context, options considered, the decision and its consequences.

## How ADRs change
| Kind of change | How |
|---|---|
| A fact or detail is stale, but the decision stands | Edit in place, and add a dated line under `## Revisions` at the bottom of the file |
| The decision is reversed or replaced | Write a new ADR. The old one's status becomes `Superseded by ADR-0xx`; its body stays as written |
| The decision is postponed | Set the status to `Deferred`, with one line of why |
| Editorial only (typo, link, cross-reference) | Edit in place; no revision line needed |

ADRs link to [`docs/schema`](../schema) for data-model details instead of repeating them, so they don't go stale when the schema changes.

**Status values:** Accepted · Accepted (time-boxed to v0) · Deferred · Superseded by ADR-0xx.

## Index

| ADR | Decision | Status |
|---|---|---|
| [ADR-001](0001-backend-architecture.md) | Backend architecture — Next.js frontend + Spring Boot API + Postgres | Accepted |
| [ADR-002](0002-repo-layout.md) | Repo layout — one monorepo, native tools | Accepted |
| [ADR-003](0003-frontend-framework.md) | Frontend framework — Next.js (App Router) as a thin UI + BFF | Accepted |
| [ADR-004](0004-api-contract.md) | API contract — code-first OpenAPI with governance checks | Accepted |
| [ADR-005](0005-database-hosting.md) | Database hosting — Neon Free, with nightly exports | Accepted |
| [ADR-006](0006-migrations-data-access.md) | Migrations and data access — Flyway + Spring JdbcClient | Accepted |
| [ADR-007](0007-tenant-isolation.md) | Tenant isolation — app-level scoping + Postgres row-level security | Accepted |
| [ADR-008](0008-auth-provider.md) | Auth provider — Auth0 Free (OIDC) | Accepted |
| [ADR-009](0009-email-sending.md) | Email sending — Auth0 built-in email provider for v0 (known limitations) | Accepted |
| [ADR-010](0010-background-jobs.md) | Background jobs — Postgres jobs table, request-driven worker (no polling) | Deferred to after v0 |
| [ADR-011](0011-llm-provider.md) | LLM provider — Groq Free, behind a PostingParser interface | Accepted |
| [ADR-012](0012-file-storage.md) | File storage — Cloudflare R2 for resumes and database backups | Accepted |
| [ADR-013](0013-hosting-environments.md) | Hosting and environments — both apps on Google Cloud Run | Accepted |
| [ADR-014](0014-ci-cd.md) | CI/CD — GitHub Actions (public repo), build once and promote, minimal Terraform | Accepted |
| [ADR-015](0015-observability.md) | Observability — platform built-ins only for v0 | Accepted |
| [ADR-016](0016-testing-strategy.md) | Testing strategy — API-only automated tests for v0 | Accepted |
