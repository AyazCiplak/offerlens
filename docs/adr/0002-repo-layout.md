# ADR-002: Repo layout — one monorepo, native tools

- **Status:** Accepted
- **Date:** 2026-11-29
- **Deciders:** owner
- **Context:** project planning, decision A2 (full discussion kept in the planning notes)
- **Depends on:** ADR-001 (Next.js + Spring Boot API + Postgres)

## Context
ADR-001 gives two apps on two toolchains (pnpm/Node and Gradle/JVM) joined by an API contract. The project has one developer, building with Claude Code.

## Options considered
1. **Monorepo with native tools** (pnpm workspaces + Gradle) and path-filtered CI.
2. **Monorepo + a build orchestrator** (Nx or Turborepo).
3. **Separate repos** for web, API and infra.

## Decision
**Option 1.** One GitHub repository:
```
apps/web              Next.js (pnpm)
apps/api              Spring Boot (Gradle, Kotlin DSL)
packages/api-client   TS client generated from the OpenAPI spec
infra/                IaC and deploy config
docs/adr/             ADRs
CLAUDE.md, README.md
```

## Rationale
- A contract change (API → spec → generated client → UI) lands in one PR and is tested together before merge.
- No client package to publish or version in a registry.
- Claude Code sees the whole system and one `CLAUDE.md`.
- CI config, secrets, dependency updates, docs and history all live in one place, and one clone helps the under-10-minute setup (criterion 7).
- An orchestrator mostly pays off with many packages. Separate repos pay off with separate teams, access rules or release schedules. Neither applies here.

## Consequences
- Setup docs and CI must handle two toolchains.
- CI must filter by changed paths so a web-only change doesn't build the API, and the reverse. Separate per-app workflows and independent deploys are still possible (ADR-014).
- When a contract change spans both apps, the API deploys first and stays backward compatible.
- Revisit and add Nx if build times become a problem.
