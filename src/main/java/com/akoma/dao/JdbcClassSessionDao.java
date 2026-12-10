package com.akoma.dao;

import java.sql.Connection;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.time.LocalTime;

/**
 * ClassSessionDao over JDBC. Each statement is fixed text and every value reaches the
 * database as a parameter. A failure other than the ones documented on the interface is
 * passed on as SQLException; com.akoma.db.Transactions turns it into a
 * DataAccessException at the one boundary every unit of work goes through.
 */
public final class JdbcClassSessionDao implements ClassSessionDao {

    /** Evening classes start at 18:00 in Accra, as in the studio's own timetable. */
    static final LocalTime EVENING_START = LocalTime.of(18, 0);
    /** How many evenings past the first day are tried before giving up. */
    static final int SEARCH_DAYS = 365;

    private static final String FIND_IDS = """
            SELECT (SELECT class_type_id FROM class_type WHERE name = ?) AS class_type_id,
                   (SELECT trainer_id FROM trainer WHERE full_name = ?) AS trainer_id
            """;
    // The evening is a local Accra time on a studio day, turned into a moment with AT
    // TIME ZONE; the first one the trainer has free is kept.
    private static final String SCHEDULE = """
            INSERT INTO class_session (class_type_id, trainer_id, starts_at, capacity)
            SELECT ?, ?, min(evening.starts_at), ?
            FROM (
                SELECT (studio_today() + day + ?::time) AT TIME ZONE 'Africa/Accra' AS starts_at
                FROM generate_series(?, ? + ?) AS day
            ) AS evening
            WHERE NOT EXISTS (SELECT FROM class_session AS taken
                              WHERE taken.trainer_id = ?
                                AND taken.starts_at = evening.starts_at)
            HAVING min(evening.starts_at) IS NOT NULL
            RETURNING session_id
            """;
    private static final String DESCRIBE = """
            SELECT ct.name || ' on '
                   || to_char(s.starts_at AT TIME ZONE 'Africa/Accra', 'YYYY-MM-DD "at" HH24:MI')
            FROM class_session AS s
            JOIN class_type AS ct USING (class_type_id)
            WHERE s.session_id = ?
            """;

    @Override
    public int scheduleOnFirstFreeEvening(Connection connection, String classType,
                                          String trainer, int daysFromToday, int capacity)
            throws SQLException {
        TimetableIds ids = findIds(connection, classType, trainer);
        try (PreparedStatement insert = connection.prepareStatement(SCHEDULE)) {
            insert.setInt(1, ids.classTypeId());
            insert.setInt(2, ids.trainerId());
            insert.setInt(3, capacity);
            insert.setObject(4, EVENING_START);
            insert.setInt(5, daysFromToday);
            insert.setInt(6, daysFromToday);
            insert.setInt(7, SEARCH_DAYS);
            insert.setInt(8, ids.trainerId());
            try (ResultSet created = insert.executeQuery()) {
                if (!created.next()) {
                    throw new IllegalStateException("Trainer " + trainer
                            + " has no free evening in the " + SEARCH_DAYS + " days from day "
                            + daysFromToday + ".");
                }
                return created.getInt("session_id");
            }
        }
    }

    private record TimetableIds(int classTypeId, int trainerId) {
    }

    // The class type's and trainer's numbers, looked up separately so that the message
    // says which of the two names is unknown.
    private static TimetableIds findIds(Connection connection, String classType, String trainer)
            throws SQLException {
        try (PreparedStatement select = connection.prepareStatement(FIND_IDS)) {
            select.setString(1, classType);
            select.setString(2, trainer);
            try (ResultSet row = select.executeQuery()) {
                // A SELECT with no FROM always returns exactly one row; a name that is
                // not found gives NULL in its column.
                row.next();
                int classTypeId = row.getInt("class_type_id");
                if (row.wasNull()) {
                    throw new IllegalArgumentException("There is no class type called "
                            + classType + ".");
                }
                int trainerId = row.getInt("trainer_id");
                if (row.wasNull()) {
                    throw new IllegalArgumentException("There is no trainer called "
                            + trainer + ".");
                }
                return new TimetableIds(classTypeId, trainerId);
            }
        }
    }

    @Override
    public String describe(Connection connection, int sessionId) throws SQLException {
        try (PreparedStatement select = connection.prepareStatement(DESCRIBE)) {
            select.setInt(1, sessionId);
            try (ResultSet row = select.executeQuery()) {
                if (!row.next()) {
                    throw new IllegalArgumentException("There is no class session number "
                            + sessionId + ".");
                }
                return row.getString(1);
            }
        }
    }
}
