-- Tables, keys and single-row rules for Akoma Fitness Studio, following MODEL.md.
-- Rules that need other rows (capacity, history, audit) are in the later scripts.
--
-- Every foreign key is ON DELETE RESTRICT: each child row is part of the studio's
-- history (a member's bookings and plans, a session's bookings, a plan's prices), and
-- the owner needs that history kept, so nothing may disappear as a side effect of
-- deleting something else.

-- The studio's today: the date in Accra, whatever time zone the connection uses. Every
-- rule and statement that needs "today" calls this, so the studio's time zone is
-- decided in one place.
CREATE OR REPLACE FUNCTION studio_today() RETURNS date
LANGUAGE sql STABLE AS $$
    SELECT (now() AT TIME ZONE 'Africa/Accra')::date;
$$;

CREATE TABLE member (
    member_id integer GENERATED ALWAYS AS IDENTITY,
    full_name text    NOT NULL,
    email     text    NOT NULL,
    phone     text    NOT NULL,
    CONSTRAINT member_pk PRIMARY KEY (member_id),
    CONSTRAINT member_full_name_not_blank_ck CHECK (btrim(full_name) <> ''),
    -- The desk must be able to reach a member, so a phone of only spaces is refused.
    CONSTRAINT member_phone_not_blank_ck CHECK (btrim(phone) <> ''),
    -- Lower case only, so KWAME.O@ and kwame.o@ cannot become two members.
    CONSTRAINT member_email_lower_case_ck CHECK (email = lower(email)),
    CONSTRAINT member_email_shape_ck CHECK (email LIKE '_%@_%'),
    CONSTRAINT member_email_uk UNIQUE (email)
);

CREATE TABLE staff (
    staff_id  integer GENERATED ALWAYS AS IDENTITY,
    full_name text    NOT NULL,
    role      text    NOT NULL,
    CONSTRAINT staff_pk PRIMARY KEY (staff_id),
    CONSTRAINT staff_full_name_not_blank_ck CHECK (btrim(full_name) <> ''),
    CONSTRAINT staff_role_not_blank_ck CHECK (btrim(role) <> '')
);

-- One row per note, so a new note is added beside an old one instead of overwriting it.
-- written_at and written_by_staff_id are empty only for notes imported from the old
-- export, which never recorded them.
CREATE TABLE member_note (
    note_id             integer GENERATED ALWAYS AS IDENTITY,
    member_id           integer     NOT NULL,
    note                text        NOT NULL,
    written_at          timestamptz DEFAULT now(),
    written_by_staff_id integer,
    CONSTRAINT member_note_pk PRIMARY KEY (note_id),
    CONSTRAINT member_note_not_blank_ck CHECK (btrim(note) <> ''),
    CONSTRAINT member_note_member_fk FOREIGN KEY (member_id)
        REFERENCES member (member_id) ON DELETE RESTRICT,
    CONSTRAINT member_note_written_by_fk FOREIGN KEY (written_by_staff_id)
        REFERENCES staff (staff_id) ON DELETE RESTRICT
);

CREATE INDEX member_note_member_idx ON member_note (member_id);
CREATE INDEX member_note_written_by_idx ON member_note (written_by_staff_id);

CREATE TABLE plan (
    plan_id integer GENERATED ALWAYS AS IDENTITY,
    code    text    NOT NULL,
    billing text    NOT NULL,
    CONSTRAINT plan_pk PRIMARY KEY (plan_id),
    CONSTRAINT plan_code_upper_case_ck CHECK (code = upper(code) AND btrim(code) <> ''),
    CONSTRAINT plan_code_uk UNIQUE (code),
    CONSTRAINT plan_billing_not_blank_ck CHECK (btrim(billing) <> '')
);

-- One row per price a plan has had. A price is found for a date by taking the row
-- with the latest valid_from on or before it. set_by_staff_id and set_at are empty
-- only for prices imported from the old exports, which never recorded them.
CREATE TABLE plan_price (
    plan_id         integer       NOT NULL,
    valid_from      date          NOT NULL,
    price_ghs       numeric(8, 2) NOT NULL,
    set_by_staff_id integer,
    set_at          timestamptz   DEFAULT now(),
    CONSTRAINT plan_price_pk PRIMARY KEY (plan_id, valid_from),
    CONSTRAINT plan_price_positive_ck CHECK (price_ghs > 0),
    CONSTRAINT plan_price_plan_fk FOREIGN KEY (plan_id)
        REFERENCES plan (plan_id) ON DELETE RESTRICT,
    CONSTRAINT plan_price_set_by_fk FOREIGN KEY (set_by_staff_id)
        REFERENCES staff (staff_id) ON DELETE RESTRICT
);

CREATE INDEX plan_price_set_by_idx ON plan_price (set_by_staff_id);

-- One row per period a member is on a plan, found for a date the same way as a price.
CREATE TABLE membership (
    member_id            integer     NOT NULL,
    valid_from           date        NOT NULL,
    plan_id              integer     NOT NULL,
    recorded_by_staff_id integer,
    recorded_at          timestamptz DEFAULT now(),
    CONSTRAINT membership_pk PRIMARY KEY (member_id, valid_from),
    CONSTRAINT membership_member_fk FOREIGN KEY (member_id)
        REFERENCES member (member_id) ON DELETE RESTRICT,
    CONSTRAINT membership_plan_fk FOREIGN KEY (plan_id)
        REFERENCES plan (plan_id) ON DELETE RESTRICT,
    CONSTRAINT membership_recorded_by_fk FOREIGN KEY (recorded_by_staff_id)
        REFERENCES staff (staff_id) ON DELETE RESTRICT
);

CREATE INDEX membership_plan_idx ON membership (plan_id);
CREATE INDEX membership_recorded_by_idx ON membership (recorded_by_staff_id);

CREATE TABLE trainer (
    trainer_id integer GENERATED ALWAYS AS IDENTITY,
    full_name  text    NOT NULL,
    CONSTRAINT trainer_pk PRIMARY KEY (trainer_id),
    CONSTRAINT trainer_full_name_not_blank_ck CHECK (btrim(full_name) <> '')
);

CREATE TABLE class_type (
    class_type_id    integer GENERATED ALWAYS AS IDENTITY,
    name             text    NOT NULL,
    default_capacity integer NOT NULL,
    CONSTRAINT class_type_pk PRIMARY KEY (class_type_id),
    CONSTRAINT class_type_name_not_blank_ck CHECK (btrim(name) <> ''),
    CONSTRAINT class_type_name_uk UNIQUE (name),
    CONSTRAINT class_type_default_capacity_positive_ck CHECK (default_capacity > 0)
);

-- A session keeps its own capacity, copied from its class type when it is created, so
-- that changing the usual capacity never changes the record of past sessions.
CREATE TABLE class_session (
    session_id    integer GENERATED ALWAYS AS IDENTITY,
    class_type_id integer     NOT NULL,
    trainer_id    integer     NOT NULL,
    starts_at     timestamptz NOT NULL,
    capacity      integer     NOT NULL,
    delivery_mode text        NOT NULL DEFAULT 'in_person',
    join_url      text,
    CONSTRAINT class_session_pk PRIMARY KEY (session_id),
    CONSTRAINT class_session_capacity_positive_ck CHECK (capacity > 0),
    CONSTRAINT class_session_delivery_mode_ck
        CHECK (delivery_mode IN ('in_person', 'virtual')),
    CONSTRAINT class_session_virtual_has_link_ck
        CHECK (delivery_mode <> 'virtual' OR join_url IS NOT NULL),
    CONSTRAINT class_session_link_only_when_virtual_ck
        CHECK (delivery_mode = 'virtual' OR join_url IS NULL),
    -- Nothing records how long a session lasts, so only an identical start time can be
    -- refused, not an overlap.
    CONSTRAINT class_session_trainer_start_uk UNIQUE (trainer_id, starts_at),
    CONSTRAINT class_session_class_type_fk FOREIGN KEY (class_type_id)
        REFERENCES class_type (class_type_id) ON DELETE RESTRICT,
    CONSTRAINT class_session_trainer_fk FOREIGN KEY (trainer_id)
        REFERENCES trainer (trainer_id) ON DELETE RESTRICT
);

CREATE INDEX class_session_class_type_idx ON class_session (class_type_id);

-- booked_at is filled by the database for every new booking; it is empty only for
-- bookings imported from the old export, which never recorded when they were made.
CREATE TABLE booking (
    booking_id   integer GENERATED ALWAYS AS IDENTITY,
    member_id    integer     NOT NULL,
    session_id   integer     NOT NULL,
    status       text        NOT NULL DEFAULT 'booked',
    booked_at    timestamptz DEFAULT now(),
    cancelled_at timestamptz,
    CONSTRAINT booking_pk PRIMARY KEY (booking_id),
    CONSTRAINT booking_status_ck CHECK (status IN ('booked', 'cancelled')),
    CONSTRAINT booking_cancelled_at_matches_status_ck
        CHECK ((status = 'cancelled') = (cancelled_at IS NOT NULL)),
    CONSTRAINT booking_cancelled_after_booked_ck CHECK (cancelled_at >= booked_at),
    CONSTRAINT booking_member_session_uk UNIQUE (member_id, session_id),
    CONSTRAINT booking_member_fk FOREIGN KEY (member_id)
        REFERENCES member (member_id) ON DELETE RESTRICT,
    CONSTRAINT booking_session_fk FOREIGN KEY (session_id)
        REFERENCES class_session (session_id) ON DELETE RESTRICT
);

-- The member's bookings are found through booking_member_session_uk; a session's
-- bookings need their own index.
CREATE INDEX booking_session_idx ON booking (session_id);
