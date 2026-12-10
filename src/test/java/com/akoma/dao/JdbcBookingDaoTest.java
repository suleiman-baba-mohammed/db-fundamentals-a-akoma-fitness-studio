package com.akoma.dao;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import com.akoma.error.AlreadyBookedException;
import com.akoma.error.BookingCancelledException;
import com.akoma.error.BookingNotFoundException;
import com.akoma.error.ClassFullException;
import com.akoma.error.ClassSessionNotFoundException;
import com.akoma.error.MemberHasLeftException;
import com.akoma.error.MemberNotFoundException;
import com.akoma.model.Booking;
import com.akoma.model.BookingStatus;
import java.sql.Connection;
import java.sql.SQLException;
import java.util.List;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

/**
 * Runs against the studio's database as loaded by db/build.sql and needs
 * AKOMA_DB_PASSWORD set. Every test is rolled back. A refusal ends the transaction, so
 * in each test the refused change comes last.
 */
class JdbcBookingDaoTest {

    private static final int ABENA = 1;
    private static final int AKOSUA = 2;
    private static final int KWAME = 8;
    private static final int NO_SUCH_ID = 999_999;

    private final BookingDao bookings = new JdbcBookingDao();
    private RolledBackConnection database;
    private Connection connection;
    private int twoPlaceYoga;
    private int laterSpin;

    @BeforeEach
    void open() throws SQLException {
        database = new RolledBackConnection();
        connection = database.connection();
        twoPlaceYoga = addClassInDays(10, 5, 2);
        laterSpin = addClassInDays(12, 3, 12);
    }

    @AfterEach
    void rollBack() throws SQLException {
        database.close();
    }

    @Test
    void bookingTakesAPlaceAndRecordsWhoMadeIt() throws SQLException {
        Booking booking = bookings.create(connection, KWAME, twoPlaceYoga);

        assertEquals(BookingStatus.BOOKED, booking.status());
        assertTrue(booking.cancelledAt().isEmpty());
        assertEquals(booking, bookings.findById(connection, booking.id()).orElseThrow());
        assertEquals(1, database.queryOne("""
                SELECT count(*)::int FROM booking_audit
                WHERE booking_id = ? AND new_status = 'booked' AND changed_by_staff_id IS NOT NULL
                """, Integer.class, booking.id()));
    }

    @Test
    void refusesABookingWhenTheClassIsFull() throws SQLException {
        bookings.create(connection, ABENA, twoPlaceYoga);
        bookings.create(connection, AKOSUA, twoPlaceYoga);

        assertThrows(ClassFullException.class,
                () -> bookings.create(connection, KWAME, twoPlaceYoga));
    }

    @Test
    void refusesASecondBookingForTheSameClass() throws SQLException {
        bookings.create(connection, KWAME, laterSpin);

        assertThrows(AlreadyBookedException.class,
                () -> bookings.create(connection, KWAME, laterSpin));
    }

    @Test
    void bookingAgainAfterCancellingGivesTheSameBookingBack() throws SQLException {
        Booking first = bookings.create(connection, KWAME, laterSpin);
        bookings.cancel(connection, first.id());

        Booking again = bookings.create(connection, KWAME, laterSpin);

        assertEquals(first.id(), again.id());
        assertEquals(BookingStatus.BOOKED, again.status());
        assertTrue(again.cancelledAt().isEmpty());
    }

    @Test
    void refusesToBookAMemberWhoHasLeft() throws SQLException {
        new JdbcMemberDao().delete(connection, KWAME);

        assertThrows(MemberHasLeftException.class,
                () -> bookings.create(connection, KWAME, laterSpin));
    }

    @Test
    void refusesToBookAMemberWhoDoesNotExist() {
        assertThrows(MemberNotFoundException.class,
                () -> bookings.create(connection, NO_SUCH_ID, laterSpin));
    }

    @Test
    void refusesToBookAClassThatDoesNotExist() {
        assertThrows(ClassSessionNotFoundException.class,
                () -> bookings.create(connection, KWAME, NO_SUCH_ID));
    }

    @Test
    void readsAnImportedBookingWhoseTimeWasNeverRecorded() throws SQLException {
        Booking imported = bookings.findById(connection, 1).orElseThrow();

        assertTrue(imported.bookedAt().isEmpty());
        assertEquals(BookingStatus.BOOKED, imported.status());
    }

    @Test
    void listsAMembersBookingsIncludingCancelledOnes() throws SQLException {
        int before = bookings.findByMember(connection, KWAME).size();
        Booking cancelled = bookings.cancel(connection,
                bookings.create(connection, KWAME, twoPlaceYoga).id());
        Booking standing = bookings.create(connection, KWAME, laterSpin);

        List<Booking> history = bookings.findByMember(connection, KWAME);

        assertEquals(before + 2, history.size());
        assertEquals(List.of(cancelled, standing), history.subList(before, before + 2));
    }

    @Test
    void listsAClassesBookingsInTheOrderTheyWereMade() throws SQLException {
        Booking abena = bookings.create(connection, ABENA, twoPlaceYoga);
        Booking akosua = bookings.create(connection, AKOSUA, twoPlaceYoga);

        assertEquals(List.of(abena, akosua), bookings.findBySession(connection, twoPlaceYoga));
    }

    @Test
    void movingKeepsTheBookingsNumberAndTheTimeItWasMade() throws SQLException {
        Booking booking = bookings.create(connection, KWAME, twoPlaceYoga);

        Booking moved = bookings.moveToSession(connection, booking.id(), laterSpin);

        assertEquals(booking.id(), moved.id());
        assertEquals(laterSpin, moved.sessionId());
        assertEquals(booking.bookedAt(), moved.bookedAt());
        assertTrue(bookings.findBySession(connection, twoPlaceYoga).isEmpty());
    }

    @Test
    void refusesToMoveABookingIntoAFullClass() throws SQLException {
        bookings.create(connection, ABENA, twoPlaceYoga);
        bookings.create(connection, AKOSUA, twoPlaceYoga);
        Booking kwame = bookings.create(connection, KWAME, laterSpin);

        assertThrows(ClassFullException.class,
                () -> bookings.moveToSession(connection, kwame.id(), twoPlaceYoga));
    }

    @Test
    void refusesToMoveACancelledBooking() throws SQLException {
        Booking booking = bookings.cancel(connection,
                bookings.create(connection, KWAME, twoPlaceYoga).id());

        assertThrows(BookingCancelledException.class,
                () -> bookings.moveToSession(connection, booking.id(), laterSpin));
    }

    @Test
    void refusesToMoveABookingThatDoesNotExist() {
        assertThrows(BookingNotFoundException.class,
                () -> bookings.moveToSession(connection, NO_SUCH_ID, laterSpin));
    }

    @Test
    void cancellingFreesThePlaceAndKeepsTheBooking() throws SQLException {
        Booking abena = bookings.create(connection, ABENA, twoPlaceYoga);
        bookings.create(connection, AKOSUA, twoPlaceYoga);

        Booking cancelled = bookings.cancel(connection, abena.id());
        bookings.create(connection, KWAME, twoPlaceYoga);

        assertEquals(BookingStatus.CANCELLED, cancelled.status());
        assertTrue(cancelled.cancelledAt().isPresent());
        assertEquals(3, bookings.findBySession(connection, twoPlaceYoga).size());
    }

    @Test
    void cancellingTwiceChangesNothing() throws SQLException {
        Booking cancelled = bookings.cancel(connection,
                bookings.create(connection, KWAME, laterSpin).id());

        assertEquals(cancelled, bookings.cancel(connection, cancelled.id()));
    }

    @Test
    void refusesToCancelABookingThatDoesNotExist() {
        assertThrows(BookingNotFoundException.class,
                () -> bookings.cancel(connection, NO_SUCH_ID));
    }

    private int addClassInDays(int days, int classTypeId, int capacity) throws SQLException {
        return database.queryOne("""
                INSERT INTO class_session (class_type_id, trainer_id, starts_at, capacity)
                VALUES (?, 1, ((now() AT TIME ZONE 'Africa/Accra')::date + ? + time '18:00')
                              AT TIME ZONE 'Africa/Accra', ?)
                RETURNING session_id
                """, Integer.class, classTypeId, days, capacity);
    }
}
