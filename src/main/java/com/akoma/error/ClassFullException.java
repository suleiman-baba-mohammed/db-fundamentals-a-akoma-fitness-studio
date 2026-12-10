package com.akoma.error;

/** The class is full (booking_capacity). */
public class ClassFullException extends RefusedException {

    public ClassFullException(int sessionId, Throwable cause) {
        super("Class session " + sessionId + " is full.", cause);
    }
}
