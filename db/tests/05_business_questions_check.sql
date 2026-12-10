-- The old export holds only bookings, so it cannot contain a session nobody booked or a
-- member who never booked, which questions 1 and 3 must both include. This adds one of
-- each, and two members question 3 must leave out: one who joins after 2025-02-28 and
-- one who left before it. It runs the questions and rolls everything back. In the
-- output, look for the Spin session on 2025-02-28 at 0 booked, 0.0%, and for Adwoa
-- Mensah with no last class; Kojo Mensah and Ama Owusu must not be listed.
--
-- Run from the repository root, after db/build.sql:
--   psql -h localhost -p 5433 -U postgres -d akoma -f db/tests/05_business_questions_check.sql

\set ON_ERROR_STOP on

BEGIN;

INSERT INTO staff (staff_id, full_name, role) OVERRIDING SYSTEM VALUE
VALUES (9001, 'Esi (check)', 'front desk');
SET LOCAL akoma.staff_id = '9001';

INSERT INTO class_session (session_id, class_type_id, trainer_id, starts_at, capacity)
OVERRIDING SYSTEM VALUE
SELECT 9001, ct.class_type_id, t.trainer_id, '2025-02-28 18:00 Africa/Accra', ct.default_capacity
FROM class_type AS ct, trainer AS t
WHERE ct.name = 'Spin' AND t.full_name = 'Daniel K.';

-- A plan period may not start in the past (db/04_history_rules.sql), but question 3 is
-- asked on 2025-02-28, so these members need plans from before then. The rule is
-- switched off only inside this transaction, which is rolled back.
ALTER TABLE membership DISABLE TRIGGER membership_not_backdated;
INSERT INTO member (member_id, full_name, email, phone) OVERRIDING SYSTEM VALUE
VALUES (9001, 'Adwoa Mensah', 'test.adwoa@example.com', '0240000009'),
       (9002, 'Kojo Mensah', 'test.kojo@example.com', '0240000010'),
       (9003, 'Ama Owusu', 'test.ama@example.com', '0240000011');
INSERT INTO membership (member_id, valid_from, plan_id)
SELECT member_id, valid_from::date, (SELECT plan_id FROM plan WHERE code = plan_code)
FROM (VALUES (9001, '2025-01-01', 'PAY_AS_YOU_GO'),
             (9002, '2025-03-15', 'PAY_AS_YOU_GO'),
             (9003, '2025-01-01', 'MONTHLY'),
             (9003, '2025-02-10', 'LEFT')) AS joined (member_id, valid_from, plan_code);

\ir ../queries/business_questions.sql

ROLLBACK;
