# ADR-003: Frontend framework — Next.js (App Router) as a thin UI + BFF

- **Status:** Accepted
- **Date:** 2026-11-29
- **Deciders:** owner
- **Context:** project planning, decision A3 (full discussion kept in the planning notes)
- **Depends on:** ADR-001 (Spring Boot API owns all business logic)

## Context
Offerlens v0 is a logged-in, desktop-only, data-dense app with no SEO needs. All business logic lives in the Spring Boot API (ADR-001). The frontend needs routing, forms, tables, loading and error states, and a secure way to hold the user's session.

## Options considered
1. **Next.js App Router as a thin UI + backend-for-frontend (BFF).**
2. **React SPA built with Vite** (static files calling the API directly).
3. **Next.js using its server features fully** (server actions and route handlers doing real work).

## Decision
**Option 1.** Next.js App Router + TypeScript + Tailwind CSS + shadcn/ui.

**Boundary rule:** Next.js holds no business logic and never touches the database. All data goes through the Spring API via the generated client (ADR-004). The Next.js server renders pages, holds the session, and forwards calls to the API.

## Rationale
- **Security:** the session lives in an httpOnly cookie on the Next.js server, so access tokens never reach browser JavaScript. Browser-to-API calls go to the same origin, so cross-origin (CORS) setup is minimal.
- **Data fetching:** server components fetch from the API on the server, close to it, so less JavaScript ships and there are fewer client-side request waterfalls.
- **Built-in structure:** file-based routing, nested layouts, and loading/error states via Suspense fit the "Parsing…" and empty-state flows.
- **Room to grow:** the roadmap's public landing page needs server rendering and SEO, and it can live in the same app.
- **Learning:** Next.js is the most widely used React framework.
- Option 3 is rejected because it would split business logic between Next.js and Spring and blur ADR-001's boundary.

## Consequences
- Two server runtimes to host and keep at $0/month (Node + JVM). ADR-013 must cover both.
- More framework complexity than a SPA. Mitigated by the boundary rule and by not using server actions for domain logic.
- Build Next.js as a standalone output / container so it can run on any Node host and isn't tied to one platform.
- ADR-008 is designed around the BFF holding the session cookie.

## Revisit if
The BFF layer turns out to add little and hosting the Node runtime threatens $0/month. In that case moving to a Vite SPA is cheap, because no business logic lives in Next.js.

## Sources (researched 2026-11-29)
- Stack Overflow Developer Survey 2025: https://survey.stackoverflow.co/2025/technology/
- State of JS 2025, meta-frameworks: https://2025.stateofjs.com/en-US/libraries/meta-frameworks/
