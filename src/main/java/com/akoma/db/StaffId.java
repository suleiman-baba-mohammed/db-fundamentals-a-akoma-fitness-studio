package com.akoma.db;

/** The staff member making a change, by their staff_id in the database. */
public record StaffId(int value) {

    public StaffId {
        if (value <= 0) {
            throw new IllegalArgumentException("A staff id is a positive number, got " + value);
        }
    }
}
