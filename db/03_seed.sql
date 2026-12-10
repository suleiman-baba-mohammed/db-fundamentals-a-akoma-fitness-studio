-- Loads the studio's old exports into the tables, as the database's starting state.
-- Each change made to the old data on the way in is listed in MODEL.md, section 5.
--
-- Bookings are inserted one at a time in their original order, so that the table rules
-- refuse the bad ones exactly as they would have refused them when they were made:
-- Kwame Owusu's second booking into the same session (booking 95) and the ninth
-- booking in an 8-place session (booking 94). Nothing in this script picks them out.
--
-- Run through db/build.sql from the repository root: the \copy paths are relative to
-- the directory psql was started in.

BEGIN;

CREATE TEMPORARY TABLE import_booking (
    booking_id     text,
    member_name    text,
    member_email   text,
    member_phone   text,
    current_plan   text,
    class_name     text,
    trainer        text,
    class_capacity text,
    class_datetime text,
    member_notes   text
) ON COMMIT DROP;

CREATE TEMPORARY TABLE import_plan (
    plan      text,
    price_ghs text,
    billing   text
) ON COMMIT DROP;

CREATE TEMPORARY TABLE import_plan_change (
    member_email text,
    old_plan     text,
    new_plan     text,
    changed_on   text,
    changed_by   text
) ON COMMIT DROP;

\copy import_booking FROM 'data/class_bookings.csv' WITH (FORMAT csv, HEADER true)
\copy import_plan FROM 'data/plans.csv' WITH (FORMAT csv, HEADER true)
\copy import_plan_change FROM 'data/plan_changes.csv' WITH (FORMAT csv, HEADER true)

-- Class times in the export are local studio times in Accra.
CREATE TEMPORARY VIEW import_booking_typed AS
SELECT booking_id::integer AS booking_id,
       member_name,
       lower(member_email) AS member_email,
       member_phone,
       current_plan,
       class_name,
       trainer,
       class_capacity::integer AS class_capacity,
       class_datetime::timestamp AT TIME ZONE 'Africa/Accra' AS starts_at,
       member_notes
FROM import_booking;

-- The date records begin (MODEL.md, A10): the earliest date in any export. Each
-- member's first plan and each plan's first price start on it.
SELECT least(
           (SELECT min(class_datetime::date) FROM import_booking),
           (SELECT min(changed_on::date) FROM import_plan_change)
       ) AS records_begin
\gset

-- The change log names staff as "Role (Name)" or by role alone; the owner's name is
-- not recorded anywhere, so the owner is listed by role.
INSERT INTO staff (full_name, role)
VALUES ('Esi', 'front desk'),
       ('Owner', 'owner');

CREATE TEMPORARY TABLE import_staff_name ON COMMIT DROP AS
SELECT changed_by, staff_id
FROM (VALUES ('Front desk (Esi)', 'Esi'),
             ('Owner', 'Owner')) AS logged (changed_by, full_name)
JOIN staff USING (full_name);

INSERT INTO plan (code, billing)
SELECT plan, billing
FROM import_plan
ORDER BY plan;

INSERT INTO plan_price (plan_id, valid_from, price_ghs, set_by_staff_id, set_at)
SELECT p.plan_id, :'records_begin', i.price_ghs::numeric, NULL, NULL
FROM import_plan AS i
JOIN plan AS p ON p.code = i.plan;

-- One member per email, ignoring letter case. Every copy of a member's details in the
-- export agrees (docs/evidence/before/02-probes.txt, probe 3a); the earliest booking's
-- copy is used.
INSERT INTO member (full_name, email, phone)
SELECT DISTINCT ON (member_email) member_name, member_email, member_phone
FROM import_booking_typed
ORDER BY member_email, booking_id;

-- Each member has one note at most (probe 3c); its date and author were never recorded.
INSERT INTO member_note (member_id, note, written_at, written_by_staff_id)
SELECT DISTINCT m.member_id, i.member_notes, NULL::timestamptz, NULL::integer
FROM import_booking_typed AS i
JOIN member AS m ON m.email = i.member_email
WHERE i.member_notes IS NOT NULL;

-- First plan period from the date records begin: the plan before the member's first
-- change, or the export's current plan if they never changed. Who recorded it is unknown.
INSERT INTO membership (member_id, valid_from, plan_id, recorded_by_staff_id, recorded_at)
SELECT m.member_id,
       :'records_begin',
       p.plan_id,
       NULL,
       NULL
FROM member AS m
JOIN LATERAL (
    SELECT coalesce(
               (SELECT c.old_plan
                FROM import_plan_change AS c
                WHERE lower(c.member_email) = m.email
                ORDER BY c.changed_on::date
                LIMIT 1),
               (SELECT b.current_plan
                FROM import_booking_typed AS b
                WHERE b.member_email = m.email
                LIMIT 1)
           ) AS code
) AS first_plan ON true
JOIN plan AS p ON p.code = first_plan.code;

-- One period per logged change, recorded by the staff member the log names. The log
-- gives the day but not the time, so recorded_at stays unknown.
INSERT INTO membership (member_id, valid_from, plan_id, recorded_by_staff_id, recorded_at)
SELECT m.member_id, c.changed_on::date, p.plan_id, s.staff_id, NULL
FROM import_plan_change AS c
JOIN member AS m ON m.email = lower(c.member_email)
JOIN plan AS p ON p.code = c.new_plan
JOIN import_staff_name AS s ON s.changed_by = c.changed_by;

INSERT INTO trainer (full_name)
SELECT DISTINCT trainer
FROM import_booking_typed
ORDER BY trainer;

-- Each class name has one capacity in the export (probe 3b); it becomes the usual
-- capacity of the class type.
INSERT INTO class_type (name, default_capacity)
SELECT DISTINCT class_name, class_capacity
FROM import_booking_typed
ORDER BY class_name;

INSERT INTO class_session (class_type_id, trainer_id, starts_at, capacity, delivery_mode)
SELECT DISTINCT ct.class_type_id, t.trainer_id, i.starts_at, i.class_capacity, 'in_person'
FROM import_booking_typed AS i
JOIN class_type AS ct ON ct.name = i.class_name
JOIN trainer AS t ON t.full_name = i.trainer
ORDER BY i.starts_at;

-- Bookings keep their original numbers, because staff and disputes refer to them.
-- When each was made was never recorded, so booked_at stays unknown.
CREATE TEMPORARY TABLE import_refused_booking (
    booking_id integer,
    reason     text
) ON COMMIT DROP;

DO $$
DECLARE
    old_booking record;
    refusal     text;
BEGIN
    FOR old_booking IN
        SELECT i.booking_id, m.member_id, s.session_id
        FROM import_booking_typed AS i
        JOIN member AS m ON m.email = i.member_email
        JOIN class_type AS ct ON ct.name = i.class_name
        JOIN trainer AS t ON t.full_name = i.trainer
        JOIN class_session AS s
          ON s.class_type_id = ct.class_type_id
         AND s.trainer_id = t.trainer_id
         AND s.starts_at = i.starts_at
        ORDER BY i.booking_id
    LOOP
        BEGIN
            INSERT INTO booking (booking_id, member_id, session_id, status, booked_at)
            OVERRIDING SYSTEM VALUE
            VALUES (old_booking.booking_id, old_booking.member_id, old_booking.session_id,
                    'booked', NULL);
        EXCEPTION WHEN unique_violation OR check_violation THEN
            GET STACKED DIAGNOSTICS refusal = MESSAGE_TEXT;
            INSERT INTO import_refused_booking VALUES (old_booking.booking_id, refusal);
        END;
    END LOOP;
END;
$$;

-- New bookings are numbered after the highest number in the export, not the highest
-- loaded, so a refused booking's number (94, 95) is never given to a different booking.
SELECT setval(pg_get_serial_sequence('booking', 'booking_id'), max(booking_id))
FROM import_booking_typed;

\echo 'Bookings the database refused:'
SELECT booking_id, reason
FROM import_refused_booking
ORDER BY booking_id;

\echo 'Rows loaded:'
SELECT 'member' AS loaded_table, count(*) AS row_count FROM member
UNION ALL SELECT 'member_note', count(*) FROM member_note
UNION ALL SELECT 'staff', count(*) FROM staff
UNION ALL SELECT 'plan', count(*) FROM plan
UNION ALL SELECT 'plan_price', count(*) FROM plan_price
UNION ALL SELECT 'membership', count(*) FROM membership
UNION ALL SELECT 'trainer', count(*) FROM trainer
UNION ALL SELECT 'class_type', count(*) FROM class_type
UNION ALL SELECT 'class_session', count(*) FROM class_session
UNION ALL SELECT 'booking', count(*) FROM booking;

COMMIT;
