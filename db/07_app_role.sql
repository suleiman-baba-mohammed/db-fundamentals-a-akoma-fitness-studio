-- The role the application signs in as, akoma_app. It may do what the front desk does
-- and nothing more: read every table, add members, plan periods, bookings and class
-- sessions, change a member's details, and cancel, move or rebook a booking.
--
-- It owns no table and is not a superuser, so it cannot switch a rule off: disabling
-- a trigger needs the table's owner, and session_replication_role needs a superuser.
-- It cannot delete or empty any table, and cannot write a staff member, plan, price or
-- audit row itself. The two rules that write to another table (the capacity rule's
-- update of the session, the booking audit) run with their owner's rights instead
-- (SECURITY DEFINER), so the role needs no right to write there directly.
--
-- Run by db/build.sql. No password is set here, so none is ever written in a file:
-- it is set once by hand with psql's \password akoma_app (README, step 2), which asks
-- for it and sends the server only its hash. A role belongs to the whole server, not
-- one database, so it and its password survive a rebuild; its rights on the tables
-- are granted again after every rebuild, because the tables are new.

SELECT 'CREATE ROLE akoma_app'
WHERE NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'akoma_app')
\gexec

ALTER ROLE akoma_app WITH LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION
    NOBYPASSRLS;

GRANT CONNECT ON DATABASE akoma TO akoma_app;
GRANT USAGE ON SCHEMA public TO akoma_app;
GRANT SELECT ON ALL TABLES IN SCHEMA public TO akoma_app;
GRANT INSERT ON member, membership, booking, class_session TO akoma_app;
GRANT UPDATE (full_name, email, phone) ON member TO akoma_app;
GRANT UPDATE (status, session_id, cancelled_at) ON booking TO akoma_app;
