package com.akoma.dao;

import com.akoma.db.DatabaseSettings;
import com.akoma.db.DriverManagerConnectionSource;
import com.akoma.db.StaffBadge;
import com.akoma.db.StaffId;
import java.sql.Connection;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;

/**
 * A connection to the studio's database, built with db/build.sql, whose transaction is
 * always rolled back on close. Members, bookings and plan periods can never be deleted,
 * so undoing the whole transaction is the only way a test can leave nothing behind.
 * Changes are made in the name of a test staff member created inside the transaction.
 * Adding a staff member needs the database's owner, not the application's role, so the
 * tests are run with AKOMA_DB_USER=postgres.
 */
final class RolledBackConnection implements AutoCloseable {

    private final Connection connection;

    RolledBackConnection() throws SQLException {
        connection = new DriverManagerConnectionSource(
                DatabaseSettings.fromEnvironment(System.getenv())).open();
        try {
            connection.setAutoCommit(false);
            StaffBadge.pin(connection, new StaffId(queryOne(
                    "INSERT INTO staff (full_name, role) VALUES (?, ?) RETURNING staff_id",
                    Integer.class, "DAO test staff", "front desk")));
        } catch (SQLException | RuntimeException failure) {
            // The test never receives this object, so it cannot close the connection:
            // it is closed here, and the first failure is the one reported.
            try {
                connection.close();
            } catch (SQLException closing) {
                failure.addSuppressed(closing);
            }
            throw failure;
        }
    }

    Connection connection() {
        return connection;
    }

    /** The single value a one-row query returns, for checking what a test changed. */
    <T> T queryOne(String sql, Class<T> type, Object... parameters) throws SQLException {
        try (PreparedStatement query = connection.prepareStatement(sql)) {
            for (int i = 0; i < parameters.length; i++) {
                query.setObject(i + 1, parameters[i]);
            }
            try (ResultSet row = query.executeQuery()) {
                if (!row.next()) {
                    throw new IllegalStateException("The query returned no row: " + sql);
                }
                return row.getObject(1, type);
            }
        }
    }

    @Override
    public void close() throws SQLException {
        try {
            connection.rollback();
        } finally {
            connection.close();
        }
    }
}
