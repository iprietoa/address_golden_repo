-- =============================================================================
-- Golden Record - Oracle Foreign Data Wrapper Configuration
-- =============================================================================
--
-- This script configures oracle_fdw to access Oracle database from PostgreSQL.
--
-- Prerequisites:
-- - oracle_fdw extension installed in PostgreSQL
-- - Oracle Instant Client installed
-- - Network connectivity to Oracle database
--
-- Execution: Runs automatically during PostgreSQL container initialization
--
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. Create oracle_fdw Extension
-- -----------------------------------------------------------------------------
-- Enable the oracle_fdw extension in the current database
CREATE EXTENSION IF NOT EXISTS oracle_fdw;

\echo '✓ oracle_fdw extension created'

-- -----------------------------------------------------------------------------
-- 2. Create Foreign Server
-- -----------------------------------------------------------------------------
-- Define connection to Oracle database
-- Note: Using 'oracle' hostname (Docker service name from docker-compose.yml)
-- IMPORTANT: Service name must be lowercase 'freepdb1' (Oracle Free 23c uses lowercase)
CREATE SERVER IF NOT EXISTS oracle_server
FOREIGN DATA WRAPPER oracle_fdw
OPTIONS (
    dbserver '//oracle:1521/freepdb1'  -- Oracle DSN: //hostname:port/service_name (lowercase!)
);

\echo '✓ Foreign server "oracle_server" created'

-- -----------------------------------------------------------------------------
-- 3. Create User Mapping
-- -----------------------------------------------------------------------------
-- Map PostgreSQL user to Oracle credentials
-- IMPORTANT: In production, use environment variables or secrets manager
DO $$
BEGIN
    -- Drop existing mapping if it exists
    IF EXISTS (
        SELECT 1 FROM pg_user_mappings
        WHERE srvname = 'oracle_server' AND usename = 'postgres'
    ) THEN
        DROP USER MAPPING FOR postgres SERVER oracle_server;
    END IF;

    -- Create user mapping with Oracle credentials
    EXECUTE format(
        'CREATE USER MAPPING FOR postgres SERVER oracle_server OPTIONS (user %L, password %L)',
        'SRI2SYS',  -- Oracle schema/username (application schema)
        'OraclePass123'  -- Oracle password (should come from env var in production)
    );
END $$;

\echo '✓ User mapping created for postgres → SRI2SYS@oracle'

-- -----------------------------------------------------------------------------
-- 4. Import Foreign Schema (Auto-detects Oracle data types)
-- -----------------------------------------------------------------------------
-- Import Oracle table schema automatically (safer than manual definition)
-- oracle_fdw will map Oracle NUMBER(11,0) → PostgreSQL BIGINT (correct type)
-- IMPORTANT: Importing from SRI2SYS schema (application schema, not SYSTEM)
DROP FOREIGN TABLE IF EXISTS sri_inv_bien_inmueble CASCADE;

IMPORT FOREIGN SCHEMA "SRI2SYS"
    LIMIT TO (SRI_INV_BIEN_INMUEBLE)
    FROM SERVER oracle_server
    INTO public;

\echo '✓ Foreign table "sri_inv_bien_inmueble" imported from SRI2SYS schema'

-- Create view alias for compatibility with PL/Python code
CREATE OR REPLACE VIEW ora_addresses AS
SELECT codigo, codped, norm_direccion, cpo, codpai, codloc
FROM sri_inv_bien_inmueble;

\echo '✓ View "ora_addresses" created (alias to sri_inv_bien_inmueble)'

-- -----------------------------------------------------------------------------
-- 5. Grant Permissions
-- -----------------------------------------------------------------------------
-- Grant SELECT permission on foreign table
GRANT SELECT ON ora_addresses TO postgres;

\echo '✓ Permissions granted on ora_addresses'

-- -----------------------------------------------------------------------------
-- 6. Test Connection (Optional)
-- -----------------------------------------------------------------------------
-- Verify that oracle_fdw can connect and query data
DO $$
DECLARE
    row_count INTEGER;
BEGIN
    SELECT COUNT(*) INTO row_count FROM ora_addresses LIMIT 1;
    RAISE NOTICE '✓ oracle_fdw connection test successful';
EXCEPTION
    WHEN OTHERS THEN
        RAISE WARNING '⚠ oracle_fdw connection test failed: %', SQLERRM;
        RAISE WARNING 'Ensure Oracle container is running and accessible';
END $$;

-- -----------------------------------------------------------------------------
-- 7. Create View with Additional Context (Optional)
-- -----------------------------------------------------------------------------
-- Convenience view that shows which fields will be used for golden record processing
CREATE OR REPLACE VIEW v_ora_addresses_for_golden AS
SELECT
    codigo,
    codped,
    COALESCE(norm_direccion, '') as norm_direccion,
    cpo,
    codpai,
    codloc,
    -- Additional computed fields for debugging
    LENGTH(norm_direccion) as address_length,
    CASE
        WHEN norm_direccion IS NULL THEN 'NULL'
        WHEN TRIM(norm_direccion) = '' THEN 'EMPTY'
        ELSE 'VALID'
    END as data_quality
FROM ora_addresses
ORDER BY codigo;

COMMENT ON VIEW v_ora_addresses_for_golden IS
'View of Oracle addresses with data quality indicators for golden record processing';

\echo '✓ View v_ora_addresses_for_golden created'

-- -----------------------------------------------------------------------------
-- 8. Statistics and Metadata
-- -----------------------------------------------------------------------------
-- Store metadata about the foreign table setup
CREATE TABLE IF NOT EXISTS fdw_metadata (
    id SERIAL PRIMARY KEY,
    server_name VARCHAR(100),
    foreign_table VARCHAR(100),
    setup_timestamp TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    oracle_dsn VARCHAR(200),
    notes TEXT
);

INSERT INTO fdw_metadata (server_name, foreign_table, oracle_dsn, notes)
VALUES (
    'oracle_server',
    'ora_addresses',
    '//oracle:1521/freepdb1',
    'Foreign Data Wrapper configured for Golden Record (esquema SRI2SYS, Oracle Free 23c)'
)
ON CONFLICT DO NOTHING;

\echo '✓ FDW metadata recorded'

-- -----------------------------------------------------------------------------
-- 9. Helper Functions for FDW Management
-- -----------------------------------------------------------------------------

-- Function to check FDW connection status
CREATE OR REPLACE FUNCTION fdw_connection_status()
RETURNS TABLE(
    server_name TEXT,
    foreign_table TEXT,
    can_connect BOOLEAN,
    row_count BIGINT,
    error_message TEXT
)
LANGUAGE plpgsql
AS $$
BEGIN
    RETURN QUERY
    SELECT
        'oracle_server'::TEXT,
        'ora_addresses'::TEXT,
        TRUE,
        (SELECT COUNT(*) FROM ora_addresses)::BIGINT,
        NULL::TEXT;
EXCEPTION
    WHEN OTHERS THEN
        RETURN QUERY
        SELECT
            'oracle_server'::TEXT,
            'ora_addresses'::TEXT,
            FALSE,
            NULL::BIGINT,
            SQLERRM::TEXT;
END;
$$;

COMMENT ON FUNCTION fdw_connection_status() IS
'Check if oracle_fdw connection is working and return row count';

\echo '✓ Helper function fdw_connection_status() created'

-- -----------------------------------------------------------------------------
-- Summary
-- -----------------------------------------------------------------------------
\echo ''
\echo '========================================================================='
\echo 'Oracle Foreign Data Wrapper Configuration Complete'
\echo '========================================================================='
\echo ''
\echo 'Foreign Server:  oracle_server → //oracle:1521/freepdb1'
\echo 'Foreign Table:   ora_addresses → SRI2SYS.SRI_INV_BIEN_INMUEBLE'
\echo 'View:            v_ora_addresses_for_golden'
\echo ''
\echo 'IMPORTANT: Using schema SRI2SYS (application schema, not SYSTEM)'
\echo 'IMPORTANT: Using lowercase "freepdb1" for Oracle Free 23c compatibility'
\echo ''
\echo 'Test connection: SELECT * FROM fdw_connection_status();'
\echo 'Sample query:    SELECT COUNT(*) FROM ora_addresses;'
\echo 'Data preview:    SELECT * FROM v_ora_addresses_for_golden LIMIT 10;'
\echo ''
\echo '========================================================================='
