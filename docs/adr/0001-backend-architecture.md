# ADR-001: Backend architecture — Next.js frontend + Spring Boot API + Postgres

- **Status:** Accepted
- **Date:** 2026-11-29
- **Deciders:** owner
- **Context:** project planning, decision A1 (full discussion kept in the planning notes)

## Context
Offerlens v0 needs auth, a CRUD API over an event log, tenant isolation at the data layer, background parsing jobs and an LLM provider interface. It has to run at $0/month with CI/CD from day one. The project is for learning and end-to-end delivery, and it favours visible, hand-built layers over services that hide them. The owner's strongest stack is Spring Boot.

## Options considered
- **A. Next.js + Supabase (backend-as-a-service):** fastest, but auth, API, isolation and storage would all come from the platform.
- **B. Next.js + Spring Boot API + Postgres:** a separate typed API in the owner's strongest stack.
- **C. Next.js + Node/TS API (Fastify/NestJS) + Postgres:** one language end to end, but a new framework on the core layer.
- **D. Any of the above + a Python worker:** only worth it once there is real ML.

## Decision
**B.** The frontend is Next.js (confirmed in ADR-003), with a separate Spring Boot API on a current Java LTS, backed by PostgreSQL.

## Rationale
- Delivery risk stays low on the hardest layer (event log, tenant isolation, jobs) because it's in a stack the owner can deliver in.
- The learning time goes to the layers my day-to-day work doesn't expose: Next.js/TypeScript, Postgres operations, cloud hosting, CI/CD and IaC.
- The API boundary is clear and visible, with a typed contract (OpenAPI → generated TS client, see ADR-004).
- A is rejected because it hides the layers the project exists to build. D is deferred to the roadmap.

## Consequences
- There are two languages and toolchains (TS/pnpm, Java/Gradle), so the repo layout (ADR-002) and contract tooling (ADR-004) must keep them in step.
- **Hosting:** a JVM API doesn't fit comfortably on 512 MB / 0.1 vCPU free instances (Render, Koyeb free). ADR-013's candidates were Google Cloud Run (scales to zero, cold starts) and an Oracle Cloud Always Free Arm VM (always on, self-managed).
- **Jobs:** on a scale-to-zero host, an in-process worker gets no CPU between requests. ADR-010 has to account for this.
- Auth (ADR-008) can be hand-built with Spring Security or delegated to a provider. Either way the API validates the identity.

## Sources (researched 2026-11-28)
- Render free tier: https://render.com/docs/free
- Koyeb free instance: https://www.koyeb.com/docs/faqs/pricing
- Cloud Run free tier: https://cloud.google.com/run/pricing
- Oracle Always Free: https://docs.oracle.com/iaas/Content/FreeTier/resourceref.htm

## Revisions
- 2026-12-07: The frontend choice is confirmed by ADR-003 (was "to be confirmed").
