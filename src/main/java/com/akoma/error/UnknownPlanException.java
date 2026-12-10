package com.akoma.error;

/** No plan has this code. */
public class UnknownPlanException extends RefusedException {

    public UnknownPlanException(String planCode) {
        super("There is no plan called " + planCode + ".");
    }
}
