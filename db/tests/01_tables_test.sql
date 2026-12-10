-- Tries each row the tables must refuse and checks it is refused by the expected
-- constraint. Runs inside a transaction that is rolled back, so the database is left
-- as it was. A refusal that does not happen, or comes from the wrong constraint,
-- stops the script with an error.
--
-- Run from the repository root, after db/build.sql:
--   psql -h localhost -p 5433 -U postgres -d akoma -f db/tests/01_tables_test.sql

\set ON_ERROR_STOP on
\ir test_helpers.sql

BEGIN;

-- Rows for the tests below to collide with. They take fixed ids from 9001 up, which
-- the studio's own data never reaches, so the tests can name them directly; a plain
-- insert would take the next identity number, which changes from run to run.
INSERT INTO member (member_id, full_name, email, phone) OVERRIDING SYSTEM VALUE
VALUES (9001, 'Kwame Owusu', 'test.kwame@example.com', '0201234567'),
       -- Has a booking but no plan, so deleting her reaches the booking rule rather
       -- than the plan-history rule.
       (9002, 'Ama Darko', 'test.ama@example.com', '0244332211'),
       -- Has only a note, so deleting her reaches the note rule.
       (9003, 'Akosua Mensah', 'test.akosua@example.com', '0244000111');
INSERT INTO staff (staff_id, full_name, role) OVERRIDING SYSTEM VALUE
VALUES (9001, 'Esi', 'front desk');
-- Every change below is made in Esi's name, as db/04_history_rules.sql requires.
SET LOCAL akoma.staff_id = '9001';
INSERT INTO member_note (note_id, member_id, note) OVERRIDING SYSTEM VALUE
VALUES (9001, 9003, 'Knee injury, avoid high-impact moves');
INSERT INTO plan (plan_id, code, billing) OVERRIDING SYSTEM VALUE
VALUES (9001, 'TEST_MONTHLY', 'per month');
-- Prices and plan periods start today, because the history rules refuse a start date
-- in the past.
INSERT INTO plan_price (plan_id, valid_from, price_ghs)
VALUES (9001, current_date, 200);
INSERT INTO membership (member_id, valid_from, plan_id)
VALUES (9001, current_date, 9001);
INSERT INTO trainer (trainer_id, full_name) OVERRIDING SYSTEM VALUE
VALUES (9001, 'Priscilla O.');
INSERT INTO class_type (class_type_id, name, default_capacity) OVERRIDING SYSTEM VALUE
VALUES (9001, 'Test Strength', 8);
INSERT INTO class_session (session_id, class_type_id, trainer_id, starts_at, capacity)
OVERRIDING SYSTEM VALUE
VALUES (9001, 9001, 9001, '2025-02-07 12:00+00', 8);
INSERT INTO booking (booking_id, member_id, session_id) OVERRIDING SYSTEM VALUE
VALUES (9001, 9001, 9001),
       (9002, 9002, 9001);

\echo 'member'
SELECT pg_temp.expect_refused('upper-case email',
    $$INSERT INTO member (full_name, email, phone)
      VALUES ('Kwame Owusu', 'TEST.KWAME@example.com', '0201234567')$$,
    '23514', 'member_email_lower_case_ck');
SELECT pg_temp.expect_refused('email already used',
    $$INSERT INTO member (full_name, email, phone)
      VALUES ('Someone Else', 'test.kwame@example.com', '0200000000')$$,
    '23505', 'member_email_uk');
SELECT pg_temp.expect_refused('email without @',
    $$INSERT INTO member (full_name, email, phone)
      VALUES ('Esi Quaye', 'esi.q.example.com', '0244880007')$$,
    '23514', 'member_email_shape_ck');
SELECT pg_temp.expect_refused('blank name',
    $$INSERT INTO member (full_name, email, phone)
      VALUES ('  ', 'blank@example.com', '0200000000')$$,
    '23514', 'member_full_name_not_blank_ck');
SELECT pg_temp.expect_refused('blank phone',
    $$INSERT INTO member (full_name, email, phone)
      VALUES ('Someone Else', 'blank.phone@example.com', '   ')$$,
    '23514', 'member_phone_not_blank_ck');
SELECT pg_temp.expect_refused('deleting a member who has a plan history',
    $$DELETE FROM member WHERE member_id = 9001$$,
    '23503', 'membership_member_fk');
SELECT pg_temp.expect_refused('deleting a member who has bookings',
    $$DELETE FROM member WHERE member_id = 9002$$,
    '23503', 'booking_member_fk');

\echo 'plan and plan_price'
SELECT pg_temp.expect_refused('plan code already used',
    $$INSERT INTO plan (code, billing) VALUES ('TEST_MONTHLY', 'per month')$$,
    '23505', 'plan_code_uk');
SELECT pg_temp.expect_refused('lower-case plan code',
    $$INSERT INTO plan (code, billing) VALUES ('test_monthly', 'per month')$$,
    '23514', 'plan_code_upper_case_ck');
SELECT pg_temp.expect_refused('price of zero',
    $$INSERT INTO plan_price (plan_id, valid_from, price_ghs)
      VALUES (9001, current_date + 30, 0)$$,
    '23514', 'plan_price_positive_ck');
SELECT pg_temp.expect_refused('two prices starting the same day',
    $$INSERT INTO plan_price (plan_id, valid_from, price_ghs)
      VALUES (9001, current_date, 220)$$,
    '23505', 'plan_price_pk');
SELECT pg_temp.expect_refused('price for a plan that does not exist',
    $$INSERT INTO plan_price (plan_id, valid_from, price_ghs)
      VALUES (9999, current_date + 30, 50)$$,
    '23503', 'plan_price_plan_fk');
-- The history rules (db/04_history_rules.sql) refuse deleting any plan or any session
-- that has started before a foreign key is checked. Each of these two tests switches
-- that rule off for its own statement only, so it is the foreign key that answers.
SELECT pg_temp.expect_refused('deleting a plan that has prices',
    $$ALTER TABLE plan DISABLE TRIGGER plan_insert_only;
      DELETE FROM plan WHERE plan_id = 9001$$,
    '23503', 'plan_price_plan_fk');

\echo 'membership'
SELECT pg_temp.expect_refused('two plans starting the same day for one member',
    $$INSERT INTO membership (member_id, valid_from, plan_id)
      VALUES (9001, current_date, 9001)$$,
    '23505', 'membership_pk');
SELECT pg_temp.expect_refused('membership of a plan that does not exist',
    $$INSERT INTO membership (member_id, valid_from, plan_id)
      VALUES (9001, current_date + 30, 9999)$$,
    '23503', 'membership_plan_fk');

\echo 'class_type and class_session'
SELECT pg_temp.expect_refused('class type with no places',
    $$INSERT INTO class_type (name, default_capacity) VALUES ('Test Spin', 0)$$,
    '23514', 'class_type_default_capacity_positive_ck');
SELECT pg_temp.expect_refused('session with no places',
    $$INSERT INTO class_session (class_type_id, trainer_id, starts_at, capacity)
      VALUES (9001, 9001, '2025-02-12 07:00+00', 0)$$,
    '23514', 'class_session_capacity_positive_ck');
SELECT pg_temp.expect_refused('session with no trainer',
    $$INSERT INTO class_session (class_type_id, trainer_id, starts_at, capacity)
      VALUES (9001, NULL, '2025-02-12 07:00+00', 8)$$,
    '23502', NULL);
SELECT pg_temp.expect_refused('trainer leading two sessions at the same time',
    $$INSERT INTO class_session (class_type_id, trainer_id, starts_at, capacity)
      VALUES (9001, 9001, '2025-02-07 12:00+00', 8)$$,
    '23505', 'class_session_trainer_start_uk');
SELECT pg_temp.expect_refused('unknown delivery mode',
    $$INSERT INTO class_session (class_type_id, trainer_id, starts_at, capacity,
                                 delivery_mode)
      VALUES (9001, 9001, '2025-02-12 07:00+00', 8, 'hybrid')$$,
    '23514', 'class_session_delivery_mode_ck');
SELECT pg_temp.expect_refused('virtual session without a join link',
    $$INSERT INTO class_session (class_type_id, trainer_id, starts_at, capacity,
                                 delivery_mode)
      VALUES (9001, 9001, '2025-02-12 07:00+00', 30, 'virtual')$$,
    '23514', 'class_session_virtual_has_link_ck');
SELECT pg_temp.expect_refused('in-person session with a join link',
    $$INSERT INTO class_session (class_type_id, trainer_id, starts_at, capacity,
                                 join_url)
      VALUES (9001, 9001, '2025-02-12 07:00+00', 8, 'https://meet.example.com/strength')$$,
    '23514', 'class_session_link_only_when_virtual_ck');
SELECT pg_temp.expect_refused('deleting a session that has bookings',
    $$ALTER TABLE class_session DISABLE TRIGGER class_session_history_not_removed;
      DELETE FROM class_session WHERE session_id = 9001$$,
    '23503', 'booking_session_fk');

\echo 'booking'
SELECT pg_temp.expect_refused('same member booked twice into one session',
    $$INSERT INTO booking (member_id, session_id) VALUES (9001, 9001)$$,
    '23505', 'booking_member_session_uk');
SELECT pg_temp.expect_refused('unknown status',
    $$UPDATE booking SET status = 'no_show' WHERE booking_id = 9001$$,
    '23514', 'booking_status_ck');
SELECT pg_temp.expect_refused('cancelled without a cancellation time',
    $$UPDATE booking SET status = 'cancelled' WHERE booking_id = 9001$$,
    '23514', 'booking_cancelled_at_matches_status_ck');
SELECT pg_temp.expect_refused('cancellation time on a booking that stands',
    $$UPDATE booking SET cancelled_at = now() WHERE booking_id = 9001$$,
    '23514', 'booking_cancelled_at_matches_status_ck');
SELECT pg_temp.expect_refused('cancelled before it was booked',
    $$UPDATE booking
      SET status = 'cancelled', cancelled_at = booked_at - interval '1 hour'
      WHERE booking_id = 9001$$,
    '23514', 'booking_cancelled_after_booked_ck');

\echo 'member_note'
SELECT pg_temp.expect_refused('blank note',
    $$INSERT INTO member_note (member_id, note) VALUES (9003, ' ')$$,
    '23514', 'member_note_not_blank_ck');
SELECT pg_temp.expect_refused('note about a member who does not exist',
    $$INSERT INTO member_note (member_id, note) VALUES (9999, 'Prefers morning classes')$$,
    '23503', 'member_note_member_fk');
SELECT pg_temp.expect_refused('note written by staff who do not exist',
    $$SET LOCAL akoma.staff_id = '9999';
      INSERT INTO member_note (member_id, note) VALUES (9003, 'Prefers morning classes')$$,
    '23503', 'member_note_written_by_fk');
SELECT pg_temp.expect_refused('deleting a member who has notes',
    $$DELETE FROM member WHERE member_id = 9003$$,
    '23503', 'member_note_member_fk');
SELECT pg_temp.expect_accepted('a second note beside the first',
    $$INSERT INTO member_note (member_id, note)
      VALUES (9003, 'Knee healed, cleared for HIIT')$$);
SELECT pg_temp.expect_true('both notes are kept',
    $$SELECT count(*) = 2 FROM member_note WHERE member_id = 9003$$);
SELECT pg_temp.expect_true('a new note gets written_at filled in',
    $$SELECT written_at IS NOT NULL FROM member_note WHERE note_id = 9001$$);

\echo 'allowed rows'
SELECT pg_temp.expect_accepted('virtual session with a join link',
    $$INSERT INTO class_session (class_type_id, trainer_id, starts_at, capacity,
                                 delivery_mode, join_url)
      VALUES (9001, 9001, '2025-03-03 18:00+00', 30, 'virtual',
              'https://meet.example.com/strength')$$);
SELECT pg_temp.expect_accepted('cancelling with a cancellation time',
    $$UPDATE booking SET status = 'cancelled', cancelled_at = now()
      WHERE booking_id = 9001$$);
SELECT pg_temp.expect_true('a new booking gets booked_at filled in',
    $$SELECT booked_at IS NOT NULL FROM booking WHERE booking_id = 9001$$);

\echo 'the studio''s today'
-- The connection's own time zone must not change the studio's day. From 15:00 to
-- midnight UTC, Tokyo is already on the next day while Accra (UTC+0) is not, so a run
-- in those hours would catch a studio_today() that used the connection's date.
SET LOCAL TIME ZONE 'Asia/Tokyo';
SELECT pg_temp.expect_true('studio_today() is the date in Accra, not the connection''s',
    $$SELECT studio_today() = (now() AT TIME ZONE 'Africa/Accra')::date$$);

ROLLBACK;

\echo 'All table tests passed.'
