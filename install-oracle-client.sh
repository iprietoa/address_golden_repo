#!/bin/bash
# =============================================================================
# Script para instalar Oracle Instant Client en Linux
# =============================================================================

set -e

GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m'

echo -e "${GREEN}==============================================================================${NC}"
echo -e "${GREEN}Instalación de Oracle Instant Client 21.9${NC}"
echo -e "${GREEN}==============================================================================${NC}"
echo ""

# Detectar distribución
if [ -f /etc/os-release ]; then
    . /etc/os-release
    OS=$ID
    VERSION=$VERSION_ID
else
    echo -e "${RED}No se pudo detectar la distribución${NC}"
    exit 1
fi

echo -e "${YELLOW}Distribución detectada: $OS $VERSION${NC}"
echo ""

# Descargar Instant Client
DOWNLOAD_URL="https://download.oracle.com/otn_software/linux/instantclient/219000/instantclient-basic-linux.x64-21.9.0.0.0dbru.zip"
TEMP_DIR="/tmp/oracle-instant-client"

echo -e "${YELLOW}[1/5] Descargando Oracle Instant Client...${NC}"
mkdir -p "$TEMP_DIR"
cd "$TEMP_DIR"

if [ -f "instantclient-basic-linux.x64-21.9.0.0.0dbru.zip" ]; then
    echo -e "${GREEN}  ✓ Archivo ya descargado${NC}"
else
    wget -q --show-progress "$DOWNLOAD_URL" || {
        echo -e "${RED}  ✗ Error al descargar. Descarga manualmente desde:${NC}"
        echo -e "${RED}    $DOWNLOAD_URL${NC}"
        exit 1
    }
    echo -e "${GREEN}  ✓ Descarga completa${NC}"
fi
echo ""

# Instalar
echo -e "${YELLOW}[2/5] Instalando Oracle Instant Client...${NC}"
sudo mkdir -p /opt/oracle
cd /opt/oracle
sudo unzip -q "$TEMP_DIR/instantclient-basic-linux.x64-21.9.0.0.0dbru.zip" || {
    echo -e "${RED}  ✗ Error al descomprimir${NC}"
    exit 1
}
echo -e "${GREEN}  ✓ Archivos extraídos en /opt/oracle/instantclient_21_9${NC}"
echo ""

# Instalar dependencias según distro
echo -e "${YELLOW}[3/5] Instalando dependencias...${NC}"
if [ "$OS" = "ubuntu" ] || [ "$OS" = "debian" ]; then
    sudo apt-get update -qq
    sudo apt-get install -y -qq libaio1 libaio-dev || true
elif [ "$OS" = "fedora" ] || [ "$OS" = "rhel" ] || [ "$OS" = "centos" ]; then
    sudo dnf install -y -q libaio || sudo yum install -y -q libaio || true
fi
echo -e "${GREEN}  ✓ Dependencias instaladas${NC}"
echo ""

# Configurar LD_LIBRARY_PATH
echo -e "${YELLOW}[4/5] Configurando variables de entorno...${NC}"

# Detectar shell
if [ -n "$ZSH_VERSION" ]; then
    SHELL_RC="$HOME/.zshrc"
elif [ -n "$BASH_VERSION" ]; then
    SHELL_RC="$HOME/.bashrc"
else
    SHELL_RC="$HOME/.profile"
fi

# Añadir a shell rc si no existe
if ! grep -q "instantclient_21_9" "$SHELL_RC" 2>/dev/null; then
    echo "" >> "$SHELL_RC"
    echo "# Oracle Instant Client" >> "$SHELL_RC"
    echo "export LD_LIBRARY_PATH=/opt/oracle/instantclient_21_9:\$LD_LIBRARY_PATH" >> "$SHELL_RC"
    echo -e "${GREEN}  ✓ Variable añadida a $SHELL_RC${NC}"
else
    echo -e "${GREEN}  ✓ Variable ya existe en $SHELL_RC${NC}"
fi

# Configurar para la sesión actual
export LD_LIBRARY_PATH=/opt/oracle/instantclient_21_9:$LD_LIBRARY_PATH
echo -e "${GREEN}  ✓ Variable configurada para esta sesión${NC}"
echo ""

# Verificar instalación
echo -e "${YELLOW}[5/5] Verificando instalación...${NC}"
if [ -f "/opt/oracle/instantclient_21_9/libclntsh.so" ]; then
    echo -e "${GREEN}  ✓ libclntsh.so encontrado${NC}"
else
    echo -e "${RED}  ✗ libclntsh.so no encontrado${NC}"
    exit 1
fi

echo ""
echo -e "${GREEN}==============================================================================${NC}"
echo -e "${GREEN}✓ Oracle Instant Client instalado correctamente${NC}"
echo -e "${GREEN}==============================================================================${NC}"
echo ""
echo -e "${YELLOW}IMPORTANTE: Debes recargar tu shell o ejecutar:${NC}"
echo -e "${YELLOW}  source $SHELL_RC${NC}"
echo ""
echo -e "${YELLOW}O exportar la variable manualmente:${NC}"
echo -e "${YELLOW}  export LD_LIBRARY_PATH=/opt/oracle/instantclient_21_9:\$LD_LIBRARY_PATH${NC}"
echo ""
echo -e "${YELLOW}Luego prueba la conexión:${NC}"
echo -e "${YELLOW}  ./run.sh test${NC}"
echo ""

# Limpiar
rm -rf "$TEMP_DIR"
