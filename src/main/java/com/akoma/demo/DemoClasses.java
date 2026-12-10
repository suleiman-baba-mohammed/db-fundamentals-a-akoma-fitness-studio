package com.akoma.demo;

import java.sql.Connection;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;

/**
 * Puts new classes on the timetable for the demo to book. The seeded classes are all in
 * the past, and class sessions are outside the two entities the data-access layer covers,
 * so the demo adds its own here rather than through a DAO. A trainer cannot teach two
 * classes that start at the same moment (class_session_trainer_start_uk), and every run
 * keeps its classes, so each class goes on the trainer's first free evening.
 */
final class DemoClasses {

    private static final String SCHEDULE = """
            INSERT INTO class_session (class_type_id, trainer_id, starts_at, capacity)
            SELECT ct.class_type_id, t.trainer_id, min(evening.starts_at), ?
            FROM class_type AS ct
            CROSS JOIN trainer AS t
            CROSS JOIN LATERAL (
                SELECT ((now() AT TIME ZONE 'Africa/Accra')::date + day + time '18:00')
                           AT TIME ZONE 'Africa/Accra' AS starts_at
                FROM generate_series(?, ? + 365) AS day
            ) AS evening
            WHERE ct.name = ? AND t.full_name = ?
              AND NOT EXISTS (SELECT FROM class_session AS taken
                              WHERE taken.trainer_id = t.trainer_id
                                AND taken.starts_at = evening.starts_at)
            GROUP BY ct.class_type_id, t.trainer_id
            RETURNING session_id
            """;
    private static final String DESCRIBE = """
            SELECT ct.name || ' on '
                   || to_char(s.starts_at AT TIME ZONE 'Africa/Accra', 'YYYY-MM-DD "at" HH24:MI')
            FROM class_session AS s
            JOIN class_type AS ct USING (class_type_id)
            WHERE s.session_id = ?
            """;

    private DemoClasses() {
    }

    /**
     * Schedules the class at 18:00 Accra time on the trainer's first free evening, at
     * least the given number of days from today.
     */
    static int schedule(Connection connection, String classType, String trainer,
                        int daysFromToday, int capacity) throws SQLException {
        try (PreparedStatement insert = connection.prepareStatement(SCHEDULE)) {
            insert.setInt(1, capacity);
            insert.setInt(2, daysFromToday);
            insert.setInt(3, daysFromToday);
            insert.setString(4, classType);
            insert.setString(5, trainer);
            try (ResultSet created = insert.executeQuery()) {
                if (!created.next()) {
                    throw new IllegalStateException(
                            "No class type " + classType + " or trainer " + trainer);
                }
                return created.getInt("session_id");
            }
        }
    }

    /** The class as the desk would say it, such as "Yoga on 2026-12-20 at 18:00" (Accra). */
    static String describe(Connection connection, int sessionId) throws SQLException {
        try (PreparedStatement select = connection.prepareStatement(DESCRIBE)) {
            select.setInt(1, sessionId);
            try (ResultSet row = select.executeQuery()) {
                row.next();
                return row.getString(1);
            }
        }
    }
}
