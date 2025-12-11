-- =============================================================================
-- Golden Record Quality Metrics
-- =============================================================================
--
-- Returns quality metrics including:
-- - Percentage of empty normalized addresses
-- - Average cluster size
-- - Distribution of cluster sizes
--
-- Usage:
--   psql -U postgres -d golden_record -f sql/queries/quality-metrics.sql
--
-- Or within psql:
--   \i sql/queries/quality-metrics.sql
--
-- =============================================================================

-- Empty normalized addresses
SELECT
    'empty_normalized_pct' as metric_name,
    ROUND(100.0 * COUNT(*) FILTER (WHERE normalized_address = '') / COUNT(*), 2) as metric_value,
    'Lower is better' as interpretation
FROM GOLDEN_ADDRESS_MAP

UNION ALL

-- Average cluster size
SELECT
    'avg_cluster_size' as metric_name,
    ROUND(AVG(cluster_size), 2) as metric_value,
    'Typical: 2-5' as interpretation
FROM (SELECT COUNT(*) as cluster_size FROM GOLDEN_ADDRESS_MAP GROUP BY golden_id) sub

UNION ALL

-- Median cluster size
SELECT
    'median_cluster_size' as metric_name,
    PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY cluster_size) as metric_value,
    'Middle value' as interpretation
FROM (SELECT COUNT(*) as cluster_size FROM GOLDEN_ADDRESS_MAP GROUP BY golden_id) sub

UNION ALL

-- Max cluster size
SELECT
    'max_cluster_size' as metric_name,
    MAX(cluster_size) as metric_value,
    'Largest cluster found' as interpretation
FROM (SELECT COUNT(*) as cluster_size FROM GOLDEN_ADDRESS_MAP GROUP BY golden_id) sub;
