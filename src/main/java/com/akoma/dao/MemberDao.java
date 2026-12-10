package com.akoma.dao;

import com.akoma.model.Member;
import com.akoma.model.NewMember;
import java.sql.Connection;
import java.sql.SQLException;
import java.util.List;
import java.util.Optional;

/**
 * Creates, reads, updates and deletes members. Every method works on the connection it
 * is given and leaves the transaction to its caller, so several changes can be saved
 * together and a test can undo them all. Changes need a staff member named on the
 * connection (see com.akoma.db.Transactions.asStaff).
 *
 * <p>A refusal by one of the studio's rules is thrown as a
 * {@link com.akoma.error.RefusedException}; any other database failure as SQLException.
 */
public interface MemberDao {

    /**
     * Saves the member and their first plan, starting today. The member is inserted
     * first, so when the plan is refused (an UnknownPlanException) the member row is
     * already in the transaction: the caller must roll it back, as
     * com.akoma.db.Transactions does whenever the work throws.
     */
    Member create(Connection connection, NewMember member) throws SQLException;

    Optional<Member> findById(Connection connection, int memberId) throws SQLException;

    /** Finds a member by email, whatever its letter case. */
    Optional<Member> findByEmail(Connection connection, String email) throws SQLException;

    /** Every member, including those who have left, in the order they joined. */
    List<Member> findAll(Connection connection) throws SQLException;

    /** Replaces the member's name, email and phone with those given. */
    Member update(Connection connection, Member member) throws SQLException;

    /**
     * Records that the member leaves the studio from tomorrow, so they keep today's
     * classes. Nothing is removed: the member, their bookings and their plan history stay
     * (MODEL.md, A18). Recording it again for a member who has already left changes
     * nothing. If a plan period already starts tomorrow, the database refuses a second one
     * on the same day (membership_pk) and the SQLException is passed on: this layer never
     * adds such a period, so only a change made outside it can cause that.
     */
    void delete(Connection connection, int memberId) throws SQLException;
}
