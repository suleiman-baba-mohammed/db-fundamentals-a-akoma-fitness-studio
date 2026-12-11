package com.akoma.dao;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.sql.Connection;
import java.sql.SQLException;
import java.time.LocalDate;
import java.time.LocalDateTime;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

/**
 * Runs against the studio's database as loaded by db/build.sql, signed in as its owner
 * (see RolledBackConnection). Every test is rolled back.
 */
class JdbcClassSessionDaoTest {

    private static final int NO_SUCH_SESSION = 999_999;

    private final ClassSessionDao classSessions = new JdbcClassSessionDao();
    private RolledBackConnection database;
    private Connection connection;

    @BeforeEach
    void open() throws SQLException {
        database = new RolledBackConnection();
        connection = database.connection();
    }

    @AfterEach
    void rollBack() throws SQLException {
        database.close();
    }

    @Test
    void schedulesAtTheEveningStartNoEarlierThanTheDayAsked() throws SQLException {
        int session = classSessions.scheduleOnFirstFreeEvening(
                connection, "Yoga", "Comfort A.", 10, 5);

        LocalDateTime startsInAccra = startsInAccra(session);
        assertEquals(JdbcClassSessionDao.EVENING_START, startsInAccra.toLocalTime());
        assertFalse(startsInAccra.toLocalDate().isBefore(studioToday().plusDays(10)),
                "the class is at least 10 days ahead");
        assertEquals(5, database.queryOne(
                "SELECT capacity FROM class_session WHERE session_id = ?",
                Integer.class, session));
    }

    @Test
    void skipsAnEveningTheTrainerIsAlreadyTeaching() throws SQLException {
        int first = classSessions.scheduleOnFirstFreeEvening(
                connection, "Yoga", "Comfort A.", 10, 5);
        int second = classSessions.scheduleOnFirstFreeEvening(
                connection, "Pilates", "Comfort A.", 10, 5);

        assertTrue(startsInAccra(second).isAfter(startsInAccra(first)),
                "the second class goes on a later evening");
    }

    @Test
    void refusesAClassTypeThatDoesNotExist() {
        IllegalArgumentException refusal = assertThrows(IllegalArgumentException.class,
                () -> classSessions.scheduleOnFirstFreeEvening(
                        connection, "Zumba", "Comfort A.", 10, 5));

        assertEquals("There is no class type called Zumba.", refusal.getMessage());
    }

    @Test
    void refusesATrainerWhoDoesNotExist() {
        IllegalArgumentException refusal = assertThrows(IllegalArgumentException.class,
                () -> classSessions.scheduleOnFirstFreeEvening(
                        connection, "Yoga", "Nobody", 10, 5));

        assertEquals("There is no trainer called Nobody.", refusal.getMessage());
    }

    @Test
    void describesAClassByTypeAndAccraTime() throws SQLException {
        int session = classSessions.scheduleOnFirstFreeEvening(
                connection, "Yoga", "Comfort A.", 10, 5);

        assertEquals("Yoga on " + startsInAccra(session).toLocalDate() + " at 18:00",
                classSessions.describe(connection, session));
    }

    @Test
    void refusesToDescribeAClassThatDoesNotExist() {
        IllegalArgumentException refusal = assertThrows(IllegalArgumentException.class,
                () -> classSessions.describe(connection, NO_SUCH_SESSION));

        assertEquals("There is no class session number " + NO_SUCH_SESSION + ".",
                refusal.getMessage());
    }

    private LocalDateTime startsInAccra(int session) throws SQLException {
        return database.queryOne(
                "SELECT starts_at AT TIME ZONE 'Africa/Accra' FROM class_session"
                        + " WHERE session_id = ?",
                LocalDateTime.class, session);
    }

    private LocalDate studioToday() throws SQLException {
        return database.queryOne("SELECT studio_today()", LocalDate.class);
    }
}
