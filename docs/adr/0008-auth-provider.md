# ADR-008: Auth provider — Auth0 Free (OIDC)

- **Status:** Accepted
- **Date:** 2026-11-29
- **Deciders:** owner
- **Context:** project planning, decision A8 (full discussion kept in the planning notes)
- **Depends on:** ADR-003 (Next.js BFF holds the session), ADR-007 (RLS uses our own `users.id`)

## Context
v0 needs email + password with verified email, Google sign-in and password reset, at $0/month. 2FA is on the brief's *Later* list. The Next.js BFF holds the session in an httpOnly cookie. The Spring API must trust a verified identity and map it to our `users.id` for RLS.

## Options considered (free tiers, researched 2026-11-29)
| | Free tier | 2FA on free tier |
|---|---|---|
| WorkOS AuthKit | First 1M MAU | Included |
| **Auth0** | Up to 25,000 MAU | Not included (Pro MFA factors are paid) |
| Clerk | 50,000 monthly retained users | Not on Hobby |
| Amazon Cognito | 10,000 MAU, no expiry | Likely (TOTP); unverified |
| Keycloak (self-hosted) | Free software | Yes; ~1 GB base memory per instance, VM-only |
| Hand-built (Spring Security) | Free | We build it |

Auth libraries inside Next.js (Auth.js, Better Auth) were excluded because they would make Next.js own the users table, contradicting ADR-003.

## Decision
**Auth0 Free**, integrated over OpenID Connect:
- **Next.js BFF** runs the authorization-code flow with PKCE and keeps the session in an httpOnly cookie. Calls to the API carry the Auth0 access token.
- **Spring Security as an OAuth2 resource server** validates the JWT: issuer, audience, and signature via Auth0's JWKS.
- **Own `users` table:** `id` (UUID, used by RLS) and `auth_subject` (Auth0 `sub`, unique). A row is created on first sign-in.
- **Connections:** Auth0 database connection (email + password, verification required) and a Google social connection.
- **Separate Auth0 tenants** for staging and production.
- **Emails:** Auth0 sends its own system emails (verification, password reset). The provider that delivers them is decided in ADR-009.

## Rationale
- The best-known managed provider, with the most documentation and tutorials. The owner preferred it.
- The free tier covers everything in v0.
- Auth is the security-critical layer where a managed provider beats hand-rolling. Real learning remains: the OIDC flow in the BFF, JWT validation, and mapping identities to RLS.
- All candidates speak OIDC, so switching later is mostly configuration plus re-linking `auth_subject`.

## Consequences
- **2FA later** needs a paid Auth0 plan or a switch (e.g. WorkOS, which includes MFA free). Recorded in the roadmap.
- Free-tier limits to watch: 1-day log retention; Management API rate limits (2 req/s per third-party summary).
- Vendor dependency is contained by our own `users` table and standard OIDC.

## Sources
- Auth0 pricing: https://auth0.com/pricing
- Auth0 Free tier summary (third party, Nov 2026): https://ssojet.com/blog/auth0-free-tier-limits
- WorkOS pricing: https://workos.com/pricing
- Clerk pricing: https://clerk.com/pricing
- Amazon Cognito pricing: https://aws.amazon.com/cognito/pricing/
- Keycloak sizing: https://www.keycloak.org/high-availability/concepts-memory-and-cpu-sizing
- Auth0 email providers: https://auth0.com/docs/customize/email/smtp-email-providers

## Revisions
- 2026-12-07: Email delivery now points to ADR-009, which chose Auth0's built-in provider for v0 (this ADR had said an external provider was required).
