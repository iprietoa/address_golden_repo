-- =============================================================================
-- Golden Record - PL/Python Wrapper Functions
-- =============================================================================
--
-- This script creates PL/Python wrapper functions that expose individual
-- methods from the GoldenRecordProcessor Python class.
--
-- These functions can be used independently in SQL queries for debugging
-- or ad-hoc analysis.
--
-- Prerequisites:
-- - PL/Python3u extension (untrusted, allows system library imports)
-- - Python module golden_record_processor.py in /docker-entrypoint-initdb.d
-- - rapidfuzz Python library installed
--
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. Enable PL/Python Extension
-- -----------------------------------------------------------------------------
CREATE EXTENSION IF NOT EXISTS plpython3u;

\echo '✓ plpython3u extension enabled'

-- -----------------------------------------------------------------------------
-- 2. Address Normalization Function
-- -----------------------------------------------------------------------------
-- Normalizes an address string for comparison
-- Removes accents, converts to lowercase, removes special chars, standardizes abbreviations
CREATE OR REPLACE FUNCTION gr_normalize(address text)
RETURNS text
LANGUAGE plpython3u
IMMUTABLE STRICT
AS $$
    import sys
    # Add init script directory to Python path
    if '/docker-entrypoint-initdb.d' not in sys.path:
        sys.path.insert(0, '/docker-entrypoint-initdb.d')

    from golden_record_processor import GoldenRecordProcessor

    # Create processor instance with default parameters
    processor = GoldenRecordProcessor()

    # Normalize and return
    return processor.normalize(address)
$$;

COMMENT ON FUNCTION gr_normalize(text) IS
'Normalize address for comparison: remove accents, lowercase, remove special chars, standardize abbreviations';

\echo '✓ Function gr_normalize() created'

-- -----------------------------------------------------------------------------
-- 3. Blocking Key Generation Function
-- -----------------------------------------------------------------------------
-- Generates a blocking key for an address to reduce comparison space
-- Combines first N characters of street name with first number found
CREATE OR REPLACE FUNCTION gr_blocking_key(address text, key_length int DEFAULT 10)
RETURNS text
LANGUAGE plpython3u
IMMUTABLE STRICT
AS $$
    import sys
    if '/docker-entrypoint-initdb.d' not in sys.path:
        sys.path.insert(0, '/docker-entrypoint-initdb.d')

    from golden_record_processor import GoldenRecordProcessor

    # Create processor with specified blocking key length
    processor = GoldenRecordProcessor(blocking_key_length=key_length)

    # Generate and return blocking key
    return processor.blocking_key(address)
$$;

COMMENT ON FUNCTION gr_blocking_key(text, int) IS
'Generate blocking key for address: {first_N_chars}_{first_number}';

\echo '✓ Function gr_blocking_key() created'

-- -----------------------------------------------------------------------------
-- 4. Fuzzy Similarity Score Function
-- -----------------------------------------------------------------------------
-- Calculates fuzzy similarity score between two addresses (0-100)
-- Uses rapidfuzz token_sort_ratio algorithm
CREATE OR REPLACE FUNCTION gr_fuzzy_score(address1 text, address2 text)
RETURNS integer
LANGUAGE plpython3u
IMMUTABLE STRICT
AS $$
    import sys
    if '/docker-entrypoint-initdb.d' not in sys.path:
        sys.path.insert(0, '/docker-entrypoint-initdb.d')

    from golden_record_processor import GoldenRecordProcessor

    processor = GoldenRecordProcessor()

    # Calculate and return fuzzy score
    return processor.fuzzy_score(address1, address2)
$$;

COMMENT ON FUNCTION gr_fuzzy_score(text, text) IS
'Calculate fuzzy similarity score between two addresses (0-100) using rapidfuzz';

\echo '✓ Function gr_fuzzy_score() created'

-- -----------------------------------------------------------------------------
-- 5. Helper: Normalize Column (Table Function)
-- -----------------------------------------------------------------------------
-- Batch normalize addresses from a table
-- Useful for ad-hoc analysis without processing full golden record pipeline
CREATE OR REPLACE FUNCTION gr_normalize_table(
    input_table regclass,
    address_column text,
    output_table text DEFAULT NULL
)
RETURNS TABLE(
    original_address text,
    normalized_address text
)
LANGUAGE plpgsql
AS $$
BEGIN
    RETURN QUERY EXECUTE format(
        'SELECT %I::text as original_address, gr_normalize(%I::text) as normalized_address FROM %s',
        address_column,
        address_column,
        input_table
    );
END;
$$;

COMMENT ON FUNCTION gr_normalize_table(regclass, text, text) IS
'Batch normalize addresses from a table for analysis';

\echo '✓ Function gr_normalize_table() created'

-- -----------------------------------------------------------------------------
-- 6. Test and Validation Functions
-- -----------------------------------------------------------------------------

-- Test basic normalization
CREATE OR REPLACE FUNCTION gr_test_normalization()
RETURNS TABLE(
    test_case text,
    input text,
    output text,
    passed boolean
)
LANGUAGE plpgsql
AS $$
BEGIN
    RETURN QUERY
    SELECT
        'Spanish abbreviation'::text,
        'C/ Mayor #25'::text,
        gr_normalize('C/ Mayor #25'),
        gr_normalize('C/ Mayor #25') = 'calle mayor 25'
    UNION ALL
    SELECT
        'Accent removal'::text,
        'José María López'::text,
        gr_normalize('José María López'),
        gr_normalize('José María López') = 'jose maria lopez'
    UNION ALL
    SELECT
        'Portuguese address'::text,
        'R. do Comércio'::text,
        gr_normalize('R. do Comércio'),
        gr_normalize('R. do Comércio') = 'rua do comercio'
    UNION ALL
    SELECT
        'Empty string'::text,
        ''::text,
        gr_normalize(''),
        gr_normalize('') = ''
    UNION ALL
    SELECT
        'NULL handling'::text,
        NULL::text,
        gr_normalize(NULL),
        gr_normalize(NULL) IS NULL;
END;
$$;

COMMENT ON FUNCTION gr_test_normalization() IS
'Run normalization tests with known inputs and expected outputs';

\echo '✓ Function gr_test_normalization() created'

-- Test blocking key generation
CREATE OR REPLACE FUNCTION gr_test_blocking()
RETURNS TABLE(
    test_case text,
    input text,
    output text,
    passed boolean
)
LANGUAGE plpgsql
AS $$
BEGIN
    RETURN QUERY
    SELECT
        'With number'::text,
        'calle mayor 25'::text,
        gr_blocking_key('calle mayor 25'),
        gr_blocking_key('calle mayor 25') LIKE '%_25'
    UNION ALL
    SELECT
        'Without number'::text,
        'plaza espana'::text,
        gr_blocking_key('plaza espana'),
        gr_blocking_key('plaza espana') = 'plaza espa'
    UNION ALL
    SELECT
        'Multiple numbers'::text,
        'avenida 5 de mayo 123'::text,
        gr_blocking_key('avenida 5 de mayo 123'),
        gr_blocking_key('avenida 5 de mayo 123') LIKE '%_5';
END;
$$;

COMMENT ON FUNCTION gr_test_blocking() IS
'Run blocking key tests with known inputs';

\echo '✓ Function gr_test_blocking() created'

-- Test fuzzy matching
CREATE OR REPLACE FUNCTION gr_test_fuzzy()
RETURNS TABLE(
    test_case text,
    address1 text,
    address2 text,
    score integer,
    passed boolean
)
LANGUAGE plpgsql
AS $$
BEGIN
    RETURN QUERY
    SELECT
        'Identical addresses'::text,
        'calle mayor 25'::text,
        'calle mayor 25'::text,
        gr_fuzzy_score('calle mayor 25', 'calle mayor 25'),
        gr_fuzzy_score('calle mayor 25', 'calle mayor 25') = 100
    UNION ALL
    SELECT
        'Similar addresses'::text,
        'calle mayor 25'::text,
        'calle mayor numero 25'::text,
        gr_fuzzy_score('calle mayor 25', 'calle mayor numero 25'),
        gr_fuzzy_score('calle mayor 25', 'calle mayor numero 25') >= 85
    UNION ALL
    SELECT
        'Different addresses'::text,
        'calle mayor 25'::text,
        'avenida libertad 10'::text,
        gr_fuzzy_score('calle mayor 25', 'avenida libertad 10'),
        gr_fuzzy_score('calle mayor 25', 'avenida libertad 10') < 50;
END;
$$;

COMMENT ON FUNCTION gr_test_fuzzy() IS
'Run fuzzy matching tests with known address pairs';

\echo '✓ Function gr_test_fuzzy() created'

-- -----------------------------------------------------------------------------
-- 7. Run All Tests
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION gr_run_all_tests()
RETURNS TABLE(
    category text,
    total_tests bigint,
    passed_tests bigint,
    failed_tests bigint,
    success_rate numeric
)
LANGUAGE plpgsql
AS $$
BEGIN
    -- Normalization tests
    RETURN QUERY
    SELECT
        'Normalization'::text,
        COUNT(*)::bigint,
        COUNT(*) FILTER (WHERE passed)::bigint,
        COUNT(*) FILTER (WHERE NOT passed)::bigint,
        ROUND(100.0 * COUNT(*) FILTER (WHERE passed) / COUNT(*), 2)
    FROM gr_test_normalization();

    -- Blocking tests
    RETURN QUERY
    SELECT
        'Blocking'::text,
        COUNT(*)::bigint,
        COUNT(*) FILTER (WHERE passed)::bigint,
        COUNT(*) FILTER (WHERE NOT passed)::bigint,
        ROUND(100.0 * COUNT(*) FILTER (WHERE passed) / COUNT(*), 2)
    FROM gr_test_blocking();

    -- Fuzzy matching tests
    RETURN QUERY
    SELECT
        'Fuzzy Matching'::text,
        COUNT(*)::bigint,
        COUNT(*) FILTER (WHERE passed)::bigint,
        COUNT(*) FILTER (WHERE NOT passed)::bigint,
        ROUND(100.0 * COUNT(*) FILTER (WHERE passed) / COUNT(*), 2)
    FROM gr_test_fuzzy();
END;
$$;

COMMENT ON FUNCTION gr_run_all_tests() IS
'Run all PL/Python function tests and return summary';

\echo '✓ Function gr_run_all_tests() created'

-- -----------------------------------------------------------------------------
-- Summary
-- -----------------------------------------------------------------------------
\echo ''
\echo '========================================================================='
\echo 'PL/Python Wrapper Functions Created'
\echo '========================================================================='
\echo ''
\echo 'Core Functions:'
\echo '  gr_normalize(address)               - Normalize address string'
\echo '  gr_blocking_key(address, [length])  - Generate blocking key'
\echo '  gr_fuzzy_score(addr1, addr2)        - Calculate similarity score'
\echo ''
\echo 'Helper Functions:'
\echo '  gr_normalize_table(table, column)   - Batch normalize table data'
\echo ''
\echo 'Test Functions:'
\echo '  gr_test_normalization()             - Test normalization'
\echo '  gr_test_blocking()                  - Test blocking keys'
\echo '  gr_test_fuzzy()                     - Test fuzzy matching'
\echo '  gr_run_all_tests()                  - Run all tests'
\echo ''
\echo 'Example Usage:'
\echo '  SELECT gr_normalize(''C/ Mayor #25'');'
\echo '  SELECT gr_blocking_key(''calle mayor 25'');'
\echo '  SELECT gr_fuzzy_score(''calle mayor 25'', ''c mayor 25'');'
\echo '  SELECT * FROM gr_run_all_tests();'
\echo ''
\echo '========================================================================='
