#!/bin/bash
# =============================================================================
# Wrapper para ejecutar el proceso de Golden Record
# Gestiona el entorno Docker/Podman y ejecuta el proceso Python
# =============================================================================

set -e  # Exit on error

# Colores para output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Configuración
PROJECT_DIR="/home/jiprieto/projects/citco"
POETRY_BIN="$HOME/.local/bin/poetry"
PYTHON_SCRIPT="address_golden_record_oracle_pg.py"

# Función para mostrar ayuda
show_help() {
    echo -e "${BLUE}==============================================================================${NC}"
    echo -e "${BLUE}Golden Record - Wrapper de Ejecución${NC}"
    echo -e "${BLUE}==============================================================================${NC}"
    echo ""
    echo "Uso: ./run.sh [COMANDO] [OPCIONES]"
    echo ""
    echo "Comandos:"
    echo "  start           Levantar contenedores Docker/Podman"
    echo "  stop            Parar contenedores (mantiene datos)"
    echo "  restart         Reiniciar contenedores"
    echo "  status          Ver estado de contenedores"
    echo "  logs            Ver logs de contenedores"
    echo "  load-data       Cargar datos en Oracle (ejecutar solo una vez)"
    echo "  test            Probar conexiones a bases de datos"
    echo "  run             Ejecutar proceso de Golden Record (Python externo)"
    echo "  run-plpython    Ejecutar proceso de Golden Record (PL/Python en PostgreSQL)"
    echo "  test-plpython   Probar funciones PL/Python"
    echo "  clean           Limpiar tablas de PostgreSQL"
    echo "  nuke            Eliminar TODO (contenedores + volúmenes + datos)"
    echo "  help            Mostrar esta ayuda"
    echo ""
    echo "Opciones para 'run':"
    echo "  --threshold N   Especificar threshold de fuzzy matching (default: 90)"
    echo ""
    echo "Ejemplos:"
    echo "  ./run.sh start              # Levantar contenedores"
    echo "  ./run.sh load-data          # Cargar datos en Oracle"
    echo "  ./run.sh test               # Probar conexiones"
    echo "  ./run.sh run                # Ejecutar proceso Python con threshold 90"
    echo "  ./run.sh run --threshold 85 # Ejecutar Python con threshold 85"
    echo "  ./run.sh run-plpython       # Ejecutar PL/Python con threshold 90"
    echo "  ./run.sh test-plpython      # Probar funciones PL/Python"
    echo "  ./run.sh clean              # Limpiar PostgreSQL"
    echo "  ./run.sh stop               # Parar contenedores"
    echo ""
}

# Función para verificar si estamos en el directorio correcto
check_directory() {
    if [ "$PWD" != "$PROJECT_DIR" ]; then
        echo -e "${YELLOW}Cambiando al directorio del proyecto...${NC}"
        cd "$PROJECT_DIR"
    fi
}

# Función para verificar dependencias
check_dependencies() {
    # Verificar podman-compose o docker-compose
    if command -v podman-compose &> /dev/null; then
        COMPOSE_CMD="podman-compose"
    elif command -v docker-compose &> /dev/null; then
        COMPOSE_CMD="docker-compose"
    elif docker compose version &> /dev/null 2>&1; then
        COMPOSE_CMD="docker compose"
    else
        echo -e "${RED}✗ Error: No se encontró podman-compose ni docker-compose${NC}"
        exit 1
    fi

    # Verificar Poetry
    if [ ! -f "$POETRY_BIN" ]; then
        echo -e "${RED}✗ Error: Poetry no encontrado en $POETRY_BIN${NC}"
        exit 1
    fi
}

# Función para verificar Oracle Instant Client (solo para comandos que lo necesitan)
check_oracle_client() {
    if [ ! -f "/opt/oracle/instantclient_21_9/libclntsh.so" ]; then
        echo -e "${RED}✗ Error: Oracle Instant Client no está instalado${NC}"
        echo -e "${YELLOW}  Instálalo ejecutando:${NC}"
        echo -e "${YELLOW}    sudo ./install-oracle-client.sh${NC}"
        echo ""
        echo -e "${YELLOW}  O consulta: INSTALL_ORACLE_CLIENT.md${NC}"
        exit 1
    fi

    if [ -z "$LD_LIBRARY_PATH" ] || [[ ! "$LD_LIBRARY_PATH" =~ "instantclient" ]]; then
        echo -e "${RED}✗ Error: Variable LD_LIBRARY_PATH no está configurada${NC}"
        echo -e "${YELLOW}  Ejecuta estos comandos:${NC}"
        echo -e "${YELLOW}    export LD_LIBRARY_PATH=/opt/oracle/instantclient_21_9:\$LD_LIBRARY_PATH${NC}"
        echo -e "${YELLOW}    echo 'export LD_LIBRARY_PATH=/opt/oracle/instantclient_21_9:\$LD_LIBRARY_PATH' >> ~/.zshrc${NC}"
        echo -e "${YELLOW}    source ~/.zshrc${NC}"
        echo ""
        echo -e "${YELLOW}  Luego vuelve a ejecutar este comando${NC}"
        exit 1
    fi

    echo -e "${GREEN}✓ Oracle Instant Client configurado correctamente${NC}"
}

# Función para levantar contenedores
start_containers() {
    echo -e "${BLUE}==============================================================================${NC}"
    echo -e "${BLUE}Levantando contenedores...${NC}"
    echo -e "${BLUE}==============================================================================${NC}"
    echo ""

    $COMPOSE_CMD up -d

    echo ""
    echo -e "${YELLOW}Esperando a que los contenedores estén listos...${NC}"
    echo -e "${YELLOW}Oracle puede tardar hasta 60 segundos${NC}"
    echo ""

    sleep 5
    $COMPOSE_CMD ps

    echo ""
    echo -e "${GREEN}✓ Contenedores iniciados${NC}"
    echo -e "${YELLOW}Espera ~60 segundos para que Oracle esté completamente lista${NC}"
    echo -e "${YELLOW}Luego ejecuta: ./run.sh load-data${NC}"
}

# Función para parar contenedores
stop_containers() {
    echo -e "${YELLOW}Parando contenedores (los datos se mantendrán)...${NC}"
    $COMPOSE_CMD stop
    echo -e "${GREEN}✓ Contenedores parados${NC}"
}

# Función para reiniciar contenedores
restart_containers() {
    echo -e "${YELLOW}Reiniciando contenedores...${NC}"
    $COMPOSE_CMD restart
    echo ""
    echo -e "${GREEN}✓ Contenedores reiniciados${NC}"
    sleep 3
    $COMPOSE_CMD ps
}

# Función para ver estado
show_status() {
    echo -e "${BLUE}Estado de contenedores:${NC}"
    echo ""
    $COMPOSE_CMD ps
    echo ""

    # Ver uso de recursos si docker está disponible
    if command -v docker &> /dev/null; then
        echo -e "${BLUE}Uso de recursos:${NC}"
        docker stats --no-stream golden-record-oracle golden-record-postgres 2>/dev/null || true
    fi
}

# Función para ver logs
show_logs() {
    echo -e "${BLUE}Mostrando logs (Ctrl+C para salir)...${NC}"
    echo ""
    $COMPOSE_CMD logs -f
}

# Función para cargar datos
load_data() {
    echo -e "${BLUE}==============================================================================${NC}"
    echo -e "${BLUE}Cargando datos en Oracle...${NC}"
    echo -e "${BLUE}==============================================================================${NC}"
    echo ""

    if [ ! -f "synthetic_addresses.csv" ]; then
        echo -e "${RED}✗ Error: No se encontró synthetic_addresses.csv${NC}"
        echo -e "${YELLOW}Genera los datos primero con:${NC}"
        echo -e "${YELLOW}  $POETRY_BIN run python generate_synthetic_data.py${NC}"
        exit 1
    fi

    cd docker
    ./load-data.sh
    cd ..

    echo ""
    echo -e "${GREEN}✓ Datos cargados${NC}"
    echo -e "${YELLOW}Ahora puedes ejecutar: ./run.sh test${NC}"
}

# Función para probar conexiones
test_connections() {
    echo -e "${BLUE}==============================================================================${NC}"
    echo -e "${BLUE}Probando conexiones a bases de datos...${NC}"
    echo -e "${BLUE}==============================================================================${NC}"
    echo ""

    # Verificar Oracle Instant Client
    check_oracle_client
    echo ""

    $POETRY_BIN run python $PYTHON_SCRIPT --test

    echo ""
    echo -e "${GREEN}✓ Conexiones verificadas${NC}"
    echo -e "${YELLOW}Ahora puedes ejecutar: ./run.sh run${NC}"
}

# Función para ejecutar el proceso
run_process() {
    local threshold=""

    # Parsear argumentos
    while [[ $# -gt 0 ]]; do
        case $1 in
            --threshold)
                threshold="--threshold $2"
                shift 2
                ;;
            *)
                echo -e "${RED}✗ Opción desconocida: $1${NC}"
                exit 1
                ;;
        esac
    done

    echo -e "${BLUE}==============================================================================${NC}"
    echo -e "${BLUE}Ejecutando proceso de Golden Record${NC}"
    if [ -n "$threshold" ]; then
        echo -e "${BLUE}Threshold: $2${NC}"
    else
        echo -e "${BLUE}Threshold: 90 (default)${NC}"
    fi
    echo -e "${BLUE}==============================================================================${NC}"
    echo ""

    # Verificar Oracle Instant Client
    check_oracle_client
    echo ""

    $POETRY_BIN run python $PYTHON_SCRIPT $threshold

    echo ""
    echo -e "${GREEN}==============================================================================${NC}"
    echo -e "${GREEN}✓ Proceso completado${NC}"
    echo -e "${GREEN}==============================================================================${NC}"
    echo ""
    echo -e "${YELLOW}Para ver resultados, ejecuta:${NC}"
    echo -e "${YELLOW}  docker exec -it golden-record-postgres psql -U postgres -d golden_record -c \"SELECT COUNT(*) FROM golden_address;\"${NC}"
}

# Función para limpiar PostgreSQL
clean_postgres() {
    echo -e "${YELLOW}==============================================================================${NC}"
    echo -e "${YELLOW}¿Estás seguro de que quieres limpiar las tablas de PostgreSQL?${NC}"
    echo -e "${YELLOW}Esto eliminará todos los golden records y mapeos.${NC}"
    echo -e "${YELLOW}==============================================================================${NC}"
    echo ""
    read -p "Escribe 'yes' para confirmar: " confirmation

    if [ "$confirmation" != "yes" ]; then
        echo -e "${YELLOW}Operación cancelada${NC}"
        exit 0
    fi

    echo ""
    echo -e "${YELLOW}Limpiando tablas de PostgreSQL...${NC}"

    docker exec -it golden-record-postgres psql -U postgres -d golden_record <<EOF
TRUNCATE TABLE GOLDEN_ADDRESS_MAP CASCADE;
TRUNCATE TABLE GOLDEN_ADDRESS CASCADE;
EOF

    echo ""
    echo -e "${GREEN}✓ Tablas limpiadas${NC}"
    echo -e "${YELLOW}Ahora puedes ejecutar: ./run.sh run${NC}"
}

# Función para eliminar todo
nuke_all() {
    echo -e "${RED}==============================================================================${NC}"
    echo -e "${RED}⚠️  ADVERTENCIA: Esto eliminará TODO${NC}"
    echo -e "${RED}==============================================================================${NC}"
    echo ""
    echo -e "${RED}Se eliminarán:${NC}"
    echo -e "${RED}  - Contenedores${NC}"
    echo -e "${RED}  - Volúmenes Docker${NC}"
    echo -e "${RED}  - Datos en ./data/oracle y ./data/postgres${NC}"
    echo ""
    echo -e "${RED}Tendrás que volver a cargar los datos con ./run.sh load-data${NC}"
    echo ""
    read -p "Escribe 'NUKE' para confirmar: " confirmation

    if [ "$confirmation" != "NUKE" ]; then
        echo -e "${YELLOW}Operación cancelada${NC}"
        exit 0
    fi

    echo ""
    echo -e "${RED}Eliminando contenedores y volúmenes...${NC}"
    $COMPOSE_CMD down -v

    echo ""
    echo -e "${GREEN}✓ Todo eliminado${NC}"
    echo -e "${YELLOW}Para empezar de nuevo:${NC}"
    echo -e "${YELLOW}  1. ./run.sh start${NC}"
    echo -e "${YELLOW}  2. Espera 60 segundos${NC}"
    echo -e "${YELLOW}  3. ./run.sh load-data${NC}"
    echo -e "${YELLOW}  4. ./run.sh run${NC}"
    echo ""
    echo -e "${BLUE}Nota: Los datos ahora se almacenan en volúmenes de Podman, no en ./data/${NC}"
}

# Función para probar PL/Python
test_plpython() {
    echo -e "${BLUE}==============================================================================${NC}"
    echo -e "${BLUE}Probando funciones PL/Python...${NC}"
    echo -e "${BLUE}==============================================================================${NC}"
    echo ""

    docker exec -it golden-record-postgres psql -U postgres -d golden_record <<EOF
-- Test individual functions
\echo 'Testing gr_normalize()...'
SELECT gr_normalize('C/ Mayor #25');

\echo ''
\echo 'Testing gr_blocking_key()...'
SELECT gr_blocking_key('calle mayor 25');

\echo ''
\echo 'Testing gr_fuzzy_score()...'
SELECT gr_fuzzy_score('calle mayor 25', 'c mayor 25');

\echo ''
\echo 'Running all tests...'
SELECT * FROM gr_run_all_tests();

\echo ''
\echo 'Checking oracle_fdw connection...'
SELECT * FROM fdw_connection_status();
EOF

    echo ""
    echo -e "${GREEN}✓ Tests completados${NC}"
}

# Función para ejecutar proceso PL/Python
run_plpython_process() {
    local threshold=90
    local key_length=10

    # Parsear argumentos
    while [[ $# -gt 0 ]]; do
        case $1 in
            --threshold)
                threshold="$2"
                shift 2
                ;;
            --key-length)
                key_length="$2"
                shift 2
                ;;
            *)
                echo -e "${RED}✗ Opción desconocida: $1${NC}"
                exit 1
                ;;
        esac
    done

    echo -e "${BLUE}==============================================================================${NC}"
    echo -e "${BLUE}Ejecutando proceso de Golden Record con PL/Python${NC}"
    echo -e "${BLUE}Threshold: $threshold | Blocking Key Length: $key_length${NC}"
    echo -e "${BLUE}==============================================================================${NC}"
    echo ""

    docker exec -it golden-record-postgres psql -U postgres -d golden_record <<EOF
-- Run golden record processing
SELECT * FROM gr_process_golden_records($threshold, $key_length, 5000);

-- Show statistics
\echo ''
\echo 'Statistics:'
SELECT * FROM gr_get_statistics();
EOF

    echo ""
    echo -e "${GREEN}==============================================================================${NC}"
    echo -e "${GREEN}✓ Proceso PL/Python completado${NC}"
    echo -e "${GREEN}==============================================================================${NC}"
}

# =============================================================================
# MAIN
# =============================================================================

check_directory
check_dependencies

# Si no hay argumentos, mostrar ayuda
if [ $# -eq 0 ]; then
    show_help
    exit 0
fi

# Procesar comando
case "$1" in
    start)
        start_containers
        ;;
    stop)
        stop_containers
        ;;
    restart)
        restart_containers
        ;;
    status)
        show_status
        ;;
    logs)
        show_logs
        ;;
    load-data)
        load_data
        ;;
    test)
        test_connections
        ;;
    run)
        shift  # Eliminar 'run' de los argumentos
        run_process "$@"
        ;;
    run-plpython)
        shift  # Eliminar 'run-plpython' de los argumentos
        run_plpython_process "$@"
        ;;
    test-plpython)
        test_plpython
        ;;
    clean)
        clean_postgres
        ;;
    nuke)
        nuke_all
        ;;
    help|--help|-h)
        show_help
        ;;
    *)
        echo -e "${RED}✗ Comando desconocido: $1${NC}"
        echo ""
        show_help
        exit 1
        ;;
esac
