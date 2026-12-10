-- Checks the rules for a member who leaves: leaving is a LEFT plan period, a member who
-- has left cannot be booked, and a member cannot leave while holding a booking for a
-- class still to come. Runs inside a transaction that is rolled back.
--
-- Run from the repository root, after db/build.sql:
--   psql -h localhost -p 5433 -U postgres -d akoma -At -f db/tests/05_member_leaving_test.sql

\set ON_ERROR_STOP on
\ir test_helpers.sql

BEGIN;

-- Ids from 9001 up are never reached by the studio's own data. Dates are counted from
-- today, because a plan period, leaving included, cannot start in the past.
INSERT INTO staff (staff_id, full_name, role) OVERRIDING SYSTEM VALUE
VALUES (9001, 'Esi', 'front desk');
SET LOCAL akoma.staff_id = '9001';
INSERT INTO plan (plan_id, code, billing) OVERRIDING SYSTEM VALUE
VALUES (9001, 'TEST_MONTHLY', 'per month');
INSERT INTO member (member_id, full_name, email, phone) OVERRIDING SYSTEM VALUE
VALUES (9001, 'Kojo Anane', 'test.kojo@example.com', '0201110002'),
       (9002, 'Abena Osei', 'test.abena@example.com', '0209990003');
INSERT INTO membership (member_id, valid_from, plan_id)
VALUES (9001, current_date, 9001),
       (9002, current_date, 9001);
INSERT INTO trainer (trainer_id, full_name) OVERRIDING SYSTEM VALUE
VALUES (9001, 'Daniel K.');
INSERT INTO class_type (class_type_id, name, default_capacity) OVERRIDING SYSTEM VALUE
VALUES (9001, 'Test Spin', 10);
-- Session 9001 is today at 23:00 Accra time, before Kojo leaves tomorrow; 9002 and 9003
-- come after.
INSERT INTO class_session (session_id, class_type_id, trainer_id, starts_at, capacity)
OVERRIDING SYSTEM VALUE
VALUES (9001, 9001, 9001, (current_date + time '23:00') AT TIME ZONE 'Africa/Accra', 10),
       (9002, 9001, 9001, (current_date + 10 + time '07:00') AT TIME ZONE 'Africa/Accra', 10),
       (9003, 9001, 9001, (current_date + 20 + time '07:00') AT TIME ZONE 'Africa/Accra', 10);
INSERT INTO booking (booking_id, member_id, session_id) OVERRIDING SYSTEM VALUE
VALUES (9001, 9001, 9001),
       (9002, 9001, 9002);

\echo 'the LEFT plan'
SELECT pg_temp.expect_true('LEFT is a plan, with no price',
    $$SELECT NOT EXISTS (SELECT FROM plan_price AS pr JOIN plan AS p USING (plan_id)
                         WHERE p.code = 'LEFT')
             AND EXISTS (SELECT FROM plan WHERE code = 'LEFT')$$);

\echo 'leaving'
SELECT pg_temp.expect_refused('leaving while booked for a class still to come',
    $$INSERT INTO membership (member_id, valid_from, plan_id)
      SELECT 9001, current_date + 1, plan_id FROM plan WHERE code = 'LEFT'$$,
    '23514', 'membership_left_without_bookings');
SELECT pg_temp.expect_accepted('cancelling that booking',
    $$UPDATE booking SET status = 'cancelled', cancelled_at = now() WHERE booking_id = 9002$$);
SELECT pg_temp.expect_accepted('leaving from tomorrow, keeping tonight''s class',
    $$INSERT INTO membership (member_id, valid_from, plan_id)
      SELECT 9001, current_date + 1, plan_id FROM plan WHERE code = 'LEFT'$$);
SELECT pg_temp.expect_true('Kojo''s plan is TEST_MONTHLY today and LEFT from tomorrow',
    $$SELECT NOT member_had_left_on(9001, current_date)
             AND member_had_left_on(9001, current_date + 1)
             AND member_had_left_on(9001, current_date + 365)$$);
SELECT pg_temp.expect_true('nothing about Kojo was removed',
    $$SELECT (SELECT count(*) FROM membership WHERE member_id = 9001) = 2
         AND (SELECT count(*) FROM booking WHERE member_id = 9001) = 2
         AND EXISTS (SELECT FROM member WHERE member_id = 9001)$$);

\echo 'a member who has left cannot be booked'
SELECT pg_temp.expect_refused('booking a class after leaving',
    $$INSERT INTO booking (member_id, session_id) VALUES (9001, 9003)$$,
    '23514', 'booking_member_not_left');
SELECT pg_temp.expect_refused('making a cancelled booking stand again after leaving',
    $$UPDATE booking SET status = 'booked', cancelled_at = NULL WHERE booking_id = 9002$$,
    '23514', 'booking_member_not_left');
SELECT pg_temp.expect_refused('moving tonight''s booking to a class after leaving',
    $$UPDATE booking SET session_id = 9003 WHERE booking_id = 9001$$,
    '23514', 'booking_member_not_left');
SELECT pg_temp.expect_accepted('cancelling tonight''s booking',
    $$UPDATE booking SET status = 'cancelled', cancelled_at = now() WHERE booking_id = 9001$$);
SELECT pg_temp.expect_accepted('a member who has not left books the same class',
    $$INSERT INTO booking (member_id, session_id) VALUES (9002, 9003)$$);

\echo 'returning'
SELECT pg_temp.expect_accepted('Kojo rejoins on TEST_MONTHLY from day 15',
    $$INSERT INTO membership (member_id, valid_from, plan_id)
      VALUES (9001, current_date + 15, 9001)$$);
SELECT pg_temp.expect_refused('still refused for a class while he was away',
    $$INSERT INTO booking (member_id, session_id) VALUES (9001, 9002)$$,
    '23514', 'booking_member_not_left');
SELECT pg_temp.expect_accepted('booked again for a class after he returns',
    $$INSERT INTO booking (member_id, session_id) VALUES (9001, 9003)$$);

ROLLBACK;

\echo 'All member leaving tests passed.'
