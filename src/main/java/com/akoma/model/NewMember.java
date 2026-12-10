package com.akoma.model;

import java.util.Objects;

/**
 * A member about to be created, before the database has numbered them, with the plan
 * they start on. The database refuses a member without a plan (MODEL.md, rule 7), so a
 * member and their first plan are always created together.
 */
public record NewMember(String fullName, String email, String phone, String firstPlanCode) {

    public NewMember {
        Objects.requireNonNull(fullName, "fullName");
        Objects.requireNonNull(phone, "phone");
        Objects.requireNonNull(firstPlanCode, "firstPlanCode");
        email = Emails.normalise(email);
    }
}
