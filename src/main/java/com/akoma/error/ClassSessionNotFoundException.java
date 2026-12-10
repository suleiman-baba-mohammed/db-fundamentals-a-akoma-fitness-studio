package com.akoma.error;

/** No class session has this number (booking_session_fk). */
public class ClassSessionNotFoundException extends RefusedException {

    public ClassSessionNotFoundException(int sessionId, Throwable cause) {
        super("There is no class session number " + sessionId + ".", cause);
    }
}
