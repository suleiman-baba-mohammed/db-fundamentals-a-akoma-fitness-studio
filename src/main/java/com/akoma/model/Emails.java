package com.akoma.model;

import java.util.Locale;
import java.util.Objects;

/**
 * The database stores emails in lower case, so that KWAME.O@ and kwame.o@ are one member
 * (MODEL.md, A11). Lowering an email before it is saved or searched for lets a capital
 * typed at the desk through, instead of being refused.
 */
public final class Emails {

    private Emails() {
    }

    public static String normalise(String email) {
        return Objects.requireNonNull(email, "email").strip().toLowerCase(Locale.ROOT);
    }
}
