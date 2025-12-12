#!/bin/bash
# =============================================================================
# Script para cargar datos sintéticos en Oracle
# Carga el archivo synthetic_addresses.csv en la tabla SRI_INV_BIEN_INMUEBLE
# =============================================================================

set -e  # Exit on error

# Colores para output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# Configuración
CONTAINER_NAME="golden-record-oracle"
ORACLE_USER="SRI2SYS"  # Usuario de aplicación (esquema donde está la tabla)
ORACLE_PASSWORD="OraclePass123"
ORACLE_SID="FREEPDB1"
CSV_FILE="../synthetic_addresses.csv"
CTL_FILE="./load_addresses_docker.ctl"

echo -e "${GREEN}==============================================================================${NC}"
echo -e "${GREEN}Script de Carga de Datos Sintéticos en Oracle${NC}"
echo -e "${GREEN}==============================================================================${NC}"
echo ""

# =============================================================================
# 1. Verificar que el contenedor Oracle esté corriendo
# =============================================================================

echo -e "${YELLOW}[1/6] Verificando estado del contenedor Oracle...${NC}"
if ! docker ps | grep -q "$CONTAINER_NAME"; then
    echo -e "${RED}✗ Error: El contenedor $CONTAINER_NAME no está corriendo${NC}"
    echo -e "${YELLOW}  Ejecuta primero: docker-compose up -d${NC}"
    exit 1
fi
echo -e "${GREEN}  ✓ Contenedor Oracle está corriendo${NC}"
echo ""

# =============================================================================
# 2. Esperar a que Oracle esté completamente lista
# =============================================================================

echo -e "${YELLOW}[2/6] Esperando a que Oracle esté lista...${NC}"
echo -e "${YELLOW}  Esto puede tardar hasta 60 segundos...${NC}"

MAX_RETRIES=30
RETRY_COUNT=0
until docker exec $CONTAINER_NAME sqlplus -s "$ORACLE_USER/$ORACLE_PASSWORD@$ORACLE_SID" <<< "SELECT 1 FROM DUAL;" > /dev/null 2>&1; do
    RETRY_COUNT=$((RETRY_COUNT+1))
    if [ $RETRY_COUNT -ge $MAX_RETRIES ]; then
        echo -e "${RED}✗ Timeout esperando a Oracle después de $MAX_RETRIES intentos${NC}"
        exit 1
    fi
    echo -e "${YELLOW}  Intento $RETRY_COUNT/$MAX_RETRIES... esperando 2 segundos${NC}"
    sleep 2
done

echo -e "${GREEN}  ✓ Oracle está lista y aceptando conexiones${NC}"
echo ""

# =============================================================================
# 3. Verificar que el archivo CSV existe
# =============================================================================

echo -e "${YELLOW}[3/6] Verificando archivo CSV...${NC}"
if [ ! -f "$CSV_FILE" ]; then
    echo -e "${RED}✗ Error: No se encontró el archivo $CSV_FILE${NC}"
    echo -e "${YELLOW}  Ejecuta primero: poetry run python generate_synthetic_data.py${NC}"
    exit 1
fi

CSV_SIZE=$(du -h "$CSV_FILE" | cut -f1)
CSV_LINES=$(wc -l < "$CSV_FILE")
echo -e "${GREEN}  ✓ Archivo encontrado: $CSV_FILE${NC}"
echo -e "${GREEN}    Tamaño: $CSV_SIZE${NC}"
echo -e "${GREEN}    Líneas: $CSV_LINES${NC}"
echo ""

# =============================================================================
# 4. Copiar CSV al contenedor
# =============================================================================

echo -e "${YELLOW}[4/6] Copiando CSV al contenedor...${NC}"
docker cp "$CSV_FILE" "$CONTAINER_NAME:/tmp/synthetic_addresses.csv"
echo -e "${GREEN}  ✓ Archivo CSV copiado al contenedor${NC}"
echo ""

# =============================================================================
# 5. Verificar tabla existe y está vacía
# =============================================================================

echo -e "${YELLOW}[5/6] Verificando tabla SRI_INV_BIEN_INMUEBLE...${NC}"

# Contar registros actuales
CURRENT_COUNT=$(docker exec $CONTAINER_NAME sqlplus -s "$ORACLE_USER/$ORACLE_PASSWORD@$ORACLE_SID" <<EOF | tail -1 | tr -d ' '
SET HEADING OFF
SET FEEDBACK OFF
SET PAGESIZE 0
SELECT COUNT(*) FROM SRI_INV_BIEN_INMUEBLE;
EXIT;
EOF
)

if [ "$CURRENT_COUNT" -gt 0 ]; then
    echo -e "${YELLOW}  ⚠ La tabla ya tiene $CURRENT_COUNT registros${NC}"
    echo -e "${YELLOW}  ¿Deseas eliminarlos y recargar? (y/N): ${NC}"
    read -r RESPONSE
    if [[ "$RESPONSE" =~ ^[Yy]$ ]]; then
        echo -e "${YELLOW}  Eliminando registros existentes...${NC}"
        docker exec $CONTAINER_NAME sqlplus -s "$ORACLE_USER/$ORACLE_PASSWORD@$ORACLE_SID" <<EOF
DELETE FROM SRI_INV_BIEN_INMUEBLE;
COMMIT;
EXIT;
EOF
        echo -e "${GREEN}  ✓ Registros eliminados${NC}"
    else
        echo -e "${YELLOW}  Cancelando carga${NC}"
        exit 0
    fi
else
    echo -e "${GREEN}  ✓ Tabla está vacía, lista para carga${NC}"
fi
echo ""

# =============================================================================
# 6. Cargar datos con SQL*Loader
# =============================================================================

echo -e "${YELLOW}[6/6] Cargando datos con SQL*Loader...${NC}"
echo -e "${YELLOW}  Esto puede tardar varios minutos para 800K registros...${NC}"
echo ""

# Modificar el control file para usar rutas correctas dentro del contenedor
docker exec $CONTAINER_NAME bash -c "
cd /tmp
cat > load_addresses_docker.ctl <<'EOFCTL'
LOAD DATA
INFILE 'synthetic_addresses.csv'
APPEND
INTO TABLE SRI_INV_BIEN_INMUEBLE
FIELDS TERMINATED BY '|'
OPTIONALLY ENCLOSED BY '\"'
TRAILING NULLCOLS
(
    CODIGO,
    CODPED,
    EXTERNO,
    CODTIPBIEINM,
    CODTIPVIA,
    DIRECCION,
    NORM_DIRECCION,
    CPO,
    CODPAI,
    CODLOC,
    FECHA_APERTURA TIMESTAMP 'YYYY-MM-DD HH24:MI:SS',
    FECHA_ACTUALIZACION TIMESTAMP 'YYYY-MM-DD HH24:MI:SS',
    FLAG_BUSQUEDA
)
EOFCTL
"

# Ejecutar SQL*Loader
docker exec $CONTAINER_NAME bash -c "
cd /tmp
sqlldr userid=$ORACLE_USER/$ORACLE_PASSWORD@$ORACLE_SID \
    control=load_addresses_docker.ctl \
    log=load.log \
    bad=load.bad \
    discard=load.dis \
    errors=50
"

SQLLDR_EXIT=$?

# =============================================================================
# 7. Verificar resultado
# =============================================================================

echo ""
echo -e "${YELLOW}Verificando resultado de la carga...${NC}"

# Obtener log
echo ""
echo -e "${YELLOW}Log de SQL*Loader:${NC}"
docker exec $CONTAINER_NAME cat /tmp/load.log | tail -30

# Contar registros cargados
FINAL_COUNT=$(docker exec $CONTAINER_NAME sqlplus -s "$ORACLE_USER/$ORACLE_PASSWORD@$ORACLE_SID" <<EOF | tail -1 | tr -d ' '
SET HEADING OFF
SET FEEDBACK OFF
SET PAGESIZE 0
SELECT COUNT(*) FROM SRI_INV_BIEN_INMUEBLE;
EXIT;
EOF
)

echo ""
echo -e "${GREEN}==============================================================================${NC}"
if [ $SQLLDR_EXIT -eq 0 ]; then
    echo -e "${GREEN}✓ CARGA COMPLETADA EXITOSAMENTE${NC}"
    echo -e "${GREEN}  Registros cargados: $FINAL_COUNT${NC}"
else
    echo -e "${YELLOW}⚠ CARGA COMPLETADA CON ADVERTENCIAS${NC}"
    echo -e "${YELLOW}  Registros cargados: $FINAL_COUNT${NC}"
    echo -e "${YELLOW}  Revisa /tmp/load.bad para registros rechazados${NC}"
fi
echo -e "${GREEN}==============================================================================${NC}"
echo ""

# =============================================================================
# 8. Mostrar estadísticas
# =============================================================================

echo -e "${YELLOW}Estadísticas de la tabla:${NC}"
docker exec $CONTAINER_NAME sqlplus -s "$ORACLE_USER/$ORACLE_PASSWORD@$ORACLE_SID" <<EOF
SET PAGESIZE 50
SET LINESIZE 150
SELECT
    'Total registros' as METRICA,
    COUNT(*) as VALOR
FROM SRI_INV_BIEN_INMUEBLE
UNION ALL
SELECT
    'Países únicos' as METRICA,
    COUNT(DISTINCT CODPAI) as VALOR
FROM SRI_INV_BIEN_INMUEBLE
UNION ALL
SELECT
    'Direcciones únicas' as METRICA,
    COUNT(DISTINCT NORM_DIRECCION) as VALOR
FROM SRI_INV_BIEN_INMUEBLE;
EXIT;
EOF

echo ""
echo -e "${GREEN}¡Datos cargados correctamente!${NC}"
echo -e "${YELLOW}Puedes conectarte a Oracle con:${NC}"
echo -e "${YELLOW}  docker exec -it $CONTAINER_NAME sqlplus $ORACLE_USER/$ORACLE_PASSWORD@$ORACLE_SID${NC}"
echo ""
