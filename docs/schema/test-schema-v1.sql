-- Offerlens schema v1 · validation script · run as offerlens_app (subject to RLS)
\set ON_ERROR_STOP on
\pset footer off
\set A '''00000000-0000-7000-8000-00000000000a'''
\set B '''00000000-0000-7000-8000-00000000000b'''

-- helper (temporary, session-only): Q3 "append last within its date"
CREATE FUNCTION pg_temp.add_event(p_user uuid, p_app uuid, p_type text, p_on date, p_detail text DEFAULT NULL)
RETURNS uuid LANGUAGE sql AS $$
  INSERT INTO application_events (id, user_id, application_id, type, occurred_on, day_position, detail)
  SELECT gen_random_uuid(), p_user, p_app, p_type, p_on, coalesce(max(day_position), 0) + 1, p_detail
  FROM application_events WHERE application_id = p_app AND occurred_on = p_on
  RETURNING id;
$$;

\echo '=== T0 sign-in creates users A and B (only app.auth_subject set) ==='
BEGIN;
SELECT set_config('app.auth_subject', 'auth0|alice', true);
SELECT count(*) AS existing FROM users WHERE auth_subject = 'auth0|alice';
INSERT INTO users (id, auth_subject, email, display_name, target_levels, preferred_locations)
VALUES (:A, 'auth0|alice', 'alice@example.com', 'Alice', '{new_grad_entry,mid}', '{Vancouver,Remote}');
-- email refresh written only if changed: unchanged -> 0 rows
UPDATE users SET email = 'alice@example.com' WHERE auth_subject = 'auth0|alice' AND email IS DISTINCT FROM 'alice@example.com';
COMMIT;
BEGIN;
SELECT set_config('app.auth_subject', 'google-oauth2|bob', true);
INSERT INTO users (id, auth_subject, email, display_name) VALUES (:B, 'google-oauth2|bob', 'bob@example.com', 'Bob');
COMMIT;

\echo '=== Seed data for Alice ==='
BEGIN;
SELECT set_config('app.user_id', :A, true);
INSERT INTO resumes (id, user_id, label, object_key, content_type, size_bytes, is_default) VALUES
 ('00000000-0000-7000-8000-000000000101', :A, 'Backend focus', 'users/a/resume/1.pdf', 'application/pdf', 120000, true),
 ('00000000-0000-7000-8000-000000000102', :A, 'Frontend focus', 'users/a/resume/2.pdf', 'application/pdf', 118000, false);
INSERT INTO applications (id, user_id, confirmed_at, title, company_name, location, work_arrangement, raw_posting_text, resume_id, created_at) VALUES
 ('00000000-0000-7000-8000-000000001001', :A, now(), 'Software Engineer II', 'Amazon.com, Inc.', 'Vancouver, BC', 'hybrid', 'pasted text…', '00000000-0000-7000-8000-000000000101', '2026-09-30'),
 ('00000000-0000-7000-8000-000000001002', :A, now(), 'Backend Engineer', 'Stripe', 'Remote (Canada)', 'remote', NULL, '00000000-0000-7000-8000-000000000102', '2026-11-19'),
 ('00000000-0000-7000-8000-000000001003', :A, now(), 'Software Engineer', 'Shopify Inc', 'Toronto, ON', 'onsite', NULL, NULL, '2026-11-28'),
 ('00000000-0000-7000-8000-000000001004', :A, NULL, 'Platform Engineer', 'Datadog', NULL, NULL, 'pasted text…', NULL, '2026-12-01'),
 ('00000000-0000-7000-8000-000000001005', :A, NULL, NULL, NULL, NULL, NULL, 'pasted text that failed to parse…', NULL, '2026-12-02');
SELECT pg_temp.add_event(:A, '00000000-0000-7000-8000-000000001001', 'applied',   '2026-10-01');
SELECT pg_temp.add_event(:A, '00000000-0000-7000-8000-000000001001', 'oa',        '2026-10-05', 'HackerRank, 90 min');
SELECT pg_temp.add_event(:A, '00000000-0000-7000-8000-000000001001', 'technical', '2026-10-20', 'Round 1, coding');
SELECT pg_temp.add_event(:A, '00000000-0000-7000-8000-000000001002', 'applied',   '2026-11-20');
-- same-day back-fill out of order: rejection logged first, then the interview
SELECT pg_temp.add_event(:A, '00000000-0000-7000-8000-000000001002', 'rejected',  '2026-11-25');
SELECT pg_temp.add_event(:A, '00000000-0000-7000-8000-000000001002', 'technical', '2026-11-25', 'System design');
SELECT pg_temp.add_event(:A, '00000000-0000-7000-8000-000000001003', 'saved',     '2026-11-28');
COMMIT;
BEGIN;
SELECT set_config('app.user_id', :B, true);
INSERT INTO resumes (id, user_id, label, object_key, content_type, size_bytes, is_default)
VALUES ('00000000-0000-7000-8000-000000000201', :B, 'Bob CV', 'users/b/resume/1.pdf', 'application/pdf', 99000, true);
INSERT INTO applications (id, user_id, confirmed_at, title, company_name)
VALUES ('00000000-0000-7000-8000-000000002001', :B, now(), 'SRE', 'Netflix');
COMMIT;

\echo '=== T1 Q1 dashboard for Alice (today = 2026-12-02) ==='
BEGIN;
SELECT set_config('app.user_id', :A, true);
SELECT (a.confirmed_at IS NULL) AS draft,
  CASE WHEN a.confirmed_at IS NOT NULL THEN NULL WHEN a.title IS NOT NULL THEN 'ready_to_review' ELSE 'parse_incomplete' END AS draft_state,
  a.company_name, a.company_normalized AS norm, a.title, a.work_arrangement AS arr,
  et.label AS current, et.phase, cur.occurred_on AS last_update, applied.applied_on,
  CASE WHEN et.phase = 'in_progress' AND DATE '2026-12-02' - cur.occurred_on >= 30 THEN DATE '2026-12-02' - cur.occurred_on END AS no_update_days
FROM applications a
LEFT JOIN LATERAL (SELECT e.type, e.occurred_on FROM application_events e WHERE e.application_id = a.id ORDER BY e.occurred_on DESC, e.day_position DESC LIMIT 1) cur ON true
LEFT JOIN event_types et ON et.code = cur.type
LEFT JOIN LATERAL (SELECT min(e.occurred_on) AS applied_on FROM application_events e WHERE e.application_id = a.id AND e.type = 'applied') applied ON true
WHERE a.user_id = :A
ORDER BY a.created_at DESC;
COMMIT;

\echo '=== T2 Q2 Stripe timeline before reorder (rejection wrongly last? no: logged first) ==='
BEGIN;
SELECT set_config('app.user_id', :A, true);
SELECT e.type, e.occurred_on, e.day_position, e.detail FROM application_events e
WHERE e.application_id = '00000000-0000-7000-8000-000000001002' AND e.user_id = :A ORDER BY e.occurred_on, e.day_position;
COMMIT;

\echo '=== T3 Q4 reorder 2026-11-25: technical before rejected (swap; deferred unique) ==='
BEGIN;
SELECT set_config('app.user_id', :A, true);
UPDATE application_events e SET day_position = o.pos
FROM unnest((SELECT array_agg(id ORDER BY CASE type WHEN 'technical' THEN 1 ELSE 2 END)
             FROM application_events WHERE application_id = '00000000-0000-7000-8000-000000001002' AND occurred_on = '2026-11-25')) WITH ORDINALITY AS o(id, pos)
WHERE e.id = o.id AND e.application_id = '00000000-0000-7000-8000-000000001002' AND e.occurred_on = '2026-11-25' AND e.user_id = :A;
COMMIT;
BEGIN;
SELECT set_config('app.user_id', :A, true);
SELECT e.type, e.occurred_on, e.day_position, e.detail FROM application_events e
WHERE e.application_id = '00000000-0000-7000-8000-000000001002' ORDER BY e.occurred_on, e.day_position;
COMMIT;

\echo '=== T4 Q2b every timeline in one query ==='
BEGIN;
SELECT set_config('app.user_id', :A, true);
SELECT a.company_name, coalesce(json_agg(e.type ORDER BY e.occurred_on, e.day_position) FILTER (WHERE e.id IS NOT NULL), '[]') AS timeline
FROM applications a LEFT JOIN application_events e ON e.application_id = a.id
WHERE a.user_id = :A GROUP BY a.id ORDER BY a.created_at DESC;
COMMIT;

\echo '=== T5 isolation: Bob sees none of Alice''s rows ==='
BEGIN;
SELECT set_config('app.user_id', :B, true);
SELECT (SELECT count(*) FROM users) AS users_visible,
       (SELECT count(*) FROM resumes) AS resumes_visible,
       (SELECT count(*) FROM applications) AS apps_visible,
       (SELECT count(*) FROM application_events) AS events_visible,
       (SELECT count(*) FROM applications WHERE user_id = :A) AS alice_apps_visible;
COMMIT;

\echo '=== T6 isolation: Bob cannot change, steal or attach to Alice''s rows ==='
BEGIN;
SELECT set_config('app.user_id', :B, true);
DO $$ DECLARE n int; BEGIN
  UPDATE applications SET title = 'hacked' WHERE id = '00000000-0000-7000-8000-000000001001'; GET DIAGNOSTICS n = ROW_COUNT;
  IF n <> 0 THEN RAISE EXCEPTION 'FAIL T6a: updated % rows', n; END IF;
  DELETE FROM application_events WHERE user_id = '00000000-0000-7000-8000-00000000000a'; GET DIAGNOSTICS n = ROW_COUNT;
  IF n <> 0 THEN RAISE EXCEPTION 'FAIL T6b: deleted % rows', n; END IF;
  RAISE NOTICE 'PASS T6a/b: Bob updates and deletes of Alice''s rows affect 0 rows';
END $$;
DO $$ BEGIN
  INSERT INTO applications (id, user_id, title, company_name) VALUES (gen_random_uuid(), '00000000-0000-7000-8000-00000000000a', 'x', 'y');
  RAISE EXCEPTION 'FAIL T6c: inserted a row owned by Alice';
EXCEPTION WHEN insufficient_privilege THEN RAISE NOTICE 'PASS T6c: RLS WITH CHECK blocks inserting as Alice (%)', SQLERRM; END $$;
DO $$ BEGIN
  INSERT INTO application_events (id, user_id, application_id, type, occurred_on, day_position)
  VALUES (gen_random_uuid(), '00000000-0000-7000-8000-00000000000b', '00000000-0000-7000-8000-000000001001', 'offer', '2026-12-01', 1);
  RAISE EXCEPTION 'FAIL T6d: attached an event to Alice''s application';
EXCEPTION WHEN foreign_key_violation THEN RAISE NOTICE 'PASS T6d: composite FK blocks an event on Alice''s application (%)', SQLERRM; END $$;
COMMIT;

\echo '=== T7 fail closed: no app.user_id set -> zero rows, no error ==='
SELECT (SELECT count(*) FROM applications) AS apps, (SELECT count(*) FROM application_events) AS events, (SELECT count(*) FROM users) AS users;

\echo '=== T8 constraints and privileges (each must fail) ==='
BEGIN;
SELECT set_config('app.user_id', :A, true);
DO $$ BEGIN
  UPDATE applications SET confirmed_at = now() WHERE id = '00000000-0000-7000-8000-000000001005';
  RAISE EXCEPTION 'FAIL T8a';
EXCEPTION WHEN check_violation THEN RAISE NOTICE 'PASS T8a: cannot confirm a draft without title/company'; END $$;
DO $$ BEGIN
  UPDATE resumes SET is_default = true WHERE id = '00000000-0000-7000-8000-000000000102';
  RAISE EXCEPTION 'FAIL T8b';
EXCEPTION WHEN unique_violation THEN RAISE NOTICE 'PASS T8b: only one default resume per user'; END $$;
DO $$ BEGIN
  UPDATE resumes SET object_key = 'users/a/resume/evil.pdf' WHERE id = '00000000-0000-7000-8000-000000000101';
  RAISE EXCEPTION 'FAIL T8c';
EXCEPTION WHEN insufficient_privilege THEN RAISE NOTICE 'PASS T8c: resume file columns are immutable (%)', SQLERRM; END $$;
DO $$ BEGIN
  DELETE FROM resumes WHERE id = '00000000-0000-7000-8000-000000000102';
  RAISE EXCEPTION 'FAIL T8d';
EXCEPTION WHEN insufficient_privilege THEN RAISE NOTICE 'PASS T8d: resumes cannot be hard-deleted'; END $$;
DO $$ BEGIN
  UPDATE resumes SET deleted_at = now() WHERE id = '00000000-0000-7000-8000-000000000101';
  RAISE EXCEPTION 'FAIL T8e';
EXCEPTION WHEN check_violation THEN RAISE NOTICE 'PASS T8e: a deleted resume cannot stay default'; END $$;
DO $$ BEGIN
  UPDATE applications SET resume_id = '00000000-0000-7000-8000-000000000201' WHERE id = '00000000-0000-7000-8000-000000001003';
  RAISE EXCEPTION 'FAIL T8f';
EXCEPTION WHEN foreign_key_violation THEN RAISE NOTICE 'PASS T8f: cannot point an application at Bob''s resume'; END $$;
DO $$ BEGIN
  UPDATE event_types SET phase = 'closed' WHERE code = 'applied';
  RAISE EXCEPTION 'FAIL T8g';
EXCEPTION WHEN insufficient_privilege THEN RAISE NOTICE 'PASS T8g: event_types is read-only for the app'; END $$;
DO $$ BEGIN
  UPDATE users SET auth_subject = 'auth0|other' WHERE id = '00000000-0000-7000-8000-00000000000a';
  RAISE EXCEPTION 'FAIL T8h';
EXCEPTION WHEN insufficient_privilege THEN RAISE NOTICE 'PASS T8h: identity columns on users are not updatable'; END $$;
DO $$ BEGIN
  INSERT INTO application_events (id, user_id, application_id, type, occurred_on, day_position)
  VALUES (gen_random_uuid(), '00000000-0000-7000-8000-00000000000a', '00000000-0000-7000-8000-000000001003', 'ghosted', '2026-12-01', 1);
  RAISE EXCEPTION 'FAIL T8i';
EXCEPTION WHEN foreign_key_violation THEN RAISE NOTICE 'PASS T8i: unknown event types are rejected'; END $$;
COMMIT;

\echo '=== T9 duplicate position on a date fails at COMMIT (deferred) ==='
DO $$ BEGIN
  PERFORM set_config('app.user_id', '00000000-0000-7000-8000-00000000000a', true);
  INSERT INTO application_events (id, user_id, application_id, type, occurred_on, day_position)
  VALUES (gen_random_uuid(), '00000000-0000-7000-8000-00000000000a', '00000000-0000-7000-8000-000000001003', 'applied', '2026-11-28', 1);
  SET CONSTRAINTS application_events_order_unique IMMEDIATE;
  RAISE EXCEPTION 'FAIL T9';
EXCEPTION WHEN unique_violation THEN RAISE NOTICE 'PASS T9: no two events share a date + position'; END $$;

\echo '=== T10 resume soft delete (Q8) and updated_at trigger ==='
BEGIN;
SELECT set_config('app.user_id', :A, true);
SELECT updated_at AS before FROM resumes WHERE id = '00000000-0000-7000-8000-000000000101' \gset
SELECT pg_sleep(0.05);
UPDATE resumes SET deleted_at = now(), is_default = false WHERE id = '00000000-0000-7000-8000-000000000101' AND deleted_at IS NULL;
SELECT label, is_default, deleted_at IS NOT NULL AS deleted, updated_at > :'before'::timestamptz AS updated_at_moved
FROM resumes WHERE id = '00000000-0000-7000-8000-000000000101';
COMMIT;

\echo '=== T11 hard delete of an application cascades to its events ==='
BEGIN;
SELECT set_config('app.user_id', :A, true);
DELETE FROM applications WHERE id = '00000000-0000-7000-8000-000000001001';
SELECT count(*) AS amazon_events_left FROM application_events WHERE application_id = '00000000-0000-7000-8000-000000001001';
ROLLBACK;

\echo '=== T12 timeline query uses the unique index (seqscan disabled to force a plan on tiny tables) ==='
BEGIN;
SELECT set_config('app.user_id', :A, true);
SET LOCAL enable_seqscan = off;
EXPLAIN (COSTS OFF) SELECT e.type FROM application_events e
WHERE e.application_id = '00000000-0000-7000-8000-000000001002' AND e.user_id = :A ORDER BY e.occurred_on, e.day_position;
COMMIT;
