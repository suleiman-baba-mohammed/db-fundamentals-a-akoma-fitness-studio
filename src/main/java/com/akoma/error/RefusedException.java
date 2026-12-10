package com.akoma.error;

/**
 * The request broke one of the studio's rules and nothing was saved. Its message is
 * written for the person at the desk, so the demo, and later a screen, can show it as is.
 */
public abstract class RefusedException extends RuntimeException {

    protected RefusedException(String message) {
        super(message);
    }

    protected RefusedException(String message, Throwable cause) {
        super(message, cause);
    }
}
