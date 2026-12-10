package com.akoma.error;

/**
 * The member cannot leave while still booked for a class still to come
 * (membership_left_without_bookings); those bookings are cancelled first.
 */
public class MemberStillBookedException extends RefusedException {

    public MemberStillBookedException(int memberId, Throwable cause) {
        super("Member " + memberId + " is still booked for a class still to come;"
                + " cancel those bookings before they leave.", cause);
    }
}
