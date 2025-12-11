-- =============================================================================
-- Reset Golden Record Tables
-- =============================================================================
--
-- Drops and recreates golden record tables from scratch
-- This is more thorough than cleanup.sql as it resets sequences and constraints
--
-- CAUTION: This operation cannot be undone!
--
-- Usage:
--   psql -U postgres -d golden_record -f sql/maintenance/reset.sql
--
-- Or within psql:
--   \i sql/maintenance/reset.sql
--
-- =============================================================================

\echo 'Resetting Golden Record tables...'
\echo ''

-- Drop tables if they exist (CASCADE to drop dependent objects)
DROP TABLE IF EXISTS GOLDEN_ADDRESS_MAP CASCADE;
DROP TABLE IF EXISTS GOLDEN_ADDRESS CASCADE;

\echo '✓ Old tables dropped'
\echo ''

-- Recreate GOLDEN_ADDRESS table
CREATE TABLE GOLDEN_ADDRESS (
    golden_id SERIAL PRIMARY KEY,
    canonical_address VARCHAR(200) NOT NULL,
    cpo VARCHAR(10),
    codpai INTEGER,
    codloc INTEGER,
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);

\echo '✓ GOLDEN_ADDRESS table created'

-- Recreate GOLDEN_ADDRESS_MAP table
CREATE TABLE GOLDEN_ADDRESS_MAP (
    map_id SERIAL PRIMARY KEY,
    golden_id INTEGER NOT NULL,
    codigo INTEGER NOT NULL,
    original_address VARCHAR(200),
    normalized_address VARCHAR(200),
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (golden_id) REFERENCES GOLDEN_ADDRESS(golden_id) ON DELETE CASCADE,
    UNIQUE(codigo)
);

\echo '✓ GOLDEN_ADDRESS_MAP table created'

-- Create indexes for performance
CREATE INDEX idx_gam_golden_id ON GOLDEN_ADDRESS_MAP(golden_id);
CREATE INDEX idx_gam_codigo ON GOLDEN_ADDRESS_MAP(codigo);

\echo '✓ Indexes created'
\echo ''
\echo '========================================================================='
\echo 'Golden Record tables have been reset successfully'
\echo '========================================================================='
\echo ''
\echo 'Tables are now empty with fresh schema'
\echo 'Run: ./scripts/ops/run.sh run-plpython'
