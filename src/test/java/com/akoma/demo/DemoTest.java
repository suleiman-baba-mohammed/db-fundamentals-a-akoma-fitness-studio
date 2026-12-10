package com.akoma.demo;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import com.akoma.db.StaffId;
import java.util.Map;
import org.junit.jupiter.api.Test;

class DemoTest {

    @Test
    void actsAsEsiWhenNoStaffMemberIsNamed() {
        assertEquals(Demo.ESI, Demo.staffFromEnvironment(Map.of()));
        assertEquals(Demo.ESI, Demo.staffFromEnvironment(Map.of("AKOMA_STAFF_ID", " ")));
    }

    @Test
    void actsAsTheStaffMemberNamed() {
        assertEquals(new StaffId(2), Demo.staffFromEnvironment(Map.of("AKOMA_STAFF_ID", "2")));
    }

    @Test
    void refusesAValueThatIsNotAStaffNumber() {
        for (String value : new String[] {"Esi", "0"}) {
            IllegalStateException refusal = assertThrows(IllegalStateException.class,
                    () -> Demo.staffFromEnvironment(Map.of("AKOMA_STAFF_ID", value)));
            assertTrue(refusal.getMessage().contains("AKOMA_STAFF_ID"),
                    "the message names the variable to correct");
        }
    }
}
