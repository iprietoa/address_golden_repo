# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

Address deduplication system using fuzzy matching to create golden records. **Two implementations available:**

1. **PL/Python (Recommended)** - Processing inside PostgreSQL using PL/Python stored procedures with oracle_fdw
2. **Python External** - Legacy implementation with external Python script

Handles 800K+ records with 6:1 compression ratio (~60 seconds execution time).

## Quick Commands

### Docker Environment (via wrapper)

```bash
# Setup (first time only)
./scripts/ops/run.sh start          # Start containers (wait 60s for Oracle)
./scripts/ops/run.sh load-data      # Load 800K synthetic records (5-10 min)
./scripts/ops/run.sh test           # Test PL/Python functions

# Daily operations (PL/Python in PostgreSQL)
./scripts/ops/run.sh run                   # Execute Golden Record process
./scripts/ops/run.sh run --threshold 85    # Custom threshold
./scripts/ops/run.sh run-plpython          # Explicit PL/Python (alias)
./scripts/ops/run.sh test-plpython         # Test functions (alias)

# Container management
./scripts/ops/run.sh status         # Check container health
./scripts/ops/run.sh logs           # View real-time logs
./scripts/ops/run.sh clean          # Truncate PostgreSQL tables
./scripts/ops/run.sh nuke           # Delete everything (requires confirmation)

# Rebuild PostgreSQL with PL/Python
./scripts/setup/rebuild-postgres.sh              # Rebuild image (keeps data)
./scripts/setup/rebuild-postgres.sh --clean-volume  # Full rebuild (resets data)
```

### SQL Queries

```bash
# Statistics and metrics
podman exec golden-record-postgres psql -U postgres -d golden_record -f sql/queries/statistics.sql
podman exec golden-record-postgres psql -U postgres -d golden_record -f sql/queries/top-duplicates.sql
podman exec golden-record-postgres psql -U postgres -d golden_record -f sql/queries/quality-metrics.sql

# Maintenance
podman exec golden-record-postgres psql -U postgres -d golden_record -f sql/maintenance/cleanup.sql
podman exec golden-record-postgres psql -U postgres -d golden_record -f sql/maintenance/reset.sql
```

**Note:** External Python implementation has been removed. All processing now happens in PostgreSQL via PL/Python stored procedures.

## Architecture

### PL/Python Architecture (Recommended)

**Data Flow:**
```
Oracle (SRI_INV_BIEN_INMUEBLE)
  → oracle_fdw (foreign table) →
PostgreSQL PL/Python (GoldenRecordProcessor class)
  ├─ normalize → block → fuzzy cluster
  └─ write to GOLDEN_ADDRESS + GOLDEN_ADDRESS_MAP
```

**Components:**
- `docker/Dockerfile.postgres` - Custom PostgreSQL image with oracle_fdw, PL/Python3u, rapidfuzz
- `docker/init-postgres/golden_record_processor.py` - Python class with all processing logic
- `docker/init-postgres/02-plpython-functions.sql` - PL/Python wrapper functions
- `docker/init-postgres/03-oracle-fdw.sql` - oracle_fdw configuration
- `docker/init-postgres/04-golden-record-procedure.sql` - Main stored procedure `gr_process_golden_records()`

### Legacy Python External Architecture

**Data Flow:**
```
Oracle (SRI_INV_BIEN_INMUEBLE)
  → cx_Oracle →
Python (normalize → block → fuzzy cluster)
  → psycopg2 →
PostgreSQL (GOLDEN_ADDRESS + GOLDEN_ADDRESS_MAP)
```

**Key Algorithm Stages:**

1. **Normalization** (golden_record_processor.py:83-127 or address_golden_record_oracle_pg.py:83-127)
   - Remove accents (Unicode NFKD)
   - Lowercase + remove special chars
   - Standardize abbreviations (multi-language: ES/PT/FR/EN)
   - Example: "C/ MAYOR 25" → "calle mayor 25"

2. **Blocking** (address_golden_record_oracle_pg.py:130-150)
   - Composite key: `{first_10_chars}_{first_number}`
   - Reduces O(n²) to O(n/k) comparisons
   - Example: "calle mayor 25" → block "calle_mayo_25"

3. **Fuzzy Clustering** (address_golden_record_oracle_pg.py:253-304)
   - Within blocks: rapidfuzz `token_sort_ratio`
   - Default threshold: 90% (configurable)
   - Greedy clustering with representative selection
   - Canonical = longest normalized string

## Configuration

**Primary config:** `config.yaml` (YAML-based, loads from address_golden_record_oracle_pg.py:35-64)

```yaml
oracle:
  user: "SYSTEM"
  password: "OraclePass123"  # Change in production!
  dsn: "localhost:1521/FREEPDB1"

postgresql:
  dbname: "golden_record"
  user: "postgres"
  password: "PostgresPass123"  # Change in production!
  host: "localhost"
  port: 5432

algorithm:
  fuzzy_threshold: 90       # 80-95 recommended range
  blocking_key_length: 10   # 5-15 recommended range
  batch_size: 5000          # PostgreSQL insert batch size
```

**Alternative:** `.env` file (sourced by docker-compose.yml with ${VAR:-default} syntax)

## Database Schema

### Oracle Source: SRI_INV_BIEN_INMUEBLE

Key columns for deduplication:
- **CODIGO** (PK): Unique address ID
- **NORM_DIRECCION**: Pre-normalized address (primary field for matching)
- **CPO**: Postal code (used in blocking + golden record)
- **CODPAI, CODLOC**: Geographic codes (propagated to golden records)

### PostgreSQL Destination

**GOLDEN_ADDRESS** (canonical records):
- golden_id (SERIAL PK)
- canonical_address (VARCHAR 200)
- cpo, codpai, codloc (copied from source)
- created_at, updated_at

**GOLDEN_ADDRESS_MAP** (1:N mapping):
- map_id (SERIAL PK)
- golden_id (FK to GOLDEN_ADDRESS)
- codigo (original Oracle CODIGO)
- original_address (original NORM_DIRECCION)
- normalized_address (fully normalized version)

## Project Structure

```
citco/
├── README.md
├── .gitignore
├── .gitattributes
│
├── docs/                               # All documentation
│   ├── SETUP.md
│   ├── USAGE.md
│   ├── TROUBLESHOOTING.md
│   ├── CLAUDE.md
│   ├── NEXT_STEPS.md
│   └── SECURITY.md
│
├── config/                             # Configuration templates
│   └── config_example.yaml             # Example config (NOT in git: config.yaml)
│
├── docker/                             # Docker configuration
│   ├── compose/
│   │   └── docker-compose.yml          # Container orchestration
│   ├── postgres/
│   │   ├── Dockerfile                  # Custom PG15 + PL/Python + oracle_fdw
│   │   └── init/                       # PostgreSQL initialization scripts
│   │       ├── 01-create-schema.sql
│   │       ├── 02-plpython-functions.sql
│   │       ├── 03-oracle-fdw.sql
│   │       ├── 04-golden-record-procedure.sql
│   │       ├── 05-tests.sql
│   │       └── golden_record_processor.py  # PL/Python class (16K)
│   ├── oracle/
│   │   └── init/
│   │       └── 01-create-schema.sql    # Oracle schema
│   └── data/                           # CSV data mount point
│
├── scripts/                            # All executable scripts
│   ├── setup/
│   │   └── rebuild-postgres.sh         # Rebuild PostgreSQL image
│   ├── data/
│   │   └── load-data.sh                # Load data into Oracle
│   └── ops/
│       └── run.sh                      # Main operational script
│
├── sql/                                # Reusable SQL queries
│   ├── queries/
│   │   ├── statistics.sql
│   │   ├── top-duplicates.sql
│   │   └── quality-metrics.sql
│   └── maintenance/
│       ├── cleanup.sql
│       └── reset.sql
│
└── archive/                            # Archived/deprecated code
    └── generate_synthetic_data.py      # Data generator (archived)
```

## Common Development Tasks

### Modifying the Algorithm

**Change normalization rules:**
Edit `normalize()` function (address_golden_record_oracle_pg.py:83-127). Add language-specific abbreviations or character replacements. Test impact:

```bash
poetry run pytest test_validation.py::test_normalize
./run.sh clean && ./run.sh run --threshold 90
```

**Adjust blocking strategy:**
Edit `blocking_key()` (address_golden_record_oracle_pg.py:130-150). Modify key composition or length. Balance: smaller keys = faster, larger keys = more accurate.

**Tune fuzzy matching:**
Change threshold via CLI (`--threshold 85`) or config.yaml. Test thresholds 80-95 and compare results:

```sql
-- Compare compression ratios
SELECT
  COUNT(DISTINCT golden_id) as golden_records,
  COUNT(*) as total_mappings,
  ROUND(COUNT(*) / COUNT(DISTINCT golden_id)::numeric, 2) as ratio
FROM GOLDEN_ADDRESS_MAP;
```

### Testing Changes

**PL/Python Testing:**
```bash
# Test PL/Python functions
./run.sh test-plpython

# Test individual functions
podman exec golden-record-postgres psql -U postgres -d golden_record -c "SELECT gr_normalize('C/ Mayor #25');"
podman exec golden-record-postgres psql -U postgres -d golden_record -c "SELECT gr_fuzzy_score('calle mayor 25', 'c mayor 25');"

# Run all unit tests
podman exec golden-record-postgres psql -U postgres -d golden_record -c "SELECT * FROM gr_run_all_tests();"

# Verify oracle_fdw connection (if Oracle running)
podman exec golden-record-postgres psql -U postgres -d golden_record -c "SELECT * FROM fdw_connection_status();"
```

**Python External Testing:**
```bash
# Unit tests (validation of normalize, blocking functions)
poetry run pytest -v

# Integration test with small dataset
poetry run python generate_synthetic_data.py
./run.sh load-data
./run.sh run --threshold 90

# Verify results
podman exec golden-record-postgres psql -U postgres -d golden_record -c \
  "SELECT COUNT(*) as golden_records FROM GOLDEN_ADDRESS;"
```

### Debugging

**Oracle connection issues:**
```bash
# Verify Oracle IC
ls -la /opt/oracle/instantclient_21_9/libclntsh.so
echo $LD_LIBRARY_PATH  # Must contain instantclient path

# Test connection
./run.sh test
```

**Slow performance:**
- Check block distribution: Too many blocks (>50K) = blocking_key_length too long
- Check block sizes: Average >100 = blocking_key_length too short
- Monitor: `docker stats golden-record-oracle golden-record-postgres`

**Unexpected results:**
```sql
-- Find addresses with many duplicates (potential false positives)
SELECT ga.canonical_address, COUNT(*) as num_dups,
       ARRAY_AGG(DISTINCT SUBSTRING(gam.original_address, 1, 50)) as samples
FROM GOLDEN_ADDRESS ga
JOIN GOLDEN_ADDRESS_MAP gam ON ga.golden_id = gam.golden_id
GROUP BY ga.golden_id, ga.canonical_address
HAVING COUNT(*) > 20
ORDER BY num_dups DESC LIMIT 10;
```

## Performance Benchmarks

**Expected results (800K records, moderate hardware):**
- Read from Oracle: 2-5 seconds
- Normalization + Blocking: 5-10 seconds
- Fuzzy clustering: 40-50 seconds (10K-15K blocks)
- Write to PostgreSQL: 3-5 seconds
- **Total: ~60 seconds**
- **Compression: 6:1 (800K → 128K golden records)**

**Tuning for performance:**
- Increase `BLOCKING_KEY_LENGTH` (10→15): Faster, may miss duplicates
- Increase `BATCH_SIZE` (5000→10000): Faster writes, more memory
- Decrease `FUZZY_THRESHOLD` (90→85): Slower, detects more duplicates

## Docker/Podman Notes

**This project uses Podman** (rootless mode) with named volumes (not bind mounts) to avoid UID mapping issues.

**Volume management:**
```bash
# List volumes
podman volume ls | grep golden-record

# Backup volumes
podman run --rm -v golden-record-oracle-data:/source:ro \
  -v $(pwd):/backup alpine tar czf /backup/oracle-backup.tar.gz -C /source .

# Inspect volume location
podman volume inspect golden-record-oracle-data | grep Mountpoint
```

**Container debugging:**
```bash
# Shell into containers
docker exec -it golden-record-oracle bash
docker exec -it golden-record-postgres bash

# Direct SQL access
docker exec -it golden-record-oracle sqlplus SYSTEM/OraclePass123@FREEPDB1
docker exec -it golden-record-postgres psql -U postgres -d golden_record
```

## Wrapper Script (run.sh)

The `run.sh` wrapper automatically:
- Detects podman-compose / docker-compose / docker compose
- Validates Oracle Instant Client installation
- Manages container lifecycle
- Provides safe data operations (clean with confirmation, nuke with double-confirmation)

**Key features:**
- `start`: Health checks with 60s timeout for Oracle
- `load-data`: Copies CSV to container, runs SQL*Loader, verifies count
- `test`: Validates both DB connections + data presence
- `run`: Passes --threshold to Python script
- `clean`: Truncates PostgreSQL tables (keeps Oracle data)
- `nuke`: Removes containers + volumes (requires typing 'NUKE')

## Security Notes

**Files excluded from git (.gitignore):**
- `config.yaml` - Contains real credentials
- `.env` - Environment variables
- `synthetic_addresses.csv` - 99MB data file
- `data/` - Persistent database files
- `*.log` - May contain sensitive data

**Included template files:**
- `config_example.yaml` - Safe defaults
- `.env.example` - Variable names only
- `docker-compose.yml` - Uses ${VAR:-default} for credentials

**Production checklist:**
- Change all default passwords (OraclePass123, PostgresPass123)
- Use environment variables or secrets manager
- Enable SSL for database connections
- Restrict database user permissions (don't use SYSTEM/postgres)

## Common Queries

```sql
-- Statistics
SELECT COUNT(DISTINCT golden_id) as golden_records,
       COUNT(*) as total_mappings,
       ROUND(COUNT(*) / COUNT(DISTINCT golden_id)::numeric, 2) as avg_dups
FROM GOLDEN_ADDRESS_MAP;

-- Top duplicated addresses
SELECT ga.canonical_address, COUNT(*) as num_sources
FROM GOLDEN_ADDRESS ga
JOIN GOLDEN_ADDRESS_MAP gam ON ga.golden_id = gam.golden_id
GROUP BY ga.golden_id, ga.canonical_address
ORDER BY num_sources DESC LIMIT 10;

-- Find specific address by original CODIGO
SELECT gam.codigo, gam.original_address, ga.canonical_address
FROM GOLDEN_ADDRESS_MAP gam
JOIN GOLDEN_ADDRESS ga ON gam.golden_id = ga.golden_id
WHERE gam.codigo = 12345;

-- Distribution of duplicate counts
SELECT num_dups, COUNT(*) as num_golden_records,
       ROUND(COUNT(*) * 100.0 / SUM(COUNT(*)) OVER(), 2) as percentage
FROM (SELECT golden_id, COUNT(*) as num_dups FROM GOLDEN_ADDRESS_MAP GROUP BY golden_id) sub
GROUP BY num_dups ORDER BY num_dups DESC LIMIT 15;
```

## Dependencies

**Production (in pyproject.toml):**
- cx-Oracle ^8.3.0 - Requires Oracle Instant Client 21.9+
- psycopg2-binary ^2.9.9 - PostgreSQL adapter
- rapidfuzz ^3.5.2 - Fast fuzzy string matching
- pyyaml ^6.0.3 - Config file parsing

**Development:**
- pytest ^7.4.3 - Testing framework
- black ^23.12.1 - Code formatter (line-length 100)
- flake8 ^7.0.0 - Linter
- mypy ^1.8.0 - Type checker

**Install all:** `poetry install`

## Troubleshooting

**"Cannot locate Oracle Client library"**
```bash
sudo ./install-oracle-client.sh
export LD_LIBRARY_PATH=/opt/oracle/instantclient_21_9:$LD_LIBRARY_PATH
echo 'export LD_LIBRARY_PATH=/opt/oracle/instantclient_21_9:$LD_LIBRARY_PATH' >> ~/.zshrc
```

**"libaio.so.1 not found" (Ubuntu 24.04)**
```bash
sudo ln -s /usr/lib/x86_64-linux-gnu/libaio.so.1t64 /usr/lib/x86_64-linux-gnu/libaio.so.1
```

**Oracle takes too long to start**
- First start: 2-3 minutes is normal
- Subsequent starts: 60-90 seconds
- Monitor: `docker logs golden-record-oracle -f` (wait for "DATABASE IS READY TO USE!")

**Port conflicts (1521, 5432)**
```bash
sudo lsof -i :1521  # Find conflicting process
sudo lsof -i :5432
```

**See also:** TROUBLESHOOTING.md for comprehensive problem-solving guide

## PL/Python Implementation (New)

### Overview

The PL/Python implementation moves all processing logic inside PostgreSQL using:
- **oracle_fdw** - Direct access to Oracle tables as foreign tables
- **PL/Python3u** - Python stored procedures within PostgreSQL
- **rapidfuzz** - Installed in PostgreSQL's Python environment
- **GoldenRecordProcessor class** - OOP design with all logic encapsulated

### Available Functions

```sql
-- Core processing functions
gr_normalize(address text) → text                    -- Normalize address
gr_blocking_key(address text, key_length int) → text -- Generate blocking key
gr_fuzzy_score(address1 text, address2 text) → int   -- Calculate similarity

-- Main processing
gr_process_golden_records(threshold int, key_length int, batch_size int)
  → TABLE(total_processed, golden_records_created, ...)

gr_process_with_threshold(threshold int)  -- Shortcut with default params

-- Helper functions
gr_get_statistics() → TABLE(metric, value, description)
gr_normalize_table(table_name, column_name) → TABLE(...)

-- Testing functions
gr_test_normalization() → TABLE(test_case, input, output, passed)
gr_test_blocking() → TABLE(...)
gr_test_fuzzy() → TABLE(...)
gr_run_all_tests() → TABLE(category, total_tests, passed_tests, ...)

-- Oracle FDW status
fdw_connection_status() → TABLE(server_name, can_connect, row_count, error_message)
```

### Execution Example

```sql
-- Process all addresses with default parameters (threshold=90)
SELECT * FROM gr_process_golden_records();

-- Process with custom threshold
SELECT * FROM gr_process_golden_records(85, 10, 5000);

-- Get statistics after processing
SELECT * FROM gr_get_statistics();

-- View results
SELECT COUNT(*) as golden_records FROM GOLDEN_ADDRESS;
SELECT COUNT(*) as total_mappings FROM GOLDEN_ADDRESS_MAP;
```

### Rebuilding PostgreSQL Image

When you modify:
- `docker/Dockerfile.postgres` - PostgreSQL image configuration
- `docker/init-postgres/*.py` - Python class code
- `docker/init-postgres/*.sql` - SQL initialization scripts

**Rebuild with data preservation:**
```bash
./rebuild-postgres.sh
```

**Full rebuild (reinitialize database):**
```bash
./rebuild-postgres.sh --clean-volume
```

This will:
1. Stop and remove container
2. Optionally remove volume (--clean-volume)
3. Remove old image
4. Build new image (downloads Oracle IC, compiles oracle_fdw)
5. Start container
6. Run all initialization scripts

### Troubleshooting PL/Python

**Extensions not loaded:**
```sql
-- Check installed extensions
\dx

-- If missing, check initialization logs
```

**Functions not created:**
```bash
# View PostgreSQL initialization logs
podman logs golden-record-postgres | grep "running /docker-entrypoint-initdb.d"

# Common issue: scripts not executed (volume already existed)
./rebuild-postgres.sh --clean-volume  # Force reinit
```

**oracle_fdw connection errors:**
```sql
-- Test FDW connection
SELECT * FROM fdw_connection_status();

-- Check if Oracle is running
podman ps | grep oracle

-- Test foreign table access
SELECT COUNT(*) FROM ora_addresses LIMIT 1;
```

**IMPORTANT: Oracle Free 23c service name must be lowercase:**
```sql
-- If you get "ORA-12514: TNS:listener does not currently know of service"
-- Verify the foreign server is using lowercase 'freepdb1' (not 'FREEPDB1')
SELECT srvoptions FROM pg_foreign_server WHERE srvname = 'oracle_server';
-- Should show: {dbserver=//oracle:1521/freepdb1}

-- If incorrect, fix with:
ALTER SERVER oracle_server OPTIONS (SET dbserver '//oracle:1521/freepdb1');
```

**Data type conversion errors (Oracle NUMBER to PostgreSQL):**
```sql
-- If you get "column X cannot be converted to or from Oracle data type (0)"
-- This happens when manually defining foreign table with wrong PostgreSQL types
-- Solution: Use IMPORT FOREIGN SCHEMA to auto-detect correct types

-- Drop manually created foreign table
DROP FOREIGN TABLE IF EXISTS ora_addresses CASCADE;

-- Let oracle_fdw auto-detect the schema
-- IMPORTANT: La tabla está en esquema SRI2SYS (no SYSTEM)
IMPORT FOREIGN SCHEMA "SRI2SYS"
    LIMIT TO (SRI_INV_BIEN_INMUEBLE)
    FROM SERVER oracle_server
    INTO public;

-- oracle_fdw maps Oracle NUMBER(11,0) → PostgreSQL BIGINT (not INTEGER!)
-- Check imported schema:
\d sri_inv_bien_inmueble
```

**Python import errors:**
```bash
# Verify rapidfuzz installed in container
podman exec golden-record-postgres python3 -c "import rapidfuzz; print(rapidfuzz.__version__)"

# Check Python module path
podman exec golden-record-postgres ls -la /docker-entrypoint-initdb.d/golden_record_processor.py
```

### Performance Comparison

| Metric | Python External | PL/Python |
|--------|----------------|-----------|
| Data Transfer | Oracle→Python→PostgreSQL | Oracle→PostgreSQL (via FDW) |
| Processing Location | External script | Inside PostgreSQL |
| Dependencies | cx_Oracle, psycopg2, rapidfuzz | oracle_fdw, plpython3u, rapidfuzz |
| Scalability | Limited by Python memory | PostgreSQL memory management |
| Maintenance | Separate deployment | Stored procedures |

### Migration from Python External

To migrate existing setup:

1. **Build new PostgreSQL image:**
   ```bash
   ./rebuild-postgres.sh --clean-volume
   ```

2. **Verify functions created:**
   ```bash
   ./run.sh test-plpython
   ```

3. **Run processing:**
   ```bash
   ./run.sh run-plpython
   ```

4. **Compare results:**
   ```sql
   -- Should match previous Python external results
   SELECT COUNT(*) FROM GOLDEN_ADDRESS;
   SELECT AVG(cluster_size) FROM (
     SELECT COUNT(*) as cluster_size
     FROM GOLDEN_ADDRESS_MAP
     GROUP BY golden_id
   ) sub;
   ```

**Note:** Both implementations use identical algorithms and should produce identical results.
