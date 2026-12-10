package com.akoma.db;

import java.sql.SQLException;

/** The database could not do what was asked. The original SQLException is the cause. */
public class DataAccessException extends RuntimeException {

    public DataAccessException(String message, SQLException cause) {
        super(message, cause);
    }
}
