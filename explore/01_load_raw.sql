-- Loads the three spreadsheet exports exactly as they are, so their problems can be
-- measured before anything is designed. These tables are copies of the spreadsheets,
-- not the database design: the design lives in MODEL.md and the schema scripts.
--
-- Run from the repository root (the \copy paths are relative to it):
--   psql -h localhost -p 5433 -U postgres -d postgres -f explore/01_load_raw.sql
--
-- Safe to re-run: it creates the akoma database only if it is missing, and rebuilds
-- only the raw schema.

\set ON_ERROR_STOP on

SELECT 'CREATE DATABASE akoma'
WHERE NOT EXISTS (SELECT FROM pg_database WHERE datname = 'akoma')
\gexec

\connect akoma

DROP SCHEMA IF EXISTS raw CASCADE;
CREATE SCHEMA raw;

-- Every column is text on purpose: a typed or constrained column would reject or
-- reshape the bad values (a repeated booking, an upper-case email) that this step is
-- meant to expose. Column names match the CSV headers.
CREATE TABLE raw.class_bookings (
    booking_id     text,
    member_name    text,
    member_email   text,
    member_phone   text,
    current_plan   text,
    class_name     text,
    trainer        text,
    class_capacity text,
    class_datetime text,
    member_notes   text
);

CREATE TABLE raw.plans (
    plan      text,
    price_ghs text,
    billing   text
);

CREATE TABLE raw.plan_changes (
    member_email text,
    old_plan     text,
    new_plan     text,
    changed_on   text,
    changed_by   text
);

\copy raw.class_bookings FROM 'data/class_bookings.csv' WITH (FORMAT csv, HEADER true)
\copy raw.plans FROM 'data/plans.csv' WITH (FORMAT csv, HEADER true)
\copy raw.plan_changes FROM 'data/plan_changes.csv' WITH (FORMAT csv, HEADER true)

-- Row counts to compare with the files (data lines, header excluded).
SELECT 'raw.class_bookings' AS loaded_table, count(*) AS row_count FROM raw.class_bookings
UNION ALL
SELECT 'raw.plans', count(*) FROM raw.plans
UNION ALL
SELECT 'raw.plan_changes', count(*) FROM raw.plan_changes;
