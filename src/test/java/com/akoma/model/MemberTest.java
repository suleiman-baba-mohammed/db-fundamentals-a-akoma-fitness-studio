package com.akoma.model;

import static org.junit.jupiter.api.Assertions.assertEquals;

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
}
