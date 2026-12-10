package com.akoma.model;

import java.util.Objects;

/** A member as stored: their number, name and contact details. */
public record Member(int id, String fullName, String email, String phone) {

    public Member {
        Objects.requireNonNull(fullName, "fullName");
        Objects.requireNonNull(phone, "phone");
        email = Emails.normalise(email);
    }

    /** The same member with new contact details, ready to pass to an update. */
    public Member withDetails(String newFullName, String newEmail, String newPhone) {
        return new Member(id, newFullName, newEmail, newPhone);
    }
}
