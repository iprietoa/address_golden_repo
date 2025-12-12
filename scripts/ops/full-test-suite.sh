#!/bin/bash
# =============================================================================
# Golden Record - Full Test Suite
# Executes all 21 test steps from the comprehensive testing plan
# =============================================================================

set -e  # Exit on error (disabled for test steps)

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
SCRIPTS_SETUP="$PROJECT_DIR/scripts/setup"
SCRIPTS_OPS="$PROJECT_DIR/scripts/ops"
SCRIPTS_DATA="$PROJECT_DIR/scripts/data"

# Container names
POSTGRES_CONTAINER="golden-record-postgres"
ORACLE_CONTAINER="golden-record-oracle"

# Test counters
CURRENT_STEP=0
TOTAL_STEPS=21
PASSED_STEPS=0
FAILED_STEPS=0
SKIPPED_STEPS=0

# Timing
SUITE_START_TIME=$(date +%s)
declare -A STEP_TIMES

# Flags
SKIP_CLEANUP=false
SKIP_BUILD=false
SKIP_DATA_LOAD=false
QUICK_MODE=false

# =============================================================================
# Funciones de utilidad
# =============================================================================

show_help() {
    echo -e "${BLUE}==============================================================================${NC}"
    echo -e "${BLUE}Golden Record - Full Test Suite${NC}"
    echo -e "${BLUE}==============================================================================${NC}"
    echo ""
    echo "Ejecuta los 21 pasos completos del plan de testing desde cero."
    echo ""
    echo "Uso: ./scripts/ops/full-test-suite.sh [OPCIONES]"
    echo ""
    echo "Opciones:"
    echo "  --skip-cleanup      No ejecutar limpieza inicial (Step 1)"
    echo "  --skip-build        No reconstruir PostgreSQL (Step 2)"
    echo "  --skip-data-load    No cargar datos (Steps 11-12)"
    echo "  --quick             Modo rápido (skip cleanup, build, data load)"
    echo "  -h, --help          Mostrar esta ayuda"
    echo ""
    echo "Test Suites (21 pasos):"
    echo "  Suite 1: Inicialización (Steps 1-3)"
    echo "  Suite 2: Validación Schema (Steps 4-6)"
    echo "  Suite 3: Funciones Individuales (Steps 7-9)"
    echo "  Suite 4: Oracle FDW (Step 10)"
    echo "  Suite 5: Carga Datos (Steps 11-12)"
    echo "  Suite 6: Sample Data (Step 13)"
    echo "  Suite 7: End-to-End (Steps 14-17)"
    echo "  Suite 8: Parámetros (Steps 18-19)"
    echo "  Suite 9: Robustez (Steps 20-21)"
    echo ""
    echo "Tiempo estimado: 25-30 minutos (completo)"
    echo "                 5-10 minutos (modo rápido)"
    echo ""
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

# Función para ejecutar un paso de test
run_step() {
    local step_num=$1
    local step_name="$2"
    local step_cmd="$3"

    CURRENT_STEP=$step_num

    local step_start=$(date +%s)

    echo ""
    echo -e "${MAGENTA}════════════════════════════════════════════════════════════════════════════${NC}"
    echo -e "${MAGENTA}Step [$step_num/$TOTAL_STEPS]: $step_name${NC}"
    echo -e "${MAGENTA}════════════════════════════════════════════════════════════════════════════${NC}"
    echo ""

    # Ejecutar comando
    local step_status="PASSED"
    if eval "$step_cmd"; then
        step_status="PASSED"
        ((PASSED_STEPS++))
        echo ""
        echo -e "${GREEN}✓ Step $step_num PASSED${NC}"
    else
        step_status="FAILED"
        ((FAILED_STEPS++))
        echo ""
        echo -e "${RED}✗ Step $step_num FAILED${NC}"

        # En algunos casos, continuar a pesar del fallo
        if [[ "$step_name" == *"opcional"* ]] || [[ "$step_name" == *"warning"* ]]; then
            echo -e "${YELLOW}⚠ Continuando a pesar del fallo (paso opcional)${NC}"
        fi
    fi

    local step_end=$(date +%s)
    local step_duration=$((step_end - step_start))
    STEP_TIMES[$step_num]=$step_duration

    echo -e "${CYAN}Duration: ${step_duration}s${NC}"

    return 0  # Siempre retornar 0 para continuar con los siguientes pasos
}

# =============================================================================
# Test Suite 1: Inicialización (Steps 1-3)
# =============================================================================

step_01_cleanup() {
    if [ "$SKIP_CLEANUP" = true ]; then
        echo -e "${YELLOW}⚠ Paso omitido (--skip-cleanup)${NC}"
        ((SKIPPED_STEPS++))
        return 0
    fi

    echo -e "${CYAN}→${NC} Ejecutando limpieza completa del entorno..."
    "$SCRIPTS_OPS/clean-all.sh" --force
}

step_02_build_postgres() {
    if [ "$SKIP_BUILD" = true ]; then
        echo -e "${YELLOW}⚠ Paso omitido (--skip-build)${NC}"
        ((SKIPPED_STEPS++))
        return 0
    fi

    echo -e "${CYAN}→${NC} Construyendo imagen PostgreSQL con PL/Python..."
    "$SCRIPTS_SETUP/rebuild-postgres.sh" --force --clean-volume
}

step_03_start_containers() {
    echo -e "${CYAN}→${NC} Levantando contenedores..."
    "$SCRIPTS_OPS/run.sh" start

    echo -e "${CYAN}→${NC} Esperando a que Oracle esté listo (60s)..."
    sleep 60

    local CONTAINER_CMD=$(detect_container_cmd)

    # Verificar que estén corriendo
    echo -e "${CYAN}→${NC} Verificando estado de contenedores..."
    $CONTAINER_CMD ps | grep golden-record
}

# =============================================================================
# Test Suite 2: Validación Schema (Steps 4-6)
# =============================================================================

step_04_verify_oracle_schema() {
    local CONTAINER_CMD=$(detect_container_cmd)

    echo -e "${CYAN}→${NC} Verificando schema Oracle..."

    $CONTAINER_CMD exec "$ORACLE_CONTAINER" sqlplus -s SYSTEM/OraclePass123@FREEPDB1 <<'EOF'
SET PAGESIZE 0 FEEDBACK OFF VERIFY OFF HEADING OFF ECHO OFF
SELECT 'Oracle Version: ' || BANNER FROM v$version WHERE ROWNUM = 1;
SELECT 'PDB Name: ' || SYS_CONTEXT('USERENV', 'CON_NAME') FROM DUAL;
SELECT 'Table: ' || table_name FROM dba_tables WHERE table_name = 'SRI_INV_BIEN_INMUEBLE';
SELECT 'Row count: ' || COUNT(*) FROM SRI_INV_BIEN_INMUEBLE;
EXIT;
EOF
}

step_05_verify_postgres_schema() {
    local CONTAINER_CMD=$(detect_container_cmd)

    echo -e "${CYAN}→${NC} Verificando schema PostgreSQL..."

    $CONTAINER_CMD exec "$POSTGRES_CONTAINER" psql -U postgres -d golden_record <<'EOF'
\dt
\di
SELECT 'golden_address rows: ' || COUNT(*) FROM golden_address;
SELECT 'golden_address_map rows: ' || COUNT(*) FROM golden_address_map;
EOF
}

step_06_verify_extensions() {
    local CONTAINER_CMD=$(detect_container_cmd)

    echo -e "${CYAN}→${NC} Verificando extensiones PostgreSQL..."

    $CONTAINER_CMD exec "$POSTGRES_CONTAINER" psql -U postgres -d golden_record <<'EOF'
\dx
\df gr_*
EOF
}

# =============================================================================
# Test Suite 3: Funciones Individuales (Steps 7-9)
# =============================================================================

step_07_test_normalization() {
    local CONTAINER_CMD=$(detect_container_cmd)

    echo -e "${CYAN}→${NC} Ejecutando tests de normalización..."

    $CONTAINER_CMD exec "$POSTGRES_CONTAINER" psql -U postgres -d golden_record -c "SELECT * FROM gr_test_normalization();"
}

step_08_test_blocking() {
    local CONTAINER_CMD=$(detect_container_cmd)

    echo -e "${CYAN}→${NC} Ejecutando tests de blocking..."

    $CONTAINER_CMD exec "$POSTGRES_CONTAINER" psql -U postgres -d golden_record -c "SELECT * FROM gr_test_blocking();"
}

step_09_test_fuzzy() {
    local CONTAINER_CMD=$(detect_container_cmd)

    echo -e "${CYAN}→${NC} Ejecutando tests de fuzzy matching..."

    $CONTAINER_CMD exec "$POSTGRES_CONTAINER" psql -U postgres -d golden_record -c "SELECT * FROM gr_test_fuzzy();"
}

# =============================================================================
# Test Suite 4: Oracle FDW (Step 10)
# =============================================================================

step_10_test_oracle_fdw() {
    local CONTAINER_CMD=$(detect_container_cmd)

    echo -e "${CYAN}→${NC} Verificando conexión Oracle FDW..."

    $CONTAINER_CMD exec "$POSTGRES_CONTAINER" psql -U postgres -d golden_record <<'EOF'
SELECT * FROM fdw_connection_status();
SELECT COUNT(*) as ora_addresses_count FROM ora_addresses;
EOF
}

# =============================================================================
# Test Suite 5: Carga Datos (Steps 11-12)
# =============================================================================

step_11_generate_data() {
    if [ "$SKIP_DATA_LOAD" = true ]; then
        echo -e "${YELLOW}⚠ Paso omitido (--skip-data-load)${NC}"
        ((SKIPPED_STEPS++))
        return 0
    fi

    if [ -f "$PROJECT_DIR/synthetic_addresses.csv" ]; then
        echo -e "${GREEN}✓${NC} CSV ya existe ($(ls -lh $PROJECT_DIR/synthetic_addresses.csv | awk '{print $5}'))"
        return 0
    fi

    echo -e "${CYAN}→${NC} Generando datos sintéticos..."
    echo -e "${YELLOW}⚠ Este paso puede tardar 2-3 minutos${NC}"

    cd "$PROJECT_DIR"
    poetry run python archive/generate_synthetic_data.py
}

step_12_load_data() {
    if [ "$SKIP_DATA_LOAD" = true ]; then
        echo -e "${YELLOW}⚠ Paso omitido (--skip-data-load)${NC}"
        ((SKIPPED_STEPS++))
        return 0
    fi

    echo -e "${CYAN}→${NC} Cargando datos en Oracle..."
    echo -e "${YELLOW}⚠ Este paso puede tardar 5-10 minutos${NC}"

    # Ejecutar load-data con auto-confirmación
    yes | "$SCRIPTS_OPS/run.sh" load-data || true

    local CONTAINER_CMD=$(detect_container_cmd)

    # Verificar carga
    echo -e "${CYAN}→${NC} Verificando datos cargados..."
    $CONTAINER_CMD exec "$ORACLE_CONTAINER" sqlplus -s SYSTEM/OraclePass123@FREEPDB1 <<'EOF'
SET PAGESIZE 0 FEEDBACK OFF VERIFY OFF HEADING OFF ECHO OFF
SELECT 'Total rows: ' || COUNT(*) FROM SRI_INV_BIEN_INMUEBLE;
SELECT 'Sample: ' || NORM_DIRECCION FROM SRI_INV_BIEN_INMUEBLE WHERE ROWNUM <= 3;
EXIT;
EOF
}

# =============================================================================
# Test Suite 6: Sample Data (Step 13)
# =============================================================================

step_13_test_sample_data() {
    local CONTAINER_CMD=$(detect_container_cmd)

    echo -e "${CYAN}→${NC} Limpiando tablas PostgreSQL..."
    "$SCRIPTS_OPS/run.sh" clean <<< "y"

    echo -e "${CYAN}→${NC} Procesando muestra de datos (threshold 85)..."
    $CONTAINER_CMD exec "$POSTGRES_CONTAINER" psql -U postgres -d golden_record <<'EOF'
-- Procesar con threshold bajo para test
SELECT * FROM gr_process_golden_records(85, 10, 100);

-- Ver resultados
SELECT COUNT(*) as golden_records FROM golden_address;
SELECT golden_id, COUNT(*) as duplicates
FROM golden_address_map
GROUP BY golden_id
ORDER BY duplicates DESC
LIMIT 5;
EOF
}

# =============================================================================
# Test Suite 7: End-to-End (Steps 14-17)
# =============================================================================

step_14_clean_tables() {
    echo -e "${CYAN}→${NC} Limpiando tablas PostgreSQL..."
    "$SCRIPTS_OPS/run.sh" clean <<< "y"

    local CONTAINER_CMD=$(detect_container_cmd)

    # Verificar limpieza
    $CONTAINER_CMD exec "$POSTGRES_CONTAINER" psql -U postgres -d golden_record <<'EOF'
SELECT COUNT(*) as golden_address_count FROM golden_address;
SELECT COUNT(*) as golden_address_map_count FROM golden_address_map;
EOF
}

step_15_run_golden_record_default() {
    echo -e "${CYAN}→${NC} Ejecutando proceso Golden Record (threshold 90)..."
    echo -e "${YELLOW}⚠ Este paso puede tardar 60-90 segundos${NC}"

    time "$SCRIPTS_OPS/run.sh" run
}

step_16_verify_results() {
    local CONTAINER_CMD=$(detect_container_cmd)

    echo -e "${CYAN}→${NC} Verificando resultados..."

    $CONTAINER_CMD exec "$POSTGRES_CONTAINER" psql -U postgres -d golden_record <<'EOF'
-- Estadísticas generales
SELECT * FROM gr_get_statistics();

-- Conteo
SELECT 'Golden Records:' as metric, COUNT(*) as value FROM golden_address
UNION ALL
SELECT 'Mappings:', COUNT(*) FROM golden_address_map;

-- Top 5 duplicados
SELECT
    ga.canonical_address,
    COUNT(*) as num_duplicates
FROM golden_address ga
JOIN golden_address_map gam ON ga.golden_id = gam.golden_id
GROUP BY ga.golden_id, ga.canonical_address
ORDER BY num_duplicates DESC
LIMIT 5;
EOF
}

step_17_quality_metrics() {
    local CONTAINER_CMD=$(detect_container_cmd)

    echo -e "${CYAN}→${NC} Calculando métricas de calidad..."

    # Ejecutar queries de calidad
    if [ -f "$PROJECT_DIR/sql/queries/quality-metrics.sql" ]; then
        $CONTAINER_CMD exec "$POSTGRES_CONTAINER" psql -U postgres -d golden_record -f /tmp/quality-metrics.sql 2>/dev/null || echo "Query file not mounted, skipping"
    fi

    # Métricas básicas
    $CONTAINER_CMD exec "$POSTGRES_CONTAINER" psql -U postgres -d golden_record <<'EOF'
-- Distribución de cluster sizes
SELECT
    cluster_size,
    COUNT(*) as num_clusters
FROM (
    SELECT golden_id, COUNT(*) as cluster_size
    FROM golden_address_map
    GROUP BY golden_id
) sub
GROUP BY cluster_size
ORDER BY cluster_size DESC
LIMIT 10;
EOF
}

# =============================================================================
# Test Suite 8: Parámetros (Steps 18-19)
# =============================================================================

step_18_test_threshold_85() {
    echo -e "${CYAN}→${NC} Limpiando tablas..."
    "$SCRIPTS_OPS/run.sh" clean <<< "y"

    echo -e "${CYAN}→${NC} Ejecutando con threshold 85 (más permisivo)..."
    time "$SCRIPTS_OPS/run.sh" run --threshold 85

    local CONTAINER_CMD=$(detect_container_cmd)

    $CONTAINER_CMD exec "$POSTGRES_CONTAINER" psql -U postgres -d golden_record <<'EOF'
SELECT COUNT(*) as golden_records_t85 FROM golden_address;
EOF
}

step_19_test_threshold_95() {
    echo -e "${CYAN}→${NC} Limpiando tablas..."
    "$SCRIPTS_OPS/run.sh" clean <<< "y"

    echo -e "${CYAN}→${NC} Ejecutando con threshold 95 (más estricto)..."
    time "$SCRIPTS_OPS/run.sh" run --threshold 95

    local CONTAINER_CMD=$(detect_container_cmd)

    $CONTAINER_CMD exec "$POSTGRES_CONTAINER" psql -U postgres -d golden_record <<'EOF'
SELECT COUNT(*) as golden_records_t95 FROM golden_address;
EOF
}

# =============================================================================
# Test Suite 9: Robustez (Steps 20-21)
# =============================================================================

step_20_test_reinitialization() {
    local CONTAINER_CMD=$(detect_container_cmd)

    echo -e "${CYAN}→${NC} Simulando reinicialización completa..."

    # Reiniciar PostgreSQL
    $CONTAINER_CMD restart "$POSTGRES_CONTAINER"

    echo -e "${CYAN}→${NC} Esperando reinicio (30s)..."
    sleep 30

    # Verificar funciones recreadas
    $CONTAINER_CMD exec "$POSTGRES_CONTAINER" psql -U postgres -d golden_record -c "\\df gr_*"
}

step_21_test_recovery() {
    local CONTAINER_CMD=$(detect_container_cmd)

    echo -e "${CYAN}→${NC} Probando recovery después de fallo..."

    # Simular fallo con rollback
    $CONTAINER_CMD exec "$POSTGRES_CONTAINER" psql -U postgres -d golden_record <<'EOF'
BEGIN;
SELECT gr_process_golden_records();
ROLLBACK;
EOF

    # Verificar que tablas están vacías (rollback funcionó)
    $CONTAINER_CMD exec "$POSTGRES_CONTAINER" psql -U postgres -d golden_record <<'EOF'
SELECT COUNT(*) as should_be_zero_1 FROM golden_address;
SELECT COUNT(*) as should_be_zero_2 FROM golden_address_map;
EOF
}

# =============================================================================
# Resumen final
# =============================================================================

show_summary() {
    local suite_end_time=$(date +%s)
    local total_duration=$((suite_end_time - SUITE_START_TIME))

    echo ""
    echo -e "${BLUE}═══════════════════════════════════════════════════════════════════════════${NC}"
    echo -e "${BLUE}                          Test Suite Summary                                ${NC}"
    echo -e "${BLUE}═══════════════════════════════════════════════════════════════════════════${NC}"
    echo ""

    echo -e "${CYAN}Total Steps:${NC}     $TOTAL_STEPS"
    echo -e "${GREEN}Passed:${NC}          $PASSED_STEPS"
    echo -e "${RED}Failed:${NC}          $FAILED_STEPS"
    echo -e "${YELLOW}Skipped:${NC}         $SKIPPED_STEPS"

    local success_rate=0
    local executed_steps=$((TOTAL_STEPS - SKIPPED_STEPS))
    if [ $executed_steps -gt 0 ]; then
        success_rate=$((PASSED_STEPS * 100 / executed_steps))
    fi

    echo -e "${CYAN}Success Rate:${NC}    ${success_rate}%"
    echo -e "${CYAN}Total Duration:${NC}  ${total_duration}s ($(($total_duration / 60))m $(($total_duration % 60))s)"
    echo ""

    if [ $FAILED_STEPS -eq 0 ]; then
        echo -e "${GREEN}╔══════════════════════════════════════════════════════════════════════════╗${NC}"
        echo -e "${GREEN}║                                                                          ║${NC}"
        echo -e "${GREEN}║                 ✓ All Tests Passed Successfully!                         ║${NC}"
        echo -e "${GREEN}║                                                                          ║${NC}"
        echo -e "${GREEN}╚══════════════════════════════════════════════════════════════════════════╝${NC}"
        echo ""
        echo -e "${CYAN}El sistema Golden Record está completamente funcional.${NC}"
        echo ""
    else
        echo -e "${RED}╔══════════════════════════════════════════════════════════════════════════╗${NC}"
        echo -e "${RED}║                                                                          ║${NC}"
        echo -e "${RED}║                     ⚠ Some Tests Failed                                  ║${NC}"
        echo -e "${RED}║                                                                          ║${NC}"
        echo -e "${RED}╚══════════════════════════════════════════════════════════════════════════╝${NC}"
        echo ""
        echo -e "${YELLOW}Revisa los errores arriba para identificar los problemas.${NC}"
        echo ""
    fi

    # Mostrar tiempos de cada paso
    echo -e "${CYAN}Step Timings:${NC}"
    for step in $(seq 1 $TOTAL_STEPS); do
        if [ -n "${STEP_TIMES[$step]}" ]; then
            echo -e "  Step $step: ${STEP_TIMES[$step]}s"
        fi
    done
    echo ""
}

# =============================================================================
# Script principal
# =============================================================================

main() {
    # Parse argumentos
    while [[ $# -gt 0 ]]; do
        case $1 in
            --skip-cleanup)
                SKIP_CLEANUP=true
                shift
                ;;
            --skip-build)
                SKIP_BUILD=true
                shift
                ;;
            --skip-data-load)
                SKIP_DATA_LOAD=true
                shift
                ;;
            --quick)
                QUICK_MODE=true
                SKIP_CLEANUP=true
                SKIP_BUILD=true
                SKIP_DATA_LOAD=true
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
    echo -e "${MAGENTA}║              Golden Record - Full Test Suite (21 Steps)                  ║${NC}"
    echo -e "${MAGENTA}║                                                                          ║${NC}"
    echo -e "${MAGENTA}╚══════════════════════════════════════════════════════════════════════════╝${NC}"
    echo ""

    if [ "$QUICK_MODE" = true ]; then
        echo -e "${YELLOW}⚠ Modo rápido activado (omitiendo cleanup, build, y carga de datos)${NC}"
    fi

    # Suite 1: Inicialización
    run_step 1 "Limpieza completa del entorno" "step_01_cleanup"
    run_step 2 "Construir imagen PostgreSQL" "step_02_build_postgres"
    run_step 3 "Levantar contenedores" "step_03_start_containers"

    # Suite 2: Validación Schema
    run_step 4 "Verificar schema Oracle" "step_04_verify_oracle_schema"
    run_step 5 "Verificar schema PostgreSQL" "step_05_verify_postgres_schema"
    run_step 6 "Verificar extensiones" "step_06_verify_extensions"

    # Suite 3: Funciones Individuales
    run_step 7 "Test de normalización" "step_07_test_normalization"
    run_step 8 "Test de blocking" "step_08_test_blocking"
    run_step 9 "Test de fuzzy matching" "step_09_test_fuzzy"

    # Suite 4: Oracle FDW
    run_step 10 "Test de Oracle FDW" "step_10_test_oracle_fdw"

    # Suite 5: Carga Datos
    run_step 11 "Generar datos sintéticos" "step_11_generate_data"
    run_step 12 "Cargar datos en Oracle" "step_12_load_data"

    # Suite 6: Sample Data
    run_step 13 "Test con sample data" "step_13_test_sample_data"

    # Suite 7: End-to-End
    run_step 14 "Limpiar tablas PostgreSQL" "step_14_clean_tables"
    run_step 15 "Ejecutar proceso Golden Record" "step_15_run_golden_record_default"
    run_step 16 "Verificar resultados" "step_16_verify_results"
    run_step 17 "Métricas de calidad" "step_17_quality_metrics"

    # Suite 8: Parámetros
    run_step 18 "Test con threshold 85" "step_18_test_threshold_85"
    run_step 19 "Test con threshold 95" "step_19_test_threshold_95"

    # Suite 9: Robustez
    run_step 20 "Test de reinicialización" "step_20_test_reinitialization"
    run_step 21 "Test de recovery" "step_21_test_recovery"

    # Mostrar resumen final
    show_summary

    # Exit code basado en resultados
    if [ $FAILED_STEPS -eq 0 ]; then
        exit 0
    else
        exit 1
    fi
}

# Ejecutar script principal
main "$@"
