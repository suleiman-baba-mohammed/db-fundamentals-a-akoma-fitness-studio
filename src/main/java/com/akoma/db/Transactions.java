package com.akoma.db;

import java.sql.Connection;
import java.sql.SQLException;
import java.util.Objects;

/**
 * Runs work in a transaction: opens a connection, commits when the work succeeds, rolls
 * back when it fails, and always closes the connection.
 *
 * <p>Two bookings for the last place in a class can collide. Under REPEATABLE READ or
 * SERIALIZABLE the database then cancels the second one with SQLSTATE 40001, and running
 * it again from the start is the documented remedy: the retry sees the first booking
 * and is refused as full, or succeeds if a place is still free.
 */
public final class Transactions {

    static final String SERIALIZATION_FAILURE = "40001";
    static final int MAX_ATTEMPTS = 3;

    private final ConnectionSource connections;

    public Transactions(ConnectionSource connections) {
        this.connections = Objects.requireNonNull(connections, "connections");
    }

    /** Runs work that changes data, in the name of the given staff member. */
    public <T> T asStaff(StaffId staff, TransactionWork<T> work) {
        Objects.requireNonNull(staff, "staff");
        Objects.requireNonNull(work, "work");
        return withRetry(connection -> {
            StaffBadge.pin(connection, staff);
            return work.run(connection);
        });
    }

    /** Runs work that only reads; the database refuses any change it attempts. */
    public <T> T readOnly(TransactionWork<T> work) {
        Objects.requireNonNull(work, "work");
        return withRetry(connection -> {
            connection.setReadOnly(true);
            return work.run(connection);
        });
    }

    private <T> T withRetry(TransactionWork<T> work) {
        for (int attempt = 1; ; attempt++) {
            try {
                return runOnce(work);
            } catch (SQLException failure) {
                boolean worthRetrying = SERIALIZATION_FAILURE.equals(failure.getSQLState())
                        && attempt < MAX_ATTEMPTS;
                if (!worthRetrying) {
                    throw new DataAccessException(failure.getMessage(), failure);
                }
            }
        }
    }

    private <T> T runOnce(TransactionWork<T> work) throws SQLException {
        try (Connection connection = connections.open()) {
            connection.setAutoCommit(false);
            try {
                T result = work.run(connection);
                connection.commit();
                return result;
            } catch (SQLException | RuntimeException failure) {
                rollBack(connection, failure);
                throw failure;
            }
        }
    }

    // A failed rollback must not hide the failure that caused it, so it is attached to
    // that failure rather than thrown in its place.
    private static void rollBack(Connection connection, Exception cause) {
        try {
            connection.rollback();
        } catch (SQLException rollbackFailure) {
            cause.addSuppressed(rollbackFailure);
        }
    }
}
