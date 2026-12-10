package com.akoma.error;

/** The member had left the studio by the day of the class (booking_member_not_left). */
public class MemberHasLeftException extends RefusedException {

    public MemberHasLeftException(int memberId, Throwable cause) {
        super("Member " + memberId + " had left the studio by the day of that class.", cause);
    }
}
