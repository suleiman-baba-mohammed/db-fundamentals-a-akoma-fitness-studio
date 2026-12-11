package com.akoma.db;

import java.sql.SQLException;

/**
 * The database could not do what was asked. The message starts with the SQLSTATE and,
 * when the database names one, the rule that refused the change, so a single line is
 * enough to tell one failure from another; the original SQLException is the cause.
 */
public final class DataAccessException extends RuntimeException {

    public DataAccessException(SQLException cause) {
        super(describe(cause), cause);
    }

    // For example "SQLSTATE 23514 (member_phone_not_blank_ck): new row for relation ...".
    private static String describe(SQLException failure) {
        String state = failure.getSQLState() == null ? "unknown" : failure.getSQLState();
        String rule = DatabaseErrors.ruleName(failure).map(name -> " (" + name + ")").orElse("");
        String detail = failure.getMessage() == null
                ? failure.getClass().getName()
                : failure.getMessage();
        return "SQLSTATE " + state + rule + ": " + detail;
    }
}
