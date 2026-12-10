#!/usr/bin/env bash
# Two members book the last place in a session at the same moment, from two
# connections, and the script reports how many standing bookings the session ends with.
# The capacity is 1, so any result above 1 means the rule was broken.
#
# Connection A books and holds its transaction open for 3 seconds; connection B books
# 1 second later, while A is still open. This is repeated at each isolation level, and
# once more at READ COMMITTED with a trigger that does not write the session row, to
# show that writing the row is what stops the second booking.
#
# Run from the repository root, after db/build.sql, with PGPASSWORD set:
#   bash db/tests/capacity_race.sh
# Set PSQL to the psql program if it is not on the PATH.

set -euo pipefail

PSQL="${PSQL:-psql}"
CONNECT=(-h localhost -p 5433 -U postgres -d akoma -X -q -At -v ON_ERROR_STOP=1)

run_sql() {
    "$PSQL" "${CONNECT[@]}" -c "$1"
}

# Every member needs a plan, and every change names a staff member
# (db/04_history_rules.sql), so the race brings its own staff member and plan.
set_up() {
    run_sql "
        INSERT INTO staff (staff_id, full_name, role) OVERRIDING SYSTEM VALUE
        VALUES (9101, 'Race Staff', 'front desk');
        SET akoma.staff_id = '9101';
        INSERT INTO plan (plan_id, code, billing) OVERRIDING SYSTEM VALUE
        VALUES (9101, 'RACE_PLAN', 'per class');
        INSERT INTO member (member_id, full_name, email, phone) OVERRIDING SYSTEM VALUE
        VALUES (9101, 'Race Member A', 'race.a@example.com', '0200000001'),
               (9102, 'Race Member B', 'race.b@example.com', '0200000002');
        INSERT INTO membership (member_id, valid_from, plan_id)
        VALUES (9101, current_date + 30, 9101),
               (9102, current_date + 30, 9101);
        INSERT INTO trainer (trainer_id, full_name) OVERRIDING SYSTEM VALUE
        VALUES (9101, 'Race Trainer');
        INSERT INTO class_type (class_type_id, name, default_capacity) OVERRIDING SYSTEM VALUE
        VALUES (9101, 'Race Class', 1);
        INSERT INTO class_session (session_id, class_type_id, trainer_id, starts_at, capacity)
        OVERRIDING SYSTEM VALUE
        VALUES (9101, 9101, 9101, '2025-03-01 07:00+00', 1);"
}

# The race's rows are test rows, so removing them is not rewriting the studio's
# history. Bookings, plan periods and audit rows refuse DELETE, so the clean-up turns
# off triggers for its own session (session_replication_role = replica, which needs
# the postgres superuser) and deletes children before parents, because the foreign
# keys, being triggers too, are off as well.
clean_up() {
    run_sql "
        SET session_replication_role = replica;
        DELETE FROM booking_audit WHERE booking_id IN
            (SELECT booking_id FROM booking WHERE session_id = 9101);
        DELETE FROM booking WHERE session_id = 9101;
        DELETE FROM membership WHERE member_id IN (9101, 9102);
        DELETE FROM class_session WHERE session_id = 9101;
        DELETE FROM class_type WHERE class_type_id = 9101;
        DELETE FROM trainer WHERE trainer_id = 9101;
        DELETE FROM member WHERE member_id IN (9101, 9102);
        DELETE FROM plan WHERE plan_id = 9101;
        DELETE FROM staff WHERE staff_id = 9101;"
}

# A copy of the trigger function that only reads the session row, used only for the
# control run.
use_trigger_without_lock() {
    run_sql "
        CREATE FUNCTION race_capacity_without_lock() RETURNS trigger
        LANGUAGE plpgsql AS \$\$
        DECLARE
            session_capacity integer;
            places_taken     integer;
        BEGIN
            SELECT capacity INTO session_capacity
            FROM class_session WHERE session_id = NEW.session_id;
            SELECT count(*) INTO places_taken
            FROM booking
            WHERE session_id = NEW.session_id AND status = 'booked'
              AND booking_id <> NEW.booking_id;
            IF places_taken >= session_capacity THEN
                RAISE EXCEPTION USING ERRCODE = 'check_violation',
                    CONSTRAINT = 'booking_capacity', MESSAGE = 'session is full';
            END IF;
            RETURN NEW;
        END;
        \$\$;
        DROP TRIGGER booking_capacity ON booking;
        CREATE TRIGGER booking_capacity
            BEFORE INSERT OR UPDATE OF status, session_id ON booking
            FOR EACH ROW EXECUTE FUNCTION race_capacity_without_lock();"
}

restore_trigger() {
    run_sql "
        DROP TRIGGER IF EXISTS booking_capacity ON booking;
        CREATE TRIGGER booking_capacity
            BEFORE INSERT OR UPDATE OF status, session_id ON booking
            FOR EACH ROW EXECUTE FUNCTION booking_enforce_capacity();
        DROP FUNCTION IF EXISTS race_capacity_without_lock();"
}

race() {
    local label="$1" isolation="$2"
    local result_a result_b taken

    set_up
    result_a=$(mktemp)
    "$PSQL" "${CONNECT[@]}" -c "
        SET akoma.staff_id = '9101';
        BEGIN ISOLATION LEVEL $isolation;
        INSERT INTO booking (member_id, session_id) VALUES (9101, 9101);
        SELECT pg_sleep(3);
        COMMIT;" >"$result_a" 2>&1 &
    local pid_a=$!
    sleep 1
    result_b=$("$PSQL" "${CONNECT[@]}" -c "
        SET akoma.staff_id = '9101';
        BEGIN ISOLATION LEVEL $isolation;
        INSERT INTO booking (member_id, session_id) VALUES (9102, 9101);
        COMMIT;" 2>&1 || true)
    wait "$pid_a" || true
    taken=$(run_sql "SELECT count(*) FROM booking WHERE session_id = 9101 AND status = 'booked'")

    echo "== $label"
    local output_a
    output_a=$(tr -d '\r' <"$result_a" | tr -s '\n' ' ' | sed 's/^ *//; s/ *$//')
    echo "Connection A: ${output_a:-booking accepted}"
    echo "Connection B: ${result_b:-booking accepted}"
    echo "Standing bookings in a 1-place session: $taken"
    if [ "$taken" -le 1 ]; then echo "Capacity held"; else echo "OVERBOOKED"; fi
    echo

    rm -f "$result_a"
    clean_up
}

trap 'restore_trigger >/dev/null 2>&1 || true; clean_up >/dev/null 2>&1 || true' EXIT

race "READ COMMITTED (PostgreSQL's default)" "READ COMMITTED"
race "REPEATABLE READ" "REPEATABLE READ"
race "SERIALIZABLE" "SERIALIZABLE"

use_trigger_without_lock
race "Control: READ COMMITTED, trigger that does not write the session row" "READ COMMITTED"
restore_trigger
