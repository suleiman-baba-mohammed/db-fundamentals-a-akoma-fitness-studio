package com.akoma.db;

import java.util.Map;
import java.util.Objects;

/**
 * Where the studio's database is and how to sign in to it, read from environment
 * variables so that no password is ever written into the code or the repository.
 */
public record DatabaseSettings(String url, String user, String password) {

    static final String URL_VARIABLE = "AKOMA_DB_URL";
    static final String USER_VARIABLE = "AKOMA_DB_USER";
    static final String PASSWORD_VARIABLE = "AKOMA_DB_PASSWORD";

    // The defaults match the database the README sets up; only the password has none.
    // The default user is the application's own role, which cannot switch a rule off
    // or remove history (db/07_app_role.sql).
    static final String DEFAULT_URL = "jdbc:postgresql://localhost:5433/akoma";
    static final String DEFAULT_USER = "akoma_app";

    public DatabaseSettings {
        Objects.requireNonNull(url, "url");
        Objects.requireNonNull(user, "user");
        Objects.requireNonNull(password, "password");
    }

    public static DatabaseSettings fromEnvironment(Map<String, String> environment) {
        String password = environment.get(PASSWORD_VARIABLE);
        if (password == null || password.isBlank()) {
            throw new IllegalStateException(
                    "Set " + PASSWORD_VARIABLE + " to the database password before running.");
        }
        return new DatabaseSettings(
                environment.getOrDefault(URL_VARIABLE, DEFAULT_URL),
                environment.getOrDefault(USER_VARIABLE, DEFAULT_USER),
                password);
    }

    // A record prints every field by default; the password must never reach a log.
    @Override
    public String toString() {
        return "DatabaseSettings[url=" + url + ", user=" + user + ", password=****]";
    }
}
