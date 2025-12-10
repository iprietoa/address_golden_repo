-- =====================================================
-- PostgreSQL Schema for Golden Address Records
-- =====================================================

-- Drop tables if they exist
DROP TABLE IF EXISTS GOLDEN_ADDRESS_MAP CASCADE;
DROP TABLE IF EXISTS GOLDEN_ADDRESS CASCADE;

-- Golden Address Table (Master Records)
CREATE TABLE GOLDEN_ADDRESS (
    golden_id SERIAL PRIMARY KEY,
    canonical_address VARCHAR(200) NOT NULL,
    cpo VARCHAR(10),
    codpai INTEGER,
    codloc INTEGER,
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);

-- Golden Address Mapping Table (links original records to golden records)
CREATE TABLE GOLDEN_ADDRESS_MAP (
    map_id SERIAL PRIMARY KEY,
    golden_id INTEGER NOT NULL,
    codigo INTEGER NOT NULL,  -- Original record ID from Oracle
    codped INTEGER,           -- Peticionario code
    original_address VARCHAR(200),
    normalized_address VARCHAR(200),
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT fk_golden_address
        FOREIGN KEY (golden_id)
        REFERENCES GOLDEN_ADDRESS(golden_id)
        ON DELETE CASCADE
);

-- Indexes for performance
CREATE INDEX idx_golden_address_canonical ON GOLDEN_ADDRESS(canonical_address);
CREATE INDEX idx_golden_address_cpo ON GOLDEN_ADDRESS(cpo);
CREATE INDEX idx_golden_map_golden_id ON GOLDEN_ADDRESS_MAP(golden_id);
CREATE INDEX idx_golden_map_codigo ON GOLDEN_ADDRESS_MAP(codigo);
CREATE INDEX idx_golden_map_codped ON GOLDEN_ADDRESS_MAP(codped);

-- Comments for documentation
COMMENT ON TABLE GOLDEN_ADDRESS IS 'Master table containing unique canonical addresses';
COMMENT ON TABLE GOLDEN_ADDRESS_MAP IS 'Mapping table linking original Oracle records to golden records';
COMMENT ON COLUMN GOLDEN_ADDRESS.golden_id IS 'Unique identifier for the golden record';
COMMENT ON COLUMN GOLDEN_ADDRESS.canonical_address IS 'Normalized canonical form of the address';
COMMENT ON COLUMN GOLDEN_ADDRESS_MAP.codigo IS 'Reference to CODIGO from Oracle SRI_INV_BIEN_INMUEBLE';
COMMENT ON COLUMN GOLDEN_ADDRESS_MAP.codped IS 'Reference to CODPED (peticionario) from Oracle';
