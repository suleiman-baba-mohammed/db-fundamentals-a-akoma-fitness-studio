package com.akoma.error;

/**
 * A cancelled booking holds no place, so there is nothing to move; the member books the
 * other class instead.
 */
public class BookingCancelledException extends RefusedException {

    public BookingCancelledException(int bookingId) {
        super("Booking " + bookingId
                + " is cancelled and cannot be moved; book the class instead.");
    }
}
