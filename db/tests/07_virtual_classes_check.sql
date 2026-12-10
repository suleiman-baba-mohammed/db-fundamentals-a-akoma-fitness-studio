-- The studio is about to offer virtual classes. This shows the schema already takes
-- them: a virtual class is added, booked and reported on with ordinary inserts and the
-- unchanged queries, and the capacity rule holds for it as for any class. A fingerprint
-- of every table, column, constraint, trigger and view is taken before and after, to
-- show nothing in the schema had to change. Runs inside a transaction that is rolled
-- back. It ends by running the five questions as they are, for the month of the virtual
-- classes: in questions 1 and 2, look for the virtual Yoga class at 11 of 40 places.
--
-- Run from the repository root, after db/build.sql:
--   psql -h localhost -p 5433 -U postgres -d akoma -f db/tests/07_virtual_classes_check.sql

\set ON_ERROR_STOP on
\ir test_helpers.sql

-- Everything the schema is made of, as one hash: a change to any table, column, type,
-- default, constraint, trigger or view changes it.
CREATE FUNCTION pg_temp.schema_fingerprint() RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT md5(string_agg(part, E'\n' ORDER BY part))
    FROM (
        SELECT format('column %s.%s %s %s %s', table_name, column_name, data_type,
                      is_nullable, column_default)
        FROM information_schema.columns
        WHERE table_schema = 'public'
        UNION ALL
        SELECT format('constraint %s %s', conname, pg_get_constraintdef(oid))
        FROM pg_constraint
        WHERE connamespace = 'public'::regnamespace
        UNION ALL
        SELECT format('trigger %s %s', tgname, pg_get_triggerdef(oid))
        FROM pg_trigger
        WHERE NOT tgisinternal
        UNION ALL
        SELECT format('view %s %s', viewname, definition)
        FROM pg_views
        WHERE schemaname = 'public'
    ) AS schema_part(part);
$$;

BEGIN;

SELECT pg_temp.schema_fingerprint() AS before_fingerprint \gset

INSERT INTO staff (staff_id, full_name, role) OVERRIDING SYSTEM VALUE
VALUES (9001, 'Esi (check)', 'front desk');
SET LOCAL akoma.staff_id = '9001';

\echo 'adding virtual classes'
SELECT pg_temp.expect_accepted('a 40-place virtual Yoga class, a week from today',
    $$INSERT INTO class_session (session_id, class_type_id, trainer_id, starts_at,
                                 capacity, delivery_mode, join_url)
      OVERRIDING SYSTEM VALUE
      SELECT 9001, ct.class_type_id, t.trainer_id,
             (current_date + 7 + time '06:30') AT TIME ZONE 'Africa/Accra',
             40, 'virtual', 'https://meet.example.com/akoma-yoga'
      FROM class_type AS ct, trainer AS t
      WHERE ct.name = 'Yoga' AND t.full_name = 'Comfort A.'$$);
SELECT pg_temp.expect_accepted('a 2-place virtual HIIT class the same evening',
    $$INSERT INTO class_session (session_id, class_type_id, trainer_id, starts_at,
                                 capacity, delivery_mode, join_url)
      OVERRIDING SYSTEM VALUE
      SELECT 9002, ct.class_type_id, t.trainer_id,
             (current_date + 7 + time '19:00') AT TIME ZONE 'Africa/Accra',
             2, 'virtual', 'https://meet.example.com/akoma-hiit'
      FROM class_type AS ct, trainer AS t
      WHERE ct.name = 'HIIT' AND t.full_name = 'Daniel K.'$$);
SELECT pg_temp.expect_true('the virtual Yoga class holds more than an in-person Yoga class',
    $$SELECT s.capacity > ct.default_capacity
      FROM class_session AS s JOIN class_type AS ct USING (class_type_id)
      WHERE s.session_id = 9001$$);

\echo 'booking them'
SELECT pg_temp.expect_accepted('all 11 members book the virtual Yoga class',
    $$INSERT INTO booking (member_id, session_id)
      SELECT member_id, 9001 FROM member$$);
SELECT pg_temp.expect_accepted('two members book the virtual HIIT class',
    $$INSERT INTO booking (member_id, session_id) VALUES (1, 9002), (2, 9002)$$);

\echo 'the capacity rule, for a virtual class'
SELECT pg_temp.expect_refused('a third member for 2 virtual places',
    $$INSERT INTO booking (member_id, session_id) VALUES (3, 9002)$$,
    '23514', 'booking_capacity');
SELECT pg_temp.expect_refused('lowering the virtual Yoga class below its 11 bookings',
    $$UPDATE class_session SET capacity = 10 WHERE session_id = 9001$$,
    '23514', 'booking_capacity');

\echo 'the history and the dispute timeline'
SELECT pg_temp.expect_true('each virtual booking is in the timeline, naming who made it',
    $$SELECT count(*) = 13 AND bool_and(recorded_by = 'Esi (check)')
      FROM booking_timeline
      WHERE class_starts_at_accra >= current_date + 7$$);

\echo 'the schema'
SELECT pg_temp.expect_true('no table, column, constraint, trigger or view changed',
    format('SELECT pg_temp.schema_fingerprint() = %L', :'before_fingerprint'));

\echo ''
\echo 'The five questions, unchanged, for the month of the virtual classes:'
SELECT (current_date + 7)::text AS today \gset
\ir ../queries/business_questions.sql

ROLLBACK;
