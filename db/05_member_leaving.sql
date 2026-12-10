-- A member who leaves the studio is never deleted: their bookings and plan history are
-- part of the studio's records (MODEL.md, A18). Leaving is recorded as a plan period on
-- the plan LEFT, so it is dated, names the staff member who recorded it, cannot be
-- backdated and cannot be erased, by the rules membership already has
-- (db/04_history_rules.sql). A member who returns starts a new plan period.
--
-- Two rules keep the records consistent with that:
--   - a member cannot hold a standing booking for a class on a day they had left;
--   - a member cannot be recorded as leaving while they still hold a standing booking
--     for a class on or after the day they leave, so the desk cancels those first.
--
-- Both refusals use SQLSTATE 23514 (check_violation), each with its own constraint name.

-- Nobody pays to have left, so LEFT has no price.
INSERT INTO plan (code, billing)
VALUES ('LEFT', 'not billed');

-- Whether the member's plan on that day, found the same way as any plan on a date, is
-- LEFT. A day before the member's records begin has no plan, and is not a day they had
-- left.
CREATE OR REPLACE FUNCTION member_had_left_on(member_to_check integer, on_day date) RETURNS boolean
LANGUAGE sql STABLE AS $$
    SELECT coalesce(
        (SELECT p.code = 'LEFT'
         FROM membership AS ms
         JOIN plan AS p USING (plan_id)
         WHERE ms.member_id = member_to_check
           AND ms.valid_from <= on_day
         ORDER BY ms.valid_from DESC
         LIMIT 1),
        false);
$$;

-- Runs for a new booking, a cancelled booking made to stand again, and a booking moved
-- to another class: each would give a place to the member on the class's day.
CREATE OR REPLACE FUNCTION booking_refuse_member_who_left() RETURNS trigger
LANGUAGE plpgsql AS $$
DECLARE
    class_day date;
BEGIN
    IF NEW.status <> 'booked' THEN
        RETURN NEW;
    END IF;

    SELECT (starts_at AT TIME ZONE 'Africa/Accra')::date
    INTO class_day
    FROM class_session
    WHERE session_id = NEW.session_id;

    IF member_had_left_on(NEW.member_id, class_day) THEN
        RAISE EXCEPTION USING
            ERRCODE = 'check_violation',
            CONSTRAINT = 'booking_member_not_left',
            MESSAGE = format('member %s had left the studio by %s and cannot be booked',
                             NEW.member_id, class_day);
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER booking_member_not_left
    BEFORE INSERT OR UPDATE OF status, session_id ON booking
    FOR EACH ROW EXECUTE FUNCTION booking_refuse_member_who_left();

CREATE OR REPLACE FUNCTION membership_refuse_leaving_with_bookings() RETURNS trigger
LANGUAGE plpgsql AS $$
DECLARE
    first_class timestamptz;
BEGIN
    IF (SELECT code FROM plan WHERE plan_id = NEW.plan_id) <> 'LEFT' THEN
        RETURN NEW;
    END IF;

    SELECT min(s.starts_at)
    INTO first_class
    FROM booking AS b
    JOIN class_session AS s USING (session_id)
    WHERE b.member_id = NEW.member_id
      AND b.status = 'booked'
      AND s.starts_at >= NEW.valid_from::timestamp AT TIME ZONE 'Africa/Accra';

    IF first_class IS NOT NULL THEN
        RAISE EXCEPTION USING
            ERRCODE = 'check_violation',
            CONSTRAINT = 'membership_left_without_bookings',
            MESSAGE = format('member %s still holds a booking for a class on %s; cancel it first',
                             NEW.member_id, (first_class AT TIME ZONE 'Africa/Accra')::date);
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER membership_left_without_bookings
    BEFORE INSERT ON membership
    FOR EACH ROW EXECUTE FUNCTION membership_refuse_leaving_with_bookings();
