package com.akoma.dao;

import java.sql.Connection;
import java.sql.SQLException;

/**
 * Puts classes on the timetable and names them as the desk would. Like the other DAOs,
 * every method works on the connection it is given and leaves the transaction to its
 * caller. The demo and the tests both schedule their classes through it, so the
 * statement exists once.
 */
public interface ClassSessionDao {

    /**
     * Schedules the class at the studio's evening start time, on the trainer's first
     * evening without a class, at least the given number of days from the studio's today.
     * A trainer cannot start two classes at the same moment
     * (class_session_trainer_start_uk), so a busy evening is skipped.
     *
     * @return the new class session's number
     * @throws IllegalArgumentException if no class type or no trainer has the name given
     * @throws IllegalStateException if the trainer has no free evening in the search window
     */
    int scheduleOnFirstFreeEvening(Connection connection, String classType, String trainer,
                                   int daysFromToday, int capacity) throws SQLException;

    /**
     * The class as the desk would say it, such as "Yoga on 2026-12-20 at 18:00", in
     * Accra time.
     *
     * @throws IllegalArgumentException if no class session has this number
     */
    String describe(Connection connection, int sessionId) throws SQLException;
}
