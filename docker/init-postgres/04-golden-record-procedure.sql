-- =============================================================================
-- Golden Record - Main Processing Stored Procedure
-- =============================================================================
--
-- This script creates the main PL/Python stored procedure that orchestrates
-- the complete golden record generation process:
--
-- 1. Read addresses from Oracle via oracle_fdw
-- 2. Process using GoldenRecordProcessor Python class
-- 3. Write golden records and mappings to PostgreSQL tables
--
-- Prerequisites:
-- - oracle_fdw configured (03-oracle-fdw.sql)
-- - PL/Python functions created (02-plpython-functions.sql)
-- - Python module golden_record_processor.py available
-- - rapidfuzz library installed
--
-- =============================================================================

-- -----------------------------------------------------------------------------
-- Main Golden Record Processing Function
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION gr_process_golden_records(
    fuzzy_threshold integer DEFAULT 90,
    blocking_key_length integer DEFAULT 10,
    batch_size integer DEFAULT 5000
)
RETURNS TABLE(
    total_processed bigint,
    golden_records_created bigint,
    mapping_records_created bigint,
    compression_ratio numeric,
    execution_time_ms bigint,
    avg_block_size numeric
)
LANGUAGE plpython3u
AS $$
    import time
    import sys

    # Add module path
    if '/docker-entrypoint-initdb.d' not in sys.path:
        sys.path.insert(0, '/docker-entrypoint-initdb.d')

    from golden_record_processor import GoldenRecordProcessor

    # Track execution time
    start_time = time.time()

    # Log start
    plpy.notice(f'Starting golden record processing...')
    plpy.notice(f'Parameters: fuzzy_threshold={fuzzy_threshold}, blocking_key_length={blocking_key_length}')

    # ==========================================================================
    # STEP 1: Read data from Oracle via FDW
    # ==========================================================================
    plpy.notice('STEP 1/5: Reading addresses from Oracle...')

    read_start = time.time()

    # Read all rows from foreign table
    query = """
        SELECT
            codigo,
            codped,
            COALESCE(norm_direccion, '') as norm_direccion,
            cpo,
            codpai,
            codloc
        FROM ora_addresses
        ORDER BY codigo
    """

    try:
        rows = plpy.execute(query)
        total_rows = len(rows)
    except Exception as e:
        plpy.error(f'Failed to read from Oracle: {str(e)}')
        return []

    read_time = time.time() - read_start
    plpy.notice(f'  ✓ Read {total_rows:,} rows in {read_time:.2f}s')

    # Convert to list of dicts for processing
    rows_data = [
        {
            'codigo': row['codigo'],
            'codped': row['codped'],
            'norm_direccion': row['norm_direccion'],
            'cpo': row['cpo'],
            'codpai': row['codpai'],
            'codloc': row['codloc']
        }
        for row in rows
    ]

    # ==========================================================================
    # STEP 2: Process with GoldenRecordProcessor
    # ==========================================================================
    plpy.notice('STEP 2/5: Processing addresses (normalize, block, cluster)...')

    process_start = time.time()

    # Create processor instance
    processor = GoldenRecordProcessor(
        fuzzy_threshold=fuzzy_threshold,
        blocking_key_length=blocking_key_length
    )

    # Process all rows
    try:
        golden_records, mapping_records = processor.process(rows_data)
    except Exception as e:
        plpy.error(f'Processing failed: {str(e)}')
        return []

    process_time = time.time() - process_start
    plpy.notice(f'  ✓ Created {len(golden_records):,} golden records in {process_time:.2f}s')

    # Calculate statistics
    num_golden = len(golden_records)
    num_mappings = len(mapping_records)
    compression_ratio = total_rows / num_golden if num_golden > 0 else 0
    avg_cluster_size = num_mappings / num_golden if num_golden > 0 else 0

    plpy.notice(f'  ✓ Compression ratio: {compression_ratio:.2f}:1')
    plpy.notice(f'  ✓ Average cluster size: {avg_cluster_size:.2f}')

    # ==========================================================================
    # STEP 3: Clear existing data
    # ==========================================================================
    plpy.notice('STEP 3/5: Clearing existing golden record tables...')

    clear_start = time.time()

    try:
        plpy.execute("TRUNCATE TABLE golden_address RESTART IDENTITY CASCADE")
    except Exception as e:
        plpy.error(f'Failed to truncate tables: {str(e)}')
        return []

    clear_time = time.time() - clear_start
    plpy.notice(f'  ✓ Tables cleared in {clear_time:.2f}s')

    # ==========================================================================
    # STEP 4: Insert golden records (batch insert)
    # ==========================================================================
    plpy.notice(f'STEP 4/5: Inserting {num_golden:,} golden records (batch size: {batch_size})...')

    insert_gr_start = time.time()

    # Prepare insert statement
    insert_gr_plan = plpy.prepare(
        """
        INSERT INTO golden_address
            (golden_id, canonical_address, cpo, codpai, codloc)
        VALUES ($1, $2, $3, $4, $5)
        """,
        ["int", "text", "text", "int", "int"]
    )

    # Insert in batches
    for i, gr in enumerate(golden_records):
        try:
            insert_gr_plan.execute([
                gr['golden_id'],
                gr['canonical_address'],
                gr['cpo'],
                gr['codpai'],
                gr['codloc']
            ])
        except Exception as e:
            plpy.warning(f'Failed to insert golden record {gr["golden_id"]}: {str(e)}')

        # Progress indicator
        if (i + 1) % batch_size == 0:
            plpy.notice(f'  ... {i + 1:,} / {num_golden:,} golden records inserted')

    insert_gr_time = time.time() - insert_gr_start
    plpy.notice(f'  ✓ Golden records inserted in {insert_gr_time:.2f}s')

    # ==========================================================================
    # STEP 5: Insert mapping records (batch insert)
    # ==========================================================================
    plpy.notice(f'STEP 5/5: Inserting {num_mappings:,} mapping records (batch size: {batch_size})...')

    insert_map_start = time.time()

    # Prepare insert statement
    insert_map_plan = plpy.prepare(
        """
        INSERT INTO golden_address_map
            (golden_id, codigo, codped, original_address, normalized_address)
        VALUES ($1, $2, $3, $4, $5)
        """,
        ["int", "int", "int", "text", "text"]
    )

    # Insert in batches
    for i, mr in enumerate(mapping_records):
        try:
            insert_map_plan.execute([
                mr['golden_id'],
                mr['codigo'],
                mr['codped'],
                mr['original_address'],
                mr['normalized_address']
            ])
        except Exception as e:
            plpy.warning(f'Failed to insert mapping for codigo {mr["codigo"]}: {str(e)}')

        # Progress indicator
        if (i + 1) % batch_size == 0:
            plpy.notice(f'  ... {i + 1:,} / {num_mappings:,} mappings inserted')

    insert_map_time = time.time() - insert_map_start
    plpy.notice(f'  ✓ Mapping records inserted in {insert_map_time:.2f}s')

    # ==========================================================================
    # Summary
    # ==========================================================================
    total_time = time.time() - start_time
    execution_time_ms = int(total_time * 1000)

    plpy.notice('')
    plpy.notice('=' * 70)
    plpy.notice('Golden Record Processing Complete')
    plpy.notice('=' * 70)
    plpy.notice(f'Total rows processed:     {total_rows:,}')
    plpy.notice(f'Golden records created:   {num_golden:,}')
    plpy.notice(f'Mapping records created:  {num_mappings:,}')
    plpy.notice(f'Compression ratio:        {compression_ratio:.2f}:1')
    plpy.notice(f'Average cluster size:     {avg_cluster_size:.2f}')
    plpy.notice(f'')
    plpy.notice(f'Execution time breakdown:')
    plpy.notice(f'  Read from Oracle:       {read_time:.2f}s ({read_time/total_time*100:.1f}%)')
    plpy.notice(f'  Processing:             {process_time:.2f}s ({process_time/total_time*100:.1f}%)')
    plpy.notice(f'  Insert golden records:  {insert_gr_time:.2f}s ({insert_gr_time/total_time*100:.1f}%)')
    plpy.notice(f'  Insert mappings:        {insert_map_time:.2f}s ({insert_map_time/total_time*100:.1f}%)')
    plpy.notice(f'  Total time:             {total_time:.2f}s')
    plpy.notice('=' * 70)

    # Return summary as result set
    return [(
        total_rows,
        num_golden,
        num_mappings,
        round(compression_ratio, 2),
        execution_time_ms,
        round(avg_cluster_size, 2)
    )]
$$;

COMMENT ON FUNCTION gr_process_golden_records(integer, integer, integer) IS
'Main golden record processing: reads from Oracle, processes addresses, writes to PostgreSQL';

\echo '✓ Function gr_process_golden_records() created'

-- -----------------------------------------------------------------------------
-- Convenience Wrapper with Default Parameters
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION gr_process_golden_records()
RETURNS TABLE(
    total_processed bigint,
    golden_records_created bigint,
    mapping_records_created bigint,
    compression_ratio numeric,
    execution_time_ms bigint,
    avg_block_size numeric
)
LANGUAGE sql
AS $$
    SELECT * FROM gr_process_golden_records(90, 10, 5000);
$$;

COMMENT ON FUNCTION gr_process_golden_records() IS
'Process golden records with default parameters (threshold=90, key_length=10, batch=5000)';

\echo '✓ Convenience wrapper gr_process_golden_records() created'

-- -----------------------------------------------------------------------------
-- Helper: Process with Custom Threshold
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION gr_process_with_threshold(threshold integer)
RETURNS TABLE(
    total_processed bigint,
    golden_records_created bigint,
    mapping_records_created bigint,
    compression_ratio numeric,
    execution_time_ms bigint,
    avg_block_size numeric
)
LANGUAGE sql
AS $$
    SELECT * FROM gr_process_golden_records(threshold, 10, 5000);
$$;

COMMENT ON FUNCTION gr_process_with_threshold(integer) IS
'Process golden records with custom fuzzy threshold (default key_length=10, batch=5000)';

\echo '✓ Helper function gr_process_with_threshold() created'

-- -----------------------------------------------------------------------------
-- Helper: Get Processing Statistics
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION gr_get_statistics()
RETURNS TABLE(
    metric text,
    value bigint,
    description text
)
LANGUAGE sql
AS $$
    SELECT 'Total Addresses'::text,
           COUNT(*)::bigint,
           'Total address records in mapping table'::text
    FROM golden_address_map

    UNION ALL

    SELECT 'Golden Records'::text,
           COUNT(*)::bigint,
           'Unique golden records created'::text
    FROM golden_address

    UNION ALL

    SELECT 'Avg Duplicates per Golden'::text,
           (SELECT ROUND(AVG(dup_count))::bigint
            FROM (SELECT COUNT(*) as dup_count
                  FROM golden_address_map
                  GROUP BY golden_id) sub),
           'Average number of source addresses per golden record'::text

    UNION ALL

    SELECT 'Max Duplicates'::text,
           MAX(dup_count)::bigint,
           'Maximum duplicates found for a single golden record'::text
    FROM (SELECT COUNT(*) as dup_count
          FROM golden_address_map
          GROUP BY golden_id) sub

    UNION ALL

    SELECT 'Unique Addresses'::text,
           COUNT(DISTINCT codigo)::bigint,
           'Unique source address identifiers'::text
    FROM golden_address_map;
$$;

COMMENT ON FUNCTION gr_get_statistics() IS
'Get summary statistics about processed golden records';

\echo '✓ Function gr_get_statistics() created'

-- -----------------------------------------------------------------------------
-- Summary
-- -----------------------------------------------------------------------------
\echo ''
\echo '========================================================================='
\echo 'Golden Record Processing Functions Created'
\echo '========================================================================='
\echo ''
\echo 'Main Functions:'
\echo '  gr_process_golden_records([threshold, key_length, batch_size])'
\echo '  gr_process_golden_records()                  - Use defaults'
\echo '  gr_process_with_threshold(threshold)         - Custom threshold only'
\echo ''
\echo 'Statistics:'
\echo '  gr_get_statistics()                          - Summary statistics'
\echo ''
\echo 'Example Usage:'
\echo '  -- Process with defaults (threshold=90)'
\echo '  SELECT * FROM gr_process_golden_records();'
\echo ''
\echo '  -- Process with custom threshold'
\echo '  SELECT * FROM gr_process_with_threshold(85);'
\echo ''
\echo '  -- Process with full control'
\echo '  SELECT * FROM gr_process_golden_records(90, 10, 5000);'
\echo ''
\echo '  -- Get statistics after processing'
\echo '  SELECT * FROM gr_get_statistics();'
\echo ''
\echo '========================================================================='
