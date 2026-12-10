package com.akoma.error;

/** No member has this number. */
public class MemberNotFoundException extends RefusedException {

    public MemberNotFoundException(int memberId) {
        super("There is no member number " + memberId + ".");
    }
}
