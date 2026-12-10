package com.akoma.dao;

import com.akoma.db.DatabaseErrors;
import com.akoma.error.AlreadyBookedException;
import com.akoma.error.BookingCancelledException;
import com.akoma.error.BookingNotFoundException;
import com.akoma.error.ClassFullException;
import com.akoma.error.ClassSessionNotFoundException;
import com.akoma.error.MemberHasLeftException;
import com.akoma.error.MemberNotFoundException;
import com.akoma.error.RefusedException;
import com.akoma.model.Booking;
import com.akoma.model.BookingStatus;
import java.sql.Connection;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.time.Instant;
import java.time.OffsetDateTime;
import java.util.ArrayList;
import java.util.List;
import java.util.Optional;

/**
 * BookingDao over JDBC. Each statement is fixed text and every value reaches the
 * database as a parameter. A failure that is not one of the studio's refusals is passed
 * on as SQLException; com.akoma.db.Transactions turns it into a DataAccessException at
 * the one boundary every unit of work goes through, so it is wrapped once, not here.
 * The database decides whether a class has room, so two desks booking the last place
 * at once cannot both get it (db/02_capacity_rule.sql).
 */
public final class JdbcBookingDao implements BookingDao {

    // Every statement returns these columns, in this order, for read(ResultSet).
    private static final String BOOKING_COLUMNS =
            "booking_id, member_id, session_id, status, booked_at, cancelled_at";
    private static final String REBOOK_CANCELLED = """
            UPDATE booking
            SET status = 'booked', cancelled_at = NULL
            WHERE member_id = ? AND session_id = ? AND status = 'cancelled'
            RETURNING %s
            """.formatted(BOOKING_COLUMNS);
    private static final String INSERT_BOOKING = """
            INSERT INTO booking (member_id, session_id)
            VALUES (?, ?)
            RETURNING %s
            """.formatted(BOOKING_COLUMNS);
    private static final String SELECT_BY_ID = """
            SELECT %s
            FROM booking
            WHERE booking_id = ?
            """.formatted(BOOKING_COLUMNS);
    private static final String SELECT_BY_MEMBER = """
            SELECT %s
            FROM booking
            WHERE member_id = ?
            ORDER BY booking_id
            """.formatted(BOOKING_COLUMNS);
    private static final String SELECT_BY_SESSION = """
            SELECT %s
            FROM booking
            WHERE session_id = ?
            ORDER BY booking_id
            """.formatted(BOOKING_COLUMNS);
    private static final String MOVE_BOOKING = """
            UPDATE booking
            SET session_id = ?
            WHERE booking_id = ? AND status = 'booked'
            RETURNING %s
            """.formatted(BOOKING_COLUMNS);
    private static final String CANCEL_BOOKING = """
            UPDATE booking
            SET status = 'cancelled', cancelled_at = now()
            WHERE booking_id = ? AND status = 'booked'
            RETURNING %s
            """.formatted(BOOKING_COLUMNS);

    @Override
    public Booking create(Connection connection, int memberId, int sessionId) throws SQLException {
        try {
            Optional<Booking> rebooked =
                    changeOne(connection, REBOOK_CANCELLED, memberId, sessionId);
            if (rebooked.isPresent()) {
                return rebooked.get();
            }
            return changeOne(connection, INSERT_BOOKING, memberId, sessionId).orElseThrow();
        } catch (SQLException failure) {
            throw refusalFor(failure, memberId, sessionId).orElseThrow(() -> failure);
        }
    }

    @Override
    public Optional<Booking> findById(Connection connection, int bookingId) throws SQLException {
        return readAll(connection, SELECT_BY_ID, bookingId).stream().findFirst();
    }

    @Override
    public List<Booking> findByMember(Connection connection, int memberId) throws SQLException {
        return readAll(connection, SELECT_BY_MEMBER, memberId);
    }

    @Override
    public List<Booking> findBySession(Connection connection, int sessionId) throws SQLException {
        return readAll(connection, SELECT_BY_SESSION, sessionId);
    }

    @Override
    public Booking moveToSession(Connection connection, int bookingId, int newSessionId)
            throws SQLException {
        // Read first: once the database refuses the move, the transaction accepts no
        // further statement, so the booking could not be looked up afterwards.
        Booking booking = findById(connection, bookingId)
                .orElseThrow(() -> new BookingNotFoundException(bookingId));
        try {
            return changeOne(connection, MOVE_BOOKING, newSessionId, bookingId)
                    .orElseThrow(() -> new BookingCancelledException(bookingId));
        } catch (SQLException failure) {
            throw refusalFor(failure, booking.memberId(), newSessionId).orElseThrow(() -> failure);
        }
    }

    @Override
    public Booking cancel(Connection connection, int bookingId) throws SQLException {
        Optional<Booking> cancelled = changeOne(connection, CANCEL_BOOKING, bookingId);
        if (cancelled.isPresent()) {
            return cancelled.get();
        }
        return findById(connection, bookingId)
                .orElseThrow(() -> new BookingNotFoundException(bookingId));
    }

    // The exception for a refusal by one of the database's booking rules; empty for any
    // other failure, which the caller passes on unchanged.
    private static Optional<RefusedException> refusalFor(
            SQLException failure, int memberId, int sessionId) {
        return DatabaseErrors.ruleName(failure).map(rule -> switch (rule) {
            case "booking_capacity" -> new ClassFullException(sessionId, failure);
            case "booking_member_session_uk" -> new AlreadyBookedException(sessionId, failure);
            case "booking_member_not_left" -> new MemberHasLeftException(memberId, failure);
            case "booking_member_fk" -> new MemberNotFoundException(memberId, failure);
            case "booking_session_fk" -> new ClassSessionNotFoundException(sessionId, failure);
            default -> null;
        });
    }

    // Runs a change that returns at most one booking, with the given values in order.
    private static Optional<Booking> changeOne(Connection connection, String sql, int... values)
            throws SQLException {
        return readAll(connection, sql, values).stream().findFirst();
    }

    private static List<Booking> readAll(Connection connection, String sql, int... values)
            throws SQLException {
        try (PreparedStatement statement = connection.prepareStatement(sql)) {
            for (int i = 0; i < values.length; i++) {
                statement.setInt(i + 1, values[i]);
            }
            try (ResultSet rows = statement.executeQuery()) {
                List<Booking> bookings = new ArrayList<>();
                while (rows.next()) {
                    bookings.add(read(rows));
                }
                return bookings;
            }
        }
    }

    private static Booking read(ResultSet row) throws SQLException {
        return new Booking(
                row.getInt("booking_id"),
                row.getInt("member_id"),
                row.getInt("session_id"),
                BookingStatus.fromDatabase(row.getString("status")),
                instant(row, "booked_at"),
                instant(row, "cancelled_at"));
    }

    private static Optional<Instant> instant(ResultSet row, String column) throws SQLException {
        return Optional.ofNullable(row.getObject(column, OffsetDateTime.class))
                .map(OffsetDateTime::toInstant);
    }
}
