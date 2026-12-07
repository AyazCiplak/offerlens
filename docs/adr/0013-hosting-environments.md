# ADR-013: Hosting and environments — both apps on Google Cloud Run

- **Status:** Accepted
- **Date:** 2026-11-30
- **Deciders:** owner
- **Context:** project planning, decision A13 (full discussion kept in the planning notes)
- **Depends on:** ADR-001 (JVM API), ADR-003 (Next.js standalone container), ADR-005 (Neon), ADR-010 (background jobs)

## Context
Two server runtimes need $0 hosting: the Next.js BFF (Node) and the Spring Boot API (JVM; too large for 512 MB / 0.1 vCPU tiers). We need staging and production (criterion 2: `main` → staging, tag → production), deployed only through the pipeline.

## Options considered (researched 2026-11-30)
| | Free tier | Verdict |
|---|---|---|
| **Google Cloud Run** | Request-based: 180k vCPU-s, 360k GiB-s, 2M requests/month; instance-based: 240k vCPU-s, 450k GiB-s; aggregated per billing account | Fits both apps |
| Vercel Hobby (web only) | 1M invocations; 4 h active CPU; 360 GB-hrs memory; personal non-commercial only | Runner-up for web |
| Oracle Always Free VM | 4 Arm OCPUs, 24 GB | Rejected: ops + idle reclamation |
| Cloudflare Workers (Next.js) | 100k requests/day; 10 ms CPU per request | Rejected: CPU cap |
| Render / Koyeb free | 512 MB / 0.1 vCPU; Render sleeps after 15 min | Rejected: too small for a JVM |
| AWS Lambda (for jobs) | 1M requests/month always free | Rejected: a second cloud, split code |

## Decision
**Both apps on Google Cloud Run**, region `us-west1` (Oregon); Neon in AWS `us-west-2`.

| Environment | Web | API | DB | Auth | Files | Deployed when |
|---|---|---|---|---|---|---|
| staging | `offerlens-web-staging` | `offerlens-api-staging` | Neon `offerlens-staging` | Auth0 staging tenant | R2 `offerlens-files-staging` | Every merge to `main` |
| prod | `offerlens-web-prod` | `offerlens-api-prod` | Neon `offerlens-prod` | Auth0 prod tenant | R2 `offerlens-files-prod` | Tag `v*` |

- **API services: billing mode decided in P2.** v0 parses synchronously (ADR-010 is deferred), so request-based billing works. If the parse queue is reintroduced, the API needs **instance-based billing** (CPU allocated while the instance is up; still scales to zero), because ADR-010's after-commit background thread would be starved of CPU under request-based billing.
- **Web services:** request-based billing.
- **No min-instances** anywhere (an always-on instance would exceed the free tier).
- **Cold starts:** Spring CDS (Boot 3.3+) + Cloud Run startup CPU boost; GraalVM native image as a later learning item; skeleton UI on slow first requests.
- **Domain:** none in v0; free `*.run.app` URLs. The BFF calls the API server-to-server, so there are no cross-site cookie issues.

## Rationale
- One platform and one deploy mechanism (container image → Cloud Run) for both apps. Cloud hosting is hands-on end to end (learning goal), and one IaC setup can cover everything.
- The slowest cold start (Spring) is on Cloud Run in every layout, so Vercel's faster web cold start was a small gain against a second platform.
- Billing mode is about correctness, not cost: both modes fit the free tier at our traffic (our estimate: ~40 API instance-hours a month ≈ 144k vCPU-s at 1 vCPU, under 240k).

## Consequences
- The first request after idle may take a few seconds (Spring startup + Neon wake). Accepted for one user; tune in P2.
- A Google Cloud billing account (card) is required. Add a **$1 budget alert** as a safety net.
- **Verify in P2:** Artifact Registry free storage vs image sizes (cleanup policies keep the last few images); instance idle lifetime vs the free allowance.
- Revisit a domain when ADR-009's email switch triggers fire.

## Sources
- Cloud Run pricing and free tier: https://cloud.google.com/run/pricing
- Spring Boot cold starts on Cloud Run (third party): https://oneuptime.com/blog/post/2026-02-17-how-to-optimize-cloud-run-cold-start-latency-for-java-and-spring-boot-applications/view
- Spring Boot CDS: https://spring.io/blog/2024/08/29/spring-boot-cds-support-and-project-leyden-anticipation
- Vercel Hobby: https://vercel.com/docs/plans/hobby
- Cloudflare Workers limits: https://developers.cloudflare.com/workers/platform/limits/
- Oracle Always Free: https://docs.oracle.com/iaas/Content/FreeTier/resourceref.htm

## Revisions
- 2026-12-02: ADR-010 deferred (v0 parses synchronously), so the API no longer requires instance-based billing in v0; its billing mode is decided in P2. Previously: instance-based billing required. (Recorded as an amendment; folded into the Decision section on 2026-12-06.)
