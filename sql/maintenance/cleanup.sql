-- =============================================================================
-- Cleanup Golden Record Tables
-- =============================================================================
--
-- Truncates all golden record tables, removing all data but keeping the schema
--
-- CAUTION: This operation cannot be undone!
--
-- Usage:
--   psql -U postgres -d golden_record -f sql/maintenance/cleanup.sql
--
-- Or within psql:
--   \i sql/maintenance/cleanup.sql
--
-- Or via run.sh:
--   ./scripts/ops/run.sh clean
--
-- =============================================================================

\echo 'Cleaning up Golden Record tables...'

-- Truncate mapping table first (has foreign key to GOLDEN_ADDRESS)
TRUNCATE TABLE GOLDEN_ADDRESS_MAP CASCADE;

-- Truncate golden address table
TRUNCATE TABLE GOLDEN_ADDRESS CASCADE;

\echo '✓ All golden record tables have been truncated'
\echo ''
\echo 'Tables are now empty and ready for new processing'
\echo 'Run: ./scripts/ops/run.sh run-plpython'
