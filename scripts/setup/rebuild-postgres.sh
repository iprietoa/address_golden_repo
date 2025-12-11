#!/bin/bash
# =============================================================================
# Script para reconstruir la imagen PostgreSQL con PL/Python y oracle_fdw
# =============================================================================
#
# Este script automatiza:
# 1. Parar contenedor PostgreSQL actual
# 2. Eliminar contenedor e imagen antigua
# 3. Construir nueva imagen desde Dockerfile
# 4. Levantar nuevo contenedor
# 5. Verificar que todo funciona
#
# Uso: ./rebuild-postgres.sh [--force] [--clean-volume]
#
# Opciones:
#   --force         No pedir confirmación
#   --clean-volume  Eliminar volumen de datos (fuerza reinicialización completa)
#
# =============================================================================

set -e  # Exit on error

# Colores para output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m' # No Color

# Configuración
PROJECT_DIR="/home/jiprieto/projects/citco"
CONTAINER_NAME="golden-record-postgres"
IMAGE_NAME="golden-record-postgres:plpython"
DOCKERFILE_PATH="docker/postgres/Dockerfile"
VOLUME_NAME="golden-record-postgres-data"

# Flags
FORCE=false
CLEAN_VOLUME=false

# Detectar docker-compose o podman-compose
if command -v podman-compose &> /dev/null; then
    COMPOSE_CMD="podman-compose"
    DOCKER_CMD="podman"
elif command -v docker-compose &> /dev/null; then
    COMPOSE_CMD="docker-compose"
    DOCKER_CMD="docker"
elif docker compose version &> /dev/null 2>&1; then
    COMPOSE_CMD="docker compose"
    DOCKER_CMD="docker"
else
    echo -e "${RED}✗ Error: No se encontró podman-compose ni docker-compose${NC}"
    exit 1
fi

# Set compose file path (now in docker/compose/)
export COMPOSE_FILE="$PROJECT_DIR/docker/compose/docker-compose.yml"

echo -e "${CYAN}Using: $COMPOSE_CMD / $DOCKER_CMD${NC}"

# =============================================================================
# Parse Arguments
# =============================================================================
while [[ $# -gt 0 ]]; do
    case $1 in
        --force)
            FORCE=true
            shift
            ;;
        --clean-volume)
            CLEAN_VOLUME=true
            shift
            ;;
        *)
            echo -e "${RED}✗ Opción desconocida: $1${NC}"
            echo "Uso: $0 [--force] [--clean-volume]"
            exit 1
            ;;
    esac
done

# Banner
echo -e "${BLUE}=============================================================================${NC}"
echo -e "${BLUE}           PostgreSQL PL/Python Image Rebuild Script${NC}"
echo -e "${BLUE}=============================================================================${NC}"
echo ""

# Verificar que estamos en el directorio correcto
if [ "$PWD" != "$PROJECT_DIR" ]; then
    echo -e "${YELLOW}Cambiando al directorio del proyecto...${NC}"
    cd "$PROJECT_DIR"
fi

# Verificar que el Dockerfile existe
if [ ! -f "$DOCKERFILE_PATH" ]; then
    echo -e "${RED}✗ Error: No se encontró $DOCKERFILE_PATH${NC}"
    exit 1
fi

# =============================================================================
# PASO 1: Confirmación
# =============================================================================
if [ "$FORCE" != "true" ]; then
    echo -e "${YELLOW}Este script va a:${NC}"
    echo -e "${YELLOW}  1. Parar y eliminar contenedor PostgreSQL actual${NC}"
    echo -e "${YELLOW}  2. Eliminar imagen antigua${NC}"

    if [ "$CLEAN_VOLUME" == "true" ]; then
        echo -e "${RED}  3. ELIMINAR VOLUMEN DE DATOS (¡se perderán todos los datos!)${NC}"
        echo -e "${YELLOW}  4. Construir nueva imagen (puede tardar 5-10 minutos)${NC}"
        echo -e "${YELLOW}  5. Levantar nuevo contenedor con inicialización completa${NC}"
    else
        echo -e "${YELLOW}  3. Construir nueva imagen (puede tardar 5-10 minutos)${NC}"
        echo -e "${YELLOW}  4. Levantar nuevo contenedor${NC}"
    fi

    echo ""
    if [ "$CLEAN_VOLUME" == "true" ]; then
        echo -e "${RED}⚠️  ADVERTENCIA: Se eliminarán TODOS los datos del volumen PostgreSQL${NC}"
        echo -e "${YELLOW}NOTA: Esto forzará la reinicialización y ejecutará todos los scripts SQL${NC}"
    else
        echo -e "${YELLOW}NOTA: Los datos persistirán en el volumen de Podman${NC}"
        echo -e "${YELLOW}      Si modificaste los scripts SQL, usa --clean-volume${NC}"
    fi
    echo ""
    read -p "¿Continuar? (y/n): " confirmation

    if [ "$confirmation" != "y" ]; then
        echo -e "${YELLOW}Operación cancelada${NC}"
        exit 0
    fi
    echo ""
fi

# =============================================================================
# PASO 2: Parar contenedor actual
# =============================================================================
echo -e "${BLUE}[1/6] Parando contenedor PostgreSQL...${NC}"

if $DOCKER_CMD ps -a --format '{{.Names}}' | grep -q "^${CONTAINER_NAME}$"; then
    echo -e "${CYAN}  Intentando parada graceful (timeout 30s)...${NC}"

    # Intentar stop graceful con timeout
    if timeout 30 $DOCKER_CMD stop "$CONTAINER_NAME" 2>/dev/null; then
        echo -e "${GREEN}  ✓ Contenedor parado${NC}"
    else
        echo -e "${YELLOW}  ⚠ Timeout - forzando parada...${NC}"
        $DOCKER_CMD kill "$CONTAINER_NAME" 2>/dev/null || true
        echo -e "${GREEN}  ✓ Contenedor forzado a parar${NC}"
    fi
else
    echo -e "${CYAN}  ⚠ Contenedor no estaba corriendo${NC}"
fi

echo ""

# =============================================================================
# PASO 3: Eliminar contenedor
# =============================================================================
echo -e "${BLUE}[2/6] Eliminando contenedor antiguo...${NC}"

if $DOCKER_CMD ps -a --format '{{.Names}}' | grep -q "^${CONTAINER_NAME}$"; then
    $DOCKER_CMD rm "$CONTAINER_NAME" 2>/dev/null || true
    echo -e "${GREEN}  ✓ Contenedor eliminado${NC}"
else
    echo -e "${CYAN}  ⚠ Contenedor no existía${NC}"
fi

echo ""

# =============================================================================
# PASO 3.5: Eliminar volumen de datos (opcional)
# =============================================================================
if [ "$CLEAN_VOLUME" == "true" ]; then
    echo -e "${BLUE}[3/6] Eliminando volumen de datos...${NC}"

    if $DOCKER_CMD volume ls --format '{{.Name}}' | grep -q "^${VOLUME_NAME}$"; then
        $DOCKER_CMD volume rm "$VOLUME_NAME" 2>/dev/null || true
        echo -e "${GREEN}  ✓ Volumen eliminado (se forzará reinicialización completa)${NC}"
    else
        echo -e "${CYAN}  ⚠ Volumen no existía${NC}"
    fi

    echo ""
fi

# =============================================================================
# PASO 4: Eliminar imagen antigua
# =============================================================================
STEP_NUM=$( [ "$CLEAN_VOLUME" == "true" ] && echo "4/7" || echo "3/6" )
echo -e "${BLUE}[$STEP_NUM] Eliminando imagen antigua...${NC}"

if $DOCKER_CMD images --format '{{.Repository}}:{{.Tag}}' | grep -q "^${IMAGE_NAME}$"; then
    $DOCKER_CMD rmi "$IMAGE_NAME" 2>/dev/null || true
    echo -e "${GREEN}  ✓ Imagen eliminada${NC}"
else
    echo -e "${CYAN}  ⚠ Imagen no existía${NC}"
fi

echo ""

# =============================================================================
# PASO 5: Construir nueva imagen
# =============================================================================
STEP_NUM=$( [ "$CLEAN_VOLUME" == "true" ] && echo "5/7" || echo "4/6" )
echo -e "${BLUE}[$STEP_NUM] Construyendo nueva imagen...${NC}"
echo -e "${CYAN}  Dockerfile: $DOCKERFILE_PATH${NC}"
echo -e "${CYAN}  Imagen: $IMAGE_NAME${NC}"
echo ""
echo -e "${YELLOW}  Esto puede tardar 5-10 minutos (descarga Oracle IC + compilación)${NC}"
echo -e "${YELLOW}  Pasos: Alpine base → Oracle IC → oracle_fdw → PL/Python → rapidfuzz${NC}"
echo ""

# Construir con output completo
if $DOCKER_CMD build -f "$DOCKERFILE_PATH" -t "$IMAGE_NAME" .; then
    echo ""
    echo -e "${GREEN}  ✓ Imagen construida exitosamente${NC}"
else
    echo ""
    echo -e "${RED}  ✗ Error en la construcción de la imagen${NC}"
    echo -e "${YELLOW}  Revisa los logs arriba para detalles del error${NC}"
    exit 1
fi

echo ""

# =============================================================================
# PASO 6: Levantar nuevo contenedor
# =============================================================================
STEP_NUM=$( [ "$CLEAN_VOLUME" == "true" ] && echo "6/7" || echo "5/6" )
echo -e "${BLUE}[$STEP_NUM] Levantando nuevo contenedor PostgreSQL...${NC}"

$COMPOSE_CMD up -d postgres

echo -e "${CYAN}  Esperando a que PostgreSQL inicialice (30 segundos)...${NC}"
sleep 30

echo -e "${GREEN}  ✓ Contenedor iniciado${NC}"
echo ""

# =============================================================================
# PASO 7: Verificación
# =============================================================================
STEP_NUM=$( [ "$CLEAN_VOLUME" == "true" ] && echo "7/7" || echo "6/6" )
echo -e "${BLUE}[$STEP_NUM] Verificando instalación...${NC}"
echo ""

# Verificar que el contenedor está corriendo
if $DOCKER_CMD ps --format '{{.Names}}' | grep -q "^${CONTAINER_NAME}$"; then
    echo -e "${GREEN}  ✓ Contenedor está corriendo${NC}"
else
    echo -e "${RED}  ✗ Contenedor NO está corriendo${NC}"
    echo -e "${YELLOW}  Ver logs: $DOCKER_CMD logs $CONTAINER_NAME${NC}"
    exit 1
fi

# Verificar extensiones
echo -e "${CYAN}  Verificando extensiones instaladas...${NC}"
if $DOCKER_CMD exec "$CONTAINER_NAME" psql -U postgres -d golden_record -c "\dx" 2>/dev/null | grep -q "plpython3u"; then
    echo -e "${GREEN}    ✓ plpython3u instalado${NC}"
else
    echo -e "${YELLOW}    ⚠ plpython3u no encontrado${NC}"
fi

if $DOCKER_CMD exec "$CONTAINER_NAME" psql -U postgres -d golden_record -c "\dx" 2>/dev/null | grep -q "oracle_fdw"; then
    echo -e "${GREEN}    ✓ oracle_fdw instalado${NC}"
else
    echo -e "${YELLOW}    ⚠ oracle_fdw no encontrado${NC}"
fi

# Verificar funciones PL/Python
echo -e "${CYAN}  Verificando funciones PL/Python...${NC}"
FUNC_COUNT=$($DOCKER_CMD exec "$CONTAINER_NAME" psql -U postgres -d golden_record -t -c "SELECT COUNT(*) FROM pg_proc WHERE proname LIKE 'gr_%';" 2>/dev/null | tr -d ' ')

if [ "$FUNC_COUNT" -gt 0 ]; then
    echo -e "${GREEN}    ✓ $FUNC_COUNT funciones gr_* creadas${NC}"
else
    echo -e "${YELLOW}    ⚠ No se encontraron funciones gr_*${NC}"
fi

# Test rápido de normalización
echo -e "${CYAN}  Test rápido de normalización...${NC}"
NORM_RESULT=$($DOCKER_CMD exec "$CONTAINER_NAME" psql -U postgres -d golden_record -t -c "SELECT gr_normalize('C/ Mayor #25');" 2>/dev/null | tr -d ' ')

if [ "$NORM_RESULT" = "callemajor25" ]; then
    echo -e "${GREEN}    ✓ gr_normalize() funciona correctamente${NC}"
    echo -e "${CYAN}      'C/ Mayor #25' → '$NORM_RESULT'${NC}"
else
    echo -e "${YELLOW}    ⚠ Resultado inesperado: '$NORM_RESULT'${NC}"
fi

echo ""

# =============================================================================
# Resumen Final
# =============================================================================
echo -e "${GREEN}=============================================================================${NC}"
echo -e "${GREEN}                    ✓ Rebuild Completado${NC}"
echo -e "${GREEN}=============================================================================${NC}"
echo ""
echo -e "${CYAN}Imagen construida:${NC}    $IMAGE_NAME"
echo -e "${CYAN}Contenedor corriendo:${NC} $CONTAINER_NAME"
echo ""
echo -e "${YELLOW}Próximos pasos:${NC}"
echo ""
echo -e "  ${CYAN}# Ejecutar tests completos${NC}"
echo -e "  ./run.sh test-plpython"
echo ""
echo -e "  ${CYAN}# Ver todas las funciones creadas${NC}"
echo -e "  $DOCKER_CMD exec $CONTAINER_NAME psql -U postgres -d golden_record -c \"\df gr_*\""
echo ""
echo -e "  ${CYAN}# Verificar oracle_fdw (si Oracle está corriendo)${NC}"
echo -e "  $DOCKER_CMD exec $CONTAINER_NAME psql -U postgres -d golden_record -c \"SELECT * FROM fdw_connection_status();\""
echo ""
echo -e "  ${CYAN}# Ejecutar proceso completo de Golden Record${NC}"
echo -e "  ./run.sh run-plpython"
echo ""
echo -e "${GREEN}=============================================================================${NC}"
