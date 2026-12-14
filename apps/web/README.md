# apps/web

Next.js (App Router) + TypeScript + Tailwind + shadcn/ui. A thin UI and backend-for-frontend (BFF): it renders pages, holds the session cookie and calls the API through the generated client. No business logic, no database access ([Web app](../../docs/v0/design.md#web-app)).

## What's here
A minimal scaffold (SCRUM-31): one placeholder page with a shadcn/ui Button. No auth or API calls yet; those arrive in later P2 stories.

- `package.json`: dependencies and scripts. Versions are pinned here; the exact resolved tree is in the root `pnpm-lock.yaml`.
- `app/`: routes (App Router). `layout.tsx` is the HTML shell, `page.tsx` is `/`, `globals.css` holds the Tailwind import and the shadcn theme (colour variables for light and dark).
- `components/ui/`: shadcn/ui components, copied into the repo and owned here. `lib/utils.ts` has the `cn()` class-name helper.
- `next.config.ts`: standalone output (a self-contained `server.js` for the container image), traced from the repo root so workspace packages are included.
- `biome.json`: lint rules (recommended, plus Next.js and React). Biome's formatter is off: there's no web formatter for now.
- `components.json`: shadcn/ui settings (Radix base, Nova style, Lucide icons).

## Prerequisites
- **Node 26** (`brew install node`; Homebrew's `node` is 26 at the time of writing, otherwise `brew install node@26`). The root `package.json` requires it, so `pnpm install` fails on another version.
- **pnpm** (`brew install pnpm`). The root `package.json` pins the exact version, and pnpm switches to it automatically.

## Commands
Run from the repo root (they run in every workspace package):

| Command | Does |
|---|---|
| `pnpm install` | Installs all dependencies from `pnpm-lock.yaml` |
| `pnpm dev` | Starts the dev server on http://localhost:3000 |
| `pnpm lint` | Biome lint; fails on warnings too. CI runs this. |
| `pnpm typecheck` | Generates Next's route types, then `tsc --noEmit`. CI runs this. |
| `pnpm build` | Production build into `apps/web/.next` (including `.next/standalone`). CI runs this. |

To add a shadcn/ui component, run from `apps/web`: `pnpm dlx shadcn@latest add <component>`, then review the new file under `components/ui/` and run `pnpm lint`.

Next.js docs matching the installed version ship in `node_modules/next/dist/docs/` (after `pnpm install`).
