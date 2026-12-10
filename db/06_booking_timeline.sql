-- When a member disputes a charge or a booking, staff must be able to reconstruct what
-- happened. Question 4 shows a member's bookings as they stand; this view shows how they
-- got there: every time a booking was made, moved, cancelled or made again, when, by
-- which staff member, and the plan and price the member was on that day.
--
-- Read it for one member, oldest first:
--   SELECT * FROM booking_timeline
--   WHERE member_email = 'kwame.o@example.com'
--   ORDER BY happened_at NULLS FIRST, class_starts_at_accra, audit_id;
--
-- The 93 bookings loaded from the old export have no recorded history: the export kept
-- neither when they were made nor who made them (MODEL.md, A9). Each still appears, as
-- "booked" with an empty time and staff member, rather than with an invented one.

CREATE VIEW booking_timeline AS
WITH change AS (
    -- Every change made since the load, as booking_audit recorded it.
    SELECT a.booking_id,
           a.audit_id,
           a.changed_at AS happened_at,
           CASE
               WHEN a.old_status IS NULL THEN 'booked'
               WHEN a.old_status = 'cancelled' AND a.new_status = 'booked' THEN 'booked again'
               WHEN a.old_status = 'booked' AND a.new_status = 'cancelled' THEN 'cancelled'
               ELSE 'moved'
           END AS event,
           a.new_session_id AS session_id,
           CASE WHEN a.old_session_id <> a.new_session_id THEN a.old_session_id END
               AS moved_from_session_id,
           a.changed_by_staff_id AS staff_id
    FROM booking_audit AS a

    UNION ALL

    -- An imported booking was made before the audit began, so nothing records its making.
    -- It was made for the class it was in before any later move.
    SELECT b.booking_id,
           NULL,
           b.booked_at,
           'booked',
           coalesce((SELECT first_change.old_session_id
                     FROM booking_audit AS first_change
                     WHERE first_change.booking_id = b.booking_id
                     ORDER BY first_change.audit_id
                     LIMIT 1),
                    b.session_id),
           NULL::integer,
           NULL::integer
    FROM booking AS b
    WHERE NOT EXISTS (SELECT FROM booking_audit AS made
                      WHERE made.booking_id = b.booking_id
                        AND made.old_status IS NULL)
)
SELECT m.member_id,
       m.full_name AS member,
       m.email AS member_email,
       c.booking_id,
       c.audit_id,
       c.happened_at AT TIME ZONE 'Africa/Accra' AS happened_at,
       c.event,
       ct.name AS class,
       s.starts_at AT TIME ZONE 'Africa/Accra' AS class_starts_at_accra,
       from_type.name AS moved_from_class,
       from_session.starts_at AT TIME ZONE 'Africa/Accra' AS moved_from_starts_at_accra,
       st.full_name AS recorded_by,
       plan_day.plan_on_date,
       p.code AS plan,
       pp.price_ghs
FROM change AS c
JOIN booking AS b USING (booking_id)
JOIN member AS m ON m.member_id = b.member_id
JOIN class_session AS s ON s.session_id = c.session_id
JOIN class_type AS ct ON ct.class_type_id = s.class_type_id
LEFT JOIN class_session AS from_session ON from_session.session_id = c.moved_from_session_id
LEFT JOIN class_type AS from_type ON from_type.class_type_id = from_session.class_type_id
LEFT JOIN staff AS st ON st.staff_id = c.staff_id
-- The plan on the day of the event, or on the class day when the event's time is
-- unknown: the same day question 4 uses.
CROSS JOIN LATERAL (
    SELECT (coalesce(c.happened_at, s.starts_at) AT TIME ZONE 'Africa/Accra')::date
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
) AS pp ON true;
