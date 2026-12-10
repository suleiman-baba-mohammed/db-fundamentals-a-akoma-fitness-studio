package com.akoma.db;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

import java.sql.Connection;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.atomic.AtomicInteger;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.Test;

/**
 * Runs against the studio's database, built with db/build.sql, signed in as its owner
 * (AKOMA_DB_USER=postgres): the rows it commits are staff rows, removed by number after
 * each test, which the application's role may not do. Only the rows a test created are
 * counted or removed, so a real staff member is never touched.
 */
class TransactionsTest {

    private static final String TEST_STAFF_NAME = "Transactions test";
    private static final StaffId ESI = new StaffId(1);

    private final ConnectionSource connections = new DriverManagerConnectionSource(
            DatabaseSettings.fromEnvironment(System.getenv()));
    private final Transactions transactions = new Transactions(connections);
    // The staff numbers this test inserted, including any a rolled-back transaction undid.
    private final List<Integer> createdStaffIds = new ArrayList<>();

    @AfterEach
    void removeTestStaff() throws SQLException {
        try (var connection = connections.open();
             PreparedStatement delete = connection.prepareStatement(
                     "DELETE FROM staff WHERE staff_id = ANY (?)")) {
            delete.setArray(1, connection.createArrayOf("integer", createdStaffIds.toArray()));
            delete.executeUpdate();
        }
    }

    @Test
    void namesTheStaffMemberForTheWholeTransaction() {
        String named = transactions.asStaff(ESI, connection -> {
            try (PreparedStatement read = connection.prepareStatement(
                    "SELECT current_setting('akoma.staff_id')");
                 ResultSet result = read.executeQuery()) {
                result.next();
                return result.getString(1);
            }
        });

        assertEquals("1", named);
    }

    @Test
    void keepsTheWorkWhenItSucceeds() {
        transactions.asStaff(ESI, connection -> insertTestStaff(connection));

        assertEquals(1, countTestStaff());
    }

    @Test
    void undoesTheWorkWhenItFails() {
        IllegalStateException failure = assertThrows(IllegalStateException.class,
                () -> transactions.asStaff(ESI, connection -> {
                    insertTestStaff(connection);
                    throw new IllegalStateException("fails after the insert");
                }));

        // The work's own exception reaches the caller unchanged.
        assertEquals("fails after the insert", failure.getMessage());

        assertEquals(0, countTestStaff());
    }

    @Test
    void runsTheWorkAgainAfterASerializationFailure() {
        AtomicInteger attempts = new AtomicInteger();

        String result = transactions.asStaff(ESI, connection -> {
            if (attempts.incrementAndGet() == 1) {
                throw new SQLException("simulated collision", Transactions.SERIALIZATION_FAILURE);
            }
            return "done";
        });

        assertEquals("done", result);
        assertEquals(2, attempts.get());
    }

    @Test
    void stopsRetryingAfterTheLastAttempt() {
        AtomicInteger attempts = new AtomicInteger();

        DataAccessException failure = assertThrows(DataAccessException.class,
                () -> transactions.asStaff(ESI, connection -> {
                    attempts.incrementAndGet();
                    throw new SQLException("simulated collision",
                            Transactions.SERIALIZATION_FAILURE);
                }));

        assertEquals(Transactions.MAX_ATTEMPTS, attempts.get());
        assertEquals(Transactions.SERIALIZATION_FAILURE,
                ((SQLException) failure.getCause()).getSQLState());
    }

    @Test
    void doesNotRetryAnyOtherFailure() {
        AtomicInteger attempts = new AtomicInteger();

        DataAccessException failure = assertThrows(DataAccessException.class,
                () -> transactions.asStaff(ESI, connection -> {
                    attempts.incrementAndGet();
                    throw new SQLException("simulated full class", "23514");
                }));

        assertEquals(1, attempts.get());
        assertEquals("23514", ((SQLException) failure.getCause()).getSQLState());
        // The message leads with the SQLSTATE, so one log line tells failures apart.
        assertEquals("SQLSTATE 23514: simulated full class", failure.getMessage());
    }

    @Test
    void refusesChangesInAReadOnlyTransaction() {
        DataAccessException failure = assertThrows(DataAccessException.class,
                () -> transactions.readOnly(connection -> insertTestStaff(connection)));

        // 25006: read_only_sql_transaction.
        assertEquals("25006", ((SQLException) failure.getCause()).getSQLState());
        assertEquals(0, countTestStaff());
    }

    private Integer insertTestStaff(Connection connection) throws SQLException {
        try (PreparedStatement insert = connection.prepareStatement(
                "INSERT INTO staff (full_name, role) VALUES (?, ?) RETURNING staff_id")) {
            insert.setString(1, TEST_STAFF_NAME);
            insert.setString(2, "front desk");
            try (ResultSet created = insert.executeQuery()) {
                created.next();
                int staffId = created.getInt(1);
                createdStaffIds.add(staffId);
                return staffId;
            }
        }
    }

    private int countTestStaff() {
        return transactions.readOnly(connection -> {
            try (PreparedStatement count = connection.prepareStatement(
                    "SELECT count(*) FROM staff WHERE staff_id = ANY (?)")) {
                count.setArray(1,
                        connection.createArrayOf("integer", createdStaffIds.toArray()));
                try (ResultSet result = count.executeQuery()) {
                    result.next();
                    return result.getInt(1);
                }
            }
        });
    }
}
