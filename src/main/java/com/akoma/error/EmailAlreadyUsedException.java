package com.akoma.error;

/** Another member already has this email (member_email_uk). */
public class EmailAlreadyUsedException extends RefusedException {

    public EmailAlreadyUsedException(String email, Throwable cause) {
        super("Another member already uses the email " + email + ".", cause);
    }
}
