package com.akoma.db;

import java.sql.SQLException;
import java.util.Optional;
import org.postgresql.util.PSQLException;
import org.postgresql.util.ServerErrorMessage;

/**
 * Reads which of the database's rules refused a change. Every rule in db/ has its own
 * name, so the name tells a full class from a duplicate booking from a taken email,
 * where the SQLSTATE alone (23514, 23505) would not.
 */
public final class DatabaseErrors {

    private DatabaseErrors() {
    }

    /** The name of the rule that refused the change, if the database gave one. */
    public static Optional<String> ruleName(SQLException failure) {
        if (failure instanceof PSQLException postgresFailure) {
            ServerErrorMessage detail = postgresFailure.getServerErrorMessage();
            if (detail != null) {
                return Optional.ofNullable(detail.getConstraint());
            }
        }
        return Optional.empty();
    }

    /** Whether the change was refused by the rule with this name. */
    public static boolean refusedBy(SQLException failure, String rule) {
        return ruleName(failure).filter(rule::equals).isPresent();
    }
}
