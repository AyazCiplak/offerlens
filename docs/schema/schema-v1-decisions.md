# Schema v1 · Finalized database decisions

Status: **IN PROGRESS** · started 2026-12-02 · Jira SCRUM-19
Only decisions the owner has confirmed are recorded here. Proposals, discussion and the bottom-up method (inputs/outputs) live in the planning notes § Schema v1. Newest decision wins.

This file is the blueprint for the Flyway migrations in P2/P3; tables are created slice by slice, not all at once.

---

## Cross-cutting decisions
| # | Decision | Date |
|---|---|---|
| D1 | **Event types are a lookup table** `event_types`, primary key = readable text code (e.g. `'oa'`), with per-type attributes (label, category, display order). `application_events.type` references it by foreign key. Chosen over a Postgres enum and text + CHECK | 2026-12-02 |
| D2 | **Child private tables carry their own `user_id`, guarded by a composite foreign key**: parent has `UNIQUE (id, user_id)`; child has `FOREIGN KEY (<parent>_id, user_id) REFERENCES <parent> (id, user_id)` with both columns NOT NULL. RLS policies stay a simple per-row `user_id` check | 2026-12-02 |
| D3 | **Primary keys are surrogate UUIDs** (`id uuid`), never natural values such as email, **on every table** (confirmed by the owner). **Version: UUIDv7** (time-ordered), **generated in the Java API** (Postgres 18's built-in `uuidv7()` is still a preview on Neon; a later migration can switch to it as a column default). **Exception:** the lookup table `event_types` uses its readable text `code` as the key (D1) | 2026-12-02 |
| D4 | **`updated_at timestamptz` on every mutable table, maintained by one shared trigger** (`BEFORE UPDATE` sets it to `now()`), so app code never has to remember it. Writes that would change nothing (e.g. the sign-in email refresh when the email is unchanged) are skipped, so `updated_at` reflects real changes. **Exception (2026-12-02):** `application_events` has no `updated_at`; the event's current values are all that matter. | 2026-12-02 |
| D5 | **No `companies` table in v0.** The company is stored on `applications` as `company_name` (text, NOT NULL, as entered or parsed) plus `company_normalized` (a Postgres generated column: lowercased, trimmed, common suffixes such as "Inc." removed), indexed with `(user_id, company_normalized)` for filtering, grouping and autocomplete. A private per-user `companies` table moves to the roadmap (company attributes, aliases, insights by company); migrating later = create from distinct normalized names, add `company_id`, backfill, drop the text columns | 2026-12-02 |
| D6 | **Draft applications.** Pasting a posting immediately creates an `applications` row as a **draft** (`confirmed_at` NULL) together with its parse job, in one transaction (ADR-010 outbox). The parse job writes the extracted fields **directly into the draft's own columns**; the user reviews and edits that same row, and **confirming** sets `confirmed_at` and inserts the first event (Saved or Applied) in one transaction. Rule: `CHECK (confirmed_at IS NULL OR (title IS NOT NULL AND company_name IS NOT NULL))`. The manual form creates an already-confirmed application with its first event. Draft display state is derived from the latest parse job: parsing (pending/running), ready to review (done), parse failed (failed → retry parse, fill in by hand, or delete). Drafts appear in the applications table; queries that count real applications (insights, applied counts, "no update") exclude `confirmed_at IS NULL` (a view such as `confirmed_applications` is an option). **No stored copy of the AI output on success**; the job keeps a status and an error field filled **only on failure** (reason + invalid output, truncated). `confirmed_at` describes the record's completeness, not application progress, so the event-log rule holds | 2026-12-02 |
| D6a | **Amendment to D6 for synchronous parsing (v0).** Paste = ① save the draft (short transaction) → ② call Groq outside any transaction (at most one quick in-request retry) → ③ write the parsed fields into the draft (short transaction). **Draft state is derived, with no extra columns:** a draft with its parsed fields (title filled) is *ready to review*; a draft without them is *parse failed or interrupted* (actions: retry parse, fill in by hand, delete). "Parsing…" exists only as the requesting page's spinner. The failure reason is returned in the paste/retry response and **not stored**. Replaces D6's job-derived states and job error field | 2026-12-02 |

## Tables

### `users` · DECIDED
One row per person. Login credentials live in Auth0 (ADR-008); this table links to the Auth0 account and holds app-level user data.

| Column | Type | Constraints | Purpose |
|---|---|---|---|
| `id` | uuid | PRIMARY KEY | Our user ID; referenced by every private table and by RLS (`app.user_id`) |
| `auth_subject` | text | NOT NULL, UNIQUE | Auth0's ID for the person (`sub` claim). Lookup key at sign-in; a row is created on first sign-in |
| `email` | text | nullable | Copy of the Auth0 email for display and export; **refreshed on sign-in, written only if it changed** (Auth0 stays the source of truth) |
| `display_name` | text | nullable | From Auth0/Google on first sign-in; editable by the user |
| `onboarding_completed_at` | timestamptz | nullable | NULL = show the onboarding (preferences/resume) page on sign-in; set when the user completes or skips it |
| `target_levels` | text[] | nullable; values from `intern`, `new_grad_entry`, `mid`, `senior`, `staff_plus` (checked by the API) | Preference: one or more target levels (display: Intern · New grad / entry · Mid · Senior · Staff+) |
| `preferred_locations` | text[] | nullable | Preference: one or more locations (e.g. `{Vancouver, Remote}`) |
| `created_at` | timestamptz | NOT NULL, DEFAULT now() | When the account row was created |
| `updated_at` | timestamptz | NOT NULL, DEFAULT now(); set by trigger (D4) | When any field last changed |

**Sign-in linking (P0 Q5):** an email-and-password account and a Google sign-in with the same verified email are **linked in Auth0** (Auth0 account linking), so each person has one Auth0 ID and `users` keeps one `auth_subject` per person. No `user_identities` table.

### `applications` · DECIDED
One row per job being tracked, including drafts (D6).

| Column | Type | Constraints | Purpose | Status |
|---|---|---|---|---|
| `id` | uuid | PRIMARY KEY | D3 | ✅ |
| `user_id` | uuid | NOT NULL, FK → `users` | Owner; RLS | ✅ |
| `confirmed_at` | timestamptz | nullable | NULL = draft (D6) | ✅ |
| `title` | text | nullable; required once confirmed (D6 CHECK) | Job title | ✅ |
| `company_name` | text | nullable; required once confirmed (D6 CHECK) | As entered or parsed (D5) | ✅ |
| `company_normalized` | text | generated from `company_name` | Grouping, filtering, autocomplete (D5) | ✅ |
| `location` | text | nullable | Free text; may list several places | ✅ |
| `work_arrangement` | enum `work_arrangement` (`onsite`, `hybrid`, `remote`) | nullable (= unknown / not stated) | Filtering; later insights. Also extracted by the parser | ✅ |
| `job_url` | text | nullable | Stored, never fetched in v0; the key for URL capture later | ✅ |
| `raw_posting_text` | text | nullable (NULL for manual entries); **length limit** (see below) | The pasted posting. Needed for drafts and retries; **kept after confirming** for re-parsing and model comparisons on real data (P0 §6). Can be cleared later with one migration if no longer wanted | ✅ |
| `resume_id` | uuid | nullable; composite FK `(resume_id, user_id)` → `resumes (id, user_id)` (D2) | The resume used for this application. Chosen when the application is marked applied: the default resume is preselected, any other saved resume can be picked, or a new one uploaded on the spot (which also adds it to the user's resumes). Must reference an existing `resumes` row or be NULL. Delete behaviour decided with `resumes` | ✅ |
| `created_at` | timestamptz | NOT NULL, DEFAULT now() | | ✅ |
| `updated_at` | timestamptz | NOT NULL, trigger (D4) | | ✅ |
| `UNIQUE (id, user_id)` | constraint | | Target for composite FKs (D2) | ✅ |

**Pasted-text length limit:** enforced in the **UI** (counter, blocks submit) and the **API** (validation → 400 Problem Details). **No database CHECK** for now (owner, 2026-12-02). **Limit: 20,000 characters** (sized against the Groq free-tier token limits); kept as a config value so it can follow the chosen model.

**Left out of v0 (moved to the roadmap):** `deadline` (apply-by date from the posting; the parser no longer extracts it) and `notes` (free-text notes on the application; events keep their own notes).

**Deleting an application = hard delete** (no `deleted_at`): after a confirmation dialog, the row is removed and its events and parse jobs go with it (`ON DELETE CASCADE` on their composite foreign keys). "Done with this" is expressed by outcome events (Rejected / Withdrawn / Offer) and dashboard filters. An **archive** action (`archived_at`) is on the roadmap.

**Not stored:** `entry_method` (derivable: `raw_posting_text IS NOT NULL`).
**Indexes:** `(user_id, created_at)` for the default dashboard order. No company index in v0: company filtering isn't a v0 feature (supersedes the index part of D5; the `company_normalized` column stays).

### `resumes` · DECIDED
A user's list of resumes (v0 scope change, 2026-12-02). The file itself is in R2 (ADR-012); a row is its record. **Resume files are immutable**: "updating" a resume means uploading a new one (a new row and a new R2 object key).

| Column | Type | Constraints | Purpose | Editable? |
|---|---|---|---|---|
| `id` | uuid | PRIMARY KEY | D3 | — |
| `user_id` | uuid | NOT NULL, FK → `users` | Owner; RLS | No |
| `label` | text | NOT NULL; defaults to the uploaded file's name | Display name (list, picker, dashboard); also the download file name (label + extension from `content_type`) | **Yes** |
| `object_key` | text | NOT NULL | Location of the file in R2; a new UUID-based key per upload, never reused | No |
| `content_type` | text | NOT NULL | PDF or DOCX, checked on upload | No |
| `size_bytes` | integer | NOT NULL | ≤ 5 MB, checked on upload | No |
| `is_default` | boolean | NOT NULL, DEFAULT false; **at most one per user**: `UNIQUE (user_id) WHERE is_default` (partial unique index) | Shown on the dashboard; preselected when marking an application applied | **Yes** |
| `deleted_at` | timestamptz | nullable | **Soft delete**: hidden from the resume list and picker; applications keep their link; the file stays in R2 | Set once |
| `created_at` | timestamptz | NOT NULL, DEFAULT now() | Upload time | — |
| `updated_at` | timestamptz | NOT NULL, trigger (D4) | Last label / default / delete change | — |
| `UNIQUE (id, user_id)` | constraint | | Target for `applications.resume_id` (D2) | — |

**Immutability is enforced at every layer:** no "replace file" API endpoint; R2 keys are never reused; and the app role gets **column-level** privileges only, `GRANT UPDATE (label, is_default, deleted_at) ON resumes TO offerlens_app`, so Postgres itself rejects changes to the file columns.
**Not stored:** `original_filename` (the label starts as the file name and covers display and download).
**Permanent deletion** of resume rows and files: none in v0 (account deletion is on the roadmap).
**Deleting the default resume** clears `is_default` in the same transaction; the user has **no default** until they pick one (the dashboard prompts "Choose a default resume").
**Roadmap:** a per-user resume limit; over the limit, old resumes' **files** are purged from R2 while their rows (labels) stay linked to past applications, with a notice that the file is gone and no longer used for resume insights.

### `application_events` · DECIDED
The event log (P0 Q6–Q11). Columns not listed here are still under discussion.

**Decided:**
- **Deleting an event is a hard delete** after a confirmation dialog ("Delete this event?"); no undo, no `deleted_at`. **Reverses P0 Q7–Q9's soft delete** (owner, 2026-12-02), consistent with applications.
- **One short free-text field, `detail`** (replaces the proposed `label` and `notes`): nullable, **max 250 characters**, enforced in the UI and the API (no DB CHECK, consistent with the pasted-text limit).
- **No `updated_at`** (exception to D4), **no `created_at`**, **no `origin`** (added later with a migration, defaulting existing rows to `manual`, when email-driven updates arrive).
- Already decided by D1/D2: `type` → `event_types.code`; `user_id` + composite FK to `applications` with `ON DELETE CASCADE` (deleting an application deletes its events).

- **Ordering: date, then a manual position within the date.** `occurred_on` (date) + `day_position integer NOT NULL`; the timeline and "current stage" order by `(occurred_on, day_position)`. A new event, or one whose date is changed, is appended last within its date (highest position + 1). The user can reorder **only events sharing a date**: a reorder endpoint receives that date's event IDs in their new order, checks they all belong to the application and date, and renumbers them 1…n in one transaction. Gaps after deletes or date changes are harmless. `UNIQUE (application_id, occurred_on, day_position) DEFERRABLE INITIALLY DEFERRED` guarantees no ties (checked at commit, so renumbering can swap values mid-transaction); it also serves as the timeline index. Drag-and-drop vs move up/down arrows is a P1b UI choice (same schema). Chosen over ordering by time logged (wrong order when back-filling) and by event-type order (assumes a typical process).

- **`occurred_on` is today or earlier** (the date the event was received, P0), defaulting to today; enforced in the UI and the API.
- **Editable after adding:** `type`, `occurred_on`, `detail`. Changing the date appends the event to the end of its new date.
- **No `recorded_at`**: ordering uses `day_position`, and only the event's current values matter.
- **Roadmap:** record when an event actually takes place, separate from when it was received (e.g. interview invite received Nov 2, interview held Nov 9), which also allows upcoming events.

**Final column list (confirmed 2026-12-02):**

| Column | Type | Constraints | Purpose | Editable? |
|---|---|---|---|---|
| `id` | uuid | PRIMARY KEY | D3 | — |
| `user_id` | uuid | NOT NULL | RLS (D2) | No |
| `application_id` | uuid | NOT NULL; `FOREIGN KEY (application_id, user_id) REFERENCES applications (id, user_id) ON DELETE CASCADE` | Which application (D2) | No |
| `type` | text | NOT NULL, FK → `event_types.code` | Event type (D1) | Yes |
| `occurred_on` | date | NOT NULL, DEFAULT current_date; today or earlier (UI + API) | Date the event was received | Yes (moves to the end of its new date) |
| `day_position` | integer | NOT NULL | Order within a date (append or reorder) | Via reorder only |
| `detail` | text | nullable; ≤ 250 chars (UI + API) | Short free text | Yes |
| `UNIQUE (application_id, occurred_on, day_position) DEFERRABLE INITIALLY DEFERRED` | constraint | | No ordering ties; also the timeline index | — |

**Not stored:** `created_at`, `updated_at`, `recorded_at`, `origin` (later), `deleted_at` (hard delete).
**Derived, never stored:** current stage (last event by `(occurred_on, day_position)`), applied date (the Applied event's date), "no update · N days".

### `event_types` · DECIDED
Global lookup table (D1): no `user_id`, no RLS; the app role has **SELECT only**. Rows are inserted by a Flyway migration; changes are new migrations.

| Column | Type | Constraints | Purpose |
|---|---|---|---|
| `code` | text | PRIMARY KEY | Stable identifier stored on events |
| `label` | text | NOT NULL | Display name |
| `phase` | text | NOT NULL; `not_applied` / `in_progress` / `closed` | What the type means for the application's status |
| `display_order` | integer | NOT NULL | Order in the "Update progress" type picker **only**; never used for timeline order |

**Rows:**
| display_order | code | label | phase |
|---|---|---|---|
| 1 | `saved` | Saved | not_applied |
| 2 | `applied` | Applied | in_progress |
| 3 | `oa` | OA | in_progress |
| 4 | `screening` | Screening | in_progress |
| 5 | `technical` | Technical | in_progress |
| 6 | `behavioural` | Behavioural | in_progress |
| 7 | `final` | Final | in_progress |
| 8 | `other_interview` | Other interview | in_progress |
| 9 | `offer` | Offer | closed |
| 10 | `rejected` | Rejected | closed |
| 11 | `withdrawn` | Withdrawn | closed |

**Rules driven by `phase`:** "no update · N days" = current event's phase is `in_progress` and it is 30+ days old (P0 Q10); "Mark applied" shortcut = phase `not_applied`; active applications = phase not `closed`. Withdrawn is `closed` (it ends the application like an outcome).

### `parse_jobs` · DEFERRED (not in v0)
**v0 parses synchronously (owner, 2026-12-02)**; this table is not created in v0. The design below is kept as the **plan for reintroducing the queue** (see ADR-010 amendment).

The paste-to-parse queue (A9 / ADR-010), **designed only for Groq parsing requests** (owner, 2026-12-02). Named `parse_jobs` (not `jobs` / `background_jobs`): unambiguous in a job-application app, and honest about its single purpose. **No `kind` column**; if a second job type is ever needed, a migration generalises the table or a new table is added.

**Proposed columns (not yet confirmed):** `id` · `user_id` · `application_id` (NOT NULL, composite FK to `applications`, `ON DELETE CASCADE`) · `status` (`pending` / `running` / `done` / `failed`) · `attempts` · `run_at` · `locked_until` · `error_message` (only on failure, D6) · `created_at` · `finished_at` · `UNIQUE (application_id)`; partial index on `(run_at) WHERE status = 'pending'`.

**Decided:**
- **"Retry parse" resets the same row** (status → pending, attempts → 0, `error_message` cleared, `run_at` → now): one job row per draft.
- **The job row is deleted when the draft is confirmed**, in the confirm transaction (it has no further use).
- **`status` is a Postgres enum** `parse_job_status` (`pending`, `running`, `done`, `failed`).

**Also proposed for reintroduction:** one `available_at` column replacing `run_at` + `locked_until` (claimable-from time: now for new/retried jobs, now + backoff after a failure, now + 2 min lease while running).

### Step 4 · DDL, key queries and test run (2026-12-02) · AWAITING OWNER REVIEW
- `docs/schema/schema-v1.sql`: full DDL draft (tables, constraints, trigger, RLS policies, app-role privileges).
- `docs/schema/schema-v1-queries.sql`: dashboard list, timeline (one app / all apps), add event, reorder, change date, confirm draft, sign-in, resume delete / set default.
- `docs/schema/schema-v1-test-results.md`: run on PostgreSQL 16 as the app role; **20/20 checks passed**; review points R1–R8 (sign-in RLS on `users`, time zones for "today", company normalising, earliest Applied date, extra constraints, privileges, migration split).

### Open items carried forward
- ~~Account deletion and R2 files~~: **account deletion is not in v0** (owner, 2026-12-02; on the roadmap). Resume rows and files are therefore never permanently deleted in v0.

---

## Changelog
- 2026-12-02: **DDL draft, key queries and test run** published (20/20 checks passed); review points R1–R8 await the owner.
- 2026-12-02: **D3 confirmed for all tables: UUIDv7 generated in Java** (`event_types` keeps its text key per D1). All small schema decisions closed; next: DDL draft + key queries.
- 2026-12-02: `users`: target levels = intern, new grad / entry, mid, senior, staff+ (API-checked); sign-in linking via Auth0 account linking. `applications`: paste limit 20,000 characters.
- 2026-12-02: Account deletion removed from v0 (owner); open item closed.
- 2026-12-02: **D6a decided:** draft parse state is derived (parsed fields present or not); failure reason not stored.
- 2026-12-02: **Synchronous parsing for v0** (owner): `parse_jobs` deferred, design kept as the reintroduction plan. 
- 2026-12-02: `parse_jobs`: retry resets the row; job deleted on confirm; `status` enum.
- 2026-12-02: **Job table renamed `parse_jobs` and scoped to Groq parsing only; no `kind` column** (owner). Account-deletion file cleanup therefore not queued (to confirm).
- 2026-12-02: **`event_types` decided**: `code`, `label`, `phase` (not_applied / in_progress / closed), `display_order` (renamed from sort_order to make clear it's picker-only); 11 rows.
- 2026-12-02: **`application_events` decided** (column list confirmed by the owner).
- 2026-12-02: `application_events`: dates today or earlier; type/date/detail editable; `recorded_at` dropped; event "actual occurrence date" added to the roadmap.
- 2026-12-02: `application_events`: **ordering decided**: `(occurred_on, day_position)` with manual reorder within a date and a deferrable unique constraint.
- 2026-12-02: **`application_events` partly decided:** hard delete with confirmation (reverses P0 soft delete); `detail` text ≤ 250 chars (UI + API); no `updated_at` (D4 exception), no `created_at`, no `origin` yet. Ordering design reopened.
- 2026-12-02: `resumes`: deleting the default leaves **no default** until the user picks one.
- 2026-12-02: **`resumes` column list decided** (owner confirmed): `original_filename` dropped (label covers it); `label`, `is_default` flag with one-default partial unique index, column-level privileges. Open: behaviour when the default is deleted.
- 2026-12-02: `resumes`: **immutability and soft delete decided**; resume limit + file purge added to the roadmap. (Correction: the full column list had been recorded as decided without the owner's confirmation; reverted to proposed.)
- 2026-12-02: `applications`: **`resume_id` added** (chosen at "mark applied"; default preselected; can upload a new one inline); index `(user_id, created_at)` only, company index dropped (no company filtering in v0). **Scope change: multiple resumes per user in v0** with one default (see brief).
- 2026-12-02: `applications`: **hard delete** with cascade to events and jobs; archive moved to the roadmap.
- 2026-12-02: `applications`: pasted-text limit enforced in UI + API only (no DB CHECK); **`deadline` and `notes` left out of v0** (roadmap).
- 2026-12-02: **`applications` partly decided:** `location` (free text), new `work_arrangement` enum (onsite/hybrid/remote, nullable, also parsed), `job_url` (never fetched), `raw_posting_text` **kept after confirming** with a length limit enforced in UI, API and DB (value to confirm). `entry_method` dropped as derivable. Open: deadline, notes, resume_id, deletion, limit value, indexes.
- 2026-12-02: **D6 decided: draft applications** (`confirmed_at`, conditional CHECK, parse writes into the draft, first event on confirm, job error stored only on failure). Chosen over a separate drafts table and storing drafts in the job row.
- 2026-12-02: **D5 decided: no `companies` table in v0**; company as text + generated normalized column on `applications`; companies table to the roadmap.
- 2026-12-02: **D4 decided: `updated_at` on every mutable table via a shared trigger**; `users.updated_at` added; email refresh writes only on change. `users` fully decided apart from the two open items.
- 2026-12-02: File created. D1 and D2 carried over from the planning notes; D3 (surrogate UUID keys) recorded. **`users` decided**: `id`, `auth_subject`, `email` (synced each sign-in), `display_name`, `onboarding_completed_at`, `target_levels text[]` (owner: array, to allow several levels), `preferred_locations text[]`, `created_at`. `updated_at` pending; target-level values and identity linking open.
