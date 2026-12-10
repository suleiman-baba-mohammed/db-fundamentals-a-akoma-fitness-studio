-- The rule the studio fears breaking most: a class session never holds more standing
-- bookings than its capacity. A CHECK constraint cannot enforce it, because it sees
-- only the row being written and the rule is about the other bookings for the session,
-- so two triggers enforce it inside the database for every client.
--
-- The refusal uses SQLSTATE 23514 (check_violation) and the constraint name
-- booking_capacity, so a client can tell a full class from any other error.

-- Refuses a booking that would take a place in a full session. Runs for a new booking,
-- a cancelled booking made to stand again, and a booking moved to another session.
-- It runs with its owner's rights (SECURITY DEFINER), because it writes the session
-- row, which the application's role may not change (db/07_app_role.sql). The fixed
-- search_path stops a caller's own objects being used in place of the studio's tables.
CREATE OR REPLACE FUNCTION booking_enforce_capacity() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE
    session_capacity integer;
    places_taken     integer;
BEGIN
    IF NEW.status <> 'booked' THEN
        RETURN NEW;
    END IF;
    IF TG_OP = 'UPDATE' AND OLD.status = 'booked' AND OLD.session_id = NEW.session_id THEN
        -- Already holds its place in this session; nothing new is taken.
        RETURN NEW;
    END IF;

    -- Two bookings for the last place must not both count the same free place. This
    -- UPDATE changes no value, but it writes the session row, which a plain
    -- SELECT ... FOR UPDATE does not: a second booking for the same session then waits
    -- here until the first ends, and afterwards either counts again with the first
    -- booking visible (READ COMMITTED) or is cancelled with a serialization failure
    -- (REPEATABLE READ, SERIALIZABLE). With only a lock, a REPEATABLE READ transaction
    -- kept counting from its earlier snapshot and overbooked
    -- (docs/evidence/schema/02-capacity-race-before.txt).
    UPDATE class_session
    SET capacity = capacity
    WHERE session_id = NEW.session_id
    RETURNING capacity INTO session_capacity;

    SELECT count(*)
    INTO places_taken
    FROM booking
    WHERE session_id = NEW.session_id
      AND status = 'booked'
      AND booking_id <> NEW.booking_id;

    IF places_taken >= session_capacity THEN
        RAISE EXCEPTION USING
            ERRCODE = 'check_violation',
            CONSTRAINT = 'booking_capacity',
            MESSAGE = format('class session %s is full: %s of %s places taken',
                             NEW.session_id, places_taken, session_capacity);
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER booking_capacity
    BEFORE INSERT OR UPDATE OF status, session_id ON booking
    FOR EACH ROW
    EXECUTE FUNCTION booking_enforce_capacity();

-- Refuses lowering a session's capacity below the bookings it already holds, which
-- would otherwise leave the session overbooked without any booking being added.
CREATE OR REPLACE FUNCTION class_session_keep_capacity_above_bookings() RETURNS trigger
LANGUAGE plpgsql AS $$
DECLARE
    places_taken integer;
BEGIN
    SELECT count(*)
    INTO places_taken
    FROM booking
    WHERE session_id = NEW.session_id
      AND status = 'booked';

    IF places_taken > NEW.capacity THEN
        RAISE EXCEPTION USING
            ERRCODE = 'check_violation',
            CONSTRAINT = 'booking_capacity',
            MESSAGE = format('class session %s holds %s bookings; capacity cannot drop to %s',
                             NEW.session_id, places_taken, NEW.capacity);
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER class_session_capacity_above_bookings
    BEFORE UPDATE OF capacity ON class_session
    FOR EACH ROW
    WHEN (NEW.capacity < OLD.capacity)
    EXECUTE FUNCTION class_session_keep_capacity_above_bookings();
