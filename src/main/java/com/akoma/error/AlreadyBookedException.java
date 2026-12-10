package com.akoma.error;

/** The member already holds a place in this class (booking_member_session_uk). */
public class AlreadyBookedException extends RefusedException {

    public AlreadyBookedException(int sessionId, Throwable cause) {
        super("The member is already booked for class session " + sessionId + ".", cause);
    }
}
