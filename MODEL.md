# Data model: Akoma Fitness Studio

This file holds the conceptual and logical model of the database that replaces the
studio's spreadsheets, and the log of everything the brief and the data left unclear,
with the decision taken and the reason. It was written after loading the raw exports
and measuring their problems, and before any schema was written.

The problems the model has to solve are measured in
[docs/evidence/before/02-probes.txt](docs/evidence/before/02-probes.txt), produced by
[explore/02_probes.sql](explore/02_probes.sql). "Today" is 2025-02-28, as set in
[BUSINESS_QUESTIONS.md](BUSINESS_QUESTIONS.md).

## 1. What the model must make possible

| Need from the brief | How the model meets it |
|---|---|
| A class can never be booked past its capacity | Each class session holds its own capacity; the schema must refuse the booking that would exceed it (mechanism chosen in the schema step) |
| How full each class was, including empty ones | Class sessions exist on their own, not only as columns of a booking |
| Members who stopped coming, including those who never booked | Members exist on their own, not only as columns of a booking |
| Which plan a member was on at any past date | `membership`: one row per period a member is on a plan; nothing is overwritten |
| Who changed a price, and when | `plan_price`: one row per price, never updated, each naming who set it and when |
| Who changed a booking, and when | `booking_audit`: one row per change to a booking, with the old and new values, who and when |
| A member's full booking history for a dispute | Bookings are cancelled, never deleted, so they stay in the history |
| Virtual classes are coming | A class session has a delivery mode; a virtual class is a new row, not a new table |

## 2. Conceptual model

Entities and how they relate, without attributes.

```mermaid
erDiagram
    MEMBER ||--o{ BOOKING : makes
    CLASS_SESSION ||--o{ BOOKING : holds
    CLASS_TYPE ||--o{ CLASS_SESSION : "is scheduled as"
    TRAINER ||--o{ CLASS_SESSION : leads
    MEMBER ||--|{ MEMBERSHIP : "is on a plan through"
    PLAN ||--o{ MEMBERSHIP : "is held in"
    PLAN ||--|{ PLAN_PRICE : "is priced by"
    STAFF |o--o{ MEMBERSHIP : records
    STAFF |o--o{ PLAN_PRICE : sets
    BOOKING ||--o{ BOOKING_AUDIT : "is traced by"
    STAFF |o--o{ BOOKING_AUDIT : "is named in"
```

Read in both directions:

- A member makes zero or many bookings; each booking is made by exactly one member.
- A class session holds zero or many bookings; each booking is for exactly one session.
- A class type is scheduled as zero or many sessions; each session is of exactly one type.
- A trainer leads zero or many sessions; each session is led by exactly one trainer.
- A member is on a plan through one or many memberships over time; each membership is
  for exactly one member.
- A plan is held in zero or many memberships; each membership is of exactly one plan.
- A plan is priced by one or many prices over time; each price belongs to exactly one plan.
- A staff member records zero or many memberships, sets zero or many prices and is named
  in zero or many booking changes; each of those names at most one staff member (zero
  where the old records do not say who, see A10).
- A booking is traced by zero or many audit rows; each audit row is about exactly one
  booking.

## 3. Logical model

Attributes, keys and cardinality. Types are logical (text, whole number, date, moment
in time, money); the PostgreSQL types are chosen in the schema. PK is the primary key,
FK a foreign key, UK a unique key.

```mermaid
erDiagram
    MEMBER {
        int member_id PK
        text full_name
        text email UK "stored lower case"
        text phone
        text notes "free-form; storage decided in the design rationale"
    }
    PLAN {
        int plan_id PK
        text code UK "MONTHLY, CLASS_PACK, PAY_AS_YOU_GO"
        text billing "per month, per 10 classes, per class"
    }
    PLAN_PRICE {
        int plan_id PK, FK
        date valid_from PK
        money price_ghs
        int set_by_staff_id FK "unknown for imported prices"
        datetime set_at
    }
    MEMBERSHIP {
        int member_id PK, FK
        date valid_from PK
        int plan_id FK
        int recorded_by_staff_id FK "unknown for imported first plans"
        datetime recorded_at
    }
    STAFF {
        int staff_id PK
        text full_name
        text role "front desk, owner"
    }
    TRAINER {
        int trainer_id PK
        text full_name
    }
    CLASS_TYPE {
        int class_type_id PK
        text name UK "Yoga, Pilates, HIIT, Spin, Strength"
        int default_capacity "copied onto each new session"
    }
    CLASS_SESSION {
        int session_id PK
        int class_type_id FK
        int trainer_id FK "required"
        datetime starts_at
        int capacity "this session's own limit"
        text delivery_mode "in_person or virtual"
        text join_url "required when virtual"
    }
    BOOKING {
        int booking_id PK
        int member_id FK "UK with session_id"
        int session_id FK "UK with member_id"
        text status "booked or cancelled"
        datetime booked_at "unknown for imported bookings"
        datetime cancelled_at "set only when cancelled"
    }
    BOOKING_AUDIT {
        int audit_id PK
        int booking_id FK
        text operation "insert, update"
        datetime changed_at
        int changed_by_staff_id FK
        text old_values
        text new_values
    }

    MEMBER ||--o{ BOOKING : makes
    CLASS_SESSION ||--o{ BOOKING : holds
    CLASS_TYPE ||--o{ CLASS_SESSION : "is scheduled as"
    TRAINER ||--o{ CLASS_SESSION : leads
    MEMBER ||--|{ MEMBERSHIP : "is on a plan through"
    PLAN ||--o{ MEMBERSHIP : "is held in"
    PLAN ||--|{ PLAN_PRICE : "is priced by"
    STAFF |o--o{ MEMBERSHIP : records
    STAFF |o--o{ PLAN_PRICE : sets
    BOOKING ||--o{ BOOKING_AUDIT : "is traced by"
    STAFF |o--o{ BOOKING_AUDIT : "is named in"
```

### Business rules the model carries

1. A session never holds more `booked` bookings than its `capacity`. Cancelled bookings
   do not take a place.
2. A member holds at most one booking per session (`member_id`, `session_id` unique).
3. An email belongs to one member, whatever its letter case.
4. A member's plan on a date is the membership with the latest `valid_from` on or before
   that date. A plan's price on a date is found the same way in `plan_price`.
5. Memberships and prices are only ever added, never changed or deleted, so the past
   cannot be rewritten.
6. Every session has a trainer. A virtual session has a join link.

### How it reaches third normal form

The bookings export repeats each member's details on every row (Efua Sarpong's on 15
rows) and each class's details on every booking for it (probe 3a, 3b). Splitting by what
each fact depends on:

- Name, email, phone and notes depend on the member only, so they move to `MEMBER`.
  Probe 3c shows a member has at most one note across all their classes, while one
  session holds up to six different notes: the note depends on the member, not the class.
- Start time, trainer and capacity depend on the session only, so they move to
  `CLASS_SESSION`.
- In the export each class name always has the same capacity (probe 3b). That is a
  dependency of a non-key column on another non-key column (session, then class name,
  then capacity), so the name and its usual capacity move to `CLASS_TYPE`. The session
  keeps a copy of the capacity because a session can differ from the usual (a virtual
  class, a smaller room) and because changing the usual capacity must not change the
  record of past sessions (A7).
- The plan shown on a booking is the member's plan today, not on the booking date
  (probe 4: 9 bookings show the wrong plan), so plan is removed from the booking and
  history moves to `MEMBERSHIP`.
- The price depends on the plan and the date, so it moves to `PLAN_PRICE`.

## 4. Ambiguity log

Each entry: what was unclear, the decision, and why. Evidence refers to the probes in
[docs/evidence/before/02-probes.txt](docs/evidence/before/02-probes.txt).

### A1. Do the notes belong to the member or to the class?
- **Unclear:** the export puts `member_notes` on each booking row.
- **Decision:** notes belong to the member. Whether they live in a column, a table or a
  document store is decided in the design rationale.
- **Why:** probe 3c: a member never has more than one distinct note; one session holds up
  to six. Akosua Mensah's knee injury is the same on her HIIT, Pilates and Yoga rows.
  The brief also says "notes on members".

### A2. How many trainers lead a class?
- **Decision:** exactly one trainer per session; a trainer leads zero or many sessions.
  The trainer is required.
- **Why:** the brief says each class is "led by a trainer", and each of the 20 sessions in
  the export has one. A class with no trainer cannot run.

### A3. Is the trainer fixed by the kind of class?
- **Unclear:** in the export Comfort A. teaches every Yoga and Pilates session, Daniel K.
  every HIIT and Spin, Priscilla O. every Strength (probe 3b).
- **Decision:** the trainer belongs to the session, not the class type.
- **Why:** three to five sessions per class type is too little to call it a rule. Fixing
  the trainer on the type would make a cover trainer impossible to record, and question 2
  would credit bookings to the wrong person.

### A4. Who is "Front desk (Esi)", and who records changes?
- **Unclear:** `plan_changes.csv` names `Front desk (Esi)` and `Owner`. "Esi" matches
  the first name of the member Esi Quaye (probe 5c).
- **Decision:** a `STAFF` entity. Esi (front desk) and the Owner are staff. They are
  treated as separate people from the member Esi Quaye, because nothing links them.
- **Why:** free text would let "Front Desk (esi)" become a second person, the same
  problem as Kwame Owusu's two emails. The database login cannot be used, because the
  application connects as one user, so every change would show the same name.

### A5. Are trainers staff?
- **Decision:** `TRAINER` and `STAFF` are separate entities.
- **Why:** they hold different facts and play different parts: trainers lead sessions,
  staff record changes. Nothing in the data shows one person doing both. If it happens,
  that person appears in both, which is the accepted limitation.

### A6. Can a booking be changed or cancelled?
- **Unclear:** the brief says "when a price or a booking is changed", but the export
  shows only bookings that stand.
- **Decision:** a booking has a status, `booked` or `cancelled`, and the time it was
  cancelled. Bookings are never deleted. Only `booked` bookings take a place in the
  session. A member who cancels and rebooks the same session reuses the same booking
  (status back to `booked`), because a member holds at most one booking per session.
- **Why:** deleting a booking would remove it from the member's history, which is what
  the owner needs when a charge is disputed.

### A7. Does capacity belong to the class type or the session?
- **Unclear:** each class name has one capacity in the export (probe 3b).
- **Decision:** `CLASS_TYPE` holds the usual capacity; each session copies it when it is
  created and keeps its own.
- **Why:** a virtual Yoga class may hold far more than 12. Keeping capacity only on the
  type would change the capacity of every past session whenever the usual value
  changed, and question 1 would report past fullness against the wrong number.

### A8. How are virtual classes recorded?
- **Decision:** a session has a delivery mode, `in_person` or `virtual`, and a join link
  that a virtual session must have.
- **Why:** a virtual class then needs a new row, not a new table. A separate location
  entity was rejected: the data has no rooms to justify it.

### A9. When was a booking made?
- **Unclear:** question 4 asks for the plan the member was on "when he made" the booking,
  but the export has only the class time.
- **Decision:** a booking records `booked_at`, filled automatically with the moment the
  database stores it. The 95 imported bookings keep it empty (unknown). Question 4 uses
  the class start time where it is empty, and says so in its output.
- **Why:** the class time is the latest moment a booking could have been made, so it is
  the best available answer, but storing it as the booking time would present a guess
  as a fact in the record used to settle disputes. Example: Kwame Owusu moved to MONTHLY
  on 2025-02-10; his Pilates class on 2025-02-14 (booking 40) was MONTHLY if he booked
  it after the change and PAY_AS_YOU_GO if he booked it before. Nobody can tell.
- **Accepted limitation:** an insert could still store an empty `booked_at` on purpose;
  the booking audit records when the row was really created.

### A10. When did each member's first plan start, and who set the first prices?
- **Unclear:** the change log records only changes. Akosua Mensah was on CLASS_PACK until
  2025-01-25, but since when is not recorded. The plans export has no dates (probe 5b).
- **Decision:** 2025-01-20, the earliest date in any export, is the date records begin.
  Each member's first membership and each plan's first price start on that date. Who
  recorded them is unknown and left empty.
- **Why:** each member's own first booking cannot be used: Akosua's first booking
  (2025-02-03) comes after her plan change (2025-01-25), so her first period would end
  before it began. An empty start date cannot be used either, because "the latest
  `valid_from` on or before a date" cannot compare an unknown date. Question 5 for a date
  before 2025-01-20 returns no plan, which is the honest answer.

### A11. Kwame Owusu is booked twice into the same session.
- **Unclear:** bookings 6 and 95 are Kwame in Pilates on 2025-02-04 12:00; booking 95
  types the email as `KWAME.O@example.com` (probe 2a). The export holds 12 emails but only
  11 people (probe 2b).
- **Decision:** emails are stored in lower case and must be unique. Booking 6 is kept and
  booking 95 is not loaded. A member can hold only one booking per session.
- **Why:** booking 6 is the earlier entry and has the email as typed everywhere else.

### A12. The overbooked session.
- **Unclear:** Strength with Priscilla O. on 2025-02-07 12:00 has capacity 8 and 9 bookings,
  86 to 94 (probe 1).
- **Decision:** bookings 86 to 93 are loaded and booking 94 is refused by the database.
  The refusal is recorded in the seed evidence.
- **Why:** booking 94 has the highest number, so it is the last one entered, the one the
  database would have refused at the time. Raising the capacity to 9 would falsify the
  studio's own limit, and loading booking 94 as cancelled would invent a cancellation.

### A13. Does a booking mean the member came?
- **Unclear:** question 3 asks who has "stopped coming"; the data has bookings, not
  attendance.
- **Decision:** a booking that is not cancelled counts as a visit.
- **Why:** it is the only evidence there is. When the studio records check-ins,
  attendance can be added and only the query changes.

### A14. What is "the last 30 days"?
- **Decision:** a member has come in the last 30 days if they hold a `booked` booking for a
  session starting from 2025-01-29 (today minus 30 days) up to the end of 2025-02-28.
  Sessions after today do not count.
- **Why:** the class time is used because `booked_at` is unknown for every imported
  booking (A9). A future booking is a plan to come, not a visit; counting it would hide a
  member who booked once far ahead and never came. With this rule Kojo Anane and Abena
  Osei, whose only class was on 2025-01-20, have stopped coming.

### A15. Are class packs counted down?
- **Unclear:** CLASS_PACK is "180 per 10 classes". Yaw Antwi has 11 bookings, from
  2025-02-03 to 2025-02-27, all on CLASS_PACK, and no row in the change log.
- **Decision:** the database does not count down pack classes.
- **Why:** no export records a pack purchase (who bought one, when, how many classes), so
  there is nothing to count from. Enforcing it would mean inventing Yaw's purchases, which
  would then decide whether his 11th booking is accepted or refused. A pack-purchase
  entity can be added later without changing what exists. None of the five questions
  needs it.

## 5. Changes made to the old data when it is loaded

| Record | Export | Database | Reason |
|---|---|---|---|
| Booking 95 | Kwame Owusu, Pilates 2025-02-04, second time | Not loaded | A11 |
| Booking 94 | Esi Quaye, ninth booking in an 8-place session | Refused by the database | A12 |
| Every email | As typed, e.g. `KWAME.O@example.com` | Lower case | A11 |
| Plan shown on each booking | The member's plan today | Removed; history comes from memberships | Probe 4 |
| `booked_at` | Not recorded | Empty for imported bookings | A9 |

## 6. Decided in later steps

- How the capacity rule is enforced in PostgreSQL, the column types, and the referential
  actions of each foreign key: in the schema.
- Where the free-form notes are stored: in the design rationale.
