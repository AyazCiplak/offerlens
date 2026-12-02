# ADR-010: Background jobs — Postgres jobs table, request-driven worker (no polling)

- **Status:** Deferred to after v0 (2026-12-02). v0 parses synchronously; this design (as refined in `docs/schema/schema-v1-decisions.md` § `parse_jobs`) is the plan for reintroducing the queue.
- **Date:** 2026-11-30
- **Deciders:** owner
- **Context:** project planning, decision A9 (full discussion kept in the planning notes)
- **Depends on:** ADR-005 (Neon scale-to-zero), ADR-006 (JdbcClient), ADR-007 (RLS)

## Context
Paste-to-parse calls an LLM, which can be slow or fail, so it runs as a background job with retries and falls back to the manual form (P0). The engineering bar requires idempotent jobs with retries. v0 has one job type (`parse_posting`) and very low volume.
Neon's compute suspends after 5 idle minutes and the Free plan includes 100 CU-hours a month. A worker querying more often than every 5 minutes keeps compute awake 24/7: about 730 h × 0.25 CU ≈ 182 CU-hours, over budget (our arithmetic). Neon's pooler doesn't support `LISTEN/NOTIFY`.

## Options considered
1. **Hand-built Postgres `jobs` table, request-driven worker.**
2. Job library on Postgres (JobRunr, db-scheduler): continuous polling by design.
3. Managed push queue (Google Cloud Tasks, Upstash QStash): calls our endpoint.
4. Message broker (Redis, RabbitMQ, SQS, Kafka).

## Decision
**Option 1, with no polling worker.**
- **Table:** `jobs(id, user_id, kind, payload jsonb, status, attempts, max_attempts, run_at, locked_until, last_error, created_at, finished_at)`, with RLS like other private tables and a unique key per (kind, application) for idempotency.
- **Enqueue:** in the same transaction that creates the application and stores the raw text (outbox pattern).
- **Run:** after commit, an in-process executor claims the job with `UPDATE … WHERE id = (SELECT id … FOR UPDATE SKIP LOCKED LIMIT 1) RETURNING *`.
- **LLM call outside any database transaction.** Then one short transaction saves the parsed fields and marks the job done. Duplicates find it done and exit.
- **Retries:** max 3 attempts, backoff via `run_at` (e.g. 10 s, 20 s, 40 s). Due retries and expired `locked_until` claims are swept **on incoming requests**, including the "Parsing…" screen's status polls.
- **Failure:** `failed` → the UI shows the manual form, prefilled with the pasted text.

## Rationale
- **$0 with Neon:** the database is only queried when the app is in use, so compute can sleep.
- **Atomic enqueue** with the application: no dual-write problem between the database and an external queue.
- **Queryable status** for the "Parsing…" screen; a queue message can't be looked up by ID.
- No extra service or always-on consumer. Volume is a few jobs a day.
- Locking, retries and idempotency are visible, hand-built and testable (learning goal).
- SQS's built-in retries and dead-letter queue are the main thing given up, cheap to replicate for one job type. Kafka is an event-streaming log, not a job queue.

## Consequences
- **Jobs only progress while the app is in use.** Fine for parsing (the user is waiting on screen). Any unattended job (e.g. scheduled re-parses) needs a push queue (option 3) or an always-on host.
- If the API instance stops mid-job, the job is reclaimed after `locked_until` on the next request.
- Integration tests cover claim-once under concurrency, retry and backoff, failure → manual fallback, and the cross-user RLS checks on `jobs`.
- **Upgrade path:** keep the table as an outbox and forward to SQS or Cloud Tasks if volume or consumers grow.

## Amendment (2026-11-30, from ADR-013)
The API runs on Google Cloud Run. Under Cloud Run's default **request-based billing**, an instance only gets CPU while handling a request, so the after-commit background thread would stall once the response is sent. **The API service must use instance-based billing** (CPU allocated while the instance is up; it still scales to zero). That keeps this design unchanged. Considered alternatives: running the job inside a client-triggered request (`POST /jobs/{id}/run`), and AWS Lambda per job (rejected: a second cloud, split code).

## Sources
- Neon Free plan limits (5-min scale-to-zero, 100 CU-hours): https://neon.com/faqs/free-plan-limits-and-quotas
- Neon pooler limitations (no LISTEN/NOTIFY): https://neon.com/docs/connect/connection-pooling

## Amendment (2026-12-02): deferred for v0
The owner chose **synchronous parsing for v0**: the request saves the draft, calls Groq outside any database transaction (with at most one quick in-request retry), and writes the parsed fields into the draft; failures leave the draft in a "parse failed" state with manual retry. No job table, outbox, claims or sweep in v0.
**Reintroduction plan:** the `parse_jobs` design in `docs/schema/schema-v1-decisions.md` (table renamed from `jobs`, no `kind`, single `available_at` lease/backoff column, retry resets the row, row deleted on confirm). The `PostingParser` interface (ADR-011) is unchanged; the API returns to instance-based billing (ADR-013).
