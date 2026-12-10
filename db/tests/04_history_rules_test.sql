-- Checks the history rules: every change names a staff member, booking changes are
-- written to booking_audit, history rows are never changed or removed, and every
-- member has a plan when the transaction commits. Runs inside a transaction that is
-- rolled back.
--
-- Run from the repository root, after db/build.sql:
--   psql -h localhost -p 5433 -U postgres -d akoma -At -f db/tests/04_history_rules_test.sql

\set ON_ERROR_STOP on
\ir test_helpers.sql

BEGIN;

-- Ids from 9001 up are never reached by the studio's own data. Session 9002 has one
-- place, taken by booking 9002, so a refused booking can be tried there.
INSERT INTO staff (staff_id, full_name, role) OVERRIDING SYSTEM VALUE
VALUES (9001, 'Esi', 'front desk'),
       (9002, 'Owner', 'owner');
SET LOCAL akoma.staff_id = '9001';
INSERT INTO plan (plan_id, code, billing) OVERRIDING SYSTEM VALUE
VALUES (9001, 'TEST_MONTHLY', 'per month');
INSERT INTO plan_price (plan_id, valid_from, price_ghs)
VALUES (9001, '2025-01-20', 200);
INSERT INTO member (member_id, full_name, email, phone) OVERRIDING SYSTEM VALUE
VALUES (9001, 'Kwame Owusu', 'test.kwame@example.com', '0201234567'),
       (9002, 'Ama Darko', 'test.ama@example.com', '0244332211');
INSERT INTO membership (member_id, valid_from, plan_id)
VALUES (9001, '2025-01-20', 9001),
       (9002, '2025-01-20', 9001);
INSERT INTO member_note (note_id, member_id, note) OVERRIDING SYSTEM VALUE
VALUES (9001, 9001, 'Prefers morning classes');
INSERT INTO trainer (trainer_id, full_name) OVERRIDING SYSTEM VALUE
VALUES (9001, 'Priscilla O.');
INSERT INTO class_type (class_type_id, name, default_capacity) OVERRIDING SYSTEM VALUE
VALUES (9001, 'Test Strength', 8);
INSERT INTO class_session (session_id, class_type_id, trainer_id, starts_at, capacity)
OVERRIDING SYSTEM VALUE
VALUES (9001, 9001, 9001, '2025-03-03 12:00+00', 8),
       (9002, 9001, 9001, '2025-03-04 12:00+00', 1);
INSERT INTO booking (booking_id, member_id, session_id) OVERRIDING SYSTEM VALUE
VALUES (9001, 9001, 9001),
       (9002, 9002, 9002);

\echo 'every change names a staff member'
SELECT pg_temp.expect_refused('booking with nobody named',
    $$SET LOCAL akoma.staff_id = '';
      INSERT INTO booking (member_id, session_id) VALUES (9002, 9001)$$,
    '23502', 'staff_named');
SELECT pg_temp.expect_refused('cancelling a booking with nobody named',
    $$SET LOCAL akoma.staff_id = '';
      UPDATE booking SET status = 'cancelled', cancelled_at = now() WHERE booking_id = 9001$$,
    '23502', 'staff_named');
SELECT pg_temp.expect_refused('new price with nobody named',
    $$SET LOCAL akoma.staff_id = '';
      INSERT INTO plan_price (plan_id, valid_from, price_ghs) VALUES (9001, '2025-03-01', 220)$$,
    '23502', 'staff_named');
SELECT pg_temp.expect_refused('plan change with nobody named',
    $$SET LOCAL akoma.staff_id = '';
      INSERT INTO membership (member_id, valid_from, plan_id) VALUES (9001, '2025-03-01', 9001)$$,
    '23502', 'staff_named');
SELECT pg_temp.expect_refused('note with nobody named',
    $$SET LOCAL akoma.staff_id = '';
      INSERT INTO member_note (member_id, note) VALUES (9001, 'Training for a 10k')$$,
    '23502', 'staff_named');
SELECT pg_temp.expect_refused('new price named to staff who do not exist',
    $$SET LOCAL akoma.staff_id = '9999';
      INSERT INTO plan_price (plan_id, valid_from, price_ghs) VALUES (9001, '2025-03-01', 220)$$,
    '23503', 'plan_price_set_by_fk');
SELECT pg_temp.expect_refused('booking named to staff who do not exist',
    $$SET LOCAL akoma.staff_id = '9999';
      INSERT INTO booking (member_id, session_id) VALUES (9002, 9001)$$,
    '23503', 'booking_audit_changed_by_fk');
SELECT pg_temp.expect_accepted('new price, sent with another author and an old time',
    $$INSERT INTO plan_price (plan_id, valid_from, price_ghs, set_by_staff_id, set_at)
      VALUES (9001, '2025-03-01', 220, 9002, '2020-01-01')$$);
SELECT pg_temp.expect_true('the price names the staff member who was named, at the time it was saved',
    $$SELECT set_by_staff_id = 9001 AND set_at = now()
      FROM plan_price WHERE plan_id = 9001 AND valid_from = '2025-03-01'$$);
SELECT pg_temp.expect_true('the plan periods and the note name Esi too',
    $$SELECT (SELECT bool_and(recorded_by_staff_id = 9001 AND recorded_at = now())
              FROM membership WHERE member_id IN (9001, 9002))
         AND (SELECT written_by_staff_id = 9001 AND written_at = now()
              FROM member_note WHERE note_id = 9001)$$);

\echo 'booking_audit'
SELECT pg_temp.expect_true('a new booking writes one audit row, with no old values',
    $$SELECT count(*) = 1
             AND bool_and(old_status IS NULL AND old_session_id IS NULL
                          AND new_status = 'booked' AND new_session_id = 9001
                          AND changed_by_staff_id = 9001 AND changed_at = now())
      FROM booking_audit WHERE booking_id = 9001$$);
SELECT pg_temp.expect_accepted('the owner moves booking 9001 to another session',
    $$SET LOCAL akoma.staff_id = '9002';
      INSERT INTO class_session (session_id, class_type_id, trainer_id, starts_at, capacity)
      OVERRIDING SYSTEM VALUE VALUES (9003, 9001, 9001, '2025-03-05 12:00+00', 8);
      UPDATE booking SET session_id = 9003 WHERE booking_id = 9001$$);
SELECT pg_temp.expect_true('the move is recorded with both sessions, in the owner''s name',
    $$SELECT old_session_id = 9001 AND new_session_id = 9003
             AND old_status = 'booked' AND new_status = 'booked'
             AND changed_by_staff_id = 9002
      FROM booking_audit WHERE booking_id = 9001 ORDER BY audit_id DESC LIMIT 1$$);
-- The owner's name, set above, holds until the transaction ends, so Esi is named again.
SELECT pg_temp.expect_accepted('Esi cancels booking 9001',
    $$SET LOCAL akoma.staff_id = '9001';
      UPDATE booking SET status = 'cancelled', cancelled_at = now() WHERE booking_id = 9001$$);
SELECT pg_temp.expect_true('the cancellation is recorded in Esi''s name',
    $$SELECT old_status = 'booked' AND new_status = 'cancelled' AND changed_by_staff_id = 9001
      FROM booking_audit WHERE booking_id = 9001 ORDER BY audit_id DESC LIMIT 1$$);
SELECT pg_temp.expect_accepted('an update that changes neither status nor session',
    $$UPDATE booking SET status = 'cancelled' WHERE booking_id = 9001$$);
SELECT pg_temp.expect_true('booking 9001 has exactly three audit rows: new, moved, cancelled',
    $$SELECT count(*) = 3 FROM booking_audit WHERE booking_id = 9001$$);
SELECT pg_temp.expect_refused('booking a full session',
    $$INSERT INTO booking (booking_id, member_id, session_id) OVERRIDING SYSTEM VALUE
      VALUES (9003, 9001, 9002)$$,
    '23514', 'booking_capacity');
SELECT pg_temp.expect_true('the refused booking left no audit row',
    $$SELECT NOT EXISTS (SELECT FROM booking_audit WHERE booking_id = 9003)$$);
SELECT pg_temp.expect_true('imported bookings have no audit rows',
    $$SELECT NOT EXISTS (SELECT FROM booking_audit WHERE booking_id < 9001)$$);

\echo 'bookings are never deleted and never change member'
SELECT pg_temp.expect_refused('deleting a booking',
    $$DELETE FROM booking WHERE booking_id = 9002$$,
    '23001', 'booking_never_deleted');
SELECT pg_temp.expect_refused('emptying the booking table',
    $$TRUNCATE booking CASCADE$$,
    '23001', 'booking_never_deleted');
SELECT pg_temp.expect_refused('moving a booking to another member',
    $$UPDATE booking SET member_id = 9001 WHERE booking_id = 9002$$,
    '23001', 'booking_member_unchanged');

\echo 'history rows are only ever added'
SELECT pg_temp.expect_refused('changing a price',
    $$UPDATE plan_price SET price_ghs = 150 WHERE plan_id = 9001 AND valid_from = '2025-01-20'$$,
    '23001', 'plan_price_insert_only');
SELECT pg_temp.expect_refused('deleting a price',
    $$DELETE FROM plan_price WHERE plan_id = 9001$$,
    '23001', 'plan_price_insert_only');
SELECT pg_temp.expect_refused('emptying the price table',
    $$TRUNCATE plan_price$$,
    '23001', 'plan_price_insert_only');
SELECT pg_temp.expect_refused('changing a plan period',
    $$UPDATE membership SET plan_id = 9001 WHERE member_id = 9001$$,
    '23001', 'membership_insert_only');
SELECT pg_temp.expect_refused('deleting a plan period',
    $$DELETE FROM membership WHERE member_id = 9001$$,
    '23001', 'membership_insert_only');
SELECT pg_temp.expect_refused('emptying the plan period table',
    $$TRUNCATE membership$$,
    '23001', 'membership_insert_only');
SELECT pg_temp.expect_refused('changing an audit row',
    $$UPDATE booking_audit SET changed_by_staff_id = 9002 WHERE booking_id = 9002$$,
    '23001', 'booking_audit_insert_only');
SELECT pg_temp.expect_refused('deleting an audit row',
    $$DELETE FROM booking_audit WHERE booking_id = 9002$$,
    '23001', 'booking_audit_insert_only');
SELECT pg_temp.expect_refused('emptying the audit table',
    $$TRUNCATE booking_audit$$,
    '23001', 'booking_audit_insert_only');

\echo 'every member has a plan'
-- SET CONSTRAINTS ... IMMEDIATE runs the commit-time check at once, so a test can see
-- the refusal without committing.
SELECT pg_temp.expect_refused('a member with no plan',
    $$INSERT INTO member (member_id, full_name, email, phone) OVERRIDING SYSTEM VALUE
      VALUES (9003, 'Esi Quaye', 'test.esi@example.com', '0244880007');
      SET CONSTRAINTS member_has_membership IMMEDIATE$$,
    '23514', 'member_has_membership');
SELECT pg_temp.expect_accepted('a member saved before their first plan, in one transaction',
    $$INSERT INTO member (member_id, full_name, email, phone) OVERRIDING SYSTEM VALUE
      VALUES (9003, 'Esi Quaye', 'test.esi@example.com', '0244880007');
      INSERT INTO membership (member_id, valid_from, plan_id) VALUES (9003, '2025-03-01', 9001);
      SET CONSTRAINTS member_has_membership IMMEDIATE$$);

ROLLBACK;

\echo 'All history rule tests passed.'
