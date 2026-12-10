package com.akoma.error;

/**
 * Another member already has this email (member_email_uk). The message leaves the email
 * out: the person at the desk has just typed it, and a message can end up in a log, where
 * a member's contact details do not belong.
 */
public class EmailAlreadyUsedException extends RefusedException {

    public EmailAlreadyUsedException(Throwable cause) {
        super("Another member already uses this email.", cause);
    }
}
