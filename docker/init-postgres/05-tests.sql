-- =============================================================================
-- Golden Record - Integration Tests
-- =============================================================================
--
-- This script provides comprehensive tests for the PL/Python golden record
-- processing system.
--
-- Tests cover:
-- 1. Individual function tests (normalize, blocking, fuzzy)
-- 2. oracle_fdw connection tests
-- 3. End-to-end processing tests with sample data
-- 4. Performance benchmarks
--
-- Run all tests: SELECT * FROM gr_run_all_tests();
--
-- =============================================================================

\echo ''
\echo '========================================================================='
\echo 'Running Golden Record Integration Tests'
\echo '========================================================================='
\echo ''

-- -----------------------------------------------------------------------------
-- Test 1: PL/Python Extension and Module Availability
-- -----------------------------------------------------------------------------
\echo 'Test 1: Checking PL/Python extension and Python modules...'

DO $$
BEGIN
    -- Check plpython3u extension
    IF EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'plpython3u') THEN
        RAISE NOTICE '  ✓ plpython3u extension installed';
    ELSE
        RAISE WARNING '  ✗ plpython3u extension NOT found';
    END IF;

    -- Check oracle_fdw extension
    IF EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'oracle_fdw') THEN
        RAISE NOTICE '  ✓ oracle_fdw extension installed';
    ELSE
        RAISE WARNING '  ✗ oracle_fdw extension NOT found';
    END IF;
END $$;

-- Test Python module import
DO $$
LANGUAGE plpython3u
AS $plpy$
    try:
        import sys
        if '/docker-entrypoint-initdb.d' not in sys.path:
            sys.path.insert(0, '/docker-entrypoint-initdb.d')

        from golden_record_processor import GoldenRecordProcessor
        import rapidfuzz

        plpy.notice('  ✓ golden_record_processor module imported successfully')
        plpy.notice(f'  ✓ rapidfuzz version: {rapidfuzz.__version__}')

        # Test instantiation
        processor = GoldenRecordProcessor()
        plpy.notice('  ✓ GoldenRecordProcessor instantiated successfully')

    except ImportError as e:
        plpy.error(f'  ✗ Failed to import module: {str(e)}')
$plpy$;

\echo ''

-- -----------------------------------------------------------------------------
-- Test 2: Individual Function Tests
-- -----------------------------------------------------------------------------
\echo 'Test 2: Testing individual PL/Python functions...'

-- Run normalization tests
\echo '  2.1: Normalization tests...'
SELECT
    CASE WHEN COUNT(*) FILTER (WHERE NOT passed) = 0
         THEN '    ✓ All normalization tests passed'
         ELSE '    ✗ ' || COUNT(*) FILTER (WHERE NOT passed) || ' normalization test(s) failed'
    END as result
FROM gr_test_normalization();

-- Run blocking key tests
\echo '  2.2: Blocking key tests...'
SELECT
    CASE WHEN COUNT(*) FILTER (WHERE NOT passed) = 0
         THEN '    ✓ All blocking key tests passed'
         ELSE '    ✗ ' || COUNT(*) FILTER (WHERE NOT passed) || ' blocking test(s) failed'
    END as result
FROM gr_test_blocking();

-- Run fuzzy matching tests
\echo '  2.3: Fuzzy matching tests...'
SELECT
    CASE WHEN COUNT(*) FILTER (WHERE NOT passed) = 0
         THEN '    ✓ All fuzzy matching tests passed'
         ELSE '    ✗ ' || COUNT(*) FILTER (WHERE NOT passed) || ' fuzzy test(s) failed'
    END as result
FROM gr_test_fuzzy();

\echo ''

-- -----------------------------------------------------------------------------
-- Test 3: Oracle FDW Connection Test
-- -----------------------------------------------------------------------------
\echo 'Test 3: Testing oracle_fdw connection...'

DO $$
DECLARE
    test_count INTEGER;
    test_success BOOLEAN;
    error_msg TEXT;
BEGIN
    -- Test foreign table access
    BEGIN
        SELECT COUNT(*) INTO test_count FROM ora_addresses LIMIT 1;
        test_success := TRUE;
        RAISE NOTICE '  ✓ oracle_fdw connection successful';
        RAISE NOTICE '    Can query foreign table ora_addresses';
    EXCEPTION
        WHEN OTHERS THEN
            test_success := FALSE;
            error_msg := SQLERRM;
            RAISE WARNING '  ✗ oracle_fdw connection failed: %', error_msg;
            RAISE WARNING '    Ensure Oracle container is running';
    END;

    -- Get connection status
    IF test_success THEN
        SELECT COUNT(*) INTO test_count FROM ora_addresses;
        RAISE NOTICE '    Total rows available: %', test_count;
    END IF;
END $$;

\echo ''

-- -----------------------------------------------------------------------------
-- Test 4: Sample Data Processing Test
-- -----------------------------------------------------------------------------
\echo 'Test 4: Testing golden record processing with sample data...'

-- Create temp table with test data
CREATE TEMPORARY TABLE test_addresses (
    codigo INTEGER PRIMARY KEY,
    codped INTEGER,
    norm_direccion VARCHAR(200),
    cpo VARCHAR(10),
    codpai INTEGER,
    codloc INTEGER
);

-- Insert test data with known duplicates
INSERT INTO test_addresses VALUES
    (1, 100, 'Calle Mayor 25', '28001', 724, 1),
    (2, 101, 'C/ Mayor, 25', '28001', 724, 1),
    (3, 102, 'CALLE MAYOR #25', '28001', 724, 1),
    (4, 103, 'Plaza España 1', '28013', 724, 1),
    (5, 104, 'Pza. de España, 1', '28013', 724, 1),
    (6, 105, 'Avenida Libertad 123', '28045', 724, 1),
    (7, 106, 'Av. Libertad 123', '28045', 724, 1),
    (8, 107, 'Avda. de la Libertad, 123', '28045', 724, 1);

\echo '  Inserted 8 test addresses (expecting 3 golden records)...'

-- Test processing logic with sample data
DO $$
LANGUAGE plpython3u
AS $plpy$
    import sys
    if '/docker-entrypoint-initdb.d' not in sys.path:
        sys.path.insert(0, '/docker-entrypoint-initdb.d')

    from golden_record_processor import GoldenRecordProcessor

    # Read test data
    rows = plpy.execute("SELECT * FROM test_addresses ORDER BY codigo")

    # Convert to list of dicts
    rows_data = [dict(row) for row in rows]

    # Process
    processor = GoldenRecordProcessor(fuzzy_threshold=90, blocking_key_length=10)
    golden_records, mapping_records = processor.process(rows_data)

    # Validate results
    total_input = len(rows_data)
    total_golden = len(golden_records)
    total_mappings = len(mapping_records)

    plpy.notice(f'  Results:')
    plpy.notice(f'    Input addresses:      {total_input}')
    plpy.notice(f'    Golden records:       {total_golden}')
    plpy.notice(f'    Mapping records:      {total_mappings}')
    plpy.notice(f'    Compression ratio:    {total_input/total_golden:.2f}:1')

    # Expected: 3 golden records (Calle Mayor, Plaza España, Av. Libertad)
    if total_golden == 3:
        plpy.notice('  ✓ Sample data test passed (3 golden records as expected)')
    else:
        plpy.warning(f'  ✗ Sample data test failed (expected 3 golden records, got {total_golden})')

    # Show golden records
    plpy.notice('  Golden records created:')
    for gr in golden_records:
        plpy.notice(f'    {gr["golden_id"]}: {gr["canonical_address"]}')
$plpy$;

-- Cleanup
DROP TABLE test_addresses;

\echo ''

-- -----------------------------------------------------------------------------
-- Test 5: Performance Benchmark (if Oracle data available)
-- -----------------------------------------------------------------------------
\echo 'Test 5: Performance benchmark (reading from oracle_fdw)...'

DO $$
DECLARE
    oracle_row_count BIGINT;
    sample_size INTEGER := 1000;  -- Test with first 1000 rows
    start_time TIMESTAMP;
    end_time TIMESTAMP;
    duration INTERVAL;
BEGIN
    -- Check if Oracle has data
    BEGIN
        SELECT COUNT(*) INTO oracle_row_count FROM ora_addresses;

        IF oracle_row_count = 0 THEN
            RAISE NOTICE '  ⚠ No data in Oracle - skipping performance test';
        ELSIF oracle_row_count < sample_size THEN
            RAISE NOTICE '  ⚠ Oracle has % rows (< % sample) - using all rows', oracle_row_count, sample_size;
            sample_size := oracle_row_count::INTEGER;
        ELSE
            RAISE NOTICE '  ✓ Oracle has % rows - testing with first % rows', oracle_row_count, sample_size;
        END IF;

        -- Benchmark read performance
        start_time := clock_timestamp();
        PERFORM COUNT(*) FROM (SELECT * FROM ora_addresses LIMIT sample_size) sub;
        end_time := clock_timestamp();
        duration := end_time - start_time;

        RAISE NOTICE '    Read % rows in: %', sample_size, duration;
        RAISE NOTICE '    Estimated time for %: % seconds',
            oracle_row_count,
            EXTRACT(EPOCH FROM duration) * (oracle_row_count::NUMERIC / sample_size);

    EXCEPTION
        WHEN OTHERS THEN
            RAISE NOTICE '  ⚠ Could not access Oracle data: %', SQLERRM;
    END;
END $$;

\echo ''

-- -----------------------------------------------------------------------------
-- Test 6: Integration Test Summary
-- -----------------------------------------------------------------------------
\echo 'Test 6: Integration test summary...'

-- Run all function tests and show summary
SELECT
    category,
    total_tests,
    passed_tests,
    failed_tests,
    success_rate || '%' as success_rate
FROM gr_run_all_tests();

\echo ''

-- -----------------------------------------------------------------------------
-- Final Summary
-- -----------------------------------------------------------------------------
\echo '========================================================================='
\echo 'Integration Tests Complete'
\echo '========================================================================='
\echo ''
\echo 'Next Steps:'
\echo '  1. Verify all tests passed (look for ✓ marks above)'
\echo '  2. If Oracle connection failed, ensure Oracle container is running'
\echo '  3. Run full processing: SELECT * FROM gr_process_golden_records();'
\echo ''
\echo 'Manual Tests:'
\echo '  -- Test normalization'
\echo '  SELECT gr_normalize(''C/ Mayor #25'');'
\echo ''
\echo '  -- Test blocking key'
\echo '  SELECT gr_blocking_key(''calle mayor 25'');'
\echo ''
\echo '  -- Test fuzzy score'
\echo '  SELECT gr_fuzzy_score(''calle mayor 25'', ''c mayor 25'');'
\echo ''
\echo '  -- Check oracle_fdw connection'
\echo '  SELECT * FROM fdw_connection_status();'
\echo ''
\echo '  -- Preview Oracle data'
\echo '  SELECT * FROM ora_addresses LIMIT 10;'
\echo ''
\echo '========================================================================='
\echo ''
