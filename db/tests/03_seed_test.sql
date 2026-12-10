-- Checks that the load of the old exports produced what MODEL.md says it should.
-- Run after db/build.sql, from the repository root:
--   psql -h localhost -p 5433 -U postgres -d akoma -At -f db/tests/03_seed_test.sql
-- Reads only; the transaction is rolled back all the same.

\set ON_ERROR_STOP on
\ir test_helpers.sql

BEGIN;

\echo 'row counts'
SELECT pg_temp.expect_true('11 members: Kwame Owusu once, not twice',
    $$SELECT count(*) = 11 FROM member$$);
SELECT pg_temp.expect_true('6 notes, one for each member who has one',
    $$SELECT count(*) = 6 AND count(DISTINCT member_id) = 6 FROM member_note$$);
SELECT pg_temp.expect_true('20 class sessions, 5 class types, 3 trainers',
    $$SELECT (SELECT count(*) FROM class_session) = 20
         AND (SELECT count(*) FROM class_type) = 5
         AND (SELECT count(*) FROM trainer) = 3$$);
-- LEFT, added by db/05_member_leaving.sql, is not in the export and has no price.
SELECT pg_temp.expect_true('the export''s 3 plans, each with one price',
    $$SELECT (SELECT count(*) FROM plan WHERE code <> 'LEFT') = 3
         AND (SELECT count(*) FROM plan_price) = 3$$);
SELECT pg_temp.expect_true('93 of the 95 bookings loaded',
    $$SELECT count(*) = 93 FROM booking$$);

\echo 'refused bookings'
SELECT pg_temp.expect_true('booking 95, Kwame Owusu''s second Pilates booking, not loaded',
    $$SELECT NOT EXISTS (SELECT FROM booking WHERE booking_id = 95)$$);
SELECT pg_temp.expect_true('booking 94, the ninth in an 8-place session, not loaded',
    $$SELECT NOT EXISTS (SELECT FROM booking WHERE booking_id = 94)$$);
SELECT pg_temp.expect_true('Strength on 2025-02-07 12:00 Accra time holds 8 bookings for 8 places',
    $$SELECT count(*) = 8 AND min(s.capacity) = 8
      FROM booking AS b
      JOIN class_session AS s USING (session_id)
      JOIN class_type AS ct USING (class_type_id)
      WHERE ct.name = 'Strength' AND s.starts_at = '2025-02-07 12:00 Africa/Accra'$$);
SELECT pg_temp.expect_true('no session holds more bookings than its capacity',
    $$SELECT NOT EXISTS (
          SELECT FROM class_session AS s
          WHERE s.capacity < (SELECT count(*) FROM booking AS b
                              WHERE b.session_id = s.session_id AND b.status = 'booked'))$$);
-- Reads the counter without drawing from it: a number drawn is never given back, even
-- when the transaction is rolled back, so drawing one would change the next run.
SELECT pg_temp.expect_true('new bookings are numbered after 95, the highest exported number',
    $$SELECT pg_sequence_last_value(pg_get_serial_sequence('booking', 'booking_id')) >= 95$$);

\echo 'plan history'
SELECT pg_temp.expect_true('Kwame Owusu: PAY_AS_YOU_GO from 2025-01-20, MONTHLY from 2025-02-10',
    $$SELECT array_agg(p.code || ' ' || ms.valid_from ORDER BY ms.valid_from)
           = ARRAY['PAY_AS_YOU_GO 2025-01-20', 'MONTHLY 2025-02-10']
      FROM membership AS ms
      JOIN member AS m USING (member_id)
      JOIN plan AS p USING (plan_id)
      WHERE m.email = 'kwame.o@example.com'$$);
SELECT pg_temp.expect_true('Yaa Boateng moved from MONTHLY to CLASS_PACK on 2025-02-14, recorded by the owner',
    $$SELECT ms.valid_from = '2025-02-14' AND p.code = 'CLASS_PACK' AND s.role = 'owner'
      FROM membership AS ms
      JOIN member AS m USING (member_id)
      JOIN plan AS p USING (plan_id)
      JOIN staff AS s ON s.staff_id = ms.recorded_by_staff_id
      WHERE m.email = 'yaa.b@example.com' AND ms.valid_from > '2025-01-20'$$);
SELECT pg_temp.expect_true('every member''s first plan starts on 2025-01-20, with no author',
    $$SELECT bool_and(first.valid_from = '2025-01-20' AND first.recorded_by_staff_id IS NULL)
      FROM (SELECT DISTINCT ON (member_id) valid_from, recorded_by_staff_id
            FROM membership ORDER BY member_id, valid_from) AS first$$);
SELECT pg_temp.expect_true('every member has a plan',
    $$SELECT NOT EXISTS (SELECT FROM member AS m
                         WHERE NOT EXISTS (SELECT FROM membership AS ms
                                           WHERE ms.member_id = m.member_id))$$);

\echo 'unknown values stay unknown'
SELECT pg_temp.expect_true('imported bookings have no booked_at',
    $$SELECT count(*) = 0 FROM booking WHERE booked_at IS NOT NULL$$);
SELECT pg_temp.expect_true('imported notes have no date or author',
    $$SELECT count(*) = 0 FROM member_note
      WHERE written_at IS NOT NULL OR written_by_staff_id IS NOT NULL$$);
SELECT pg_temp.expect_true('imported prices have no author or time',
    $$SELECT count(*) = 0 FROM plan_price
      WHERE set_by_staff_id IS NOT NULL OR set_at IS NOT NULL$$);

ROLLBACK;

\echo 'All seed tests passed.'
