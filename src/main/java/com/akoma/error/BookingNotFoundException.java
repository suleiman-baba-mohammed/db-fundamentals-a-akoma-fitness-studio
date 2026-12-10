package com.akoma.error;

/** No booking has this number. */
public class BookingNotFoundException extends RefusedException {

    public BookingNotFoundException(int bookingId) {
        super("There is no booking number " + bookingId + ".");
    }
}
