# ADR-012: File storage — Cloudflare R2 for resumes and database backups

- **Status:** Accepted
- **Date:** 2026-11-30
- **Deciders:** owner
- **Context:** project planning, decision A11 (full discussion kept in the planning notes)
- **Depends on:** ADR-005 (nightly `pg_dump` must live off Neon), ADR-007 (tenant isolation)

## Context
Two storage needs:
1. **Resume files:** a user keeps several resumes (PDF/DOCX), optionally one as the default. Private and tenant-scoped. The resume model is defined in [`docs/schema`](../schema).
2. **Nightly database exports** (ADR-005): must live outside Neon, ideally with a different provider.

Volume is tens of MB in total. Must be $0.

## Options considered (researched 2026-11-30)
| | Free tier | Egress | API |
|---|---|---|---|
| **Cloudflare R2** | 10 GB-month; 1M Class A + 10M Class B ops/month | Free | S3-compatible |
| Backblaze B2 | First 10 GB always free | Free up to 3× stored | S3-compatible |
| Google Cloud Storage | 5 GB-months, US regions only | Paid beyond allowance | GCS (S3 interop) |
| Oracle Object Storage | 20 GiB Always Free | Free allowance | S3-compatible |
| Postgres `bytea` (resumes only) | Inside Neon's 1 GB | n/a | SQL; can't hold the backups |

## Decision
**Cloudflare R2 for both.**
- **Buckets:**
  - `offerlens-files-staging` and `offerlens-files-prod`: private; object keys `users/{userId}/resume/{uuid}.{ext}`.
  - `offerlens-backups`: nightly `pg_dump` files; write-only credentials for the CI job; lifecycle rules apply ~30 daily + 12 monthly retention.
- **Upload:** multipart through the Spring API, which validates type (PDF/DOCX) and size (≤ 5 MB) and checks ownership, then writes to R2 via the AWS SDK for Java v2 (endpoint override). The object key is recorded on the resume's row.
- **View:** a presigned GET URL valid for ~5 minutes, issued only after app + RLS ownership checks.
- **Immutable objects:** a resume's file is never overwritten. A new version is a new upload with a new key; keys are never reused. Deleting a resume in the app hides it but keeps the object.
- Resumes are **never sent to an LLM** in v0.

## Rationale
- Generous free tier with free egress, and S3-compatible, so the standard AWS SDK, presigned URLs and lifecycle rules work as on S3.
- A different provider from Neon, so backups survive a Neon problem.
- One object store covers both needs. The roadmap's resume versions grow naturally here.
- Postgres `bytea` was workable for one small resume, but a second store would still be needed for backups, and object storage + signed URLs is the industry pattern.

## Consequences
- An extra account and credentials (Cloudflare), kept in managed secrets per environment (ADR-014).
- Objects are never deleted in v0, so storage only grows (tens of MB, far below the free tier). Account deletion and a per-user resume limit are on the roadmap; when they arrive, they must delete the user's objects too.
- Verify at setup whether enabling R2 requires a payment method on file.
- Integration tests use an S3-compatible local container (e.g. MinIO) in CI, never real R2.

## Sources
- Cloudflare R2 pricing: https://developers.cloudflare.com/r2/pricing/
- Backblaze B2 pricing: https://www.backblaze.com/cloud-storage/pricing
- Google Cloud free tier: https://cloud.google.com/free
- Oracle Always Free resources: https://docs.oracle.com/iaas/Content/FreeTier/resourceref.htm

## Revisions
- 2026-12-06: Brought in line with schema v1: several immutable resumes instead of one replaceable file; key on the resume's row (was `resumes.file_path`); objects are kept on delete; account deletion is not in v0.
