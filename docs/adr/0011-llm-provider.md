# ADR-011: LLM provider — Groq Free, behind a PostingParser interface

- **Status:** Accepted
- **Date:** 2026-11-30
- **Deciders:** owner
- **Context:** project planning, decision A10 (full discussion kept in the planning notes)
- **Depends on:** ADR-010 (deferred: v0 parses synchronously)

## Context
Paste-to-parse extracts title, company, location and work arrangement from pasted posting text. Success criterion 4: on 10 postings from different ATSs, ≥ 8 correct with no edits; the rest fall back cleanly to the manual form. Constraints: $0; a swappable provider interface; no live LLM calls in CI; postings may go to free tiers, but resumes and emails never go to a provider that trains on inputs. In v0 only posting text is sent. Volume: a few postings a day, about 1–3k tokens in and ~150 out each.

## Options considered (researched 2026-11-30)
| | Free limits | Trains on inputs | Structured output |
|---|---|---|---|
| **Groq Free** | Per model, e.g. gpt-oss-120b: 30 req/min, 1,000 req/day, 8K tokens/min, 200K tokens/day | No (services agreement) | JSON Schema; strict mode on gpt-oss-20b/120b |
| Gemini API free quota | Per model | **Yes** on unpaid use; human review possible | JSON Schema |
| Cloudflare Workers AI | 10,000 neurons/day (~15–25 short calls) | Not verified | JSON Schema |
| OpenRouter `:free` | 20 req/min; 50 req/day without credits | Depends on underlying provider | Depends on model |

Self-hosted models were excluded for production (no free host has the resources).

## Decision
**Groq Free.**
- **Interface:** `PostingParser.parse(rawText) → ParsedPosting { title, company, location?, workArrangement? }`.
  - `GroqPostingParser`: a hand-built Spring `RestClient` call to Groq's OpenAI-compatible endpoint, with `response_format: { type: json_schema, strict: true }`.
  - `FixturePostingParser`: canned responses for tests and CI; no network.
- **Model:** a strict-mode-capable model (e.g. `openai/gpt-oss-20b` or `-120b`), chosen in P2 by running the criterion-4 eval set of 10 real postings. The model ID lives in config.
- **Validation:** parse into a Java record; reject empty title or company; normalise location. A schema or validation failure counts as a failed attempt. v0 parses synchronously with at most one quick in-request retry; after that the draft waits for the user to retry, fill it in by hand or delete it (schema decision D6a).
- **Data:** zero-data-retention enabled in Groq's data controls; only posting text is sent; raw text is stored on our side for re-parsing.
- **Rate limiting:** a per-user daily parse limit (e.g. 20/day).

## Rationale
- No training on inputs, retention off by default with a zero-retention toggle, and limits far above our needs.
- Strict JSON-schema output reduces parse failures.
- The OpenAI-compatible API keeps switching cheap (base URL + model change behind the same interface).
- Gemini's free tier would use inputs to improve Google products. That's allowed for postings by P0, but weaker on privacy. The other options have tighter caps.

## Consequences
- Free limits are per model and can change. Watch Groq's rate-limit response headers and log 429s. The fallback is the manual form, never a blocked add.
- Groq's strict mode has some community reports of glitches. Our validation and retries cover them, and the eval set measures them.
- Model deprecations need a config change plus a rerun of the eval set.
- Any future feature sending resumes must re-check the provider's terms (principle: never to a provider that trains on inputs).

## Sources
- Groq rate limits: https://console.groq.com/docs/rate-limits · sample free limits: https://benchlm.ai/free-tier/groq
- Groq data handling: https://console.groq.com/docs/your-data · https://standardcompute.com/providers/groq
- Groq structured outputs: https://console.groq.com/docs/structured-outputs
- Gemini API terms: https://ai.google.dev/gemini-api/terms
- Cloudflare Workers AI pricing: https://developers.cloudflare.com/workers-ai/platform/pricing/
- OpenRouter free limits (third party): https://blogs.novita.ai/free-llm-api-comparison-2026/

## Revisions
- 2026-12-07: `deadline` dropped from v0 and `workArrangement` added, matching the schema. Failure handling follows synchronous parsing (schema decision D6a); the ADR-010 queue and its retries are deferred.
