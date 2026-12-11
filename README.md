# Akoma Fitness Studio: database, business questions and data access

Akoma Fitness Studio keeps its bookings, plans and plan changes in spreadsheets, and
cannot answer its owner's questions, settle a disputed charge, or stop a class being
booked past its capacity. This repository replaces the spreadsheets with a PostgreSQL
database in third normal form that refuses overbooking and never loses history, answers
the five business questions in SQL, and wraps members and bookings in a Java (JDBC)
data-access layer with a runnable demo. It is the applied lab for **Database
Fundamentals**.

## Where each part is

| Deliverable | Where |
|---|---|
| Model: conceptual and logical ERD, ambiguity log | [MODEL.md](MODEL.md) |
| Schema and seed data | [db/01_tables.sql](db/01_tables.sql) to [db/07_app_role.sql](db/07_app_role.sql), run in order by [db/build.sql](db/build.sql) |
| SQL for the business questions, each with a note | [db/queries/business_questions.sql](db/queries/business_questions.sql), answering [BUSINESS_QUESTIONS.md](BUSINESS_QUESTIONS.md) |
| Java data-access layer and demo | [src/main/java/com/akoma/](src/main/java/com/akoma/), tests in [src/test/java/com/akoma/](src/test/java/com/akoma/) |
| Design rationale, including virtual classes and where the notes belong | [DESIGN.md](DESIGN.md) |
| Improvement: a dispute timeline | [db/06_booking_timeline.sql](db/06_booking_timeline.sql), [db/queries/booking_timeline.sql](db/queries/booking_timeline.sql), explained in [DESIGN.md](DESIGN.md), section 4 |
| Tests and checks for the database | [db/tests/](db/tests/) |
| Evidence: the command, code version, date and machine behind each result | [docs/evidence/](docs/evidence/README.md), indexed file by file |
| The raw exports, measured before any design | [explore/](explore/), with results in [docs/evidence/before/](docs/evidence/before/) |
| How AI tools were used | [AI-USE-LOG.md](AI-USE-LOG.md) |

## What was given

- `data/class_bookings.csv`, `data/plans.csv`, `data/plan_changes.csv`: the studio's
  exports, messy on purpose. `db/build.sql` loads them; nothing needs importing by hand.
- [BUSINESS_QUESTIONS.md](BUSINESS_QUESTIONS.md): the questions the database must answer
  and the rule it must enforce.

## Running it

You need PostgreSQL 17 (Docker is the quickest), `psql` 16 or later (the query files
pass their values with `\bind`), Java 21 or later and Maven 3.9. Maven downloads the
PostgreSQL JDBC driver itself, at the version pinned in [pom.xml](pom.xml)
(`postgresql.version`).
The commands are run from the repository root, in bash; PowerShell equivalents are given
where they differ.

**1. Start PostgreSQL on port 5433**, the port the code expects by default:

```bash
docker run --name akoma-db -e POSTGRES_PASSWORD=lab -p 5433:5432 -d postgres:17
export PGPASSWORD=lab                 # PowerShell: $env:PGPASSWORD = "lab"
```

`lab` is a throwaway password for a database on your own machine; use real ones
anywhere else.

**2. Build the database.** This creates the `akoma` database if it is missing, then
creates the tables and rules, loads the exports, and creates `akoma_app`, the role the
application signs in as. Run it again at any time to return to the seed data.

```bash
psql -h localhost -p 5433 -U postgres -d postgres -f db/build.sql
psql -h localhost -p 5433 -U postgres -d akoma -c "\password akoma_app"
```

The second command is needed once: it asks for `akoma_app`'s password (type `lab`
twice) and sends the server only its hash, so the password is never written in a file.
`\password` needs a terminal to type into. A script with none, such as a CI job, would
instead run `ALTER ROLE akoma_app PASSWORD` with a value from its secret store, never
one written in the repository.
`akoma_app` can do the front desk's work but cannot remove history or switch a rule off
([db/07_app_role.sql](db/07_app_role.sql)); `postgres` owns the tables.

**3. Run the database tests.** Each prints a `PASS` line per check, stops at the first
failure, and rolls back what it changed.

```bash
for t in db/tests/0*_test.sql; do psql -h localhost -p 5433 -U postgres -d akoma -At -f "$t"; done
bash db/tests/capacity_race.sh        # two connections race for the last place
```

The loop runs every file named `NN_<name>_test.sql`, so a new database test must
follow that pattern to be run. The two files ending in `_check.sql` are not tests:
`db/tests/05_business_questions_check.sql` and `db/tests/07_virtual_classes_check.sql`
add data the export lacks (a class nobody booked, a virtual class), run the questions,
and roll back.

**4. Answer the business questions**, and show a member's dispute timeline:

```bash
psql -h localhost -p 5433 -U postgres -d akoma -f db/queries/business_questions.sql
psql -h localhost -p 5433 -U postgres -d akoma -v email=kwame.o@example.com \
     -f db/queries/booking_timeline.sql
```

The questions take `-v today=`, `-v history_email=`, `-v plan_email=` and
`-v plan_date=`; their defaults are the examples in BUSINESS_QUESTIONS.md.

**5. Run the Java tests and the demo:**

```bash
AKOMA_DB_USER=postgres AKOMA_DB_PASSWORD=lab mvn test   # as the owner
AKOMA_DB_PASSWORD=lab mvn -q compile exec:java           # the front desk demo, as akoma_app
```

In PowerShell:

```powershell
$env:AKOMA_DB_USER = "postgres"; $env:AKOMA_DB_PASSWORD = "lab"; mvn test
Remove-Item Env:AKOMA_DB_USER; mvn -q compile exec:java
```

The tests sign in as the owner, because they add test staff members and remove the few
rows they commit, which `akoma_app` may never do; every other test is rolled back and
leaves nothing. The demo signs in as `akoma_app` and commits its work.

| Setting | Default | What it is |
|---|---|---|
| `AKOMA_DB_PASSWORD` | none: required | The password of the user below |
| `AKOMA_DB_URL` | `jdbc:postgresql://localhost:5433/akoma` | Where the database is |
| `AKOMA_DB_USER` | `akoma_app` | The database user |
| `AKOMA_STAFF_ID` | `1` (Esi, front desk) | The staff member the demo acts as |

The demo commits what it does, in the name of a staff member, because nothing a member
or a booking leaves behind can be deleted. Each run uses its own emails and classes, so
it can be run again; `db/build.sql` returns the database to the seed.

Where failures show: a step the studio's rules refuse prints `Refused:` and the reason,
and the demo carries on, because refusing is part of what it shows. A missing setting
or a database it cannot reach prints one line starting `The demo stopped:` on standard
error and exits with code 1. A failed Java test is reported by Maven, with the details
in `target/surefire-reports/`; a failed database test prints `FAIL` and stops psql with
a non-zero exit code.
