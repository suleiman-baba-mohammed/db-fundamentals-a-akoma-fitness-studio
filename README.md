# Akoma Fitness Studio: Data and Business Questions

Starter materials for the **Database Fundamentals** applied lab. Read the lab brief
alongside these files; it explains the business and how your work is assessed.
There is no starter code: you design and build the database from the brief.

## What you are given

- `data/class_bookings.csv`, `data/plans.csv`, `data/plan_changes.csv`: today's records.
- `BUSINESS_QUESTIONS.md`: the questions your database and SQL must answer, and the
  rule it must enforce. Your schema and queries are checked against it.

The files are exports from how the business keeps its records today. They are messy
on purpose. Read them before you design anything: they show what goes wrong when the
data lives this way.

## Setting up PostgreSQL

The lab uses **PostgreSQL**. The quickest setup is Docker:

```bash
docker run --name labdb -e POSTGRES_PASSWORD=lab -p 5432:5432 -d postgres:17
```

Then connect with any client (psql, IntelliJ's database tool, DBeaver) to
`localhost:5432`, user `postgres`, password `lab`. Load the CSV files with your
client's import tool or with `\copy` in psql.

## What you hand in

See the lab brief for the full list. In short:

1. **MODEL.md**, committed before you write any schema: your draft ERD and your
   ambiguity log. Your reviewer reads it, and when it was committed, in the live review.
2. Your schema (DDL) and seed-data scripts. Your constraints must make an overbooked class impossible.
3. Your SQL answers to every question in `BUSINESS_QUESTIONS.md`, each with a one-line note.
4. A Java data-access layer over JDBC for two of your entities, with full create, read,
   update and delete and a small runnable demo. Every query must use parameters: never
   build SQL by pasting values into a string.
5. Your design rationale and one improvement beyond the brief.

In this repository: the model is [MODEL.md](MODEL.md), the design rationale and the
improvement (a dispute timeline) are explained in [DESIGN.md](DESIGN.md), and the
evidence behind each claim is under [docs/evidence/](docs/evidence/).

## Running the data-access layer and the demo

The database for this repository runs on port 5433 (see `docs/evidence` for the setup
each result was produced on). Build it, then run the Java tests and the demo with Maven
and Java 21 or later:

```bash
psql -h localhost -p 5433 -U postgres -d postgres -f db/build.sql
export AKOMA_DB_PASSWORD=lab           # PowerShell: $env:AKOMA_DB_PASSWORD = "lab"
mvn test                                # every test is rolled back and leaves nothing
mvn -q compile exec:java                # the front desk demo, which commits its work
```

`AKOMA_DB_URL` and `AKOMA_DB_USER` override the defaults,
`jdbc:postgresql://localhost:5433/akoma` and `postgres`.

The demo commits what it does, in the name of Esi at the front desk, because nothing a
member or a booking leaves behind can be deleted. Each run uses its own emails and
classes, so it can be run again; `db/build.sql` returns the database to the seed.
