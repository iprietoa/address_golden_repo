-- ============================================================================
-- Script de inicialización de PostgreSQL para Golden Record
-- Crea las tablas GOLDEN_ADDRESS y GOLDEN_ADDRESS_MAP
-- ============================================================================

-- Conectar a la base de datos golden_record
\c golden_record

-- ============================================================================
-- Eliminar tablas si existen (para reinicializaciones)
-- ============================================================================

DROP TABLE IF EXISTS GOLDEN_ADDRESS_MAP CASCADE;
DROP TABLE IF EXISTS GOLDEN_ADDRESS CASCADE;

-- ============================================================================
-- Crear tabla GOLDEN_ADDRESS (direcciones canónicas)
-- ============================================================================

CREATE TABLE GOLDEN_ADDRESS (
    golden_id SERIAL PRIMARY KEY,
    canonical_address VARCHAR(200) NOT NULL,
    cpo VARCHAR(10),
    codpai INTEGER,
    codloc INTEGER,
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);

-- ============================================================================
-- Crear tabla GOLDEN_ADDRESS_MAP (mapeo de direcciones originales)
-- ============================================================================

CREATE TABLE GOLDEN_ADDRESS_MAP (
    map_id SERIAL PRIMARY KEY,
    golden_id INTEGER NOT NULL,
    codigo INTEGER NOT NULL,
    codped INTEGER,
    original_address VARCHAR(200),
    normalized_address VARCHAR(200),
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT fk_golden_address
        FOREIGN KEY (golden_id)
        REFERENCES GOLDEN_ADDRESS(golden_id)
        ON DELETE CASCADE
);

-- ============================================================================
-- Crear índices para mejorar performance
-- ============================================================================

-- Índices en GOLDEN_ADDRESS
CREATE INDEX idx_golden_address_canonical ON GOLDEN_ADDRESS(canonical_address);
CREATE INDEX idx_golden_address_cpo ON GOLDEN_ADDRESS(cpo);
CREATE INDEX idx_golden_address_codpai ON GOLDEN_ADDRESS(codpai);

-- Índices en GOLDEN_ADDRESS_MAP
CREATE INDEX idx_golden_map_golden_id ON GOLDEN_ADDRESS_MAP(golden_id);
CREATE INDEX idx_golden_map_codigo ON GOLDEN_ADDRESS_MAP(codigo);
CREATE INDEX idx_golden_map_codped ON GOLDEN_ADDRESS_MAP(codped);
CREATE INDEX idx_golden_map_normalized ON GOLDEN_ADDRESS_MAP(normalized_address);

-- ============================================================================
-- Añadir comentarios para documentación
-- ============================================================================

COMMENT ON TABLE GOLDEN_ADDRESS IS 'Master table containing unique canonical addresses';
COMMENT ON TABLE GOLDEN_ADDRESS_MAP IS 'Mapping table linking original Oracle records to golden records';

COMMENT ON COLUMN GOLDEN_ADDRESS.golden_id IS 'Unique identifier for the golden record';
COMMENT ON COLUMN GOLDEN_ADDRESS.canonical_address IS 'Normalized canonical form of the address';
COMMENT ON COLUMN GOLDEN_ADDRESS.cpo IS 'Postal code';
COMMENT ON COLUMN GOLDEN_ADDRESS.codpai IS 'Country code';
COMMENT ON COLUMN GOLDEN_ADDRESS.codloc IS 'Location code';

COMMENT ON COLUMN GOLDEN_ADDRESS_MAP.map_id IS 'Unique identifier for the mapping';
COMMENT ON COLUMN GOLDEN_ADDRESS_MAP.golden_id IS 'Reference to the golden record';
COMMENT ON COLUMN GOLDEN_ADDRESS_MAP.codigo IS 'Original CODIGO from Oracle SRI_INV_BIEN_INMUEBLE';
COMMENT ON COLUMN GOLDEN_ADDRESS_MAP.codped IS 'Peticionario code from Oracle';
COMMENT ON COLUMN GOLDEN_ADDRESS_MAP.original_address IS 'Original NORM_DIRECCION from Oracle';
COMMENT ON COLUMN GOLDEN_ADDRESS_MAP.normalized_address IS 'Fully normalized address after processing';

-- ============================================================================
-- Crear función para actualizar updated_at automáticamente
-- ============================================================================

CREATE OR REPLACE FUNCTION update_updated_at_column()
RETURNS TRIGGER AS $$
BEGIN
    NEW.updated_at = CURRENT_TIMESTAMP;
    RETURN NEW;
END;
$$ language 'plpgsql';

-- Trigger para actualizar updated_at en GOLDEN_ADDRESS
CREATE TRIGGER update_golden_address_updated_at
    BEFORE UPDATE ON GOLDEN_ADDRESS
    FOR EACH ROW
    EXECUTE FUNCTION update_updated_at_column();

-- ============================================================================
-- Mensaje de confirmación
-- ============================================================================

DO $$
BEGIN
    RAISE NOTICE 'Schema creado exitosamente en base de datos: golden_record';
    RAISE NOTICE 'Tablas creadas:';
    RAISE NOTICE '  - GOLDEN_ADDRESS (master)';
    RAISE NOTICE '  - GOLDEN_ADDRESS_MAP (mappings)';
    RAISE NOTICE 'Índices creados: 9 índices para optimizar consultas';
END $$;

-- Verificar tablas creadas
\dt

-- Verificar índices
\di
