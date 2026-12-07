# ADR-015: Observability — platform built-ins only for v0

- **Status:** Accepted (time-boxed to v0; see revisit triggers)
- **Date:** 2026-11-30
- **Deciders:** owner
- **Context:** project planning, decision A15 (full discussion kept in the planning notes)
- **Depends on:** ADR-005 (Neon scale-to-zero), ADR-013 (Cloud Run; API billing mode decided in P2), ADR-014 (CI smoke tests, budget alert)

## Context
Brief §5's engineering bar lists structured logs, error tracking and health checks. The owner wants monitoring kept very minimal for v0. Two cost traps apply:
- Cloud Run may keep an idle instance alive for up to 15 minutes. If the API is on instance-based billing (ADR-013 decides the mode in P2; it's required if the parse queue returns), that time is billed, so scheduled pings of the API would keep it running 24/7 and exceed the free tier (~2.6M vCPU-s/month at 5-minute pings vs 240k free; our arithmetic). On request-based billing pings cost little CPU, but any that touch the database keep Neon awake (next point).
- Health checks that query the database would also keep Neon awake.
- Cloud Monitoring alerting policies are billed per condition per month.

## Options considered
1. Full: JSON logs, request IDs, Sentry (browser + server), Actuator health probes.
2. Minimal: platform built-ins + JSON logs + request IDs + Actuator for CI; Sentry deferred.
3. **Built-ins only.**

## Decision
**Option 3: platform built-ins only.**
- **Used as-is:** Cloud Logging (stdout/stderr + Cloud Run request logs; 50 GiB/project/month free, 30-day retention), Cloud Run metrics dashboards (incl. instance count, to check the free-tier estimate), Google Error Reporting (automatic exception grouping from logs), GitHub workflow-failure emails, Neon / Auth0 / Groq / R2 dashboards.
- **Console settings only:** Error Reporting new-error email notifications; the $1 Cloud Billing budget alert.
- **No scheduled pings** of the API or database. No Cloud Monitoring alert policies.
- **CI smoke test:** web sign-in page → 200; API OpenAPI spec endpoint → 200; one authenticated test call against staging exercises the database.

## Known gaps (accepted)
| Gap | Effect |
|---|---|
| Plain-text logs | Harder filtering; multi-line Java stack traces may split into one log entry per line, weakening Error Reporting grouping |
| No request ID | BFF and API logs are matched by timestamp |
| No browser error capture | Client-side errors are only seen if noticed |
| No dedicated health endpoint | The smoke test uses real endpoints |

## Revisit triggers
A production bug that takes long to trace; Error Reporting missing or mis-grouping exceptions; anyone other than the owner using the app.

## Upgrade path
1. JSON logs (one Spring Boot property; `pino` in Next.js).
2. Request ID from BFF to API.
3. Sentry Developer (free: 1 user, 5,000 errors/month, 5M spans).
4. Actuator liveness/startup probes (never DB on a schedule).

## Consequences
- Brief §5's engineering bar is marked "structured logs, error tracking, health checks: deferred" at v1.1.
- Debugging relies on Cloud Logging search and Error Reporting.

## Sources
- Cloud Run idle instances (up to 15 min): https://cloud.google.com/run/docs/about-instance-autoscaling
- Cloud Run billing settings: https://cloud.google.com/run/docs/configuring/billing-settings
- Google Cloud Observability pricing: https://cloud.google.com/stackdriver/pricing
- Error Reporting: https://cloud.google.com/error-reporting
- Sentry pricing: https://sentry.io/pricing/

## Revisions
- 2026-12-07: The API's billing mode is no longer fixed as instance-based (ADR-013 decides it in P2); the no-pings reasoning now covers both modes. The decision is unchanged.
