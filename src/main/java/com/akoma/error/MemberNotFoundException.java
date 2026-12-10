package com.akoma.error;

/** No member has this number. */
public class MemberNotFoundException extends RefusedException {

    public MemberNotFoundException(int memberId) {
        super("There is no member number " + memberId + ".");
    }

    /** The database refused the change; its refusal is kept as the cause, for the log. */
    public MemberNotFoundException(int memberId, Throwable cause) {
        super("There is no member number " + memberId + ".", cause);
    }
}
