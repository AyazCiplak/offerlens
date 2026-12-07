# ADR-016: Testing strategy — API-only automated tests for v0

- **Status:** Accepted (time-boxed to v0; see revisit triggers)
- **Date:** 2026-12-01
- **Deciders:** owner
- **Context:** project planning, decision A16 (full discussion kept in the planning notes)
- **Depends on:** ADR-004 (contract checks), ADR-006 (integration test per query), ADR-007 (cross-user suite, RLS), ADR-011 (no live LLM in CI), ADR-014 (PR pipeline, smoke test)

## Context
Success criteria 2, 5 and 6 need automated tests: every PR runs tests; one SQL query rebuilds each timeline; user A can't read or change user B's data. Earlier ADRs rely on tests in place of other safeguards. ADR-006 dropped compile-time SQL checks in favour of an integration test for every query. ADR-007 requires a cross-user suite.

The owner wants the v0 test suite small and focused on the backend, where the risk is.

## Options considered
1. Full pyramid: API unit + integration + API/security + contract, web component tests, Groq adapter tests (WireMock), Playwright E2E against staging, manual live-LLM eval.
2. Full E2E in PR CI against a local Docker Compose stack with Auth0 stubbed.
3. **API-only automated tests; the rest deferred.**

## Decision
**Option 3.** Every PR runs:

| Layer | Covers | Tools |
|---|---|---|
| Unit (API) | Current-stage derivation, "no update · N days", parse validation | JUnit 5, AssertJ |
| Integration (API) | Every repository query against real Postgres migrated by Flyway (also rehearses migrations from scratch); RLS policies; R2 calls against an S3-compatible container; the timeline query (criterion 5) | Spring Boot Test, Testcontainers (Postgres, MinIO) |
| API slice / security | Every endpoint: validation, Problem Details, auth required; **cross-user suite**: B using A's IDs → 404 and A's data unchanged, with a route-listing check so new endpoints can't be missed (criterion 6) | MockMvc, Spring Security test JWTs |
| Contract | Spec + TS client up to date, Spectral lint, breaking-change check | ADR-004 tooling |

Web PRs run lint, type-check and build only.

**Database-level isolation tests:** with `app.user_id` = B, no A rows visible or writable; with no `app.user_id` set, zero rows (fail closed); every private table has RLS forced and a policy.

**Rules (in `CLAUDE.md`, no coverage-percentage gate):** every repository method has an integration test; every ID-taking endpoint is in the cross-user suite; every bug fix starts with a failing test. Real dependencies over mocks wherever a container is cheap.

## Deferred (roadmap, Later)
| Layer | Revisit when |
|---|---|
| Playwright E2E against staging (3–5 journeys) | A deploy breaks a journey the API tests passed; or the UI settles after P3 |
| Web component tests (Vitest + React Testing Library + MSW) | Non-trivial client logic appears, or a UI regression ships |
| Groq adapter tests (WireMock, recorded responses) | First parse failure in staging/prod, or a model/provider change |
| Job-claim concurrency (`SKIP LOCKED`) and retry backoff | The parse queue (ADR-010, deferred) is reintroduced |
| LLM eval (10 postings, live Groq, manual workflow) | Before changing model/provider, or when parse quality is in doubt |

## Consequences
- **Criterion 4** (≥ 8/10 postings parse correctly) is checked **once by hand** at P4 on staging; results are recorded in the README.
- The deployed UI → BFF → API → Auth0 path is checked only by the ADR-014/015 smoke test (sign-in page, OpenAPI spec, one authenticated staging call). The staging Auth0 test user is still needed for that call.
- `GroqPostingParser` has no automated tests; a parse failure falls back to the manual form (brief §7).
- UI regressions are caught by hand until web tests are added.
- CI stays fast and needs no secrets for tests (Testcontainers runs on the GitHub-hosted runner).

## Sources
- Testcontainers for Java: https://java.testcontainers.org/
- Spring Security testing (JWT): https://docs.spring.io/spring-security/reference/servlet/test/mockmvc/oauth2.html
- Playwright: https://playwright.dev/

## Revisions
- 2026-12-07: Job-claim concurrency and retry-backoff tests moved to Deferred, because the parse queue (ADR-010) is deferred.
