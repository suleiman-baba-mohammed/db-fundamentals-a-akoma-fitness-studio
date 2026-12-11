# Akoma Fitness Studio: design rationale

Why the database is shaped the way it is, how it takes on virtual classes without a
rebuild, where the members' free-form notes belong, and what it deliberately does not
do. The model itself (ERD, rules and the ambiguity log, A1 to A19) is in
[MODEL.md](MODEL.md); this document gives the reasons and points to the evidence.

The owner asked for two things: that her questions can be answered, and that **history
is never lost**. Most decisions below follow from the second.

## 1. Key modelling and normalisation decisions

### Split each fact by what it depends on (third normal form)

The bookings export repeats each member's details on every booking (Efua Sarpong's on
15 rows) and each class's details on every booking for it. Every repeated fact moved to
the table of the thing it depends on: member details to `member`, session details to
`class_session`, a class's name and usual capacity to `class_type`, and a price to the
plan and the date it applies from (`plan_price`). The step-by-step reasoning is in
MODEL.md, "How it reaches third normal form".

Two copies are kept on purpose, because they record a different fact:

- **A session keeps its own capacity** rather than reading the class type's (A7). A
  session's capacity is what was true for that class; changing the usual capacity must
  not rewrite how full past classes were, and a virtual class can hold more.
- **A booking does not keep the member's plan.** The export showed the member's plan
  today on every old booking (9 bookings showed the wrong plan), so the plan on any date
  comes from the member's plan periods instead (`membership`).

### Keep history as rows, never overwrite it

The brief names the problem: "when a member changes plan, the old plan simply
disappears". So nothing that a charge or a dispute depends on is ever updated in place:

| What changes | How it is kept |
|---|---|
| A plan's price | A new `plan_price` row from a date; old prices stay |
| A member's plan | A new `membership` period from a date; old periods stay |
| A note about a member | A new `member_note` row; old notes stay |
| A booking | Cancelled or moved, never deleted; every change is copied to `booking_audit` |
| A member leaving | A plan period on the plan `LEFT` (A18); the member and their history stay |

`plan`, `plan_price`, `membership`, `member_note` and `booking_audit` are insert-only:
updates and deletes are refused by triggers, and so is `TRUNCATE` (for `plan`, by the
foreign keys that point at it). A booking is never deleted, and a class session that has
started is never changed or removed.
Each new row names the staff member who made it, so a dispute can be traced to a person.
A new price or plan period cannot start before today, so the past cannot be rewritten
by adding a backdated row. Evidence: `docs/evidence/schema/04-history-rules.txt`.

### Make the rule that must never break impossible in the database

"A class can never be booked past its capacity" cannot be a `CHECK` constraint, because
it compares one booking with all the others in the class. It is a trigger
(`db/02_capacity_rule.sql`) that counts the standing bookings before accepting a new,
moved or restored one. Counting alone is not enough when two desks book the last place
at the same moment: both count one free place. The trigger therefore first writes the
session's row, which makes the second booking wait for the first and then count again.

`db/tests/capacity_race.sh` runs that race between two connections. Under READ
COMMITTED, REPEATABLE READ and SERIALIZABLE, the class keeps one booking. A control run,
with a trigger that only counts, ends with two bookings in a one-place class, which shows
the test would catch an overbooking. Evidence:
`docs/evidence/schema/02-capacity-race-before.txt` and `02-capacity-race-after.txt`. The session in the export that was already overbooked
(booking 94) is refused when the data is loaded (A12).

### Every foreign key refuses deletion

All 15 foreign keys are `ON DELETE RESTRICT`. Each one protects history: a member with
bookings, a plan someone was on, a class that was booked, a staff member named on a
change. `CASCADE` would delete that history along with its parent, and `SET NULL` would
leave a booking that no longer says whose it was. The studio's real-world "deletions"
are modelled instead: a booking is cancelled, a member leaves (A18).

### Keys

Each thing the studio names (a member, staff member, plan, trainer, class type, class,
booking, note) has a generated number as its key, so names and emails can be corrected
without changing the rows that point at them. A price and a plan period are keyed by
what they belong to and the date they start (`plan_id, valid_from` and
`member_id, valid_from`), which also makes two prices or plans starting the same day
impossible. The natural rules are kept as unique constraints: one member per email
(stored in lower case, so `KWAME.O@` and `kwame.o@` are one member, A11), one plan per
code, one booking per member per class, and one class at a time for each trainer.

## 2. How the schema takes on virtual classes without a rebuild

The studio is about to offer virtual classes. The schema already holds them (A8):

- `class_session.delivery_mode` is `in_person` or `virtual`.
- `class_session.join_url` is required for a virtual class and refused for an in-person
  one, by two check constraints.
- Capacity belongs to the session, so a virtual Yoga class can hold 40 while an
  in-person one holds 12.

Nothing else needs to know the difference. A virtual booking is an ordinary booking: the
capacity rule, the history rules, the dispute timeline and all five questions apply to
it unchanged.

`db/tests/07_virtual_classes_check.sql` shows it. It adds a 40-place virtual Yoga class
and a 2-place virtual HIIT class with plain inserts, books every member into the first,
and has a third member refused from the second. Question 1 then reports the Yoga class
at 11 of 40 places (27.5%). A fingerprint of every table, column, constraint, trigger
and view is identical before and after. The fingerprint shows the check needed no
`CREATE`, `ALTER` or `DROP`; the reason none was needed is the design above, decided
before the schema was written. Evidence: `docs/evidence/schema/07-virtual-classes.txt`.

The same design leaves room to grow without a rebuild: a hybrid class would be a third
`delivery_mode` value, and recording who actually joined a virtual class would be a new
table pointing at `booking`, with nothing existing changed.

## 3. Where the free-form notes belong

**Recommendation: in the relational database, as one row per note in `member_note`.**

The owner keeps notes such as injuries, preferences and goals, and is not sure they
belong in the same database. A document store fits data that is large, varied, read
without joins, and needs to grow apart from everything else. These notes are none of
those. The reasons, for this studio:

1. **A note is about a member and written by staff.** Foreign keys guarantee a note can
   never point at a member or staff member who does not exist. A document store would
   leave that to the application.
2. **History must never be lost.** Notes are insert-only and name their author, through
   the same triggers that protect prices and plans. A second store would need those
   rules built again, and kept in step.
3. **One database is one backup and one transaction.** A new member, their first plan
   and a note about an injury are saved together or not at all. Across two stores,
   either could be saved without the other.
4. **The volume is tiny.** The export holds 6 notes for 11 members. A second system
   would cost more to run, secure and back up than the notes are worth.
5. **The text is free, and PostgreSQL stores free text well.** If notes later need
   structure (an injury with a body part and a date it was cleared), a `jsonb` column on
   `member_note` holds that, and can be searched and indexed, without leaving the
   database.

6. **A note can hold health details, such as an injury.** In one database the same
   grants that guard members decide who can read notes (`db/07_app_role.sql`); a second
   store would need its own access rules, kept in step.

What would change this recommendation: notes that grow into large documents or files
(scans, videos), or a separate product reading them at a scale the studio database
should not carry. Neither is in the brief.

## 4. The improvement: a dispute timeline

The brief says: "When a member disputes a charge or a booking, staff cannot reconstruct
what actually happened." Question 4 lists a member's bookings as they stand now, so a
booking that was moved shows only its new class, and a cancellation shows no one's
name.

The view `booking_timeline` (`db/06_booking_timeline.sql`) lists every booking, move,
cancellation and rebooking, with when it happened, which staff member did it, and the
plan and price the member was on that day. `db/queries/booking_timeline.sql` runs it for
one member. The evidence shows the demo's Adwoa: question 4 shows one cancelled Spin
booking; the timeline shows it was booked for Yoga, moved to Spin and cancelled, each
step by Esi. Evidence: `docs/evidence/schema/06-booking-timeline.txt`.

It was chosen over two other candidates:

- **A waitlist for full classes** would turn refused bookings into filled places, but
  needs rules the data gives no basis for (who is offered a place, for how long) and sits
  beside the capacity rule, where a mistake is the costliest.
- **An index for the capacity check** is sound in principle, but with 93 bookings no
  measurement could show a gain, so its value could not be shown.

## 5. The data-access layer

The Java layer (`src/main/java/com/akoma`) covers members and bookings, and puts
classes on the timetable for the demo and the tests through a small `ClassSessionDao`,
so every statement lives in the data-access layer and exists once.

- **Parameters only.** Every statement is fixed text with `?` placeholders; no value is
  ever joined into SQL.
- **Resources closed.** Every connection, statement and result set is closed by
  try-with-resources, including on failure.
- **One transaction per unit of work.** `Transactions.asStaff` names the staff member,
  commits when the work succeeds and rolls back when it fails, and retries a booking
  that collided with another under REPEATABLE READ or SERIALIZABLE (SQLSTATE 40001).
- **The database decides, the Java layer explains.** Java does not count places or check
  dates. Each refusal is recognised by the name of the database rule that raised it and
  becomes an exception with a message for the desk, such as `ClassFullException`.
- **Tests leave nothing behind.** Members and bookings cannot be deleted, so every test
  runs in a transaction that is rolled back.
- **Tests run against the seeded database, on purpose.** They use the real rules and the
  real imported records, such as Kwame Owusu and the bookings with no recorded time, rather
  than a copy of them. That is how a test found the Java model wrongly assuming every
  booking has a time. The price is that the tests need `db/build.sql` run first, which the
  README says.

Evidence: `docs/evidence/app/`.

## 6. Deliberate changes, and known limits

### Changes from the old records and the brief

| Change | Why |
|---|---|
| Booking 95, Kwame Owusu's second booking for the same class, is not loaded | A member holds one booking per class (A11) |
| Booking 94, a ninth booking in an eight-place class, is refused | The capacity rule (A12) |
| Emails are stored in lower case, and the Java layer lowers them before saving or searching | One member per email whatever the capitals (A11); a capital typed at the desk is accepted, not refused |
| Deleting a member records them leaving from tomorrow | Their history is never lost (A18) |
| The demo acts as Esi unless `AKOMA_STAFF_ID` names another staff member | Every change must name a real staff member; a database with different staff can still run it |
| Booking a class the member had cancelled gives the same booking back | One booking per member per class, with its history (A6) |
| The application signs in as `akoma_app`, not the `postgres` superuser; its password is set once with `\password` | A superuser can switch every rule off, the capacity rule included; `akoma_app` can do the front desk's work and nothing more ([evidence](docs/evidence/schema/09-app-role.txt)) |
| A class session that has started, and every plan, can no longer be changed or removed, and a cancellation keeps its time | Questions 1, 2, 4 and 5 are read from them, so a change rewrote the past with no trace ([evidence](docs/evidence/schema/08-session-and-plan-history.txt)) |
| The query files send their values as bind parameters (`\bind`), so they need psql 16 or later | A value pasted into the SQL text could change the query; a bind parameter never can ([evidence](docs/evidence/queries/bind-parameters.txt)) |
| Question 3 counts only members on a plan by the day asked, and not those who have left; the last class shown is the last one up to that day | A member who had not joined yet, or who told the studio they were going, did not stop quietly (A14, [evidence](docs/evidence/queries/question-3-who-can-stop.txt)) |
| A member's phone may not be only spaces | The desk must be able to reach every member ([evidence](docs/evidence/app/06-refusal-messages-and-failures.txt)) |
| A refusal's message leaves the member's email out, and a `Member` prints only its number | Messages and printed objects can reach a log, where contact details do not belong |
| "Today" is the database function `studio_today()`, the date in Accra, used by every rule and statement | The studio's day was worked out in five places; now one decides it, whatever time zone a connection uses ([evidence](docs/evidence/app/08-data-access-cleanup.txt)) |
| The demo and the tests put classes on the timetable through `ClassSessionDao`, not their own SQL | Every statement lives in the data-access layer and exists once ([evidence](docs/evidence/app/08-data-access-cleanup.txt)) |

The full list of changes to the loaded data is in MODEL.md, section 5.

### Known limits

Each was accepted for a reason, and each can be added later without rebuilding what
exists.

1. **A member's name, email and phone keep no history** (A19). No question or dispute in
   the brief turns on an old phone number; keeping them would need an audit table like
   `booking_audit`.
2. **Class packs are not counted down** (A15). No export records a pack purchase, so
   there is nothing to count from; enforcing it would mean inventing purchases.
3. **Imported records have no time or author** (A9, A16). The export never recorded
   when a booking or note was made, or by whom. The database leaves them empty rather
   than inventing them; every record made since the load has both.
4. **A member leaves for a whole day.** Leaving starts from a date, not a time, so a
   member who leaves keeps that day's classes and cannot leave part-way through one.
5. **A rebuild does not remove a function that was renamed or deleted.** `db/build.sql`
   drops the tables and view, and replaces the functions it creates, but an old function
   left in an existing database stays there until it is dropped by hand.
6. **The demo's rows stay.** The demo commits its work as Esi, and nothing it saves can
   be deleted; `db/build.sql` returns the database to the seed.
7. **A session can still be added with a time that has passed.** A class that ran while
   the system was down must still be recordable, and it is a new row, not a change to an
   old one; only moving an existing session into the past is refused.
8. **Trainer and class-type names can be corrected.** A name is a label behind an id,
   like a member's details (A19): fixing a misspelt name changes how the past reads,
   not who taught a class or which class ran.
9. **The staff member behind a change is named, not proven.** Each transaction names
   its staff member with `akoma.staff_id`, and the database refuses a change with no
   name or an unknown one, but it cannot tell whether the person at the keyboard is the
   one named: the front desk has no sign-in of its own. With one, each staff member
   would get their own database role, and the name would come from the role.
10. **A trainer can be given two classes that overlap.** The same trainer cannot start
    two classes at the same moment (`class_session_trainer_start_uk`), but no class
    length is recorded, so a 07:00 class and a 07:30 class are both accepted. Storing a
    length per class type would let an exclusion constraint refuse the overlap.
