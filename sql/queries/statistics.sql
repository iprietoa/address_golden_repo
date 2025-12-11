-- =============================================================================
-- Golden Record Statistics Query
-- =============================================================================
--
-- Returns comprehensive statistics about golden records and compression ratio
--
-- Usage:
--   psql -U postgres -d golden_record -f sql/queries/statistics.sql
--
-- Or within psql:
--   \i sql/queries/statistics.sql
--
-- =============================================================================

SELECT COUNT(DISTINCT golden_id) as golden_records,
       COUNT(*) as total_mappings,
       ROUND(COUNT(*) / COUNT(DISTINCT golden_id)::numeric, 2) as compression_ratio,
       MIN(created_at) as first_record,
       MAX(created_at) as last_record
FROM GOLDEN_ADDRESS_MAP;
