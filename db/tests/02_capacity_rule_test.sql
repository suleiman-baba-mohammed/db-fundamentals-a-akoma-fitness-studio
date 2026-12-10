-- Checks that no change to a booking or a session can leave a session holding more
-- standing bookings than its capacity. Runs inside a transaction that is rolled back.
-- Two bookings at the same moment are checked separately, by capacity_race.sh, because
-- that needs two connections.
--
-- Run from the repository root, after db/build.sql:
--   psql -h localhost -p 5433 -U postgres -d akoma -f db/tests/02_capacity_rule_test.sql

\set ON_ERROR_STOP on
\ir test_helpers.sql

BEGIN;

-- Session 9001 has 2 places; session 9002 has 1. Ids from 9001 up are never reached
-- by the studio's own data. Both are next week, because a session that has started
-- can no longer have its capacity changed (db/04_history_rules.sql).
INSERT INTO member (member_id, full_name, email, phone) OVERRIDING SYSTEM VALUE
VALUES (9001, 'Ama Darko', 'test.ama@example.com', '0244332211'),
       (9002, 'Kwame Owusu', 'test.kwame@example.com', '0201234567'),
       (9003, 'Esi Quaye', 'test.esi@example.com', '0244880007');
INSERT INTO staff (staff_id, full_name, role) OVERRIDING SYSTEM VALUE
VALUES (9001, 'Esi', 'front desk');
-- Every booking change below is made in Esi's name, as db/04_history_rules.sql requires.
SET LOCAL akoma.staff_id = '9001';
INSERT INTO trainer (trainer_id, full_name) OVERRIDING SYSTEM VALUE
VALUES (9001, 'Priscilla O.');
INSERT INTO class_type (class_type_id, name, default_capacity) OVERRIDING SYSTEM VALUE
VALUES (9001, 'Test Strength', 8);
INSERT INTO class_session (session_id, class_type_id, trainer_id, starts_at, capacity)
OVERRIDING SYSTEM VALUE
VALUES (9001, 9001, 9001, now() + interval '7 days', 2),
       (9002, 9001, 9001, now() + interval '8 days', 1);

\echo 'filling a session'
SELECT pg_temp.expect_accepted('first of two places',
    $$INSERT INTO booking (booking_id, member_id, session_id) OVERRIDING SYSTEM VALUE
      VALUES (9001, 9001, 9001)$$);
SELECT pg_temp.expect_accepted('second of two places',
    $$INSERT INTO booking (booking_id, member_id, session_id) OVERRIDING SYSTEM VALUE
      VALUES (9002, 9002, 9001)$$);
SELECT pg_temp.expect_refused('booking a full session',
    $$INSERT INTO booking (booking_id, member_id, session_id) OVERRIDING SYSTEM VALUE
      VALUES (9003, 9003, 9001)$$,
    '23514', 'booking_capacity');
SELECT pg_temp.expect_accepted('changing a standing booking without taking a new place',
    $$UPDATE booking SET status = 'booked' WHERE booking_id = 9001$$);

\echo 'cancelled bookings free their place'
SELECT pg_temp.expect_accepted('cancelling a booking',
    $$UPDATE booking SET status = 'cancelled', cancelled_at = now()
      WHERE booking_id = 9002$$);
SELECT pg_temp.expect_accepted('booking the place the cancellation freed',
    $$INSERT INTO booking (booking_id, member_id, session_id) OVERRIDING SYSTEM VALUE
      VALUES (9003, 9003, 9001)$$);
SELECT pg_temp.expect_refused('making a cancelled booking stand again in a full session',
    $$UPDATE booking SET status = 'booked', cancelled_at = NULL WHERE booking_id = 9002$$,
    '23514', 'booking_capacity');

\echo 'moving bookings between sessions'
SELECT pg_temp.expect_accepted('moving a booking into a session with a free place',
    $$UPDATE booking SET session_id = 9002 WHERE booking_id = 9003$$);
SELECT pg_temp.expect_refused('moving a booking into a full session',
    $$UPDATE booking SET session_id = 9002 WHERE booking_id = 9001$$,
    '23514', 'booking_capacity');

\echo 'changing a session''s capacity'
SELECT pg_temp.expect_accepted('raising capacity',
    $$UPDATE class_session SET capacity = 3 WHERE session_id = 9001$$);
SELECT pg_temp.expect_accepted('booking the place the raise added',
    $$UPDATE booking SET status = 'booked', cancelled_at = NULL WHERE booking_id = 9002$$);
SELECT pg_temp.expect_accepted('moving a booking into the last place',
    $$UPDATE booking SET session_id = 9001 WHERE booking_id = 9003$$);
SELECT pg_temp.expect_refused('lowering capacity below the bookings held',
    $$UPDATE class_session SET capacity = 2 WHERE session_id = 9001$$,
    '23514', 'booking_capacity');
SELECT pg_temp.expect_accepted('raising capacity again',
    $$UPDATE class_session SET capacity = 4 WHERE session_id = 9001$$);
SELECT pg_temp.expect_accepted('lowering capacity to exactly the bookings held',
    $$UPDATE class_session SET capacity = 3 WHERE session_id = 9001$$);

SELECT pg_temp.expect_true('no session holds more standing bookings than its capacity',
    $$SELECT bool_and(taken <= s.capacity)
      FROM class_session AS s
      CROSS JOIN LATERAL (SELECT count(*) AS taken
                          FROM booking AS b
                          WHERE b.session_id = s.session_id
                            AND b.status = 'booked') AS counted$$);

ROLLBACK;

\echo 'All capacity tests passed.'
