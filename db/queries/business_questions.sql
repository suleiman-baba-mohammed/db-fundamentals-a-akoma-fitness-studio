-- The five questions in BUSINESS_QUESTIONS.md, answered from the database.
--
-- Run from the repository root, after db/build.sql:
--   psql -h localhost -p 5433 -U postgres -d akoma -f db/queries/business_questions.sql
--
-- The values each question depends on are psql variables, so another day, member or
-- date is a change on the command line, not in the SQL, for example:
--   psql ... -v today=2025-03-31 -v history_email=yaa.b@example.com -f ...
-- Each query takes them as bind parameters ($1, $2), sent by \bind apart from the SQL
-- text, as the Java code does with ?, so a value can never become part of a query.
-- \bind needs psql 16 or later.
--
-- Class times are stored as moments in time; every date below is the studio's date in
-- Accra, so a class at 23:30 belongs to the day the studio saw it on.

\set ON_ERROR_STOP on

-- "Today" is 2025-02-28, and "last month" is February 2025, as BUSINESS_QUESTIONS.md
-- defines them: the month that contains today.
\if :{?today}
\else
    \set today 2025-02-28
\endif
\if :{?history_email}
\else
    \set history_email kwame.o@example.com
\endif
\if :{?plan_email}
\else
    \set plan_email yaa.b@example.com
\endif
\if :{?plan_date}
\else
    \set plan_date 2025-02-01
\endif

\echo '1. How full was each class last month?'
-- Note: the bookings are joined with LEFT JOIN, and the standing-only condition sits in
-- the join, not in WHERE, so a session nobody booked still appears, at 0%.
WITH last_month AS (
    SELECT date_trunc('month', $1::date)::timestamp AT TIME ZONE 'Africa/Accra'
               AS starts,
           (date_trunc('month', $1::date) + interval '1 month')::timestamp
               AT TIME ZONE 'Africa/Accra' AS ends
)
SELECT ct.name AS class,
       s.starts_at AT TIME ZONE 'Africa/Accra' AS starts_at_accra,
       t.full_name AS trainer,
       count(b.booking_id) AS booked,
       s.capacity,
       round(100.0 * count(b.booking_id) / s.capacity, 1) AS percent_full
FROM class_session AS s
CROSS JOIN last_month
JOIN class_type AS ct USING (class_type_id)
JOIN trainer AS t USING (trainer_id)
LEFT JOIN booking AS b
       ON b.session_id = s.session_id
      AND b.status = 'booked'
WHERE s.starts_at >= last_month.starts
  AND s.starts_at < last_month.ends
GROUP BY s.session_id, ct.name, t.full_name
ORDER BY s.starts_at
\bind :today \g

\echo '2. Which trainers are the most booked?'
-- Note: rank() gives trainers with the same number of bookings the same place, and the
-- LEFT JOINs keep a trainer who led no booked class last month, at 0.
WITH last_month AS (
    SELECT date_trunc('month', $1::date)::timestamp AT TIME ZONE 'Africa/Accra'
               AS starts,
           (date_trunc('month', $1::date) + interval '1 month')::timestamp
               AT TIME ZONE 'Africa/Accra' AS ends
)
SELECT rank() OVER (ORDER BY count(b.booking_id) DESC) AS place,
       t.full_name AS trainer,
       count(b.booking_id) AS bookings,
       count(DISTINCT s.session_id) AS sessions_led
FROM trainer AS t
CROSS JOIN last_month
LEFT JOIN class_session AS s
       ON s.trainer_id = t.trainer_id
      AND s.starts_at >= last_month.starts
      AND s.starts_at < last_month.ends
LEFT JOIN booking AS b
       ON b.session_id = s.session_id
      AND b.status = 'booked'
GROUP BY t.trainer_id, t.full_name
ORDER BY place, trainer
\bind :today \g

\echo '3. Which members have quietly stopped coming?'
-- Note: "coming" is a standing booking for a class in the 30 days up to and including
-- today, because the studio records bookings, not attendance; NOT EXISTS keeps members
-- who never booked, shown with no last class. Only members on a plan by today count:
-- one who joined later had not stopped, and one who has left did not stop quietly
-- (MODEL.md, A14). The last class is the last one up to today, not one booked ahead.
WITH last_30_days AS (
    SELECT ($1::date - 30)::timestamp AT TIME ZONE 'Africa/Accra' AS starts,
           ($1::date + 1)::timestamp AT TIME ZONE 'Africa/Accra' AS ends
)
SELECT m.full_name,
       m.email,
       m.phone,
       (SELECT max(s.starts_at) AT TIME ZONE 'Africa/Accra'
        FROM booking AS b
        JOIN class_session AS s USING (session_id)
        WHERE b.member_id = m.member_id
          AND b.status = 'booked'
          AND s.starts_at < last_30_days.ends) AS last_class_accra
FROM member AS m
CROSS JOIN last_30_days
WHERE EXISTS (
    SELECT FROM membership AS ms
    WHERE ms.member_id = m.member_id
      AND ms.valid_from <= $1::date
)
  AND NOT member_had_left_on(m.member_id, $1::date)
  AND NOT EXISTS (
    SELECT FROM booking AS b
    JOIN class_session AS s USING (session_id)
    WHERE b.member_id = m.member_id
      AND b.status = 'booked'
      AND s.starts_at >= last_30_days.starts
      AND s.starts_at < last_30_days.ends
)
ORDER BY last_class_accra NULLS FIRST, m.full_name
\bind :today \g

\echo '4. A member''s booking history, for a disputed charge.'
-- Note: the plan is the membership in force on the day the booking was made; the old
-- export never recorded that day, so for imported bookings the class's day is used and
-- plan_on_date says which day was used (MODEL.md, A9).
SELECT b.booking_id,
       ct.name AS class,
       s.starts_at AT TIME ZONE 'Africa/Accra' AS starts_at_accra,
       b.status,
       b.booked_at,
       b.cancelled_at,
       plan_day.plan_on_date,
       p.code AS plan,
       p.billing,
       pp.price_ghs
FROM booking AS b
JOIN member AS m USING (member_id)
JOIN class_session AS s USING (session_id)
JOIN class_type AS ct USING (class_type_id)
CROSS JOIN LATERAL (
    SELECT (coalesce(b.booked_at, s.starts_at) AT TIME ZONE 'Africa/Accra')::date
               AS plan_on_date
) AS plan_day
LEFT JOIN LATERAL (
    SELECT ms.plan_id
    FROM membership AS ms
    WHERE ms.member_id = b.member_id
      AND ms.valid_from <= plan_day.plan_on_date
    ORDER BY ms.valid_from DESC
    LIMIT 1
) AS plan_then ON true
LEFT JOIN plan AS p ON p.plan_id = plan_then.plan_id
LEFT JOIN LATERAL (
    SELECT pr.price_ghs
    FROM plan_price AS pr
    WHERE pr.plan_id = plan_then.plan_id
      AND pr.valid_from <= plan_day.plan_on_date
    ORDER BY pr.valid_from DESC
    LIMIT 1
) AS pp ON true
WHERE m.email = lower($1::text)
ORDER BY s.starts_at
\bind :history_email \g

\echo '5. Which plan was a member on, on a given date?'
-- Note: the plan on a date is the membership with the latest start on or before it; a
-- date before the member's records begin returns no plan rather than a guess.
SELECT m.full_name,
       $1::date AS on_date,
       p.code AS plan,
       p.billing,
       plan_then.valid_from AS on_plan_since,
       pp.price_ghs
FROM member AS m
LEFT JOIN LATERAL (
    SELECT ms.plan_id, ms.valid_from
    FROM membership AS ms
    WHERE ms.member_id = m.member_id
      AND ms.valid_from <= $1::date
    ORDER BY ms.valid_from DESC
    LIMIT 1
) AS plan_then ON true
LEFT JOIN plan AS p ON p.plan_id = plan_then.plan_id
LEFT JOIN LATERAL (
    SELECT pr.price_ghs
    FROM plan_price AS pr
    WHERE pr.plan_id = plan_then.plan_id
      AND pr.valid_from <= $1::date
    ORDER BY pr.valid_from DESC
    LIMIT 1
) AS pp ON true
WHERE m.email = lower($2::text)
\bind :plan_date :plan_email \g
