-- ============================================================================
-- Script de inicialización de Oracle para Golden Record
-- Crea usuario SRI2SYS y tabla SRI_INV_BIEN_INMUEBLE en ese esquema
-- ============================================================================

-- Conectar como SYSTEM al PDB para crear recursos administrativos
ALTER SESSION SET CONTAINER = FREEPDB1;

-- Crear tablespace para la aplicación (opcional pero recomendado)
CREATE TABLESPACE golden_record_data
    DATAFILE '/opt/oracle/oradata/FREE/FREEPDB1/golden_record01.dbf'
    SIZE 500M
    AUTOEXTEND ON
    NEXT 100M
    MAXSIZE UNLIMITED;

-- ============================================================================
-- Crear usuario/esquema SRI2SYS (simula entorno de producción)
-- ============================================================================
-- Usuario SRI2SYS para separar datos de aplicación de administración
-- (SYSTEM solo debe usarse para tareas administrativas)

-- Crear usuario SRI2SYS
CREATE USER SRI2SYS IDENTIFIED BY OraclePass123
    DEFAULT TABLESPACE golden_record_data
    TEMPORARY TABLESPACE temp
    QUOTA UNLIMITED ON golden_record_data;

-- Otorgar permisos necesarios
GRANT CONNECT, RESOURCE TO SRI2SYS;
GRANT CREATE SESSION TO SRI2SYS;
GRANT CREATE TABLE TO SRI2SYS;
GRANT CREATE SEQUENCE TO SRI2SYS;
GRANT CREATE VIEW TO SRI2SYS;

-- Mensaje de confirmación
SELECT 'Usuario SRI2SYS creado exitosamente' AS status FROM DUAL;

-- ============================================================================
-- Conectar como SRI2SYS para crear objetos de aplicación
-- ============================================================================
CONNECT SRI2SYS/OraclePass123@//localhost:1521/FREEPDB1;

-- ============================================================================
-- Crear tabla SRI_INV_BIEN_INMUEBLE
-- ============================================================================

-- Eliminar tabla si existe (para reinicializaciones)
BEGIN
    EXECUTE IMMEDIATE 'DROP TABLE SRI_INV_BIEN_INMUEBLE CASCADE CONSTRAINTS';
EXCEPTION
    WHEN OTHERS THEN
        IF SQLCODE != -942 THEN  -- ORA-00942: table or view does not exist
            RAISE;
        END IF;
END;
/

-- Crear tabla principal
CREATE TABLE SRI_INV_BIEN_INMUEBLE (
    CODIGO NUMBER(11,0) NOT NULL,
    CODPED NUMBER(11,0),
    EXTERNO VARCHAR2(100) NOT NULL,
    CODTIPBIEINM NUMBER(11,0),
    CODTIPVIA NUMBER(11,0),
    DIRECCION VARCHAR2(200),
    NORM_DIRECCION VARCHAR2(200),
    CPO VARCHAR2(10),
    CODPAI NUMBER(11,0),
    CODLOC NUMBER(11,0),
    FECHA_APERTURA DATE DEFAULT SYSDATE NOT NULL,
    FECHA_ACTUALIZACION DATE DEFAULT SYSDATE,
    FLAG_BUSQUEDA NUMBER(1,0),
    CONSTRAINT PK_INVBIEINM PRIMARY KEY (CODIGO)
) TABLESPACE golden_record_data;

-- Crear índices para mejorar performance
CREATE INDEX IDX_INVBIEINM_CODPED ON SRI_INV_BIEN_INMUEBLE(CODPED) TABLESPACE golden_record_data;
CREATE INDEX IDX_INVBIEINM_CPO ON SRI_INV_BIEN_INMUEBLE(CPO) TABLESPACE golden_record_data;
CREATE INDEX IDX_INVBIEINM_CODPAI ON SRI_INV_BIEN_INMUEBLE(CODPAI) TABLESPACE golden_record_data;
CREATE INDEX IDX_INVBIEINM_NORM_DIRECCION ON SRI_INV_BIEN_INMUEBLE(NORM_DIRECCION) TABLESPACE golden_record_data;

-- Comentarios para documentación
COMMENT ON TABLE SRI_INV_BIEN_INMUEBLE IS 'Tabla de bienes inmuebles con direcciones normalizadas (esquema SRI2SYS)';
COMMENT ON COLUMN SRI_INV_BIEN_INMUEBLE.CODIGO IS 'Código único del inmueble (PK)';
COMMENT ON COLUMN SRI_INV_BIEN_INMUEBLE.CODPED IS 'Código del peticionario';
COMMENT ON COLUMN SRI_INV_BIEN_INMUEBLE.EXTERNO IS 'Referencia externa';
COMMENT ON COLUMN SRI_INV_BIEN_INMUEBLE.CODTIPBIEINM IS 'Tipo de bien inmueble';
COMMENT ON COLUMN SRI_INV_BIEN_INMUEBLE.CODTIPVIA IS 'Tipo de vía';
COMMENT ON COLUMN SRI_INV_BIEN_INMUEBLE.DIRECCION IS 'Dirección original sin normalizar';
COMMENT ON COLUMN SRI_INV_BIEN_INMUEBLE.NORM_DIRECCION IS 'Dirección normalizada para matching';
COMMENT ON COLUMN SRI_INV_BIEN_INMUEBLE.CPO IS 'Código postal';
COMMENT ON COLUMN SRI_INV_BIEN_INMUEBLE.CODPAI IS 'Código de país';
COMMENT ON COLUMN SRI_INV_BIEN_INMUEBLE.CODLOC IS 'Código de localidad';

-- Mensaje de confirmación
SELECT 'Tabla SRI_INV_BIEN_INMUEBLE creada exitosamente en esquema SRI2SYS' AS status FROM DUAL;

COMMIT;
EXIT;
