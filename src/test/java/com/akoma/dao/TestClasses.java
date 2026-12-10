package com.akoma.dao;

import java.sql.SQLException;

/**
 * Adds classes for a test to book, inside its rolled-back transaction. A trainer cannot
 * teach two classes that start at the same moment (class_session_trainer_start_uk), and
 * the demo commits classes of its own, so each class goes on the trainer's first free
 * evening at least the given number of days ahead.
 *
 * <p>The demo schedules its classes with the same statement (com.akoma.demo.DemoClasses).
 * It is repeated here rather than shared, so the tests do not depend on the demo's code.
 */
final class TestClasses {

    private TestClasses() {
    }

    static int schedule(RolledBackConnection database, String classType, int daysFromToday,
                        int capacity) throws SQLException {
        return database.queryOne("""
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
                """, Integer.class,
                capacity, daysFromToday, daysFromToday, classType, "Comfort A.");
    }
}
