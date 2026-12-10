-- Assertions shared by the test scripts. They live in pg_temp, the session's own
-- temporary schema, so they vanish when the session ends and never become part of
-- the studio's database.
--
-- The statements passed in are fixed text written in the test scripts, never user
-- input, which is why running them with EXECUTE is safe here.

-- Runs a statement that must fail, and checks it fails with the expected SQLSTATE and,
-- when one is given, the expected constraint name. The statement runs in its own
-- subtransaction (the BEGIN ... EXCEPTION block), so its failure does not end the
-- test's transaction.
CREATE FUNCTION pg_temp.expect_refused(
    test_name           text,
    statement           text,
    expected_state      text,
    expected_constraint text
) RETURNS text
LANGUAGE plpgsql AS $$
DECLARE
    actual_state      text;
    actual_constraint text;
BEGIN
    BEGIN
        EXECUTE statement;
    EXCEPTION WHEN OTHERS THEN
        GET STACKED DIAGNOSTICS actual_state = RETURNED_SQLSTATE,
                                actual_constraint = CONSTRAINT_NAME;
        IF actual_state <> expected_state
           OR (expected_constraint IS NOT NULL
               AND actual_constraint IS DISTINCT FROM expected_constraint) THEN
            RAISE EXCEPTION 'FAIL %: expected % %, got % %',
                test_name, expected_state, expected_constraint,
                actual_state, actual_constraint;
        END IF;
        RETURN format('PASS %s: refused with %s',
                      test_name, concat_ws(' ', actual_state, nullif(actual_constraint, '')));
    END;
    RAISE EXCEPTION 'FAIL %: the statement was accepted', test_name;
END;
$$;

-- Runs a query that returns one boolean, and checks it is true.
CREATE FUNCTION pg_temp.expect_true(
    test_name text,
    query     text
) RETURNS text
LANGUAGE plpgsql AS $$
DECLARE
    result boolean;
BEGIN
    EXECUTE query INTO result;
    IF result IS NOT TRUE THEN
        RAISE EXCEPTION 'FAIL %: expected true, got %', test_name, result;
    END IF;
    RETURN format('PASS %s', test_name);
END;
$$;

-- Runs a statement that must succeed. Its changes stay in the test's transaction.
CREATE FUNCTION pg_temp.expect_accepted(
    test_name text,
    statement text
) RETURNS text
LANGUAGE plpgsql AS $$
BEGIN
    EXECUTE statement;
    RETURN format('PASS %s: accepted', test_name);
EXCEPTION WHEN OTHERS THEN
    RAISE EXCEPTION 'FAIL %: refused with % %', test_name, SQLSTATE, SQLERRM;
END;
$$;
