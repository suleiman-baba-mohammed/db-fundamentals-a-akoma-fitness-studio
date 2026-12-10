package com.akoma.db;

import java.sql.Connection;
import java.sql.DriverManager;
import java.sql.SQLException;
import java.util.Objects;

/**
 * Opens a fresh connection for every request. The studio has one front desk, so a
 * connection pool would add a dependency without a load that needs it.
 */
public final class DriverManagerConnectionSource implements ConnectionSource {

    private final DatabaseSettings settings;

    public DriverManagerConnectionSource(DatabaseSettings settings) {
        this.settings = Objects.requireNonNull(settings, "settings");
    }

    @Override
    public Connection open() throws SQLException {
        return DriverManager.getConnection(settings.url(), settings.user(), settings.password());
    }
}
