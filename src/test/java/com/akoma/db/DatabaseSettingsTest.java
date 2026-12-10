package com.akoma.db;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;

import java.util.Map;
import org.junit.jupiter.api.Test;

class DatabaseSettingsTest {

    @Test
    void usesTheDefaultUrlAndUserWhenOnlyThePasswordIsSet() {
        DatabaseSettings settings = DatabaseSettings.fromEnvironment(
                Map.of("AKOMA_DB_PASSWORD", "secret"));

        assertEquals("jdbc:postgresql://localhost:5433/akoma", settings.url());
        assertEquals("postgres", settings.user());
        assertEquals("secret", settings.password());
    }

    @Test
    void takesTheUrlAndUserFromTheEnvironmentWhenSet() {
        DatabaseSettings settings = DatabaseSettings.fromEnvironment(Map.of(
                "AKOMA_DB_URL", "jdbc:postgresql://db.example:5432/akoma",
                "AKOMA_DB_USER", "front_desk",
                "AKOMA_DB_PASSWORD", "secret"));

        assertEquals("jdbc:postgresql://db.example:5432/akoma", settings.url());
        assertEquals("front_desk", settings.user());
    }

    @Test
    void refusesToStartWithoutAPassword() {
        IllegalStateException refusal = assertThrows(IllegalStateException.class,
                () -> DatabaseSettings.fromEnvironment(Map.of()));

        assertEquals("Set AKOMA_DB_PASSWORD to the database password before running.",
                refusal.getMessage());
    }

    @Test
    void refusesABlankPassword() {
        assertThrows(IllegalStateException.class,
                () -> DatabaseSettings.fromEnvironment(Map.of("AKOMA_DB_PASSWORD", "  ")));
    }

    @Test
    void neverPrintsThePassword() {
        DatabaseSettings settings = new DatabaseSettings(
                "jdbc:postgresql://localhost:5433/akoma", "postgres", "secret");

        assertFalse(settings.toString().contains("secret"), settings.toString());
    }
}
