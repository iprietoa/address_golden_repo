-- =============================================================================
-- Top Addresses with Most Duplicates
-- =============================================================================
--
-- Returns the top 10 golden record addresses with the highest number of
-- duplicate source addresses
--
-- Usage:
--   psql -U postgres -d golden_record -f sql/queries/top-duplicates.sql
--
-- Or within psql:
--   \i sql/queries/top-duplicates.sql
--
-- =============================================================================

SELECT
    ga.canonical_address,
    COUNT(*) as num_sources,
    STRING_AGG(DISTINCT SUBSTRING(gam.original_address, 1, 50), ' | ' ORDER BY SUBSTRING(gam.original_address, 1, 50)) as sample_sources
FROM GOLDEN_ADDRESS ga
JOIN GOLDEN_ADDRESS_MAP gam ON ga.golden_id = gam.golden_id
GROUP BY ga.golden_id, ga.canonical_address
ORDER BY num_sources DESC
LIMIT 10;
