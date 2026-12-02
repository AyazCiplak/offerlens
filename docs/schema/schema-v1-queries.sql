-- =============================================================================
-- Offerlens · Schema v1 · Key queries (DRAFT for review) · 2026-12-02
-- Run by the API as `offerlens_app`, inside a transaction that first runs
--   SELECT set_config('app.user_id', :user_id, true);
-- Every query also filters by user_id explicitly (ADR-007: app scoping + RLS).
-- Parameters are shown as :name (JdbcClient named parameters).
-- :today = the user's local date, sent by the API (not the server's UTC date).
-- =============================================================================


-- Q1 · Dashboard list: confirmed applications and drafts, newest first ---------
-- current stage = latest event by (occurred_on, day_position)
-- applied date  = earliest Applied event
-- no update     = current phase is in_progress and 30+ days old (P0 Q10)
-- draft state   = derived from the draft's fields (D6a)
SELECT
  a.id,
  (a.confirmed_at IS NULL)                                   AS is_draft,
  CASE
    WHEN a.confirmed_at IS NOT NULL THEN NULL
    WHEN a.title IS NOT NULL        THEN 'ready_to_review'
    ELSE                                 'parse_incomplete'  -- retry, fill in by hand, or delete
  END                                                        AS draft_state,
  a.title,
  a.company_name,
  a.location,
  a.work_arrangement,
  cur.type                                                   AS current_type,
  et.label                                                   AS current_label,
  et.phase                                                   AS current_phase,
  cur.occurred_on                                            AS last_update_on,
  applied.applied_on,
  CASE
    WHEN et.phase = 'in_progress' AND :today - cur.occurred_on >= 30
    THEN :today - cur.occurred_on
  END                                                        AS no_update_days,
  a.created_at
FROM applications a
LEFT JOIN LATERAL (
  SELECT e.type, e.occurred_on
  FROM application_events e
  WHERE e.application_id = a.id
  ORDER BY e.occurred_on DESC, e.day_position DESC
  LIMIT 1
) cur ON true
LEFT JOIN event_types et ON et.code = cur.type
LEFT JOIN LATERAL (
  SELECT min(e.occurred_on) AS applied_on
  FROM application_events e
  WHERE e.application_id = a.id AND e.type = 'applied'
) applied ON true
WHERE a.user_id = :user_id
ORDER BY a.created_at DESC;


-- Q2 · Timeline of one application (success criterion 5) ----------------------
SELECT e.id, e.type, et.label, et.phase, e.occurred_on, e.day_position, e.detail
FROM application_events e
JOIN event_types et ON et.code = e.type
WHERE e.application_id = :application_id
  AND e.user_id = :user_id
ORDER BY e.occurred_on, e.day_position;


-- Q2b · Every application's ordered timeline in one query (also criterion 5) --
SELECT
  a.id,
  a.title,
  coalesce(
    json_agg(json_build_object(
      'type', e.type, 'occurred_on', e.occurred_on, 'detail', e.detail)
      ORDER BY e.occurred_on, e.day_position)
    FILTER (WHERE e.id IS NOT NULL),
    '[]') AS timeline
FROM applications a
LEFT JOIN application_events e ON e.application_id = a.id
WHERE a.user_id = :user_id
GROUP BY a.id, a.title
ORDER BY a.created_at DESC;


-- Q3 · Add an event: appended last within its date -----------------------------
INSERT INTO application_events (id, user_id, application_id, type, occurred_on, day_position, detail)
SELECT :id, :user_id, :application_id, :type, :occurred_on,
       coalesce(max(day_position), 0) + 1, :detail
FROM application_events
WHERE application_id = :application_id AND occurred_on = :occurred_on;


-- Q4 · Reorder the events of one date (one transaction) ------------------------
-- :ordered_ids = that date's event ids in their new order. The API first checks
-- the count matches the date's events; the deferred unique constraint allows
-- the swap and is verified at COMMIT.
UPDATE application_events e
SET day_position = o.pos
FROM unnest(CAST(:ordered_ids AS uuid[])) WITH ORDINALITY AS o(id, pos)
WHERE e.id = o.id
  AND e.application_id = :application_id
  AND e.occurred_on = :occurred_on
  AND e.user_id = :user_id;


-- Q5 · Change an event's date: moves to the end of its new date ----------------
UPDATE application_events
SET occurred_on  = :new_date,
    day_position = (SELECT coalesce(max(day_position), 0) + 1
                    FROM application_events
                    WHERE application_id = :application_id AND occurred_on = :new_date)
WHERE id = :event_id AND user_id = :user_id;


-- Q6 · Confirm a draft (one transaction with Q3 for the first event) ----------
-- Fails the D6 CHECK if title or company is missing.
UPDATE applications
SET confirmed_at = now(), resume_id = :resume_id   -- resume set when marking applied
WHERE id = :application_id AND user_id = :user_id AND confirmed_at IS NULL;
-- then Q3 with type 'saved' or 'applied'


-- Q7 · Sign-in: find or create the user (transaction sets app.auth_subject) ---
-- SELECT set_config('app.auth_subject', :sub, true);
SELECT id FROM users WHERE auth_subject = :sub;
-- if none:
INSERT INTO users (id, auth_subject, email, display_name)
VALUES (:new_id, :sub, :email, :display_name);
-- email refresh, written only when it changed (D4):
UPDATE users SET email = :email
WHERE auth_subject = :sub AND email IS DISTINCT FROM :email;
-- then: SELECT set_config('app.user_id', <id>, true) for the rest of the request


-- Q8 · Delete a resume (soft) — clears default in the same statement ----------
UPDATE resumes
SET deleted_at = now(), is_default = false
WHERE id = :resume_id AND user_id = :user_id AND deleted_at IS NULL;


-- Q9 · Set the default resume (one transaction) -------------------------------
UPDATE resumes SET is_default = false WHERE user_id = :user_id AND is_default;
UPDATE resumes SET is_default = true
WHERE id = :resume_id AND user_id = :user_id AND deleted_at IS NULL;
