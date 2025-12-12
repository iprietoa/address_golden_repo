#!/bin/bash
# =============================================================================
# Golden Record - Environment Validation
# Quick validation that all components are working correctly
# =============================================================================

set -e  # Exit on error

# Colores para output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
MAGENTA='\033[0;35m'
NC='\033[0m' # No Color

# Configuración
PROJECT_DIR="/home/jiprieto/projects/citco"
COMPOSE_FILE="$PROJECT_DIR/docker/compose/docker-compose.yml"

# Container names
POSTGRES_CONTAINER="golden-record-postgres"
ORACLE_CONTAINER="golden-record-oracle"

# Counters
TOTAL_CHECKS=0
PASSED_CHECKS=0
FAILED_CHECKS=0
WARNING_CHECKS=0

# =============================================================================
# Funciones de utilidad
# =============================================================================

show_help() {
    echo -e "${BLUE}==============================================================================${NC}"
    echo -e "${BLUE}Golden Record - Environment Validation${NC}"
    echo -e "${BLUE}==============================================================================${NC}"
    echo ""
    echo "Valida que todos los componentes del sistema Golden Record estén funcionando."
    echo ""
    echo "Uso: ./scripts/ops/validate-env.sh [OPCIONES]"
    echo ""
    echo "Opciones:"
    echo "  -v, --verbose     Mostrar output detallado de cada check"
    echo "  -h, --help        Mostrar esta ayuda"
    echo ""
    echo "Validaciones:"
    echo "  • Docker/Podman instalado y corriendo"
    echo "  • Contenedores corriendo (Oracle, PostgreSQL)"
    echo "  • Health checks de contenedores"
    echo "  • Conexiones a bases de datos"
    echo "  • Schema de tablas"
    echo "  • Funciones PL/Python"
    echo "  • oracle_fdw configurado"
    echo ""
}

# Función para verificar Docker/Podman
detect_container_cmd() {
    ((TOTAL_CHECKS++))
    echo -e "${CYAN}[1/10]${NC} Verificando Docker/Podman..."

    if command -v podman &> /dev/null; then
        CONTAINER_CMD="podman"
        echo -e "  ${GREEN}✓${NC} Podman instalado: $(podman --version | head -1)"
        ((PASSED_CHECKS++))
    elif command -v docker &> /dev/null; then
        CONTAINER_CMD="docker"
        echo -e "  ${GREEN}✓${NC} Docker instalado: $(docker --version)"
        ((PASSED_CHECKS++))
    else
        echo -e "  ${RED}✗${NC} No se encontró podman ni docker"
        ((FAILED_CHECKS++))
        return 1
    fi
}

# Función para verificar que los contenedores existen
check_containers_exist() {
    ((TOTAL_CHECKS++))
    echo -e "${CYAN}[2/10]${NC} Verificando contenedores existen..."

    local all_exist=true

    if $CONTAINER_CMD inspect "$POSTGRES_CONTAINER" &> /dev/null; then
        echo -e "  ${GREEN}✓${NC} $POSTGRES_CONTAINER existe"
    else
        echo -e "  ${RED}✗${NC} $POSTGRES_CONTAINER no existe"
        all_exist=false
    fi

    if $CONTAINER_CMD inspect "$ORACLE_CONTAINER" &> /dev/null; then
        echo -e "  ${GREEN}✓${NC} $ORACLE_CONTAINER existe"
    else
        echo -e "  ${RED}✗${NC} $ORACLE_CONTAINER no existe"
        all_exist=false
    fi

    if [ "$all_exist" = true ]; then
        ((PASSED_CHECKS++))
    else
        ((FAILED_CHECKS++))
        echo -e "  ${YELLOW}→${NC} Ejecuta: ${YELLOW}./scripts/ops/run.sh start${NC}"
        return 1
    fi
}

# Función para verificar que los contenedores están corriendo
check_containers_running() {
    ((TOTAL_CHECKS++))
    echo -e "${CYAN}[3/10]${NC} Verificando contenedores corriendo..."

    local all_running=true

    local pg_status=$($CONTAINER_CMD inspect "$POSTGRES_CONTAINER" --format='{{.State.Status}}' 2>/dev/null || echo "not found")
    if [ "$pg_status" = "running" ]; then
        echo -e "  ${GREEN}✓${NC} $POSTGRES_CONTAINER corriendo"
    else
        echo -e "  ${RED}✗${NC} $POSTGRES_CONTAINER no está corriendo (status: $pg_status)"
        all_running=false
    fi

    local ora_status=$($CONTAINER_CMD inspect "$ORACLE_CONTAINER" --format='{{.State.Status}}' 2>/dev/null || echo "not found")
    if [ "$ora_status" = "running" ]; then
        echo -e "  ${GREEN}✓${NC} $ORACLE_CONTAINER corriendo"
    else
        echo -e "  ${RED}✗${NC} $ORACLE_CONTAINER no está corriendo (status: $ora_status)"
        all_running=false
    fi

    if [ "$all_running" = true ]; then
        ((PASSED_CHECKS++))
    else
        ((FAILED_CHECKS++))
        echo -e "  ${YELLOW}→${NC} Ejecuta: ${YELLOW}./scripts/ops/run.sh start${NC}"
        return 1
    fi
}

# Función para verificar health checks
check_health_status() {
    ((TOTAL_CHECKS++))
    echo -e "${CYAN}[4/10]${NC} Verificando health checks..."

    local all_healthy=true

    # PostgreSQL health
    local pg_health=$($CONTAINER_CMD inspect "$POSTGRES_CONTAINER" --format='{{.State.Health.Status}}' 2>/dev/null || echo "none")
    if [ "$pg_health" = "healthy" ] || [ "$pg_health" = "none" ]; then
        if [ "$pg_health" = "none" ]; then
            echo -e "  ${YELLOW}⚠${NC} $POSTGRES_CONTAINER sin healthcheck configurado"
            ((WARNING_CHECKS++))
        else
            echo -e "  ${GREEN}✓${NC} $POSTGRES_CONTAINER healthy"
        fi
    else
        echo -e "  ${RED}✗${NC} $POSTGRES_CONTAINER unhealthy (status: $pg_health)"
        all_healthy=false
    fi

    # Oracle health
    local ora_health=$($CONTAINER_CMD inspect "$ORACLE_CONTAINER" --format='{{.State.Health.Status}}' 2>/dev/null || echo "none")
    if [ "$ora_health" = "healthy" ]; then
        echo -e "  ${GREEN}✓${NC} $ORACLE_CONTAINER healthy"
    elif [ "$ora_health" = "none" ]; then
        echo -e "  ${YELLOW}⚠${NC} $ORACLE_CONTAINER sin healthcheck configurado"
        ((WARNING_CHECKS++))
    elif [ "$ora_health" = "starting" ]; then
        # Oracle is starting - check if it's actually functional
        if $CONTAINER_CMD exec "$ORACLE_CONTAINER" sqlplus -s SYSTEM/OraclePass123@freepdb1 <<< "SELECT 1 FROM DUAL;" &> /dev/null; then
            echo -e "  ${YELLOW}⚠${NC} $ORACLE_CONTAINER healthcheck: starting (pero funcional)"
            ((WARNING_CHECKS++))
        else
            echo -e "  ${RED}✗${NC} $ORACLE_CONTAINER unhealthy (status: $ora_health)"
            all_healthy=false
        fi
    else
        echo -e "  ${RED}✗${NC} $ORACLE_CONTAINER unhealthy (status: $ora_health)"
        all_healthy=false
    fi

    if [ "$all_healthy" = true ]; then
        ((PASSED_CHECKS++))
    else
        ((FAILED_CHECKS++))
        echo -e "  ${YELLOW}→${NC} Verifica logs: ${YELLOW}./scripts/ops/run.sh logs${NC}"
        return 1
    fi
}

# Función para verificar conexión PostgreSQL
check_postgres_connection() {
    ((TOTAL_CHECKS++))
    echo -e "${CYAN}[5/10]${NC} Verificando conexión PostgreSQL..."

    if $CONTAINER_CMD exec "$POSTGRES_CONTAINER" psql -U postgres -d golden_record -c "SELECT 1;" &> /dev/null; then
        echo -e "  ${GREEN}✓${NC} Conexión PostgreSQL exitosa"
        ((PASSED_CHECKS++))
    else
        echo -e "  ${RED}✗${NC} No se pudo conectar a PostgreSQL"
        ((FAILED_CHECKS++))
        echo -e "  ${YELLOW}→${NC} Verifica: ${YELLOW}podman logs $POSTGRES_CONTAINER${NC}"
        return 1
    fi
}

# Función para verificar schema PostgreSQL
check_postgres_schema() {
    ((TOTAL_CHECKS++))
    echo -e "${CYAN}[6/10]${NC} Verificando schema PostgreSQL..."

    local tables_output=$($CONTAINER_CMD exec "$POSTGRES_CONTAINER" psql -U postgres -d golden_record -t -c "\dt" 2>/dev/null || echo "")

    local tables_found=true
    if echo "$tables_output" | grep -q "golden_address"; then
        echo -e "  ${GREEN}✓${NC} Tabla golden_address existe"
    else
        echo -e "  ${RED}✗${NC} Tabla golden_address no existe"
        tables_found=false
    fi

    if echo "$tables_output" | grep -q "golden_address_map"; then
        echo -e "  ${GREEN}✓${NC} Tabla golden_address_map existe"
    else
        echo -e "  ${RED}✗${NC} Tabla golden_address_map no existe"
        tables_found=false
    fi

    if [ "$tables_found" = true ]; then
        ((PASSED_CHECKS++))
    else
        ((FAILED_CHECKS++))
        echo -e "  ${YELLOW}→${NC} Reinicializa PostgreSQL: ${YELLOW}./scripts/setup/rebuild-postgres.sh --clean-volume${NC}"
        return 1
    fi
}

# Función para verificar funciones PL/Python
check_plpython_functions() {
    ((TOTAL_CHECKS++))
    echo -e "${CYAN}[7/10]${NC} Verificando funciones PL/Python..."

    local functions_output=$($CONTAINER_CMD exec "$POSTGRES_CONTAINER" psql -U postgres -d golden_record -t -c "\\df gr_*" 2>/dev/null || echo "")

    local key_functions=("gr_normalize" "gr_blocking_key" "gr_fuzzy_score" "gr_process_golden_records" "gr_get_statistics")
    local all_functions_exist=true

    for func in "${key_functions[@]}"; do
        if echo "$functions_output" | grep -q "$func"; then
            echo -e "  ${GREEN}✓${NC} Función $func existe"
        else
            echo -e "  ${RED}✗${NC} Función $func no existe"
            all_functions_exist=false
        fi
    done

    if [ "$all_functions_exist" = true ]; then
        ((PASSED_CHECKS++))
    else
        ((FAILED_CHECKS++))
        echo -e "  ${YELLOW}→${NC} Reinicializa PostgreSQL: ${YELLOW}./scripts/setup/rebuild-postgres.sh --clean-volume${NC}"
        return 1
    fi
}

# Función para verificar conexión Oracle
check_oracle_connection() {
    ((TOTAL_CHECKS++))
    echo -e "${CYAN}[8/10]${NC} Verificando conexión Oracle..."

    if $CONTAINER_CMD exec "$ORACLE_CONTAINER" sqlplus -s SYSTEM/OraclePass123@freepdb1 <<< "SELECT 1 FROM DUAL;" &> /dev/null; then
        echo -e "  ${GREEN}✓${NC} Conexión Oracle exitosa"
        ((PASSED_CHECKS++))
    else
        echo -e "  ${RED}✗${NC} No se pudo conectar a Oracle"
        ((FAILED_CHECKS++))
        echo -e "  ${YELLOW}→${NC} Verifica: ${YELLOW}podman logs $ORACLE_CONTAINER${NC}"
        echo -e "  ${YELLOW}→${NC} Oracle puede tardar 60-90s en inicializar"
        return 1
    fi
}

# Función para verificar schema Oracle
check_oracle_schema() {
    ((TOTAL_CHECKS++))
    echo -e "${CYAN}[9/10]${NC} Verificando schema Oracle..."

    # Use oracle_fdw to check table existence (more reliable than direct sqlplus)
    local row_count=$($CONTAINER_CMD exec "$POSTGRES_CONTAINER" psql -U postgres -d golden_record -t -c "SELECT COUNT(*) FROM ora_addresses;" 2>/dev/null | tr -d ' \n\r')

    if [ -n "$row_count" ] && [ "$row_count" -ge 0 ] 2>/dev/null; then
        echo -e "  ${GREEN}✓${NC} Tabla SRI_INV_BIEN_INMUEBLE existe (via oracle_fdw)"

        if [ "$row_count" -gt 0 ] 2>/dev/null; then
            echo -e "  ${GREEN}✓${NC} Tabla tiene datos: $row_count registros"
            ((PASSED_CHECKS++))
        else
            echo -e "  ${YELLOW}⚠${NC} Tabla está vacía (sin datos cargados)"
            echo -e "  ${YELLOW}→${NC} Carga datos: ${YELLOW}./scripts/ops/run.sh load-data${NC}"
            ((PASSED_CHECKS++))
            ((WARNING_CHECKS++))
        fi
    else
        echo -e "  ${RED}✗${NC} No se pudo verificar tabla SRI_INV_BIEN_INMUEBLE"
        echo -e "  ${YELLOW}→${NC} Verifica oracle_fdw: ${YELLOW}SELECT * FROM fdw_connection_status();${NC}"
        ((FAILED_CHECKS++))
        return 1
    fi
}

# Función para verificar oracle_fdw
check_oracle_fdw() {
    ((TOTAL_CHECKS++))
    echo -e "${CYAN}[10/10]${NC} Verificando oracle_fdw..."

    # Verificar que la función fdw_connection_status existe
    local fdw_func_exists=$($CONTAINER_CMD exec "$POSTGRES_CONTAINER" psql -U postgres -d golden_record -t -c "\\df fdw_connection_status" 2>/dev/null || echo "")

    if ! echo "$fdw_func_exists" | grep -q "fdw_connection_status"; then
        echo -e "  ${RED}✗${NC} Función fdw_connection_status no existe"
        ((FAILED_CHECKS++))
        echo -e "  ${YELLOW}→${NC} Reinicializa PostgreSQL: ${YELLOW}./scripts/setup/rebuild-postgres.sh --clean-volume${NC}"
        return 1
    fi

    # Ejecutar test de conexión FDW
    local fdw_status=$($CONTAINER_CMD exec "$POSTGRES_CONTAINER" psql -U postgres -d golden_record -t -c "SELECT can_connect FROM fdw_connection_status();" 2>/dev/null | tr -d ' \n\r' || echo "f")

    if [ "$fdw_status" = "t" ]; then
        echo -e "  ${GREEN}✓${NC} oracle_fdw puede conectar a Oracle"

        # Verificar que puede leer datos
        local fdw_rows=$($CONTAINER_CMD exec "$POSTGRES_CONTAINER" psql -U postgres -d golden_record -t -c "SELECT COUNT(*) FROM ora_addresses;" 2>/dev/null | tr -d ' \n\r' || echo "0")

        if [ "$fdw_rows" -gt 0 ] 2>/dev/null; then
            echo -e "  ${GREEN}✓${NC} oracle_fdw puede leer datos: $fdw_rows registros"
        else
            echo -e "  ${YELLOW}⚠${NC} oracle_fdw conecta pero no hay datos en Oracle"
        fi

        ((PASSED_CHECKS++))
    else
        echo -e "  ${RED}✗${NC} oracle_fdw no puede conectar a Oracle"
        ((FAILED_CHECKS++))
        echo -e "  ${YELLOW}→${NC} Verifica que Oracle esté corriendo y sea accesible"
        echo -e "  ${YELLOW}→${NC} Ejecuta: ${YELLOW}podman exec $POSTGRES_CONTAINER psql -U postgres -d golden_record -c \"SELECT * FROM fdw_connection_status();\"${NC}"
        return 1
    fi
}

# Función para mostrar resumen
show_summary() {
    echo ""
    echo -e "${BLUE}==============================================================================${NC}"
    echo -e "${BLUE}Resumen de Validación${NC}"
    echo -e "${BLUE}==============================================================================${NC}"
    echo ""

    local success_rate=0
    if [ $TOTAL_CHECKS -gt 0 ]; then
        success_rate=$((PASSED_CHECKS * 100 / TOTAL_CHECKS))
    fi

    echo -e "${CYAN}Total de validaciones:${NC} $TOTAL_CHECKS"
    echo -e "${GREEN}Exitosas:${NC}              $PASSED_CHECKS"
    echo -e "${RED}Fallidas:${NC}              $FAILED_CHECKS"
    echo -e "${YELLOW}Advertencias:${NC}          $WARNING_CHECKS"
    echo -e "${CYAN}Tasa de éxito:${NC}         ${success_rate}%"
    echo ""

    if [ $FAILED_CHECKS -eq 0 ]; then
        echo -e "${GREEN}╔══════════════════════════════════════════════════════════════════════════╗${NC}"
        echo -e "${GREEN}║                                                                          ║${NC}"
        echo -e "${GREEN}║                    ✓ Entorno completamente funcional                     ║${NC}"
        echo -e "${GREEN}║                                                                          ║${NC}"
        echo -e "${GREEN}╚══════════════════════════════════════════════════════════════════════════╝${NC}"
        echo ""

        if [ $WARNING_CHECKS -gt 0 ]; then
            echo -e "${YELLOW}Advertencias no críticas encontradas. El sistema es funcional.${NC}"
            echo ""
        fi

        echo -e "${CYAN}Próximos pasos:${NC}"
        echo -e "  ${YELLOW}→${NC} Ejecutar proceso: ${YELLOW}./scripts/ops/run.sh run${NC}"
        echo -e "  ${YELLOW}→${NC} Ver estadísticas: ${YELLOW}podman exec $POSTGRES_CONTAINER psql -U postgres -d golden_record -c \"SELECT * FROM gr_get_statistics();\"${NC}"
        echo ""
        return 0
    else
        echo -e "${RED}╔══════════════════════════════════════════════════════════════════════════╗${NC}"
        echo -e "${RED}║                                                                          ║${NC}"
        echo -e "${RED}║                      ✗ Entorno con problemas                             ║${NC}"
        echo -e "${RED}║                                                                          ║${NC}"
        echo -e "${RED}╚══════════════════════════════════════════════════════════════════════════╝${NC}"
        echo ""
        echo -e "${YELLOW}Revisa los mensajes arriba para solucionar los problemas.${NC}"
        echo ""
        return 1
    fi
}

# =============================================================================
# Script principal
# =============================================================================

main() {
    # Parse argumentos
    local VERBOSE=false
    while [[ $# -gt 0 ]]; do
        case $1 in
            -v|--verbose)
                VERBOSE=true
                shift
                ;;
            -h|--help)
                show_help
                exit 0
                ;;
            *)
                echo -e "${RED}✗ Error: Opción desconocida: $1${NC}"
                echo ""
                show_help
                exit 1
                ;;
        esac
    done

    echo ""
    echo -e "${MAGENTA}╔══════════════════════════════════════════════════════════════════════════╗${NC}"
    echo -e "${MAGENTA}║                                                                          ║${NC}"
    echo -e "${MAGENTA}║              Golden Record - Environment Validation                      ║${NC}"
    echo -e "${MAGENTA}║                                                                          ║${NC}"
    echo -e "${MAGENTA}╚══════════════════════════════════════════════════════════════════════════╝${NC}"
    echo ""

    # Ejecutar todas las validaciones
    detect_container_cmd || true
    check_containers_exist || true
    check_containers_running || true
    check_health_status || true
    check_postgres_connection || true
    check_postgres_schema || true
    check_plpython_functions || true
    check_oracle_connection || true
    check_oracle_schema || true
    check_oracle_fdw || true

    # Mostrar resumen
    show_summary
    exit_code=$?

    exit $exit_code
}

# Ejecutar script principal
main "$@"
