# .github/workflows

GitHub Actions workflows. The full planned set, with triggers and steps, is in [CI/CD and infrastructure](../../docs/v0/design.md#cicd-and-infrastructure); this file explains the ones that exist.

## PR checks: `web.yml` and `api.yml`
Both run on **every** pull request and have the same three jobs:

1. **`changes`** diffs the PR against its base (`git diff base...head`) and outputs whether any relevant file changed:
   - web: `apps/web/**`, `packages/**`, root `package.json`, `pnpm-lock.yaml`, `pnpm-workspace.yaml`, `web.yml`;
   - api: `apps/api/**`, `api.yml`.
2. **The heavy job** runs only if something relevant changed; otherwise it is skipped.
   - `web.yml` → `build`: `pnpm install --frozen-lockfile`, `pnpm lint`, `pnpm typecheck`, `pnpm build` (Node 26, pnpm from the root `packageManager`).
   - `api.yml` → `check`: wrapper-jar validation, then `./gradlew check` in `apps/api` (JDK 25 Temurin; Spotless format check, compile, tests). The integration tests start Postgres in Docker, which GitHub's Linux runners include.
3. **The summary job** (`web-ok`, `api-ok`) always runs. It passes when every job it needs succeeded or was skipped, and fails if any failed or was cancelled.

**`web-ok` and `api-ok` are the required checks** in `main`'s branch protection. Why not filter the whole workflow with `on.pull_request.paths`? A required check from a workflow that never starts stays "Expected" forever and blocks the merge. A summary job always reports, and it also catches a heavy job that failed, which a plain skipped-or-passed rule would miss.

Change detection is a plain `git diff` step rather than a third-party action: one less dependency that runs inside every PR job, and it needs no permission beyond `contents: read`.

## Conventions for every workflow
- `permissions: contents: read` at the top; a job asks for more only if it needs it.
- Actions pinned to a full commit SHA with a `# vX.Y.Z` comment. Dependabot (`../dependabot.yml`) bumps both.
- `actions/checkout` with `persist-credentials: false`, so later steps can't reuse the token.
- Values from the event (`${{ github.event… }}`) reach scripts through `env:`, never pasted into `run:`.
- `concurrency` per workflow and PR, with `cancel-in-progress: true`.
- `pull_request`, never `pull_request_target`: PR code runs with a read-only token and no secrets.
