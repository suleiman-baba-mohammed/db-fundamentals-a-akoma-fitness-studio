-- Measures what is wrong with keeping Akoma's records in the spreadsheet exports.
-- Each probe runs against the unchanged copies in the raw schema (01_load_raw.sql).
--
-- Run from the repository root, after 01_load_raw.sql:
--   psql -h localhost -p 5433 -U postgres -d akoma -f explore/02_probes.sql

\set ON_ERROR_STOP on
\pset footer on

\echo
\echo '=== Probe 1: bookings per class session against its capacity'
-- One output row per session; over_capacity is true where the session holds more
-- bookings than its stated capacity.
SELECT class_name,
       trainer,
       class_datetime,
       class_capacity::int AS capacity,
       count(*) AS bookings,
       count(*) > class_capacity::int AS over_capacity
FROM raw.class_bookings
GROUP BY class_name, trainer, class_datetime, class_capacity
ORDER BY class_datetime;

\echo
\echo '=== Probe 2a: the same member booked into the same session more than once'
-- Emails are compared ignoring letter case, because the same person can be typed
-- as kwame.o@ and KWAME.O@.
SELECT lower(member_email) AS member_email_ignoring_case,
       class_name,
       class_datetime,
       count(*) AS times_booked,
       string_agg(booking_id || ' as ' || member_email, ', ' ORDER BY booking_id::int) AS bookings
FROM raw.class_bookings
GROUP BY lower(member_email), class_name, class_datetime
HAVING count(*) > 1;

\echo
\echo '=== Probe 2b: how many members there appear to be, by exact email and ignoring case'
SELECT count(DISTINCT member_email) AS emails_exact,
       count(DISTINCT lower(member_email)) AS emails_ignoring_case
FROM raw.class_bookings;

\echo
\echo '=== Probe 3a: member details repeated on every booking row'
-- A distinct count above 1 would mean the copies of one member's details disagree.
SELECT lower(member_email) AS member_email_ignoring_case,
       count(*) AS rows_repeating_details,
       count(DISTINCT member_name) AS names,
       count(DISTINCT member_phone) AS phones,
       count(DISTINCT current_plan) AS plans,
       count(DISTINCT member_notes) AS notes
FROM raw.class_bookings
GROUP BY lower(member_email)
ORDER BY rows_repeating_details DESC, member_email_ignoring_case;

\echo
\echo '=== Probe 3b: class details repeated on every booking row'
-- Shows whether capacity and trainer vary within one kind of class.
SELECT class_name,
       count(*) AS rows_repeating_details,
       count(DISTINCT class_datetime) AS sessions,
       string_agg(DISTINCT class_capacity, ', ') AS capacities_seen,
       string_agg(DISTINCT trainer, ', ') AS trainers_seen
FROM raw.class_bookings
GROUP BY class_name
ORDER BY class_name;

\echo
\echo '=== Probe 3c: does a note belong to the member or to the class?'
-- notes_per_member counts distinct notes one member has across all their classes;
-- notes_per_session counts distinct notes inside one session.
SELECT 'most distinct notes for one member' AS measure,
       max(notes) AS value
FROM (SELECT count(DISTINCT member_notes) AS notes
      FROM raw.class_bookings
      GROUP BY lower(member_email)) AS per_member
UNION ALL
SELECT 'most distinct notes in one session',
       max(notes)
FROM (SELECT count(DISTINCT member_notes) AS notes
      FROM raw.class_bookings
      GROUP BY class_name, class_datetime) AS per_session;

\echo
\echo '=== Probe 4: current_plan shows the wrong plan for bookings made before a plan change'
-- A booking dated before the change happened under old_plan, but the export
-- shows the member's plan as it is today.
SELECT b.booking_id::int AS booking_id,
       b.member_name,
       b.class_name,
       b.class_datetime,
       b.current_plan AS plan_shown_in_export,
       c.old_plan AS plan_on_that_date,
       c.changed_on
FROM raw.class_bookings AS b
JOIN raw.plan_changes AS c
  ON lower(c.member_email) = lower(b.member_email)
WHERE b.class_datetime::timestamp < c.changed_on::date
ORDER BY b.member_name, b.class_datetime, b.booking_id::int;

\echo
\echo '=== Probe 5a: sessions with no bookings, which the export cannot show'
-- Every session in the export exists only because someone booked it, so the
-- smallest session still has bookings.
SELECT min(bookings) AS fewest_bookings_in_any_session
FROM (SELECT count(*) AS bookings
      FROM raw.class_bookings
      GROUP BY class_name, class_datetime) AS per_session;

\echo
\echo '=== Probe 5b: the columns the plans export keeps'
-- No date or author column: an old price is overwritten with no record of who
-- changed it or when.
SELECT column_name
FROM information_schema.columns
WHERE table_schema = 'raw' AND table_name = 'plans'
ORDER BY ordinal_position;

\echo
\echo '=== Probe 5c: who the plan-change log says made each change'
-- The log names people by first name only, so a match here shows the name is
-- ambiguous, not that the member made the change.
SELECT c.changed_by,
       EXISTS (SELECT 1
               FROM raw.class_bookings AS b
               WHERE b.member_name LIKE '%' || substring(c.changed_by FROM '\((.*)\)') || '%')
           AS first_name_matches_a_member
FROM raw.plan_changes AS c
ORDER BY c.changed_on;
