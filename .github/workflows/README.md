# .github/workflows

Planned pipelines ([ADR-014](../../docs/adr/0014-ci-cd.md)):

| Workflow | Trigger | Purpose |
|---|---|---|
| `web.yml`, `api.yml` | Pull requests (path-filtered) | Lint, type-check, tests, build |
| `contract.yml` | API changes | Spec + client up to date, lint, breaking-change check |
| `deploy-staging.yml` | Push to `main` | Build images, migrate, deploy, smoke test |
| `deploy-prod.yml` | Tag `v*` | Promote the same images, migrate, deploy (approval gate) |
| `backup.yml` | Nightly | `pg_dump` to R2; monthly restore test |
| `infra.yml` | Terraform changes | `plan` on PR, `apply` on `main` |

Added in the walking skeleton (P2).
