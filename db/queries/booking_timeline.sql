-- A member's dispute timeline: every time one of their bookings was made, moved,
-- cancelled or made again, when, by whom, and the plan and price that day. Question 4
-- shows the bookings as they stand; this shows how they got there.
--
-- Run from the repository root, after db/build.sql; the member defaults to Kwame Owusu:
--   psql -h localhost -p 5433 -U postgres -d akoma -f db/queries/booking_timeline.sql
--   psql ... -v email=yaa.b@example.com -f db/queries/booking_timeline.sql
-- psql passes :'email' to the server as a quoted literal, never as SQL text.

\set ON_ERROR_STOP on

\if :{?email}
\else
    \set email kwame.o@example.com
\endif

-- Note: imported bookings come first, with no time or staff member, because the old
-- export never recorded them; every change since then follows in the order it was made.
SELECT booking_id,
       happened_at,
       event,
       class,
       class_starts_at_accra,
       moved_from_class,
       moved_from_starts_at_accra,
       recorded_by,
       plan,
       price_ghs
FROM booking_timeline
WHERE member_email = lower(:'email')
ORDER BY happened_at NULLS FIRST, class_starts_at_accra, audit_id;
