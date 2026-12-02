# ADR-004: API contract — code-first OpenAPI with governance checks

- **Status:** Accepted
- **Date:** 2026-11-29
- **Deciders:** owner
- **Context:** project planning, decision A4 (full discussion kept in the planning notes)
- **Depends on:** ADR-001 (Spring API), ADR-002 (monorepo), ADR-003 (Next.js client)

## Context
The Java API and the TypeScript frontend must agree on every request and response shape. Shapes written by hand on both sides drift apart quietly and fail at runtime. One developer owns both sides, and the API has one consumer (the Next.js app).

## Options considered
1. **Code-first OpenAPI:** the spec is generated from Spring code; the TS client is generated from the spec.
2. **Spec-first OpenAPI:** a hand-written spec; Java interfaces and the TS client are generated from it.
3. **Hand-written types on both sides.**

## Decision
**Option 1, plus governance checks borrowed from larger organisations.**
- **Spec:** springdoc-openapi generates `apps/api/openapi.json` from controllers and DTOs. It's committed. Java nullability and required fields are annotated so the generated types are accurate.
- **Client:** `openapi-typescript` generates `packages/api-client/src/schema.d.ts` (committed). `openapi-fetch` provides the typed calls.
- **CI:**
  1. Regenerate the spec and client; fail if either differs from what's committed.
  2. Lint the spec with **Spectral**.
  3. **Breaking-change check** (e.g. oasdiff) against the spec on `main`.
- **Versioning:** `/api/v1` path prefix; additive changes only; the API deploys before the frontend; a breaking change needs `/v2`.
- **Errors:** RFC 9457 Problem Details (`application/problem+json`).

## Rationale
- One hand-written source (Java). Everything else is generated, so the frontend and API can't drift without a compile error.
- Code-first is idiomatic Spring with low friction. Spec-first's main benefit, letting many consumer teams agree on a contract before implementation, doesn't apply to one developer with one consumer.
- Committing the generated files makes every API change visible in the PR and keeps a fresh clone working without extra steps.
- Linting and breaking-change checks give the safety and practice of API-first organisations without hand-writing YAML.

## Consequences
- Annotations take discipline (nullability, `@Schema`). Enforce it through a `CLAUDE.md` rule and review.
- Every API change includes a regeneration step (`pnpm api:generate`). CI enforces it.
- Switching to spec-first later is cheap: the committed spec becomes the source.
- Tool versions are confirmed against the current Spring Boot release in P2.

## Sources (researched 2026-11-29)
- Zalando RESTful API guidelines: https://opensource.zalando.com/restful-api-guidelines/
- Postman State of the API 2025: https://www.postman.com/state-of-api/2025/
