package com.akoma.db;

import java.sql.Connection;
import java.sql.PreparedStatement;
import java.sql.SQLException;

/**
 * Names the staff member behind the changes in the current transaction. The database's
 * history rules (db/04_history_rules.sql) read this name, and refuse any change that
 * comes without one.
 */
public final class StaffBadge {

    // The third argument, true, ends the setting with the transaction, so a connection
    // used next for someone else can never carry this person's name into their change.
    private static final String PIN_SQL = "SELECT set_config('akoma.staff_id', ?, true)";

    private StaffBadge() {
    }

    public static void pin(Connection connection, StaffId staff) throws SQLException {
        try (PreparedStatement statement = connection.prepareStatement(PIN_SQL)) {
            statement.setString(1, Integer.toString(staff.value()));
            statement.execute();
        }
    }
}
