# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

This is a Python-based address deduplication and golden record system. The project implements a fuzzy matching algorithm to consolidate duplicate address records from an Oracle database into canonical "golden records" stored in PostgreSQL.

The system is designed to handle 800K+ address records with realistic duplicate rates (~20-30%) across multiple countries (Spain, Portugal, France, UK/USA).

## Architecture

**Data Flow:**
```
Oracle 19 (SRI_INV_BIEN_INMUEBLE)
    ↓ Read via cx_Oracle
Python Processing (normalization, blocking, fuzzy clustering)
    ↓ Write via psycopg2
PostgreSQL (GOLDEN_ADDRESS + GOLDEN_ADDRESS_MAP)
```

## Database Schema

### Source Table (Oracle): SRI_INV_BIEN_INMUEBLE

Complete schema with all constraints:
- **CODIGO** (NUMBER): Unique address identifier (PK)
- **CODPED** (NUMBER): Peticionario code
- **EXTERNO** (VARCHAR2): External reference (NOT NULL)
- **CODTIPBIEINM** (NUMBER): Property type code (FK to SRI_TIPO_BIEN_INMUEBLE)
- **CODTIPVIA** (NUMBER): Street type code (FK to SRI_TIPO_VIA)
- **DIRECCION** (VARCHAR2): Original unnormalized address
- **NORM_DIRECCION** (VARCHAR2): Normalized address (used for deduplication)
- **CPO** (VARCHAR2): Postal code
- **CODPAI** (NUMBER): Country code (FK to TBL_PAIS)
- **CODLOC** (NUMBER): Location code (FK to TBL_LOCALIDAD)
- **FECHA_APERTURA** (DATE): Registration date
- **FECHA_ACTUALIZACION** (DATE): Last update date
- **FLAG_BUSQUEDA** (NUMBER): Search flag (0 or 1)

### Destination Tables (PostgreSQL)

1. **GOLDEN_ADDRESS** (master table)
   - golden_id (SERIAL PK): Unique golden record identifier
   - canonical_address (VARCHAR): Canonical form of the address
   - cpo, codpai, codloc: Geographic attributes
   - created_at, updated_at: Timestamps

2. **GOLDEN_ADDRESS_MAP** (mapping table)
   - map_id (SERIAL PK)
   - golden_id (FK to GOLDEN_ADDRESS): Reference to golden record
   - codigo: Original Oracle CODIGO
   - codped: Peticionario code
   - original_address: Original NORM_DIRECCION value
   - normalized_address: Fully normalized address
   - created_at: Timestamp

## Core Algorithm

The deduplication process uses a three-stage approach:

1. **Normalization** (address_golden_record_oracle_pg.py:53-105)
   - Removes accents using Unicode normalization (NFKD)
   - Converts to lowercase
   - Removes special characters (keeps only alphanumeric + spaces)
   - Standardizes abbreviations for multiple languages:
     - Spanish: c/→calle, av→avenida, pl→plaza
     - Portuguese: r→rua, pr→praca
     - French: rue, ave→avenue, bd→boulevard
     - English: st→street, rd→road, dr→drive

2. **Blocking** (address_golden_record_oracle_pg.py:108-127)
   - Creates composite keys: `{first_10_chars}_{first_number}`
   - Example: "Calle Mayor 25" → "calle_mayo_25"
   - Reduces O(n²) comparisons to O(n/k) where k is average block size
   - Typical block sizes: 2-50 addresses

3. **Fuzzy Clustering** (address_golden_record_oracle_pg.py:191-220)
   - Within each block, uses rapidfuzz `token_sort_ratio`
   - Default threshold: 90% (configurable via --threshold)
   - Greedy clustering: compares each item to cluster representatives
   - Canonical selection: chooses longest normalized string as golden record

## Project Files

### Main Scripts

1. **address_golden_record_oracle_pg.py** - Production script
   - Reads from Oracle, writes to PostgreSQL
   - Handles 800K+ records efficiently
   - Batch processing with configurable batch size
   - Command-line interface with --test and --threshold flags

2. **address_golden_record.py** - Original PostgreSQL-only version
   - Legacy script for PostgreSQL-to-PostgreSQL processing
   - Kept for reference

3. **generate_synthetic_data.py** - Test data generator
   - Generates 800K synthetic addresses
   - 20-30% realistic duplicates with variations
   - Multi-country support (Spain, Portugal, France, UK/USA)
   - Output: CSV + SQL*Loader control file

### Configuration Files

- **pyproject.toml** - Poetry configuration and dependencies
- **postgresql_schema.sql** - DDL for PostgreSQL tables
- **config_example.py** - Configuration template
- **README.md** - Complete setup and usage guide
- **.gitignore** - Git ignore patterns

## Dependency Management

This project uses **Poetry** for dependency management. Poetry provides:
- Deterministic dependency resolution
- Isolated virtual environments
- Easy dependency updates
- Development vs production dependencies separation

### Installing Poetry

```bash
curl -sSL https://install.python-poetry.org | python3 -
```

### Dependencies

**Production:**
- cx-Oracle ^8.3.0 - Oracle database connectivity
- psycopg2-binary ^2.9.9 - PostgreSQL connectivity
- rapidfuzz ^3.5.2 - Fuzzy string matching

**Development:**
- pytest - Unit testing
- black - Code formatting
- flake8 - Linting
- mypy - Type checking

## Setup and Usage

### Prerequisites

```bash
# 1. Install Poetry
curl -sSL https://install.python-poetry.org | python3 -

# 2. Install project dependencies
poetry install

# 3. Install Oracle Instant Client (required for cx_Oracle)
# Download from: https://www.oracle.com/database/technologies/instant-client/downloads.html
# Set LD_LIBRARY_PATH on Linux/macOS or PATH on Windows
```

### Database Setup

```bash
# 1. Create PostgreSQL tables
psql -U postgres -d your_database -f postgresql_schema.sql

# 2. Generate test data (optional)
poetry run python generate_synthetic_data.py

# 3. Load test data to Oracle (optional)
sqlldr userid=user/pass@ORACLE_SID control=load_addresses.ctl log=load.log
```

### Configuration

Edit database credentials in `address_golden_record_oracle_pg.py`:
- ORACLE_CONFIG (lines 27-32): Oracle connection details
- POSTGRES_CONFIG (lines 34-40): PostgreSQL connection details

### Execution

```bash
# Test connections
poetry run python address_golden_record_oracle_pg.py --test

# Run with default threshold (90)
poetry run python address_golden_record_oracle_pg.py

# Run with custom threshold
poetry run python address_golden_record_oracle_pg.py --threshold 85

# Run tests
poetry run pytest

# Alternative: activate virtual environment
poetry shell
python address_golden_record_oracle_pg.py --test
```

## Key Configuration Parameters

Located in `address_golden_record_oracle_pg.py`:

- **FUZZY_THRESHOLD** (line 45, default: 90)
  - Range: 0-100
  - Higher = stricter matching (fewer duplicates detected)
  - Recommended: 85-90 for balanced results

- **BLOCKING_KEY_LENGTH** (line 46, default: 10)
  - Number of characters from street name for blocking
  - Lower = larger blocks (slower but may catch more variants)
  - Higher = smaller blocks (faster but may miss some duplicates)

- **BATCH_SIZE** (line 47, default: 5000)
  - Records per batch for PostgreSQL inserts
  - Increase for faster inserts (more memory usage)
  - Decrease if running into memory issues

## Expected Performance

For 800K records on moderate hardware:
- Oracle read: ~2-3 minutes
- Normalization + blocking: ~1-2 minutes
- Fuzzy clustering: ~10-15 minutes
- PostgreSQL write: ~2-3 minutes
- **Total: ~15-25 minutes**

Compression ratio typically: 1.2-1.4:1 (e.g., 800K → 570K-665K golden records)

## Synthetic Data Generation

The `generate_synthetic_data.py` script creates realistic test data:

**Features:**
- 800K total records (configurable)
- 25% duplicates with realistic variations:
  - Abbreviation changes (Calle → C/)
  - Case variations (upper/lower/mixed)
  - Extra spaces
  - Typos (keyboard-adjacent characters)
  - Number repositioning
- Multi-country addresses with proper postal codes
- All Oracle table fields populated

**Output files:**
- `synthetic_addresses.csv`: Pipe-delimited (|) CSV file
- `load_addresses.ctl`: Oracle SQL*Loader control file

## Common Queries

After processing, useful PostgreSQL queries:

```sql
-- Statistics
SELECT
    COUNT(DISTINCT golden_id) as golden_records,
    COUNT(*) as total_mappings,
    ROUND(COUNT(*) / COUNT(DISTINCT golden_id)::numeric, 2) as avg_dups_per_golden
FROM GOLDEN_ADDRESS_MAP;

-- Top duplicated addresses
SELECT ga.canonical_address, COUNT(*) as num_sources
FROM GOLDEN_ADDRESS ga
JOIN GOLDEN_ADDRESS_MAP gam ON ga.golden_id = gam.golden_id
GROUP BY ga.golden_id, ga.canonical_address
ORDER BY num_sources DESC
LIMIT 20;

-- Find original address by CODIGO
SELECT gam.codigo, gam.original_address, ga.canonical_address
FROM GOLDEN_ADDRESS_MAP gam
JOIN GOLDEN_ADDRESS ga ON gam.golden_id = ga.golden_id
WHERE gam.codigo = 12345;
```

## Troubleshooting

**Oracle connection issues:**
- Verify Oracle Instant Client installation and LD_LIBRARY_PATH
- Check DSN format: `host:port/service_name`
- Test with: `python3 address_golden_record_oracle_pg.py --test`

**Slow performance:**
- Reduce BLOCKING_KEY_LENGTH for fewer, larger blocks
- Increase BATCH_SIZE for faster PostgreSQL inserts
- Ensure PostgreSQL indexes exist (created by postgresql_schema.sql)

**Too many/few duplicates detected:**
- Adjust FUZZY_THRESHOLD via --threshold flag
- Review normalize() function for language-specific patterns
- Check blocking_key() strategy for your address format
