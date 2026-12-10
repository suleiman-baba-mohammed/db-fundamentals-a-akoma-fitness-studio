-- Rebuilds the Akoma database from nothing: creates the akoma database if it is
-- missing, drops the studio's view and tables (their triggers go with them; functions
-- are replaced) and runs each script in order: the tables, the capacity rule, the load
-- of the old exports, the history rules, which apply only to changes made after the
-- load, the rules for a member who leaves, the dispute timeline, and the role the
-- application signs in as.
--
-- Run from the repository root:
--   psql -h localhost -p 5433 -U postgres -d postgres -f db/build.sql

\set ON_ERROR_STOP on

SELECT 'CREATE DATABASE akoma'
WHERE NOT EXISTS (SELECT FROM pg_database WHERE datname = 'akoma')
\gexec

\connect akoma

-- The view reads the tables, so it goes first; naming it, rather than dropping the
-- tables with CASCADE, means nothing else is removed without being listed here.
DROP VIEW IF EXISTS booking_timeline;

DROP TABLE IF EXISTS
    booking_audit,
    booking,
    class_session,
    class_type,
    trainer,
    membership,
    plan_price,
    plan,
    member_note,
    staff,
    member;

\ir 01_tables.sql
\ir 02_capacity_rule.sql
\ir 03_seed.sql
\ir 04_history_rules.sql
\ir 05_member_leaving.sql
\ir 06_booking_timeline.sql
\ir 07_app_role.sql
