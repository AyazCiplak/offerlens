# infra

Minimal Terraform for Google Cloud (Cloud Run, Artifact Registry, Secret Manager, Workload Identity Federation) and Backblaze B2 buckets. `plan` on pull requests, `apply` on `main` ([CI/CD and infrastructure](../docs/v0/design.md#cicd-and-infrastructure)). The accounts themselves and the Google Cloud budgets are set up by hand ([runbook](../docs/runbook.md)).

Added in the walking skeleton (P2). No secrets or state files are ever committed.
