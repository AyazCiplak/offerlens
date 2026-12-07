# ADR-009: Email sending — Auth0 built-in email provider for v0 (known limitations)

- **Status:** Accepted (time-boxed to v0; see switch triggers)
- **Date:** 2026-11-29
- **Deciders:** owner
- **Context:** project planning, decision A12 (full discussion kept in the planning notes)
- **Depends on:** ADR-008 (Auth0)

## Context
In v0 the only emails are Auth0 system emails: sign-up verification, password reset, password changed, blocked account. Google sign-ins need none. Auth0 decides when to send and what to say; an email provider delivers. There are no app-level emails in v0.

## Options considered (researched 2026-11-29)
| | Free tier | Notes |
|---|---|---|
| **Auth0 built-in provider** | Included | Testing only per Auth0; limits below |
| Resend | 3,000/month, 100/day, permanent | Supported Auth0 provider; needs a verified domain |
| Mailgun / Brevo / Postmark | 100/day · 300/day · 100/month | Permanent free tiers |
| SendGrid | 100/day for 60 days | Trial only |
| Amazon SES | Paid after AWS credits | Breaks $0 |

## Decision
**Use Auth0's built-in email provider for v0.** Strictly $0, with no domain needed.

## Known limitations (accepted)
| Limitation | Impact |
|---|---|
| **Not supported for production use**; Auth0 may change or restrict it | No delivery guarantees |
| **Max 10 emails per minute; excess silently discarded** | Fine for one user; would break with multi-user sign-up bursts |
| **No custom email templates** | Auth0 default wording and branding, not Offerlens |
| **High bounce rates can reduce or block tenant sending** | Use real addresses only; no fake test domains |
| **Lower deliverability** (may land in spam, e.g. Gmail) | A verification or reset email may not arrive |

## Mitigations
- Check spam first when an email is missing; Auth0 tenant logs show send failures.
- Google sign-in remains available as a fallback login.

## Switch triggers (any one)
1. A verification or reset email fails to arrive.
2. Anyone other than the owner starts using the app.
3. Branded email templates are wanted.
4. The app needs its own emails (e.g. no-update nudges on the roadmap).

## Upgrade path
Buy a domain (decided with ADR-013), verify it in **Resend** (SPF/DKIM DNS records), then switch Auth0's email provider to Resend in its settings. No application code changes.

## Consequences
- Recorded as a risk in brief §7 (v1.1) and in the P1a cost table (the domain is the first potential non-zero cost).
- Email deliverability (DNS, SPF/DKIM) is deferred as a learning item.

## Sources
- Auth0 built-in provider (not for production; no custom templates; bounce blocking): https://auth0.com/docs/customize/email/configure-test-smtp-email-servers
- Built-in provider rate limit (10/min, excess discarded): https://community.auth0.com/t/choosing-an-email-provider/125487
- Auth0 supported email providers: https://auth0.com/docs/customize/email/smtp-email-providers
- Resend limits: https://resend.com/docs/knowledge-base/resend-sending-limits
- Email API free tiers compared: https://cli.nylas.com/guides/email-api-free-tiers-compared
