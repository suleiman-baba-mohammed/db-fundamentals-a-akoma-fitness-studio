package com.akoma.model;

import java.util.Locale;

/** Only a booked booking takes a place in its class; a cancelled one stays as history. */
public enum BookingStatus {
    BOOKED,
    CANCELLED;

    /** The status as the database writes it. */
    public String databaseValue() {
        return name().toLowerCase(Locale.ROOT);
    }

    public static BookingStatus fromDatabase(String value) {
        return valueOf(value.toUpperCase(Locale.ROOT));
    }
}
