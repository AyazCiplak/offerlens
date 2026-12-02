# Schema v1 · Test run results (2026-12-02)

**Setup:** PostgreSQL 16.15 in Claude's workspace (Neon runs 16/17; nothing here is version-specific beyond 15+). Tables created by a non-superuser owner role (`offerlens_owner`); all tests run as `offerlens_app`, exactly as the API will, so row-level security and privileges apply. Superusers bypass RLS, so they were not used for tests.

**Files:** `schema-v1.sql` (DDL), `schema-v1-queries.sql` (key queries), `test-schema-v1.sql` (this test run).

**Test data:** Alice (5 applications: Amazon with 3 events, Stripe with a same-day back-fill, Shopify saved, a ready-to-review draft, a failed-parse draft; 2 resumes) and Bob (1 application, 1 resume). "Today" = 2026-12-02.

## Results: 20 / 20 passed

| # | Check | Result |
|---|---|---|
| T0 | Sign-in creates a user with only the Auth0 subject known; unchanged email refresh writes 0 rows | ✅ |
| T1 | Dashboard query: drafts (ready to review / parse incomplete), current stage, applied date, "no update · 43 days" for Amazon | ✅ (see output below) |
| T2–T3 | Same-day back-fill (Rejected logged before Technical) fixed by reordering; swap allowed by the deferred unique constraint | ✅ |
| T4 | Every application's ordered timeline in one query (criterion 5) | ✅ |
| T5 | Bob sees only his own rows (0 of Alice's) in every table | ✅ |
| T6a–d | Bob can't update/delete Alice's rows (0 rows), can't insert a row as Alice (RLS), can't attach an event to Alice's application (composite FK) | ✅ |
| T7 | No user set → zero rows, no error (fails closed) | ✅ |
| T8a | Confirming a draft without title/company is rejected | ✅ |
| T8b | Only one default resume per user | ✅ |
| T8c–d | Resume file columns can't be changed; resumes can't be hard-deleted | ✅ |
| T8e | A deleted resume can't stay default | ✅ |
| T8f | An application can't point at another user's resume | ✅ |
| T8g | `event_types` is read-only for the app | ✅ |
| T8h | `users.auth_subject` / `id` can't be changed by the app | ✅ |
| T8i | Unknown event types are rejected | ✅ |
| T9 | Two events can't share a date + position | ✅ |
| T10 | Resume soft delete clears default; `updated_at` trigger fires | ✅ |
| T11 | Deleting an application deletes its events | ✅ |
| T12 | Timeline query uses the `(application_id, occurred_on, day_position)` index | ✅ |

**Dashboard output (T1, before the Stripe reorder):**
```
 draft | draft_state      | company_name     | norm       | current   | phase       | last_update | applied_on | no_update_days
 t     | parse_incomplete |                  |            |           |             |             |            |
 t     | ready_to_review  | Datadog          | datadog    |           |             |             |            |
 f     |                  | Shopify Inc      | shopify    | Saved     | not_applied | 2026-11-28  |            |
 f     |                  | Stripe           | stripe     | Technical | in_progress | 2026-11-25  | 2026-11-20 |
 f     |                  | Amazon.com, Inc. | amazon.com | Technical | in_progress | 2026-10-20  | 2026-10-01 | 43
```

## Points for the owner's review
Things the draft does that weren't explicitly discussed, or that the test surfaced:

| # | Point | What the draft does |
|---|---|---|
| R1 | **Sign-in vs RLS on `users`.** At sign-in the API knows only the Auth0 subject, not our `users.id`, so a policy on `id` alone would hide the row | Policy allows a row if `id = app.user_id` **or** `auth_subject = app.auth_subject`; the API sets `app.auth_subject` from the validated token during sign-in only |
| R2 | **"Today" depends on time zone.** The server runs in UTC; at 9 pm in Vancouver it's already tomorrow in UTC | The API sends the user's local date for new events, "today or earlier" checks and "no update · N days"; the database default `current_date` is only a fallback |
| R3 | Company normalising keeps ".com": "Amazon.com, Inc." → `amazon.com` | Removes trailing Inc / LLC / Ltd / Corp / Corporation / Co only. Could also strip ".com" |
| R4 | Applied date when there are several Applied events | Uses the **earliest** |
| R5 | Extra safety constraints | `resumes.object_key` unique; `event_types.display_order` unique; "a deleted resume can't be default" check |
| R6 | App privileges | `users`: no DELETE, only profile columns updatable; `resumes`: no DELETE, only label/default/deleted updatable; full access on applications and events; read-only `event_types` |
| R7 | Migration split | P2: helpers, grants, `users`; P3 slices: `resumes`, `applications`, `event_types` + `application_events` |
| R8 | Helper `app_user_id()` | Turns an unset or reset `app.user_id` into NULL so policies fail closed instead of erroring |
