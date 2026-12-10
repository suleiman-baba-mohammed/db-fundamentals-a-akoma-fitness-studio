package com.akoma.dao;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertInstanceOf;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import com.akoma.error.EmailAlreadyUsedException;
import com.akoma.error.MemberNotFoundException;
import com.akoma.error.MemberStillBookedException;
import com.akoma.error.UnknownPlanException;
import com.akoma.model.Member;
import com.akoma.model.NewMember;
import java.sql.Connection;
import java.sql.SQLException;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

/**
 * Runs against the studio's database as loaded by db/build.sql, signed in as its owner
 * (see RolledBackConnection). Every test is rolled back.
 */
class JdbcMemberDaoTest {

    private static final int KWAME = 8;
    private static final int NO_SUCH_MEMBER = 999_999;

    private final MemberDao members = new JdbcMemberDao();
    private RolledBackConnection database;
    private Connection connection;

    @BeforeEach
    void open() throws SQLException {
        database = new RolledBackConnection();
        connection = database.connection();
    }

    @AfterEach
    void rollBack() throws SQLException {
        database.close();
    }

    @Test
    void createsAMemberWithTheirFirstPlanFromToday() throws SQLException {
        Member adwoa = members.create(connection,
                new NewMember("Adwoa Mensah", "Adwoa.M@Example.com", "0240000009", "MONTHLY"));

        assertEquals("adwoa.m@example.com", adwoa.email());
        assertEquals(adwoa, members.findById(connection, adwoa.id()).orElseThrow());
        assertEquals("MONTHLY", database.queryOne("""
                SELECT p.code FROM membership AS ms JOIN plan AS p USING (plan_id)
                WHERE ms.member_id = ?
                  AND ms.valid_from = (now() AT TIME ZONE 'Africa/Accra')::date
                """, String.class, adwoa.id()));
        // The commit-time rule that every member has a plan, checked now.
        try (var check = connection.createStatement()) {
            check.execute("SET CONSTRAINTS member_has_membership IMMEDIATE");
        }
    }

    @Test
    void refusesAnEmailAnotherMemberUses() {
        EmailAlreadyUsedException refusal = assertThrows(EmailAlreadyUsedException.class,
                () -> members.create(connection, new NewMember(
                        "Kwame Owusu", "KWAME.O@example.com", "0201234567", "MONTHLY")));
        // The email is left out of the message, which may be logged.
        assertEquals("Another member already uses this email.", refusal.getMessage());
    }

    @Test
    void refusesAPlanThatDoesNotExist() {
        UnknownPlanException refusal = assertThrows(UnknownPlanException.class,
                () -> members.create(connection, new NewMember(
                        "Adwoa Mensah", "adwoa.m@example.com", "0240000009", "GOLD")));
        assertEquals("There is no plan called GOLD.", refusal.getMessage());
    }

    @Test
    void findsAMemberByEmailWhateverTheLetterCase() throws SQLException {
        Member kwame = members.findByEmail(connection, " KWAME.O@EXAMPLE.COM ").orElseThrow();

        assertEquals(KWAME, kwame.id());
        assertEquals("Kwame Owusu", kwame.fullName());
    }

    @Test
    void findsNoMemberForANumberNobodyHas() throws SQLException {
        assertTrue(members.findById(connection, NO_SUCH_MEMBER).isEmpty());
    }

    @Test
    void listsEveryMemberInTheOrderTheyJoined() throws SQLException {
        int before = members.findAll(connection).size();
        Member adwoa = members.create(connection,
                new NewMember("Adwoa Mensah", "adwoa.m@example.com", "0240000009", "MONTHLY"));

        var all = members.findAll(connection);

        assertEquals(before + 1, all.size());
        assertEquals("Abena Osei", all.getFirst().fullName());
        assertEquals(adwoa, all.getLast());
    }

    @Test
    void updatesAMembersContactDetails() throws SQLException {
        Member kwame = members.findById(connection, KWAME).orElseThrow();

        members.update(connection, kwame.withDetails("Kwame Owusu", "kwame.owusu@example.com",
                "0207654321"));

        Member saved = members.findById(connection, KWAME).orElseThrow();
        assertEquals("kwame.owusu@example.com", saved.email());
        assertEquals("0207654321", saved.phone());
    }

    @Test
    void refusesToGiveAMemberAnotherMembersEmail() throws SQLException {
        Member kwame = members.findById(connection, KWAME).orElseThrow();

        EmailAlreadyUsedException refusal = assertThrows(EmailAlreadyUsedException.class,
                () -> members.update(connection,
                        kwame.withDetails(kwame.fullName(), "efua.s@example.com", kwame.phone())));
        assertEquals("Another member already uses this email.", refusal.getMessage());
    }

    @Test
    void refusesToUpdateAMemberWhoDoesNotExist() {
        MemberNotFoundException refusal = assertThrows(MemberNotFoundException.class,
                () -> members.update(connection,
                        new Member(NO_SUCH_MEMBER, "Nobody", "nobody@example.com", "0200000000")));
        assertEquals("There is no member number " + NO_SUCH_MEMBER + ".", refusal.getMessage());
    }

    @Test
    void deletingRecordsTheMemberLeavingFromTomorrowAndKeepsThem() throws SQLException {
        Member adwoa = members.create(connection,
                new NewMember("Adwoa Mensah", "adwoa.m@example.com", "0240000009", "MONTHLY"));

        members.delete(connection, adwoa.id());

        assertFalse(database.queryOne(
                "SELECT member_had_left_on(?, (now() AT TIME ZONE 'Africa/Accra')::date)",
                Boolean.class, adwoa.id()));
        assertTrue(database.queryOne(
                "SELECT member_had_left_on(?, (now() AT TIME ZONE 'Africa/Accra')::date + 1)",
                Boolean.class, adwoa.id()));
        assertEquals(adwoa, members.findById(connection, adwoa.id()).orElseThrow());
    }

    @Test
    void deletingAMemberWhoHasLeftChangesNothing() throws SQLException {
        members.delete(connection, KWAME);
        int periodsAfterLeaving = countPlanPeriods(KWAME);

        members.delete(connection, KWAME);

        assertEquals(periodsAfterLeaving, countPlanPeriods(KWAME));
    }

    @Test
    void refusesToDeleteAMemberStillBookedForAClassToCome() throws SQLException {
        int session = TestClasses.schedule(database, "Yoga", 10, 12);
        database.queryOne("INSERT INTO booking (member_id, session_id) VALUES (?, ?) RETURNING 1",
                Integer.class, KWAME, session);

        MemberStillBookedException refusal = assertThrows(MemberStillBookedException.class,
                () -> members.delete(connection, KWAME));
        assertEquals("Member " + KWAME + " is still booked for a class still to come;"
                + " cancel those bookings before they leave.", refusal.getMessage());
    }

    @Test
    void refusesToDeleteAMemberWhoDoesNotExist() {
        MemberNotFoundException refusal = assertThrows(MemberNotFoundException.class,
                () -> members.delete(connection, NO_SUCH_MEMBER));
        assertEquals("There is no member number " + NO_SUCH_MEMBER + ".", refusal.getMessage());
        // The database's own refusal stays attached, for whoever reads the log.
        assertInstanceOf(SQLException.class, refusal.getCause());
    }

    private int countPlanPeriods(int memberId) throws SQLException {
        return database.queryOne("SELECT count(*)::int FROM membership WHERE member_id = ?",
                Integer.class, memberId);
    }
}
