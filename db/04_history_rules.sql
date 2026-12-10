-- The owner's rule that history is never lost, and that every change names who made it
-- (MODEL.md, business rules 5, 7, 8 and 9).
--
-- These rules are created after the old exports are loaded (db/03_seed.sql), because
-- the old records cannot say who made them (MODEL.md, A17). From here on:
--   - every new price, plan period, note and booking change names a staff member,
--     taken from the setting akoma.staff_id, or it is refused;
--   - every new booking and every change to its status or session is written to
--     booking_audit;
--   - plans, prices, plan periods, notes and audit rows are only ever added;
--   - a new price or plan period starts today or later, never in the past;
--   - a class session that has started is never changed or removed, and no session
--     is moved to a time that has already passed;
--   - a booking is never deleted, never moves to another member, and keeps the time
--     it was made and, while it stays cancelled, the time it was cancelled;
--   - every member has at least one plan period when the transaction commits.
--
-- A client names the staff member once per transaction, before its changes:
--   SELECT set_config('akoma.staff_id', '1', true);
-- The third argument, true, makes the setting end with the transaction, so a
-- connection reused from a pool never carries one person's name into the next change.
--
-- SQLSTATEs used, so a client can tell the refusals apart:
--   23502 (not_null_violation), constraint staff_named: no staff member was named.
--   23001 (restrict_violation): a change that would rewrite history.
--   23514 (check_violation), constraint member_has_membership: a member with no plan.
--   23514 (check_violation), constraint <table>_not_backdated: a start date in the past.

-- Returns the staff member named for the current transaction, or refuses the change.
CREATE OR REPLACE FUNCTION staff_making_change() RETURNS integer
LANGUAGE plpgsql STABLE AS $$
DECLARE
    -- Once a transaction-local setting ends, PostgreSQL reports it as an empty string
    -- rather than missing, so both mean that nobody was named.
    named_staff text := nullif(current_setting('akoma.staff_id', true), '');
BEGIN
    IF named_staff IS NULL THEN
        RAISE EXCEPTION USING
            ERRCODE = 'not_null_violation',
            CONSTRAINT = 'staff_named',
            MESSAGE = 'no staff member is named for this change',
            HINT = 'Name one first: SELECT set_config(''akoma.staff_id'', <staff_id>, true).';
    END IF;
    RETURN named_staff::integer;
END;
$$;

-- The author and time of a new row are always set here, never taken from the row the
-- client sends, so a client cannot fill in the author column or backdate the time. The
-- author is the staff member the client named for the transaction: the database checks
-- that one was named and exists (the column's foreign key), not that it was really them
-- (DESIGN.md, known limits).
CREATE OR REPLACE FUNCTION plan_price_name_author() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
    NEW.set_by_staff_id := staff_making_change();
    NEW.set_at := now();
    RETURN NEW;
END;
$$;

CREATE TRIGGER plan_price_author
    BEFORE INSERT ON plan_price
    FOR EACH ROW EXECUTE FUNCTION plan_price_name_author();

CREATE OR REPLACE FUNCTION membership_name_author() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
    NEW.recorded_by_staff_id := staff_making_change();
    NEW.recorded_at := now();
    RETURN NEW;
END;
$$;

CREATE TRIGGER membership_author
    BEFORE INSERT ON membership
    FOR EACH ROW EXECUTE FUNCTION membership_name_author();

CREATE OR REPLACE FUNCTION member_note_name_author() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
    NEW.written_by_staff_id := staff_making_change();
    NEW.written_at := now();
    RETURN NEW;
END;
$$;

CREATE TRIGGER member_note_author
    BEFORE INSERT ON member_note
    FOR EACH ROW EXECUTE FUNCTION member_note_name_author();

-- A price or plan period added today with a start date in the past would change the
-- answer to "what did this plan cost, or which plan was this member on, on that date"
-- without changing any existing row. So a new one starts today or later. "Today" is
-- the studio's day in Accra, whatever time zone the connection uses.
CREATE OR REPLACE FUNCTION refuse_backdating() RETURNS trigger
LANGUAGE plpgsql AS $$
DECLARE
    studio_today date := (now() AT TIME ZONE 'Africa/Accra')::date;
BEGIN
    IF NEW.valid_from < studio_today THEN
        RAISE EXCEPTION USING
            ERRCODE = 'check_violation',
            CONSTRAINT = TG_TABLE_NAME || '_not_backdated',
            MESSAGE = format('a new %s cannot start in the past: %s is before %s',
                             TG_TABLE_NAME, NEW.valid_from, studio_today);
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER plan_price_not_backdated
    BEFORE INSERT ON plan_price
    FOR EACH ROW EXECUTE FUNCTION refuse_backdating();

CREATE TRIGGER membership_not_backdated
    BEFORE INSERT ON membership
    FOR EACH ROW EXECUTE FUNCTION refuse_backdating();

-- One row per new booking and per change to a booking's status or session. The old
-- values are empty on the row for a new booking. Bookings imported from the old export
-- have no row here: nobody recorded who made them (MODEL.md, A17).
CREATE TABLE booking_audit (
    audit_id            integer GENERATED ALWAYS AS IDENTITY,
    booking_id          integer     NOT NULL,
    old_status          text,
    new_status          text        NOT NULL,
    old_session_id      integer,
    new_session_id      integer     NOT NULL,
    changed_at          timestamptz NOT NULL,
    changed_by_staff_id integer     NOT NULL,
    CONSTRAINT booking_audit_pk PRIMARY KEY (audit_id),
    CONSTRAINT booking_audit_old_values_together_ck
        CHECK ((old_status IS NULL) = (old_session_id IS NULL)),
    CONSTRAINT booking_audit_booking_fk FOREIGN KEY (booking_id)
        REFERENCES booking (booking_id) ON DELETE RESTRICT,
    CONSTRAINT booking_audit_old_session_fk FOREIGN KEY (old_session_id)
        REFERENCES class_session (session_id) ON DELETE RESTRICT,
    CONSTRAINT booking_audit_new_session_fk FOREIGN KEY (new_session_id)
        REFERENCES class_session (session_id) ON DELETE RESTRICT,
    CONSTRAINT booking_audit_changed_by_fk FOREIGN KEY (changed_by_staff_id)
        REFERENCES staff (staff_id) ON DELETE RESTRICT
);

CREATE INDEX booking_audit_booking_idx ON booking_audit (booking_id);
CREATE INDEX booking_audit_old_session_idx ON booking_audit (old_session_id);
CREATE INDEX booking_audit_new_session_idx ON booking_audit (new_session_id);
CREATE INDEX booking_audit_changed_by_idx ON booking_audit (changed_by_staff_id);

-- Runs after the change, so a booking the capacity rule refuses leaves no audit row.
-- It runs with its owner's rights (SECURITY DEFINER), so the application's role can
-- have an audit row written for it but can never write one itself (db/07_app_role.sql).
-- The fixed search_path stops a caller's own objects being used in place of the table.
CREATE OR REPLACE FUNCTION booking_record_change() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
BEGIN
    INSERT INTO booking_audit (booking_id, old_status, new_status, old_session_id,
                               new_session_id, changed_at, changed_by_staff_id)
    VALUES (NEW.booking_id,
            CASE WHEN TG_OP = 'UPDATE' THEN OLD.status END,
            NEW.status,
            CASE WHEN TG_OP = 'UPDATE' THEN OLD.session_id END,
            NEW.session_id,
            now(),
            staff_making_change());
    RETURN NULL;
END;
$$;

CREATE TRIGGER booking_audit_new
    AFTER INSERT ON booking
    FOR EACH ROW EXECUTE FUNCTION booking_record_change();

CREATE TRIGGER booking_audit_change
    AFTER UPDATE OF status, session_id ON booking
    FOR EACH ROW
    WHEN (OLD.status IS DISTINCT FROM NEW.status
          OR OLD.session_id IS DISTINCT FROM NEW.session_id)
    EXECUTE FUNCTION booking_record_change();

-- Refuses any change but an insert to a table whose rows are history. TRUNCATE is
-- refused too, because it removes rows without firing the row triggers.
CREATE OR REPLACE FUNCTION refuse_rewriting_history() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
    RAISE EXCEPTION USING
        ERRCODE = 'restrict_violation',
        CONSTRAINT = TG_TABLE_NAME || '_insert_only',
        MESSAGE = format('%s rows are history and are only ever added; %s is refused',
                         TG_TABLE_NAME, TG_OP);
END;
$$;

CREATE TRIGGER plan_price_insert_only
    BEFORE UPDATE OR DELETE ON plan_price
    FOR EACH ROW EXECUTE FUNCTION refuse_rewriting_history();
CREATE TRIGGER plan_price_insert_only_truncate
    BEFORE TRUNCATE ON plan_price
    FOR EACH STATEMENT EXECUTE FUNCTION refuse_rewriting_history();

CREATE TRIGGER membership_insert_only
    BEFORE UPDATE OR DELETE ON membership
    FOR EACH ROW EXECUTE FUNCTION refuse_rewriting_history();
CREATE TRIGGER membership_insert_only_truncate
    BEFORE TRUNCATE ON membership
    FOR EACH STATEMENT EXECUTE FUNCTION refuse_rewriting_history();

-- A note is corrected or brought up to date by writing a new one beside it (MODEL.md,
-- A1), so an injury that has healed stays in the member's history.
CREATE TRIGGER member_note_insert_only
    BEFORE UPDATE OR DELETE ON member_note
    FOR EACH ROW EXECUTE FUNCTION refuse_rewriting_history();
CREATE TRIGGER member_note_insert_only_truncate
    BEFORE TRUNCATE ON member_note
    FOR EACH STATEMENT EXECUTE FUNCTION refuse_rewriting_history();

CREATE TRIGGER booking_audit_insert_only
    BEFORE UPDATE OR DELETE ON booking_audit
    FOR EACH ROW EXECUTE FUNCTION refuse_rewriting_history();
CREATE TRIGGER booking_audit_insert_only_truncate
    BEFORE TRUNCATE ON booking_audit
    FOR EACH STATEMENT EXECUTE FUNCTION refuse_rewriting_history();

-- A plan's code and billing are how every past plan period and price is read (questions
-- 4 and 5), so renaming a plan would rewrite them. A new plan is a new row. TRUNCATE
-- needs no trigger here or on class_session: the foreign keys pointing at both refuse it.
CREATE TRIGGER plan_insert_only
    BEFORE UPDATE OR DELETE ON plan
    FOR EACH ROW EXECUTE FUNCTION refuse_rewriting_history();

-- A session that has started is the record of a class that took place: how full it was
-- (question 1) and who taught it (question 2) are read from it. So once it has started
-- it is never changed or removed. A session still to come can be changed, but not moved
-- to a time that has already passed, which would add to the past in the same way.
CREATE OR REPLACE FUNCTION class_session_keep_history() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
    IF OLD.starts_at <= now() THEN
        RAISE EXCEPTION USING
            ERRCODE = 'restrict_violation',
            CONSTRAINT = 'class_session_started_unchanged',
            MESSAGE = format('class session %s has started, so %s is refused',
                             OLD.session_id, TG_OP);
    END IF;
    IF TG_OP = 'UPDATE' AND NEW.starts_at <= now() THEN
        RAISE EXCEPTION USING
            ERRCODE = 'restrict_violation',
            CONSTRAINT = 'class_session_not_moved_to_past',
            MESSAGE = format('class session %s cannot be moved to %s, which has passed',
                             OLD.session_id, NEW.starts_at);
    END IF;
    IF TG_OP = 'DELETE' THEN
        RETURN OLD;
    END IF;
    RETURN NEW;
END;
$$;

-- The capacity rule (db/02_capacity_rule.sql) updates a session's row without changing
-- it, to make competing bookings wait their turn, so only an update that changes
-- something is checked.
CREATE TRIGGER class_session_history_unchanged
    BEFORE UPDATE ON class_session
    FOR EACH ROW
    WHEN (OLD.* IS DISTINCT FROM NEW.*)
    EXECUTE FUNCTION class_session_keep_history();
CREATE TRIGGER class_session_history_not_removed
    BEFORE DELETE ON class_session
    FOR EACH ROW EXECUTE FUNCTION class_session_keep_history();

-- The time a booking was made is the database's clock, never the client's, so it can
-- be trusted in a dispute about who booked first.
CREATE OR REPLACE FUNCTION booking_stamp_booked_at() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
    NEW.booked_at := now();
    RETURN NEW;
END;
$$;

CREATE TRIGGER booking_booked_at_from_clock
    BEFORE INSERT ON booking
    FOR EACH ROW EXECUTE FUNCTION booking_stamp_booked_at();

-- A booking is cancelled, never deleted, always stays with the member who made it and
-- keeps the time it was made, so a member's booking history can be trusted in a
-- dispute (MODEL.md, rule 8).
CREATE OR REPLACE FUNCTION booking_keep_history() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
    IF TG_OP = 'UPDATE' AND OLD.member_id IS DISTINCT FROM NEW.member_id THEN
        RAISE EXCEPTION USING
            ERRCODE = 'restrict_violation',
            CONSTRAINT = 'booking_member_unchanged',
            MESSAGE = format('booking %s belongs to member %s and cannot move to another member',
                             OLD.booking_id, OLD.member_id);
    END IF;
    IF TG_OP = 'UPDATE' AND OLD.booked_at IS DISTINCT FROM NEW.booked_at THEN
        RAISE EXCEPTION USING
            ERRCODE = 'restrict_violation',
            CONSTRAINT = 'booking_booked_at_unchanged',
            MESSAGE = format('the time booking %s was made cannot be changed', OLD.booking_id);
    END IF;
    IF TG_OP = 'UPDATE' THEN
        RAISE EXCEPTION USING
            ERRCODE = 'restrict_violation',
            CONSTRAINT = 'booking_cancelled_at_unchanged',
            MESSAGE = format('the time booking %s was cancelled cannot be changed',
                             OLD.booking_id);
    END IF;
    RAISE EXCEPTION USING
        ERRCODE = 'restrict_violation',
        CONSTRAINT = 'booking_never_deleted',
        MESSAGE = 'bookings are cancelled, never deleted';
END;
$$;

CREATE TRIGGER booking_never_deleted
    BEFORE DELETE ON booking
    FOR EACH ROW EXECUTE FUNCTION booking_keep_history();
CREATE TRIGGER booking_never_deleted_truncate
    BEFORE TRUNCATE ON booking
    FOR EACH STATEMENT EXECUTE FUNCTION booking_keep_history();
CREATE TRIGGER booking_member_unchanged
    BEFORE UPDATE OF member_id ON booking
    FOR EACH ROW
    WHEN (OLD.member_id IS DISTINCT FROM NEW.member_id)
    EXECUTE FUNCTION booking_keep_history();
CREATE TRIGGER booking_booked_at_unchanged
    BEFORE UPDATE OF booked_at ON booking
    FOR EACH ROW
    WHEN (OLD.booked_at IS DISTINCT FROM NEW.booked_at)
    EXECUTE FUNCTION booking_keep_history();
-- Cancelling and booking again stay possible, and booking_audit records both; only the
-- time of a cancellation that still stands is fixed.
CREATE TRIGGER booking_cancelled_at_unchanged
    BEFORE UPDATE OF cancelled_at ON booking
    FOR EACH ROW
    WHEN (OLD.status = 'cancelled' AND NEW.status = 'cancelled'
          AND OLD.cancelled_at IS DISTINCT FROM NEW.cancelled_at)
    EXECUTE FUNCTION booking_keep_history();

-- Checked when the transaction commits rather than after each statement, so a new
-- member and their first plan period can be saved in either order in one transaction.
-- Only a new member needs checking: plan periods are never deleted.
CREATE OR REPLACE FUNCTION member_require_membership() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
    IF NOT EXISTS (SELECT FROM membership WHERE member_id = NEW.member_id) THEN
        RAISE EXCEPTION USING
            ERRCODE = 'check_violation',
            CONSTRAINT = 'member_has_membership',
            MESSAGE = format('member %s has no plan', NEW.member_id);
    END IF;
    RETURN NULL;
END;
$$;

CREATE CONSTRAINT TRIGGER member_has_membership
    AFTER INSERT ON member
    DEFERRABLE INITIALLY DEFERRED
    FOR EACH ROW EXECUTE FUNCTION member_require_membership();
