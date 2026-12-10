-- The old export holds only bookings, so it cannot contain a session nobody booked or a
-- member who never booked, which questions 1 and 3 must both include. This adds one of
-- each, runs the questions, and rolls everything back. In the output, look for the
-- Spin session on 2025-02-28 at 0 booked, 0.0%, and for Adwoa Mensah with no last class.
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

-- Every member must have a plan, starting today at the earliest.
INSERT INTO member (member_id, full_name, email, phone) OVERRIDING SYSTEM VALUE
VALUES (9001, 'Adwoa Mensah', 'test.adwoa@example.com', '0240000009');
INSERT INTO membership (member_id, valid_from, plan_id)
SELECT 9001, current_date, plan_id FROM plan WHERE code = 'PAY_AS_YOU_GO';

\ir ../queries/business_questions.sql

ROLLBACK;
