#!/bin/bash
# =============================================================================
# Golden Record - Test Report Generator
# Executes validation tests and generates markdown report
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
REPORT_DIR="$PROJECT_DIR/test-reports"
TIMESTAMP=$(date +"%Y%m%d_%H%M%S")
REPORT_FILE="$REPORT_DIR/test-report-$TIMESTAMP.md"

# Container names
POSTGRES_CONTAINER="golden-record-postgres"
ORACLE_CONTAINER="golden-record-oracle"

# Counters
TOTAL_TESTS=0
PASSED_TESTS=0
FAILED_TESTS=0
SKIPPED_TESTS=0

# Timing
START_TIME=$(date +%s)

# =============================================================================
# Funciones de utilidad
# =============================================================================

show_help() {
    echo -e "${BLUE}==============================================================================${NC}"
    echo -e "${BLUE}Golden Record - Test Report Generator${NC}"
    echo -e "${BLUE}==============================================================================${NC}"
    echo ""
    echo "Ejecuta tests de validación y genera un reporte en formato markdown."
    echo ""
    echo "Uso: ./scripts/ops/test-report.sh [OPCIONES]"
    echo ""
    echo "Opciones:"
    echo "  -o, --output FILE    Archivo de salida (default: test-reports/test-report-TIMESTAMP.md)"
    echo "  -h, --help           Mostrar esta ayuda"
    echo ""
    echo "El reporte incluye:"
    echo "  • Información del entorno"
    echo "  • Resultados de cada test con timing"
    echo "  • Resumen de éxito/fallo"
    echo "  • Recomendaciones"
    echo ""
}

# Función para inicializar reporte
init_report() {
    mkdir -p "$REPORT_DIR"

    cat > "$REPORT_FILE" <<EOF
# Golden Record - Test Report

**Generated:** $(date +"%Y-%m-%d %H:%M:%S")
**Report File:** $REPORT_FILE

---

## Environment Information

EOF
}

# Función para agregar al reporte
append_report() {
    echo "$1" >> "$REPORT_FILE"
}

# Función para ejecutar un test y registrar resultado
run_test() {
    local test_name="$1"
    local test_cmd="$2"
    local test_description="$3"

    ((TOTAL_TESTS++))

    local test_start=$(date +%s)
    local test_output=""
    local test_status="PASSED"

    echo -e "${CYAN}[$TOTAL_TESTS]${NC} Ejecutando: $test_name..."

    # Ejecutar test y capturar output
    if test_output=$(eval "$test_cmd" 2>&1); then
        test_status="PASSED"
        ((PASSED_TESTS++))
        echo -e "  ${GREEN}✓${NC} PASSED"
    else
        test_status="FAILED"
        ((FAILED_TESTS++))
        echo -e "  ${RED}✗${NC} FAILED"
    fi

    local test_end=$(date +%s)
    local test_duration=$((test_end - test_start))

    # Agregar al reporte
    if [ "$test_status" = "PASSED" ]; then
        append_report "### ✅ Test: $test_name"
    else
        append_report "### ❌ Test: $test_name"
    fi

    append_report ""
    append_report "**Description:** $test_description  "
    append_report "**Status:** $test_status  "
    append_report "**Duration:** ${test_duration}s  "
    append_report ""

    if [ "$test_status" = "FAILED" ]; then
        append_report "<details>"
        append_report "<summary>Error Output</summary>"
        append_report ""
        append_report "\`\`\`"
        append_report "$test_output"
        append_report "\`\`\`"
        append_report ""
        append_report "</details>"
        append_report ""
    fi

    append_report "---"
    append_report ""
}

# Función para detectar comando de contenedor
detect_container_cmd() {
    if command -v podman &> /dev/null; then
        echo "podman"
    elif command -v docker &> /dev/null; then
        echo "docker"
    else
        echo "none"
    fi
}

# Función para obtener información del entorno
gather_env_info() {
    local CONTAINER_CMD=$(detect_container_cmd)

    append_report "- **OS:** $(uname -s) $(uname -r)"
    append_report "- **Date:** $(date)"

    if [ "$CONTAINER_CMD" != "none" ]; then
        if [ "$CONTAINER_CMD" = "podman" ]; then
            append_report "- **Container Runtime:** Podman $(podman --version 2>/dev/null | head -1)"
        else
            append_report "- **Container Runtime:** Docker $(docker --version 2>/dev/null)"
        fi
    else
        append_report "- **Container Runtime:** Not found"
    fi

    # PostgreSQL version (si está corriendo)
    if $CONTAINER_CMD inspect "$POSTGRES_CONTAINER" &> /dev/null; then
        local pg_version=$($CONTAINER_CMD exec "$POSTGRES_CONTAINER" psql -U postgres -t -c "SELECT version();" 2>/dev/null | head -1 | xargs)
        append_report "- **PostgreSQL:** ${pg_version:-Unknown}"
    else
        append_report "- **PostgreSQL:** Container not running"
    fi

    # Oracle version (si está corriendo)
    if $CONTAINER_CMD inspect "$ORACLE_CONTAINER" &> /dev/null; then
        local ora_version=$($CONTAINER_CMD exec "$ORACLE_CONTAINER" sqlplus -s SYSTEM/OraclePass123@FREEPDB1 <<< "SELECT BANNER FROM v\$version WHERE ROWNUM = 1;" 2>/dev/null | grep -i "oracle" || echo "Unknown")
        append_report "- **Oracle:** ${ora_version:-Unknown}"
    else
        append_report "- **Oracle:** Container not running"
    fi

    append_report ""
    append_report "---"
    append_report ""
    append_report "## Test Results"
    append_report ""
}

# =============================================================================
# Tests específicos
# =============================================================================

test_container_runtime() {
    local CONTAINER_CMD=$(detect_container_cmd)
    if [ "$CONTAINER_CMD" != "none" ]; then
        return 0
    else
        return 1
    fi
}

test_containers_exist() {
    local CONTAINER_CMD=$(detect_container_cmd)
    $CONTAINER_CMD inspect "$POSTGRES_CONTAINER" &> /dev/null && \
    $CONTAINER_CMD inspect "$ORACLE_CONTAINER" &> /dev/null
}

test_containers_running() {
    local CONTAINER_CMD=$(detect_container_cmd)
    local pg_status=$($CONTAINER_CMD inspect "$POSTGRES_CONTAINER" --format='{{.State.Status}}' 2>/dev/null)
    local ora_status=$($CONTAINER_CMD inspect "$ORACLE_CONTAINER" --format='{{.State.Status}}' 2>/dev/null)

    [ "$pg_status" = "running" ] && [ "$ora_status" = "running" ]
}

test_postgres_connection() {
    local CONTAINER_CMD=$(detect_container_cmd)
    $CONTAINER_CMD exec "$POSTGRES_CONTAINER" psql -U postgres -d golden_record -c "SELECT 1;" &> /dev/null
}

test_postgres_schema() {
    local CONTAINER_CMD=$(detect_container_cmd)
    local tables=$($CONTAINER_CMD exec "$POSTGRES_CONTAINER" psql -U postgres -d golden_record -t -c "\dt" 2>/dev/null)
    echo "$tables" | grep -q "golden_address" && echo "$tables" | grep -q "golden_address_map"
}

test_plpython_functions() {
    local CONTAINER_CMD=$(detect_container_cmd)
    local functions=$($CONTAINER_CMD exec "$POSTGRES_CONTAINER" psql -U postgres -d golden_record -t -c "\\df gr_*" 2>/dev/null)

    echo "$functions" | grep -q "gr_normalize" && \
    echo "$functions" | grep -q "gr_blocking_key" && \
    echo "$functions" | grep -q "gr_fuzzy_score" && \
    echo "$functions" | grep -q "gr_process_golden_records"
}

test_normalization() {
    local CONTAINER_CMD=$(detect_container_cmd)
    $CONTAINER_CMD exec "$POSTGRES_CONTAINER" psql -U postgres -d golden_record -c "SELECT * FROM gr_test_normalization();" &> /dev/null
}

test_blocking() {
    local CONTAINER_CMD=$(detect_container_cmd)
    $CONTAINER_CMD exec "$POSTGRES_CONTAINER" psql -U postgres -d golden_record -c "SELECT * FROM gr_test_blocking();" &> /dev/null
}

test_fuzzy() {
    local CONTAINER_CMD=$(detect_container_cmd)
    $CONTAINER_CMD exec "$POSTGRES_CONTAINER" psql -U postgres -d golden_record -c "SELECT * FROM gr_test_fuzzy();" &> /dev/null
}

test_oracle_connection() {
    local CONTAINER_CMD=$(detect_container_cmd)
    $CONTAINER_CMD exec "$ORACLE_CONTAINER" sqlplus -s SYSTEM/OraclePass123@FREEPDB1 <<< "SELECT 1 FROM DUAL;" &> /dev/null
}

test_oracle_schema() {
    local CONTAINER_CMD=$(detect_container_cmd)
    local table_exists=$($CONTAINER_CMD exec "$ORACLE_CONTAINER" sqlplus -s SYSTEM/OraclePass123@FREEPDB1 <<< "SET PAGESIZE 0 FEEDBACK OFF VERIFY OFF HEADING OFF ECHO OFF
SELECT COUNT(*) FROM dba_tables WHERE table_name = 'SRI_INV_BIEN_INMUEBLE';
EXIT;" 2>/dev/null | tr -d ' \n\r')

    [ "$table_exists" = "1" ]
}

test_oracle_fdw() {
    local CONTAINER_CMD=$(detect_container_cmd)
    local can_connect=$($CONTAINER_CMD exec "$POSTGRES_CONTAINER" psql -U postgres -d golden_record -t -c "SELECT can_connect FROM fdw_connection_status();" 2>/dev/null | tr -d ' \n\r')

    [ "$can_connect" = "t" ]
}

# =============================================================================
# Script principal
# =============================================================================

main() {
    # Parse argumentos
    while [[ $# -gt 0 ]]; do
        case $1 in
            -o|--output)
                REPORT_FILE="$2"
                shift 2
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
    echo -e "${MAGENTA}║              Golden Record - Test Report Generator                       ║${NC}"
    echo -e "${MAGENTA}║                                                                          ║${NC}"
    echo -e "${MAGENTA}╚══════════════════════════════════════════════════════════════════════════╝${NC}"
    echo ""

    # Inicializar reporte
    init_report
    gather_env_info

    # Ejecutar tests
    echo -e "${BLUE}Ejecutando tests...${NC}"
    echo ""

    run_test "Container Runtime" "test_container_runtime" "Verifica que Docker/Podman está instalado"
    run_test "Containers Exist" "test_containers_exist" "Verifica que los contenedores existen"
    run_test "Containers Running" "test_containers_running" "Verifica que los contenedores están corriendo"
    run_test "PostgreSQL Connection" "test_postgres_connection" "Verifica conexión a PostgreSQL"
    run_test "PostgreSQL Schema" "test_postgres_schema" "Verifica que las tablas existen"
    run_test "PL/Python Functions" "test_plpython_functions" "Verifica que las funciones PL/Python existen"
    run_test "PL/Python Normalization Test" "test_normalization" "Ejecuta tests de normalización"
    run_test "PL/Python Blocking Test" "test_blocking" "Ejecuta tests de blocking"
    run_test "PL/Python Fuzzy Test" "test_fuzzy" "Ejecuta tests de fuzzy matching"
    run_test "Oracle Connection" "test_oracle_connection" "Verifica conexión a Oracle"
    run_test "Oracle Schema" "test_oracle_schema" "Verifica que la tabla Oracle existe"
    run_test "Oracle FDW Connection" "test_oracle_fdw" "Verifica que oracle_fdw puede conectar"

    # Calcular tiempo total
    local END_TIME=$(date +%s)
    local TOTAL_DURATION=$((END_TIME - START_TIME))

    # Agregar resumen al reporte
    append_report "## Summary"
    append_report ""
    append_report "| Metric | Value |"
    append_report "|--------|-------|"
    append_report "| **Total Tests** | $TOTAL_TESTS |"
    append_report "| **Passed** | $PASSED_TESTS ✅ |"
    append_report "| **Failed** | $FAILED_TESTS ❌ |"
    append_report "| **Skipped** | $SKIPPED_TESTS ⏭️ |"

    local success_rate=0
    if [ $TOTAL_TESTS -gt 0 ]; then
        success_rate=$((PASSED_TESTS * 100 / TOTAL_TESTS))
    fi

    append_report "| **Success Rate** | ${success_rate}% |"
    append_report "| **Total Duration** | ${TOTAL_DURATION}s |"
    append_report ""

    # Recomendaciones
    if [ $FAILED_TESTS -gt 0 ]; then
        append_report "## ⚠️ Recommendations"
        append_report ""
        append_report "Some tests failed. Please review the error output above and:"
        append_report ""
        append_report "1. Check container status: \`./scripts/ops/run.sh status\`"
        append_report "2. View logs: \`./scripts/ops/run.sh logs\`"
        append_report "3. Validate environment: \`./scripts/ops/validate-env.sh\`"
        append_report "4. If needed, rebuild: \`./scripts/setup/rebuild-postgres.sh --clean-volume\`"
        append_report ""
    else
        append_report "## ✅ All Tests Passed!"
        append_report ""
        append_report "The Golden Record system is fully functional and ready to use."
        append_report ""
        append_report "**Next steps:**"
        append_report ""
        append_report "1. Load data (if not loaded): \`./scripts/ops/run.sh load-data\`"
        append_report "2. Run golden record process: \`./scripts/ops/run.sh run\`"
        append_report "3. View statistics: \`podman exec $POSTGRES_CONTAINER psql -U postgres -d golden_record -c \"SELECT * FROM gr_get_statistics();\"\`"
        append_report ""
    fi

    append_report "---"
    append_report ""
    append_report "*Report generated by Golden Record Test Suite*"

    # Mostrar resumen en consola
    echo ""
    echo -e "${BLUE}==============================================================================${NC}"
    echo -e "${BLUE}Test Summary${NC}"
    echo -e "${BLUE}==============================================================================${NC}"
    echo ""
    echo -e "${CYAN}Total Tests:${NC}    $TOTAL_TESTS"
    echo -e "${GREEN}Passed:${NC}         $PASSED_TESTS"
    echo -e "${RED}Failed:${NC}         $FAILED_TESTS"
    echo -e "${YELLOW}Skipped:${NC}        $SKIPPED_TESTS"
    echo -e "${CYAN}Success Rate:${NC}   ${success_rate}%"
    echo -e "${CYAN}Duration:${NC}       ${TOTAL_DURATION}s"
    echo ""
    echo -e "${GREEN}✓ Report saved to:${NC} $REPORT_FILE"
    echo ""

    if [ $FAILED_TESTS -eq 0 ]; then
        exit 0
    else
        exit 1
    fi
}

# Ejecutar script principal
main "$@"
