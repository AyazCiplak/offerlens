# ADR-005: Database hosting — Neon Free, with nightly exports

- **Status:** Accepted
- **Date:** 2026-11-29
- **Deciders:** owner
- **Context:** project planning, decision A5 (full discussion kept in the planning notes)
- **Depends on:** ADR-001 (Spring Boot API on PostgreSQL)

## Context
Postgres holds the event log, the source of truth. The host must be $0/month with no expiry, keep data safe and recoverable, support staging and production, and work with a Spring Boot connection pool. Local development uses Postgres in Docker; CI uses Testcontainers. Only staging and production need hosting.

## Options considered (free tiers, researched 2026-11-29)
| | Storage | Idle behaviour | Time limit | Notes |
|---|---|---|---|---|
| **Neon Free** | 1 GB per project | Scales to zero after 5 min; wakes in a few hundred ms | None | 100 CU-hours/project/month; 100 projects; 10 branches each; 6 h instant restore |
| Supabase Free | 500 MB per project | Paused after 1 week of low activity | None | 2 active projects; no backups; BaaS features unused under ADR-001 |
| Aiven Free | 1 GB | Reported to power off when idle | None | 1 CPU / 1 GB RAM; 20 max connections |
| Render Free | 1 GB | — | Expires after 30 days; deleted after 14 more | 1 per workspace |
| Self-host on a VM (e.g. Oracle Always Free) | VM disk | Always on, but Oracle may reclaim idle Always Free instances | None | We own backups, restore tests, upgrades, security and disk |

## Decision
**Neon Free**, as two projects: `offerlens-staging` and `offerlens-prod`. CI uses a throwaway Postgres via Testcontainers, never Neon.

**Backups, in two layers:**
1. **Built in (Neon):** instant restore (point-in-time recovery) to any moment within the last **6 hours** (Free plan; capped at 1 GB of change history). No setup; the history window must stay above 0.
2. **Ours:** a nightly scheduled CI job:
   - runs `pg_dump` against prod using a read-only role,
   - compresses it and uploads it to object storage, ideally with a different provider than Neon (bucket chosen in ADR-012),
   - keeps about 30 daily and 12 monthly copies,
   - plus a **monthly restore test**: load the latest dump into a throwaway Postgres and run sanity queries.

## Rationale
- No expiry and no manual-resume pause. Scale-to-zero wakes in milliseconds, which suits a low-traffic, single-user app.
- Managed hosting keeps backups, upgrades and security off our plate. Self-hosting would add ongoing ops work, and Oracle's idle reclamation is an unacceptable risk for the source of truth.
- Separate projects have separate allowances (staging can't use up prod's compute) and isolate the environments.
- Neon's 6-hour PITR covers mistakes noticed quickly. The nightly export covers anything noticed later (up to ~24 h data loss), gives an exit route if Neon's free tier changes, and is a hands-on backup/restore learning item.
- Supabase isn't needed: with our own API only its Postgres would be used, and it's the weaker host. Render expires; Aiven's limits and idle behaviour are less clear.

## Consequences
- **Recovery:** mistakes noticed within 6 hours can be restored to the second. After that, restore from the latest nightly dump and lose up to a day of changes.
- **Compute budget:** 100 CU-hours/month is about 400 active hours at 0.25 CU (our arithmetic). Fine for one user, but not 24/7, so scale-to-zero must work.
- **Connection pool (verify in P2):** HikariCP idle connections may keep compute awake. Use `minimumIdle=0`, a short idle timeout and Neon's pooled connection string, then confirm compute usage after the first week.
- The first request after idle has a small wake-up delay on top of any API cold start (ADR-013).
- Storage cap is 1 GB per project. Resumes go to object storage (ADR-012), so the event log stays far below this.
- If a free-plan limit is hit, compute is suspended until the next month. Data is kept.
- The backup workflow and its storage are part of ADR-012/ADR-014 and the cost table.

## Sources
- Neon Free plan: https://neon.com/faqs/free-plan-limits-and-quotas · https://neon.com/pricing
- Neon history window / instant restore: https://neon.com/docs/introduction/restore-window
- Supabase: https://supabase.com/pricing · https://supabase.com/kb/faqs/platform/free-project-pausing
- Aiven: https://aiven.io/free-postgresql-database
- Render: https://render.com/docs/free
- Oracle idle compute reclamation: https://docs.oracle.com/en-us/iaas/Content/FreeTier/resourceref.htm
