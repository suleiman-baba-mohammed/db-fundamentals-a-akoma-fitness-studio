package com.akoma.db;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.util.Map;
import org.junit.jupiter.api.Test;

class DatabaseSettingsTest {

    @Test
    void usesTheDefaultUrlAndUserWhenOnlyThePasswordIsSet() {
        DatabaseSettings settings = DatabaseSettings.fromEnvironment(
                Map.of("AKOMA_DB_PASSWORD", "secret"));

        assertEquals("jdbc:postgresql://localhost:5433/akoma", settings.url());
        assertEquals("akoma_app", settings.user());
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

        assertTrue(refusal.getMessage().contains("AKOMA_DB_PASSWORD"),
                "the message names the variable to set");
    }

    @Test
    void refusesABlankPassword() {
        IllegalStateException refusal = assertThrows(IllegalStateException.class,
                () -> DatabaseSettings.fromEnvironment(Map.of("AKOMA_DB_PASSWORD", "  ")));

        assertTrue(refusal.getMessage().contains("AKOMA_DB_PASSWORD"),
                "the message names the variable to set");
    }

    @Test
    void neverPrintsThePassword() {
        DatabaseSettings settings = new DatabaseSettings(
                "jdbc:postgresql://localhost:5433/akoma", "postgres", "secret");

        assertFalse(settings.toString().contains("secret"), settings.toString());
    }
}
