package com.akoma.model;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

import org.junit.jupiter.api.Test;

class MemberTest {

    @Test
    void printsOnlyTheMembersNumber() {
        Member kwame = new Member(8, "Kwame Owusu", "kwame.o@example.com", "0201234567");

        assertEquals("Member[id=8]", kwame.toString());
    }

    @Test
    void storesTheEmailInLowerCase() {
        Member kwame = new Member(8, "Kwame Owusu", " KWAME.O@Example.com ", "0201234567");

        assertEquals("kwame.o@example.com", kwame.email());
    }

    @Test
    void withDetailsKeepsTheNumberAndReplacesTheContactDetails() {
        Member kwame = new Member(8, "Kwame Owusu", "kwame.o@example.com", "0201234567");

        Member changed = kwame.withDetails("Kwame O. Owusu", "KWAME.OWUSU@example.com",
                "0207654321");

        assertEquals(new Member(8, "Kwame O. Owusu", "kwame.owusu@example.com", "0207654321"),
                changed);
    }

    // The messages come from Objects.requireNonNull, so only the type is checked.
    @Test
    void refusesAMissingNameEmailOrPhone() {
        assertThrows(NullPointerException.class,
                () -> new Member(8, null, "kwame.o@example.com", "0201234567"));
        assertThrows(NullPointerException.class,
                () -> new Member(8, "Kwame Owusu", null, "0201234567"));
        assertThrows(NullPointerException.class,
                () -> new Member(8, "Kwame Owusu", "kwame.o@example.com", null));
    }
}
