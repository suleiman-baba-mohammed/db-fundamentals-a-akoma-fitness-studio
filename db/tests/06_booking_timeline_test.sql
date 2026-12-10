-- Checks the dispute timeline: every booking appears, imported ones with no invented
-- time or author, and each change made since the load is shown in order with who made
-- it and the plan and price that day. Runs inside a transaction that is rolled back.
--
-- Run from the repository root, after db/build.sql:
--   psql -h localhost -p 5433 -U postgres -d akoma -At -f db/tests/06_booking_timeline_test.sql

\set ON_ERROR_STOP on
\ir test_helpers.sql

BEGIN;

\echo 'the imported bookings'
SELECT pg_temp.expect_true('every booking appears, once, as booked',
    $$SELECT (SELECT count(*) FROM booking_timeline) = (SELECT count(*) FROM booking)
         AND (SELECT count(DISTINCT booking_id) FROM booking_timeline WHERE event = 'booked')
             = (SELECT count(*) FROM booking)$$);
SELECT pg_temp.expect_true('an imported booking has no invented time or author',
    $$SELECT bool_and(happened_at IS NULL AND recorded_by IS NULL AND audit_id IS NULL)
      FROM booking_timeline$$);
SELECT pg_temp.expect_true(
    'Kwame''s 10 bookings: 4 on PAY_AS_YOU_GO at 25, then 6 on MONTHLY at 200',
    $$SELECT count(*) = 10
         AND count(*) FILTER (WHERE plan = 'PAY_AS_YOU_GO' AND price_ghs = 25
                                AND class_starts_at_accra < '2025-02-10') = 4
         AND count(*) FILTER (WHERE plan = 'MONTHLY' AND price_ghs = 200
                                AND class_starts_at_accra >= '2025-02-10') = 6
      FROM booking_timeline
      WHERE member_email = 'kwame.o@example.com'$$);

-- Ids from 9001 up are never reached by the studio's own data. Dates are counted from
-- today, because a plan or price cannot start in the past.
INSERT INTO staff (staff_id, full_name, role) OVERRIDING SYSTEM VALUE
VALUES (9001, 'Esi (test)', 'front desk');
SET LOCAL akoma.staff_id = '9001';
INSERT INTO plan (plan_id, code, billing) OVERRIDING SYSTEM VALUE
VALUES (9001, 'TEST_MONTHLY', 'per month');
INSERT INTO plan_price (plan_id, valid_from, price_ghs)
VALUES (9001, current_date, 300);
INSERT INTO member (member_id, full_name, email, phone) OVERRIDING SYSTEM VALUE
VALUES (9001, 'Adwoa Mensah', 'test.adwoa@example.com', '0240000009');
INSERT INTO membership (member_id, valid_from, plan_id)
VALUES (9001, current_date, 9001);
INSERT INTO trainer (trainer_id, full_name) OVERRIDING SYSTEM VALUE
VALUES (9001, 'Test trainer');
INSERT INTO class_type (class_type_id, name, default_capacity) OVERRIDING SYSTEM VALUE
VALUES (9001, 'Test Spin', 10), (9002, 'Test Yoga', 1);
INSERT INTO class_session (session_id, class_type_id, trainer_id, starts_at, capacity)
OVERRIDING SYSTEM VALUE
VALUES (9001, 9001, 9001, (current_date + 10 + time '18:00') AT TIME ZONE 'Africa/Accra', 10),
       (9002, 9002, 9001, (current_date + 12 + time '18:00') AT TIME ZONE 'Africa/Accra', 1);

\echo 'changes made since the load'
SELECT pg_temp.expect_accepted('Adwoa books Test Spin, moves to Test Yoga, cancels and books again',
    $$INSERT INTO booking (booking_id, member_id, session_id) OVERRIDING SYSTEM VALUE
      VALUES (9001, 9001, 9001);
      UPDATE booking SET session_id = 9002 WHERE booking_id = 9001;
      UPDATE booking SET status = 'cancelled', cancelled_at = now() WHERE booking_id = 9001;
      UPDATE booking SET status = 'booked', cancelled_at = NULL WHERE booking_id = 9001$$);
SELECT pg_temp.expect_true('the four events, in order, with where the move came from',
    $$SELECT string_agg(event || ' ' || class || coalesce(' from ' || moved_from_class, ''),
                        ', ' ORDER BY audit_id)
             = 'booked Test Spin, moved Test Yoga from Test Spin, '
               'cancelled Test Yoga, booked again Test Yoga'
      FROM booking_timeline
      WHERE booking_id = 9001$$);
SELECT pg_temp.expect_true('each names Esi, its time, and the plan and price that day',
    $$SELECT count(*) = 4
         AND bool_and(recorded_by = 'Esi (test)' AND happened_at IS NOT NULL
                      AND plan = 'TEST_MONTHLY' AND price_ghs = 300)
      FROM booking_timeline
      WHERE booking_id = 9001$$);

\echo 'an imported booking changed since the load'
SELECT pg_temp.expect_accepted('Kwame''s imported HIIT booking is moved to Test Spin',
    $$UPDATE booking SET session_id = 9001 WHERE booking_id = 2$$);
SELECT pg_temp.expect_true('it was booked for HIIT, with no time, then moved by Esi',
    $$SELECT string_agg(event || ' ' || class || coalesce(' from ' || moved_from_class, '')
                            || ' by ' || coalesce(recorded_by, 'unknown'),
                        ', ' ORDER BY happened_at NULLS FIRST, audit_id)
             = 'booked HIIT by unknown, moved Test Spin from HIIT by Esi (test)'
      FROM booking_timeline
      WHERE booking_id = 2$$);

\echo 'a refused booking'
SELECT pg_temp.expect_refused('Kwame tries to book the full Test Yoga class',
    $$INSERT INTO booking (member_id, session_id) VALUES (8, 9002)$$,
    '23514', 'booking_capacity');
SELECT pg_temp.expect_true('leaves nothing in the timeline',
    $$SELECT NOT EXISTS (SELECT FROM booking_timeline
                         WHERE member_id = 8 AND class = 'Test Yoga')$$);

ROLLBACK;

\echo 'All booking timeline tests passed.'
