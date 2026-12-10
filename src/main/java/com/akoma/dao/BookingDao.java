package com.akoma.dao;

import com.akoma.model.Booking;
import java.sql.Connection;
import java.sql.SQLException;
import java.util.List;
import java.util.Optional;

/**
 * Creates, reads, moves and cancels bookings. A booking is never deleted: cancelling is
 * its delete, and moving it to another class is its update (MODEL.md, A6). Every method
 * works on the connection it is given and leaves the transaction to its caller. Changes
 * need a staff member named on the connection (see com.akoma.db.Transactions.asStaff),
 * because the database records who made each one.
 *
 * <p>A refusal by one of the studio's rules is thrown as a
 * {@link com.akoma.error.RefusedException}; any other database failure as SQLException.
 */
public interface BookingDao {

    /**
     * Gives the member a place in the class. A member who had cancelled their place in
     * that class gets the same booking back, because a member holds at most one booking
     * per class.
     */
    Booking create(Connection connection, int memberId, int sessionId) throws SQLException;

    Optional<Booking> findById(Connection connection, int bookingId) throws SQLException;

    /**
     * The member's bookings, cancelled ones included, in the order they were made: their
     * history in a dispute.
     */
    List<Booking> findByMember(Connection connection, int memberId) throws SQLException;

    /** The class's bookings, cancelled ones included, in the order they were made. */
    List<Booking> findBySession(Connection connection, int sessionId) throws SQLException;

    /** Moves a standing booking to another class, keeping its number and the time it was made. */
    Booking moveToSession(Connection connection, int bookingId, int newSessionId)
            throws SQLException;

    /**
     * Cancels the booking, which frees its place and keeps it in the member's history.
     * Cancelling a booking that is already cancelled changes nothing.
     */
    Booking cancel(Connection connection, int bookingId) throws SQLException;
}
