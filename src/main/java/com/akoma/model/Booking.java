package com.akoma.model;

import java.time.Instant;
import java.util.Objects;
import java.util.Optional;

/**
 * A member's place in one class session. The database sets the time a booking was made;
 * it is empty for the bookings imported from the old export, which never recorded it
 * (MODEL.md, A9). The time it was cancelled is present only for a cancelled booking.
 */
public record Booking(
        int id,
        int memberId,
        int sessionId,
        BookingStatus status,
        Optional<Instant> bookedAt,
        Optional<Instant> cancelledAt) {

    public Booking {
        Objects.requireNonNull(status, "status");
        Objects.requireNonNull(bookedAt, "bookedAt");
        Objects.requireNonNull(cancelledAt, "cancelledAt");
    }
}
