package com.akoma.dao;

import com.akoma.db.DatabaseErrors;
import com.akoma.error.EmailAlreadyUsedException;
import com.akoma.error.MemberNotFoundException;
import com.akoma.error.MemberStillBookedException;
import com.akoma.error.UnknownPlanException;
import com.akoma.model.Emails;
import com.akoma.model.Member;
import com.akoma.model.NewMember;
import java.sql.Connection;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.util.ArrayList;
import java.util.List;
import java.util.Optional;

/**
 * MemberDao over JDBC. Each statement is fixed text and every value reaches the
 * database as a parameter. A failure that is not one of the studio's refusals is passed
 * on as SQLException; com.akoma.db.Transactions turns it into a DataAccessException at
 * the one boundary every unit of work goes through, so it is wrapped once, not here.
 * "Today" is studio_today(), the studio's day in Accra that the database's own rules
 * use.
 */
public final class JdbcMemberDao implements MemberDao {

    // Every read returns these columns, in this order, for read(ResultSet).
    private static final String MEMBER_COLUMNS = "member_id, full_name, email, phone";
    private static final String INSERT_MEMBER = """
            INSERT INTO member (full_name, email, phone)
            VALUES (?, ?, ?)
            RETURNING member_id
            """;
    private static final String INSERT_FIRST_PLAN = """
            INSERT INTO membership (member_id, valid_from, plan_id)
            SELECT ?, studio_today(), plan_id
            FROM plan
            WHERE code = ?
            """;
    private static final String SELECT_BY_ID = """
            SELECT %s
            FROM member
            WHERE member_id = ?
            """.formatted(MEMBER_COLUMNS);
    private static final String SELECT_BY_EMAIL = """
            SELECT %s
            FROM member
            WHERE email = ?
            """.formatted(MEMBER_COLUMNS);
    private static final String SELECT_ALL = """
            SELECT %s
            FROM member
            ORDER BY member_id
            """.formatted(MEMBER_COLUMNS);
    private static final String UPDATE_MEMBER = """
            UPDATE member
            SET full_name = ?, email = ?, phone = ?
            WHERE member_id = ?
            """;
    // Deleting a member adds this plan period on LEFT from tomorrow; no row is removed.
    // It adds nothing when the member has already left by tomorrow, so deleting twice is
    // safe.
    private static final String INSERT_LEFT_PERIOD = """
            INSERT INTO membership (member_id, valid_from, plan_id)
            SELECT ?, studio_today() + 1, plan_id
            FROM plan
            WHERE code = 'LEFT'
              AND NOT member_had_left_on(?, studio_today() + 1)
            """;

    private static final String EMAIL_RULE = "member_email_uk";
    private static final String MEMBER_EXISTS_RULE = "membership_member_fk";
    private static final String NO_BOOKINGS_LEFT_RULE = "membership_left_without_bookings";

    @Override
    public Member create(Connection connection, NewMember member) throws SQLException {
        int memberId = insertMember(connection, member);
        try (PreparedStatement insert = connection.prepareStatement(INSERT_FIRST_PLAN)) {
            insert.setInt(1, memberId);
            insert.setString(2, member.firstPlanCode());
            if (insert.executeUpdate() == 0) {
                throw new UnknownPlanException(member.firstPlanCode());
            }
        }
        return new Member(memberId, member.fullName(), member.email(), member.phone());
    }

    private static int insertMember(Connection connection, NewMember member) throws SQLException {
        try (PreparedStatement insert = connection.prepareStatement(INSERT_MEMBER)) {
            insert.setString(1, member.fullName());
            insert.setString(2, member.email());
            insert.setString(3, member.phone());
            try (ResultSet created = insert.executeQuery()) {
                if (!created.next()) {
                    throw new IllegalStateException(
                            "The database returned no number for the new member.");
                }
                return created.getInt("member_id");
            }
        } catch (SQLException failure) {
            if (DatabaseErrors.refusedBy(failure, EMAIL_RULE)) {
                throw new EmailAlreadyUsedException(failure);
            }
            throw failure;
        }
    }

    @Override
    public Optional<Member> findById(Connection connection, int memberId) throws SQLException {
        try (PreparedStatement select = connection.prepareStatement(SELECT_BY_ID)) {
            select.setInt(1, memberId);
            return readOne(select);
        }
    }

    @Override
    public Optional<Member> findByEmail(Connection connection, String email) throws SQLException {
        try (PreparedStatement select = connection.prepareStatement(SELECT_BY_EMAIL)) {
            select.setString(1, Emails.normalise(email));
            return readOne(select);
        }
    }

    @Override
    public List<Member> findAll(Connection connection) throws SQLException {
        try (PreparedStatement select = connection.prepareStatement(SELECT_ALL);
             ResultSet rows = select.executeQuery()) {
            List<Member> members = new ArrayList<>();
            while (rows.next()) {
                members.add(read(rows));
            }
            return members;
        }
    }

    @Override
    public Member update(Connection connection, Member member) throws SQLException {
        try (PreparedStatement update = connection.prepareStatement(UPDATE_MEMBER)) {
            update.setString(1, member.fullName());
            update.setString(2, member.email());
            update.setString(3, member.phone());
            update.setInt(4, member.id());
            if (update.executeUpdate() == 0) {
                throw new MemberNotFoundException(member.id());
            }
            return member;
        } catch (SQLException failure) {
            if (DatabaseErrors.refusedBy(failure, EMAIL_RULE)) {
                throw new EmailAlreadyUsedException(failure);
            }
            throw failure;
        }
    }

    @Override
    public void delete(Connection connection, int memberId) throws SQLException {
        try (PreparedStatement insert = connection.prepareStatement(INSERT_LEFT_PERIOD)) {
            insert.setInt(1, memberId);
            insert.setInt(2, memberId);
            insert.executeUpdate();
        } catch (SQLException failure) {
            if (DatabaseErrors.refusedBy(failure, MEMBER_EXISTS_RULE)) {
                throw new MemberNotFoundException(memberId, failure);
            }
            if (DatabaseErrors.refusedBy(failure, NO_BOOKINGS_LEFT_RULE)) {
                throw new MemberStillBookedException(memberId, failure);
            }
            throw failure;
        }
    }

    private static Optional<Member> readOne(PreparedStatement select) throws SQLException {
        try (ResultSet rows = select.executeQuery()) {
            return rows.next() ? Optional.of(read(rows)) : Optional.empty();
        }
    }

    private static Member read(ResultSet row) throws SQLException {
        return new Member(
                row.getInt("member_id"),
                row.getString("full_name"),
                row.getString("email"),
                row.getString("phone"));
    }
}
