-- Checks the application's role, akoma_app (db/07_app_role.sql): it can do the front
-- desk's work, every rule still applies to it, and it cannot remove history, write
-- what only the rules may write, or switch a rule off. The test rows are added as the
-- owner, then the checks run as akoma_app. Runs inside a transaction that is rolled back.
--
-- Run from the repository root, after db/build.sql:
--   psql -h localhost -p 5433 -U postgres -d akoma -At -f db/tests/07_app_role_test.sql

\set ON_ERROR_STOP on
\ir test_helpers.sql

BEGIN;

\echo 'what the role is'
SELECT pg_temp.expect_true('akoma_app signs in, and is not a superuser',
    $$SELECT rolcanlogin AND NOT rolsuper AND NOT rolbypassrls
      FROM pg_roles WHERE rolname = 'akoma_app'$$);
SELECT pg_temp.expect_true('akoma_app owns no table, view or function',
    $$SELECT NOT EXISTS (SELECT FROM pg_class WHERE relowner = 'akoma_app'::regrole)
         AND NOT EXISTS (SELECT FROM pg_proc WHERE proowner = 'akoma_app'::regrole)$$);

-- Ids from 9001 up are never reached by the studio's own data. Session 9001, next week,
-- has one place.
INSERT INTO staff (staff_id, full_name, role) OVERRIDING SYSTEM VALUE
VALUES (9001, 'Esi', 'front desk');
SET LOCAL akoma.staff_id = '9001';
INSERT INTO member (member_id, full_name, email, phone) OVERRIDING SYSTEM VALUE
VALUES (9001, 'Ama Darko', 'test.ama@example.com', '0244332211'),
       (9002, 'Kwame Owusu', 'test.kwame@example.com', '0201234567');
INSERT INTO membership (member_id, valid_from, plan_id)
SELECT member_id, current_date, (SELECT plan_id FROM plan WHERE code = 'MONTHLY')
FROM member WHERE member_id IN (9001, 9002);
INSERT INTO trainer (trainer_id, full_name) OVERRIDING SYSTEM VALUE
VALUES (9001, 'Priscilla O.');
INSERT INTO class_type (class_type_id, name, default_capacity) OVERRIDING SYSTEM VALUE
VALUES (9001, 'Test Strength', 1);
INSERT INTO class_session (session_id, class_type_id, trainer_id, starts_at, capacity)
OVERRIDING SYSTEM VALUE
VALUES (9001, 9001, 9001, now() + interval '7 days', 1);

SET LOCAL ROLE akoma_app;

\echo 'the front desk''s work'
SELECT pg_temp.expect_accepted('booking the last place',
    $$INSERT INTO booking (booking_id, member_id, session_id) OVERRIDING SYSTEM VALUE
      VALUES (9001, 9001, 9001)$$);
SELECT pg_temp.expect_true('the booking is audited, in Esi''s name',
    $$SELECT changed_by_staff_id = 9001 FROM booking_audit WHERE booking_id = 9001$$);
SELECT pg_temp.expect_accepted('changing a member''s phone',
    $$UPDATE member SET phone = '0244000001' WHERE member_id = 9001$$);
SELECT pg_temp.expect_accepted('adding a class session',
    $$INSERT INTO class_session (session_id, class_type_id, trainer_id, starts_at, capacity)
      OVERRIDING SYSTEM VALUE VALUES (9002, 9001, 9001, now() + interval '8 days', 1)$$);

\echo 'every rule still applies'
SELECT pg_temp.expect_refused('booking a full class',
    $$INSERT INTO booking (member_id, session_id) VALUES (9002, 9001)$$,
    '23514', 'booking_capacity');

\echo 'removing or rewriting history'
-- 42501 is insufficient_privilege: the role was never given the right.
SELECT pg_temp.expect_refused('deleting a booking',
    $$DELETE FROM booking WHERE booking_id = 9001$$,
    '42501', NULL);
SELECT pg_temp.expect_refused('emptying the booking table',
    $$TRUNCATE booking$$,
    '42501', NULL);
SELECT pg_temp.expect_refused('moving a booking to another member',
    $$UPDATE booking SET member_id = 9002 WHERE booking_id = 9001$$,
    '42501', NULL);
SELECT pg_temp.expect_refused('writing an audit row itself',
    $$INSERT INTO booking_audit (booking_id, new_status, new_session_id, changed_at,
                                 changed_by_staff_id)
      VALUES (9001, 'cancelled', 9001, now(), 9001)$$,
    '42501', NULL);
SELECT pg_temp.expect_refused('changing a price',
    $$UPDATE plan_price SET price_ghs = 1$$,
    '42501', NULL);
SELECT pg_temp.expect_refused('adding a staff member',
    $$INSERT INTO staff (full_name, role) VALUES ('Someone', 'owner')$$,
    '42501', NULL);
SELECT pg_temp.expect_refused('changing a class session''s capacity',
    $$UPDATE class_session SET capacity = 50 WHERE session_id = 9001$$,
    '42501', NULL);

\echo 'switching a rule off'
SELECT pg_temp.expect_refused('turning off the capacity trigger',
    $$ALTER TABLE booking DISABLE TRIGGER booking_capacity$$,
    '42501', NULL);
SELECT pg_temp.expect_refused('turning off every trigger for its session',
    $$SET LOCAL session_replication_role = replica$$,
    '42501', NULL);

ROLLBACK;

\echo 'All app role tests passed.'
