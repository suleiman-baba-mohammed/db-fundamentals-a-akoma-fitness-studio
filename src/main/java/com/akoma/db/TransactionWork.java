package com.akoma.db;

import java.sql.Connection;
import java.sql.SQLException;

/** Work done on one connection, inside a transaction that Transactions opens and ends. */
@FunctionalInterface
public interface TransactionWork<T> {

    T run(Connection connection) throws SQLException;
}
