package com.akoma.db;

import java.sql.Connection;
import java.sql.SQLException;

/** Opens a new connection to the studio's database. The caller must close it. */
@FunctionalInterface
public interface ConnectionSource {

    Connection open() throws SQLException;
}
