package com.akoma.demo;

import com.akoma.dao.BookingDao;
import com.akoma.dao.JdbcBookingDao;
import com.akoma.dao.JdbcMemberDao;
import com.akoma.dao.MemberDao;
import com.akoma.db.DatabaseSettings;
import com.akoma.db.DriverManagerConnectionSource;
import com.akoma.db.StaffId;
import com.akoma.db.TransactionWork;
import com.akoma.db.Transactions;
import com.akoma.error.RefusedException;
import com.akoma.model.Booking;
import com.akoma.model.Member;
import com.akoma.model.NewMember;
import java.io.PrintStream;
import java.time.Instant;

/**
 * A morning at the front desk, run against the studio's database: Esi signs up a member,
 * books, moves and cancels her classes, and records her leaving, and the database refuses
 * what the studio's rules forbid. Each step is its own transaction and is committed, so a
 * refused step undoes only itself. Nothing saved can be deleted, so each run uses its own
 * emails and classes and can be repeated; db/build.sql returns the database to the seed.
 *
 * <p>Run with AKOMA_DB_PASSWORD set: mvn -q compile exec:java
 */
public final class Demo {

    // Esi at the front desk, from the seed (db/03_seed.sql).
    private static final StaffId ESI = new StaffId(1);

    private final Transactions transactions;
    private final MemberDao members;
    private final BookingDao bookings;
    private final PrintStream out;
    private final String runId;

    Demo(Transactions transactions, MemberDao members, BookingDao bookings, PrintStream out,
         String runId) {
        this.transactions = transactions;
        this.members = members;
        this.bookings = bookings;
        this.out = out;
        this.runId = runId;
    }

    public static void main(String[] args) {
        DatabaseSettings settings = DatabaseSettings.fromEnvironment(System.getenv());
        Transactions transactions = new Transactions(new DriverManagerConnectionSource(settings));
        String runId = Long.toString(Instant.now().getEpochSecond());
        new Demo(transactions, new JdbcMemberDao(), new JdbcBookingDao(), System.out, runId).run();
    }

    void run() {
        out.println("Akoma Fitness Studio front desk demo, run " + runId);

        step("1. Esi signs up Adwoa, Yaw and Afia on MONTHLY");
        Member adwoa = save(c -> members.create(c, newMember("Adwoa Mensah", "adwoa")));
        Member yaw = save(c -> members.create(c, newMember("Yaw Darko", "yaw")));
        Member afia = save(c -> members.create(c, newMember("Afia Owusu", "afia")));
        showMember(adwoa);
        showMember(yaw);
        showMember(afia);

        step("2. Esi puts a 2-place Yoga class and a Spin class on the timetable");
        int yoga = save(c -> DemoClasses.schedule(c, "Yoga", "Comfort A.", 10, 2));
        int spin = save(c -> DemoClasses.schedule(c, "Spin", "Daniel K.", 12, 12));
        out.println("   Yoga is class " + yoga + " and Spin is class " + spin
                + ", on each trainer's first free evening from 10 and 12 days ahead");

        step("3. Adwoa and Yaw book the Yoga class, then Afia tries to");
        Booking adwoaBooking = save(c -> bookings.create(c, adwoa.id(), yoga));
        save(c -> bookings.create(c, yaw.id(), yoga));
        attempt(c -> bookings.create(c, afia.id(), yoga));
        out.println("   Yoga bookings: " + read(c -> bookings.findBySession(c, yoga)).size()
                + " (Afia's refused booking left nothing behind)");

        step("4. Adwoa moves to the Spin class, which frees her Yoga place for Afia");
        showBooking(save(c -> bookings.moveToSession(c, adwoaBooking.id(), spin)));
        showBooking(save(c -> bookings.create(c, afia.id(), yoga)));

        step("5. Adwoa asks to leave while still booked for Spin");
        attempt(c -> {
            members.delete(c, adwoa.id());
            return null;
        });

        step("6. Esi cancels Adwoa's Spin booking, then records her leaving from tomorrow");
        showBooking(save(c -> bookings.cancel(c, adwoaBooking.id())));
        save(c -> {
            members.delete(c, adwoa.id());
            return null;
        });
        out.println("   Adwoa has left; her member record is kept: "
                + read(c -> members.findById(c, adwoa.id())).isPresent());

        step("7. Esi tries to book Adwoa into the Spin class again");
        attempt(c -> bookings.create(c, adwoa.id(), spin));

        step("8. Adwoa's booking history, as the owner would see it in a dispute");
        read(c -> bookings.findByMember(c, adwoa.id())).forEach(this::showBooking);

        out.println();
        out.println("Done. Every saved step names Esi in the history tables.");
    }

    private NewMember newMember(String fullName, String emailName) {
        return new NewMember(fullName, "demo." + emailName + "." + runId + "@example.com",
                "0240000000", "MONTHLY");
    }

    private <T> T save(TransactionWork<T> work) {
        return transactions.asStaff(ESI, work);
    }

    private <T> T read(TransactionWork<T> work) {
        return transactions.readOnly(work);
    }

    // Runs a step the studio's rules are expected to refuse, and shows the refusal.
    private void attempt(TransactionWork<?> work) {
        try {
            save(work);
            out.println("   Saved, which the rules should have refused");
        } catch (RefusedException refusal) {
            out.println("   Refused: " + refusal.getMessage());
        }
    }

    private void step(String description) {
        out.println();
        out.println(description);
    }

    private void showMember(Member member) {
        out.println("   Member " + member.id() + ": " + member.fullName() + ", " + member.email());
    }

    private void showBooking(Booking booking) {
        out.println("   Booking " + booking.id() + ": class " + booking.sessionId() + ", "
                + booking.status().databaseValue()
                + booking.cancelledAt().map(at -> " at " + at).orElse(""));
    }
}
