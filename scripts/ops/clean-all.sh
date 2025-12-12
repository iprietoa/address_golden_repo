#!/bin/bash
# =============================================================================
# Golden Record - Complete Environment Cleanup
# Removes all Docker/Podman resources (containers, images, volumes, network)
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

# Image names
POSTGRES_IMAGE="golden-record-postgres:plpython"
ORACLE_IMAGE="gvenzl/oracle-free:latest"

# Volume names
POSTGRES_VOLUME="golden-record-postgres-data"
ORACLE_VOLUME="golden-record-oracle-data"

# Network name
NETWORK_NAME="golden-record-network"

# Flags
FORCE=false
KEEP_IMAGES=false
KEEP_VOLUMES=false

# Counters para el resumen
CONTAINERS_REMOVED=0
IMAGES_REMOVED=0
VOLUMES_REMOVED=0
NETWORKS_REMOVED=0
SPACE_FREED=0

# =============================================================================
# Funciones de utilidad
# =============================================================================

show_help() {
    echo -e "${BLUE}==============================================================================${NC}"
    echo -e "${BLUE}Golden Record - Complete Environment Cleanup${NC}"
    echo -e "${BLUE}==============================================================================${NC}"
    echo ""
    echo "Elimina TODOS los recursos Docker/Podman del proyecto Golden Record."
    echo ""
    echo "Uso: ./scripts/ops/clean-all.sh [OPCIONES]"
    echo ""
    echo "Opciones:"
    echo "  --force           No pedir confirmación antes de borrar"
    echo "  --keep-images     No borrar imágenes (solo contenedores y volúmenes)"
    echo "  --keep-volumes    No borrar volúmenes (solo contenedores e imágenes)"
    echo "  -h, --help        Mostrar esta ayuda"
    echo ""
    echo "Eliminará:"
    echo "  • Contenedores: $POSTGRES_CONTAINER, $ORACLE_CONTAINER"
    echo "  • Imágenes:     $POSTGRES_IMAGE, $ORACLE_IMAGE"
    echo "  • Volúmenes:    $POSTGRES_VOLUME, $ORACLE_VOLUME"
    echo "  • Red:          $NETWORK_NAME"
    echo "  • Build cache:  Docker/Podman build cache"
    echo ""
    echo "Ejemplos:"
    echo "  ./scripts/ops/clean-all.sh                # Con confirmación"
    echo "  ./scripts/ops/clean-all.sh --force        # Sin confirmación"
    echo "  ./scripts/ops/clean-all.sh --keep-images  # Mantener imágenes"
    echo "  ./scripts/ops/clean-all.sh --keep-volumes # Mantener volúmenes"
    echo ""
    echo -e "${YELLOW}ADVERTENCIA: Esta operación no se puede deshacer.${NC}"
    echo -e "${YELLOW}            Los datos en los volúmenes se perderán permanentemente.${NC}"
    echo ""
}

# Función para verificar si estamos en el directorio correcto
check_directory() {
    if [ ! -d "$PROJECT_DIR" ]; then
        echo -e "${RED}✗ Error: Directorio del proyecto no encontrado: $PROJECT_DIR${NC}"
        exit 1
    fi

    if [ ! -f "$COMPOSE_FILE" ]; then
        echo -e "${RED}✗ Error: docker-compose.yml no encontrado: $COMPOSE_FILE${NC}"
        exit 1
    fi
}

# Función para detectar comando compose
detect_compose_cmd() {
    if command -v podman &> /dev/null; then
        CONTAINER_CMD="podman"
        if command -v podman-compose &> /dev/null; then
            COMPOSE_CMD="podman-compose"
        else
            COMPOSE_CMD="podman compose"
        fi
    elif command -v docker &> /dev/null; then
        CONTAINER_CMD="docker"
        if command -v docker-compose &> /dev/null; then
            COMPOSE_CMD="docker-compose"
        elif docker compose version &> /dev/null 2>&1; then
            COMPOSE_CMD="docker compose"
        else
            echo -e "${RED}✗ Error: No se encontró docker-compose${NC}"
            exit 1
        fi
    else
        echo -e "${RED}✗ Error: No se encontró podman ni docker${NC}"
        exit 1
    fi

    echo -e "${CYAN}ℹ Usando: $CONTAINER_CMD ($COMPOSE_CMD)${NC}"
}

# Función para obtener tamaño de un objeto antes de borrarlo
get_size() {
    local type=$1
    local name=$2
    local size=""

    case $type in
        container)
            size=$($CONTAINER_CMD inspect "$name" --format='{{.SizeRw}}' 2>/dev/null || echo "0")
            ;;
        image)
            size=$($CONTAINER_CMD images "$name" --format "{{.Size}}" 2>/dev/null | head -1 || echo "0")
            ;;
        volume)
            # Obtener el tamaño del volumen (aproximado)
            if [ "$CONTAINER_CMD" = "podman" ]; then
                local mountpoint=$($CONTAINER_CMD volume inspect "$name" --format '{{.Mountpoint}}' 2>/dev/null || echo "")
                if [ -n "$mountpoint" ] && [ -d "$mountpoint" ]; then
                    size=$(du -sh "$mountpoint" 2>/dev/null | cut -f1 || echo "unknown")
                else
                    size="unknown"
                fi
            else
                # Docker no permite acceso directo al mountpoint sin sudo
                size="unknown"
            fi
            ;;
    esac

    echo "$size"
}

# Función para listar lo que se va a eliminar
show_resources_to_delete() {
    echo -e "${BLUE}==============================================================================${NC}"
    echo -e "${BLUE}Recursos que serán eliminados:${NC}"
    echo -e "${BLUE}==============================================================================${NC}"
    echo ""

    # Contenedores
    echo -e "${CYAN}Contenedores:${NC}"
    local container_found=false
    for container in $POSTGRES_CONTAINER $ORACLE_CONTAINER; do
        if $CONTAINER_CMD inspect "$container" &> /dev/null; then
            local status=$($CONTAINER_CMD inspect "$container" --format='{{.State.Status}}')
            local size=$(get_size container "$container")
            echo -e "  ${YELLOW}✓${NC} $container (${status}) - Size: $size"
            container_found=true
        else
            echo -e "  ${GREEN}-${NC} $container (no existe)"
        fi
    done
    if [ "$container_found" = false ]; then
        echo -e "  ${GREEN}(ninguno)${NC}"
    fi
    echo ""

    # Imágenes
    if [ "$KEEP_IMAGES" = false ]; then
        echo -e "${CYAN}Imágenes:${NC}"
        local image_found=false
        for image in "$POSTGRES_IMAGE" "$ORACLE_IMAGE"; do
            if $CONTAINER_CMD images "$image" --format "{{.Repository}}:{{.Tag}}" 2>/dev/null | grep -q "^${image}$"; then
                local size=$(get_size image "$image")
                echo -e "  ${YELLOW}✓${NC} $image - Size: $size"
                image_found=true
            else
                echo -e "  ${GREEN}-${NC} $image (no existe)"
            fi
        done
        if [ "$image_found" = false ]; then
            echo -e "  ${GREEN}(ninguna)${NC}"
        fi
        echo ""
    else
        echo -e "${CYAN}Imágenes:${NC}"
        echo -e "  ${GREEN}(se mantendrán - --keep-images)${NC}"
        echo ""
    fi

    # Volúmenes
    if [ "$KEEP_VOLUMES" = false ]; then
        echo -e "${CYAN}Volúmenes:${NC}"
        local volume_found=false
        for volume in $POSTGRES_VOLUME $ORACLE_VOLUME; do
            if $CONTAINER_CMD volume inspect "$volume" &> /dev/null; then
                local size=$(get_size volume "$volume")
                echo -e "  ${YELLOW}✓${NC} $volume - Size: $size"
                volume_found=true
            else
                echo -e "  ${GREEN}-${NC} $volume (no existe)"
            fi
        done
        if [ "$volume_found" = false ]; then
            echo -e "  ${GREEN}(ninguno)${NC}"
        fi
        echo ""
    else
        echo -e "${CYAN}Volúmenes:${NC}"
        echo -e "  ${GREEN}(se mantendrán - --keep-volumes)${NC}"
        echo ""
    fi

    # Red
    echo -e "${CYAN}Red:${NC}"
    if $CONTAINER_CMD network inspect "$NETWORK_NAME" &> /dev/null; then
        echo -e "  ${YELLOW}✓${NC} $NETWORK_NAME"
    else
        echo -e "  ${GREEN}-${NC} $NETWORK_NAME (no existe)"
    fi
    echo ""

    # Build cache
    echo -e "${CYAN}Build cache:${NC}"
    echo -e "  ${YELLOW}✓${NC} Se limpiará el build cache de $CONTAINER_CMD"
    echo ""
}

# Función para pedir confirmación
ask_confirmation() {
    if [ "$FORCE" = true ]; then
        return 0
    fi

    echo -e "${RED}==============================================================================${NC}"
    echo -e "${RED}¡ADVERTENCIA!${NC}"
    echo -e "${RED}==============================================================================${NC}"
    echo -e "${YELLOW}Esta operación eliminará TODOS los recursos listados arriba.${NC}"
    echo -e "${YELLOW}Los datos en los volúmenes se perderán PERMANENTEMENTE.${NC}"
    echo ""

    # Confirmación especial si hay volúmenes con datos
    if [ "$KEEP_VOLUMES" = false ]; then
        echo -e "${RED}Los volúmenes contienen datos de bases de datos.${NC}"
        echo -e "${RED}Si continúas, perderás:${NC}"
        echo -e "${RED}  • Todos los registros en Oracle${NC}"
        echo -e "${RED}  • Todos los golden records en PostgreSQL${NC}"
        echo ""

        read -p "¿Estás SEGURO de que quieres borrar los volúmenes? (escribe 'YES' para confirmar): " confirm1
        if [ "$confirm1" != "YES" ]; then
            echo -e "${GREEN}✓ Operación cancelada${NC}"
            exit 0
        fi
    fi

    read -p "¿Continuar con la limpieza completa? (y/N): " confirm2
    if [ "$confirm2" != "y" ] && [ "$confirm2" != "Y" ]; then
        echo -e "${GREEN}✓ Operación cancelada${NC}"
        exit 0
    fi
}

# =============================================================================
# Funciones de limpieza
# =============================================================================

stop_and_remove_containers() {
    echo -e "${BLUE}[1/6] Parando y eliminando contenedores...${NC}"

    for container in $POSTGRES_CONTAINER $ORACLE_CONTAINER; do
        if $CONTAINER_CMD inspect "$container" &> /dev/null; then
            echo -e "  ${CYAN}→${NC} Parando $container..."
            $CONTAINER_CMD stop "$container" &> /dev/null || true

            echo -e "  ${CYAN}→${NC} Eliminando $container..."
            $CONTAINER_CMD rm -f "$container" &> /dev/null || true

            echo -e "  ${GREEN}✓${NC} $container eliminado"
            ((CONTAINERS_REMOVED++))
        else
            echo -e "  ${GREEN}✓${NC} $container no existe (omitido)"
        fi
    done
    echo ""
}

remove_images() {
    if [ "$KEEP_IMAGES" = true ]; then
        echo -e "${BLUE}[2/6] Imágenes (omitido - --keep-images)${NC}"
        echo ""
        return 0
    fi

    echo -e "${BLUE}[2/6] Eliminando imágenes...${NC}"

    for image in "$POSTGRES_IMAGE" "$ORACLE_IMAGE"; do
        if $CONTAINER_CMD images "$image" --format "{{.Repository}}:{{.Tag}}" 2>/dev/null | grep -q "^${image}$"; then
            echo -e "  ${CYAN}→${NC} Eliminando $image..."
            $CONTAINER_CMD rmi -f "$image" &> /dev/null || true
            echo -e "  ${GREEN}✓${NC} $image eliminado"
            ((IMAGES_REMOVED++))
        else
            echo -e "  ${GREEN}✓${NC} $image no existe (omitido)"
        fi
    done
    echo ""
}

remove_volumes() {
    if [ "$KEEP_VOLUMES" = true ]; then
        echo -e "${BLUE}[3/6] Volúmenes (omitido - --keep-volumes)${NC}"
        echo ""
        return 0
    fi

    echo -e "${BLUE}[3/6] Eliminando volúmenes...${NC}"

    for volume in $POSTGRES_VOLUME $ORACLE_VOLUME; do
        if $CONTAINER_CMD volume inspect "$volume" &> /dev/null; then
            echo -e "  ${CYAN}→${NC} Eliminando $volume..."
            $CONTAINER_CMD volume rm -f "$volume" &> /dev/null || true
            echo -e "  ${GREEN}✓${NC} $volume eliminado"
            ((VOLUMES_REMOVED++))
        else
            echo -e "  ${GREEN}✓${NC} $volume no existe (omitido)"
        fi
    done
    echo ""
}

remove_network() {
    echo -e "${BLUE}[4/6] Eliminando red...${NC}"

    if $CONTAINER_CMD network inspect "$NETWORK_NAME" &> /dev/null; then
        echo -e "  ${CYAN}→${NC} Eliminando $NETWORK_NAME..."
        $CONTAINER_CMD network rm "$NETWORK_NAME" &> /dev/null || true
        echo -e "  ${GREEN}✓${NC} $NETWORK_NAME eliminado"
        ((NETWORKS_REMOVED++))
    else
        echo -e "  ${GREEN}✓${NC} $NETWORK_NAME no existe (omitido)"
    fi
    echo ""
}

clean_build_cache() {
    echo -e "${BLUE}[5/6] Limpiando build cache...${NC}"

    if [ "$CONTAINER_CMD" = "podman" ]; then
        echo -e "  ${CYAN}→${NC} Ejecutando podman system prune..."
        $CONTAINER_CMD system prune -f &> /dev/null || true
        echo -e "  ${GREEN}✓${NC} Build cache limpiado"
    else
        echo -e "  ${CYAN}→${NC} Ejecutando docker builder prune..."
        $CONTAINER_CMD builder prune -f &> /dev/null || true
        echo -e "  ${GREEN}✓${NC} Build cache limpiado"
    fi
    echo ""
}

cleanup_dangling_resources() {
    echo -e "${BLUE}[6/6] Limpiando recursos huérfanos...${NC}"

    # Limpiar contenedores huérfanos relacionados con golden-record
    echo -e "  ${CYAN}→${NC} Buscando contenedores huérfanos..."
    local orphan_containers=$($CONTAINER_CMD ps -a --filter "name=golden-record" --format "{{.Names}}" 2>/dev/null || true)
    if [ -n "$orphan_containers" ]; then
        while IFS= read -r container; do
            echo -e "  ${CYAN}→${NC} Eliminando contenedor huérfano: $container"
            $CONTAINER_CMD rm -f "$container" &> /dev/null || true
        done <<< "$orphan_containers"
    else
        echo -e "  ${GREEN}✓${NC} No hay contenedores huérfanos"
    fi

    # Limpiar volúmenes huérfanos relacionados con golden-record
    echo -e "  ${CYAN}→${NC} Buscando volúmenes huérfanos..."
    local orphan_volumes=$($CONTAINER_CMD volume ls --filter "name=golden-record" --format "{{.Name}}" 2>/dev/null || true)
    if [ -n "$orphan_volumes" ] && [ "$KEEP_VOLUMES" = false ]; then
        while IFS= read -r volume; do
            # Solo si no es uno de nuestros volúmenes principales
            if [ "$volume" != "$POSTGRES_VOLUME" ] && [ "$volume" != "$ORACLE_VOLUME" ]; then
                echo -e "  ${CYAN}→${NC} Eliminando volumen huérfano: $volume"
                $CONTAINER_CMD volume rm -f "$volume" &> /dev/null || true
            fi
        done <<< "$orphan_volumes"
    else
        echo -e "  ${GREEN}✓${NC} No hay volúmenes huérfanos"
    fi

    # Limpiar redes huérfanas relacionadas con golden-record
    echo -e "  ${CYAN}→${NC} Buscando redes huérfanas..."
    local orphan_networks=$($CONTAINER_CMD network ls --filter "name=golden-record" --format "{{.Name}}" 2>/dev/null || true)
    if [ -n "$orphan_networks" ]; then
        while IFS= read -r network; do
            if [ "$network" != "$NETWORK_NAME" ]; then
                echo -e "  ${CYAN}→${NC} Eliminando red huérfana: $network"
                $CONTAINER_CMD network rm "$network" &> /dev/null || true
            fi
        done <<< "$orphan_networks"
    else
        echo -e "  ${GREEN}✓${NC} No hay redes huérfanas"
    fi

    echo ""
}

show_summary() {
    echo -e "${GREEN}==============================================================================${NC}"
    echo -e "${GREEN}✓ Limpieza completada exitosamente${NC}"
    echo -e "${GREEN}==============================================================================${NC}"
    echo ""
    echo -e "${CYAN}Resumen:${NC}"
    echo -e "  ${YELLOW}•${NC} Contenedores eliminados: $CONTAINERS_REMOVED"
    echo -e "  ${YELLOW}•${NC} Imágenes eliminadas:     $IMAGES_REMOVED"
    echo -e "  ${YELLOW}•${NC} Volúmenes eliminados:    $VOLUMES_REMOVED"
    echo -e "  ${YELLOW}•${NC} Redes eliminadas:        $NETWORKS_REMOVED"
    echo ""

    if [ "$KEEP_IMAGES" = true ] || [ "$KEEP_VOLUMES" = true ]; then
        echo -e "${CYAN}Recursos mantenidos:${NC}"
        if [ "$KEEP_IMAGES" = true ]; then
            echo -e "  ${GREEN}✓${NC} Imágenes (--keep-images)"
        fi
        if [ "$KEEP_VOLUMES" = true ]; then
            echo -e "  ${GREEN}✓${NC} Volúmenes (--keep-volumes)"
        fi
        echo ""
    fi

    echo -e "${BLUE}Próximos pasos:${NC}"
    echo -e "  ${CYAN}→${NC} Para reconstruir el entorno desde cero:"
    echo -e "    ${YELLOW}./scripts/setup/rebuild-postgres.sh --clean-volume${NC}"
    echo -e "    ${YELLOW}./scripts/ops/run.sh start${NC}"
    echo -e "    ${YELLOW}./scripts/ops/run.sh load-data${NC}"
    echo ""
}

# =============================================================================
# Script principal
# =============================================================================

main() {
    # Parse argumentos
    while [[ $# -gt 0 ]]; do
        case $1 in
            --force)
                FORCE=true
                shift
                ;;
            --keep-images)
                KEEP_IMAGES=true
                shift
                ;;
            --keep-volumes)
                KEEP_VOLUMES=true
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
    echo -e "${MAGENTA}║              Golden Record - Complete Environment Cleanup                ║${NC}"
    echo -e "${MAGENTA}║                                                                          ║${NC}"
    echo -e "${MAGENTA}╚══════════════════════════════════════════════════════════════════════════╝${NC}"
    echo ""

    # Verificaciones
    check_directory
    detect_compose_cmd

    echo ""

    # Mostrar lo que se va a eliminar
    show_resources_to_delete

    # Pedir confirmación
    ask_confirmation

    echo ""
    echo -e "${BLUE}==============================================================================${NC}"
    echo -e "${BLUE}Iniciando limpieza...${NC}"
    echo -e "${BLUE}==============================================================================${NC}"
    echo ""

    # Ejecutar limpieza en orden
    stop_and_remove_containers
    remove_images
    remove_volumes
    remove_network
    clean_build_cache
    cleanup_dangling_resources

    # Mostrar resumen
    show_summary
}

# Ejecutar script principal
main "$@"
