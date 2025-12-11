# 📦 Setup - Golden Record Address Deduplication System

Esta guía proporciona instrucciones completas de instalación y configuración del sistema de deduplicación de direcciones.

## 📋 Tabla de Contenidos

- [Requisitos del Sistema](#requisitos-del-sistema)
- [Instalación de Dependencias](#instalación-de-dependencias)
- [Instalación de Oracle Instant Client](#instalación-de-oracle-instant-client)
- [Configuración del Proyecto](#configuración-del-proyecto)
- [Levantar Contenedores](#levantar-contenedores)
- [Cargar Datos de Prueba](#cargar-datos-de-prueba)
- [Verificación Post-Instalación](#verificación-post-instalación)
- [Solución de Problemas Comunes](#solución-de-problemas-comunes)

---

## Requisitos del Sistema

### Hardware Mínimo

- **RAM:** 6 GB disponible
- **Disco:** 5 GB libre
- **CPU:** 2 cores (recomendado 4+)

### Software Requerido

- **Sistema Operativo:** Linux (Ubuntu 20.04+, Debian 10+) o WSL2
- **Docker/Podman:** 20.10+ o Podman 4.0+
- **Python:** 3.9 o superior
- **Poetry:** 1.5+ (gestor de dependencias Python)
- **Git:** Para clonar el repositorio

### Puertos Necesarios

- **1521:** Oracle Database
- **5432:** PostgreSQL

Verifica que estén libres:
```bash
sudo lsof -i :1521
sudo lsof -i :5432
```

---

## Instalación de Dependencias

### 1. Instalar Docker/Podman

**Ubuntu/Debian (Docker):**
```bash
# Actualizar repositorios
sudo apt-get update

# Instalar Docker
sudo apt-get install -y docker.io docker-compose

# Añadir usuario al grupo docker
sudo usermod -aG docker $USER
newgrp docker

# Verificar instalación
docker --version
docker-compose --version
```

**Ubuntu/Debian (Podman - Recomendado):**
```bash
# Instalar Podman
sudo apt-get update
sudo apt-get install -y podman podman-compose

# Verificar instalación
podman --version
podman-compose --version
```

**Nota sobre Podman:** Este proyecto usa volúmenes nombrados en lugar de bind mounts para compatibilidad con Podman rootless. Ver [Podman vs Docker](#podman-vs-docker) para más detalles.

### 2. Instalar Poetry

Poetry es el gestor de dependencias Python utilizado en el proyecto:

```bash
# Instalar Poetry
curl -sSL https://install.python-poetry.org | python3 -

# Añadir Poetry al PATH
echo 'export PATH="$HOME/.local/bin:$PATH"' >> ~/.bashrc
source ~/.bashrc

# Verificar instalación
poetry --version
```

### 3. Clonar el Repositorio

```bash
cd ~/projects
git clone <repository-url> citco
cd citco
```

### 4. Instalar Dependencias Python

```bash
# Instalar todas las dependencias del proyecto
poetry install

# Verificar instalación
poetry run python --version
```

**Dependencias instaladas:**
- `cx-Oracle 8.3.0` - Conectividad Oracle
- `psycopg2-binary 2.9.9` - Conectividad PostgreSQL
- `rapidfuzz 3.5.2` - Fuzzy string matching
- `PyYAML 6.0.3` - Configuración YAML
- `pytest` - Testing (dev)

---

## Instalación de Oracle Instant Client

Oracle Instant Client es **obligatorio** para que Python pueda conectarse a Oracle Database.

### Opción 1: Instalación Automática (Recomendada)

```bash
# Ejecutar script de instalación
sudo ./install-oracle-client.sh
```

**¿Qué hace este script?**
1. Descarga Oracle Instant Client 21.9
2. Extrae archivos a `/opt/oracle/instantclient_21_9`
3. Instala dependencia `libaio1`
4. Configura variable `LD_LIBRARY_PATH`

### Opción 2: Instalación Manual

Si prefieres hacerlo manualmente:

```bash
# 1. Descargar Instant Client
cd /tmp
wget https://download.oracle.com/otn_software/linux/instantclient/219000/instantclient-basic-linux.x64-21.9.0.0.0dbru.zip

# 2. Extraer archivos
sudo mkdir -p /opt/oracle
cd /opt/oracle
sudo unzip /tmp/instantclient-basic-linux.x64-21.9.0.0.0dbru.zip

# 3. Instalar dependencias
sudo apt-get update
sudo apt-get install -y libaio1

# 4. Para Ubuntu 24.04: crear symlink para libaio
sudo ln -s /usr/lib/x86_64-linux-gnu/libaio.so.1t64 /usr/lib/x86_64-linux-gnu/libaio.so.1

# 5. Configurar variable de entorno
echo 'export LD_LIBRARY_PATH=/opt/oracle/instantclient_21_9:$LD_LIBRARY_PATH' >> ~/.zshrc
source ~/.zshrc

# 6. Verificar configuración
echo $LD_LIBRARY_PATH
ls -la /opt/oracle/instantclient_21_9/libclntsh.so
```

### Verificación de Oracle Instant Client

```bash
# Test de importación cx_Oracle
poetry run python -c "import cx_Oracle; print('✓ cx_Oracle funciona:', cx_Oracle.version)"
```

Debe mostrar:
```
✓ cx_Oracle funciona: 8.3.0
```

---

## Configuración del Proyecto

### 1. Archivo de Configuración

Crea el archivo `config.yaml` con tus credenciales:

```bash
cp config_example.yaml config.yaml
```

Edita `config.yaml`:

```yaml
oracle:
  user: "SYSTEM"
  password: "OraclePass123"
  dsn: "localhost:1521/XEPDB1"

postgresql:
  dbname: "golden_record"
  user: "postgres"
  password: "PostgresPass123"
  host: "localhost"
  port: 5432

algorithm:
  fuzzy_threshold: 90        # 0-100, mayor = más estricto
  blocking_key_length: 10    # Longitud de clave de bloque
  batch_size: 5000          # Registros por lote
```

**Nota:** Las credenciales por defecto funcionan con los contenedores Docker incluidos. Cámbialas si usas bases de datos externas.

### 2. Generar Datos Sintéticos (Opcional)

Si quieres probar el sistema con datos de ejemplo:

```bash
poetry run python generate_synthetic_data.py
```

Esto genera:
- `synthetic_addresses.csv` (99 MB, 800K registros)
- `load_addresses.ctl` (control file SQL*Loader)

**Características de los datos:**
- 800,000 direcciones sintéticas
- 20-30% duplicados realistas
- 4 países: España, Portugal, Francia, UK/USA
- Variaciones: abreviaciones, mayúsculas, espacios, typos

---

## Levantar Contenedores

### Usando el Wrapper (Recomendado)

```bash
./run.sh start
```

**Tiempo de espera:**
- PostgreSQL: ~10 segundos
- Oracle: ~60 segundos (primera vez puede tardar 2-3 minutos)

### Manualmente

```bash
# Con Podman
podman-compose up -d

# Con Docker
docker-compose up -d
```

### Verificar Estado

```bash
./run.sh status
```

Debe mostrar:
```
NAME                    STATUS
golden-record-oracle    Up (healthy)
golden-record-postgres  Up (healthy)
```

### Ver Logs

```bash
# Ver logs en tiempo real
./run.sh logs

# Ver solo logs de Oracle
podman logs golden-record-oracle -f

# Ver solo logs de PostgreSQL
podman logs golden-record-postgres -f
```

**Busca estas líneas en los logs:**

**Oracle:**
```
DATABASE IS READY TO USE!
```

**PostgreSQL:**
```
database system is ready to accept connections
```

---

## Cargar Datos de Prueba

Una vez que los contenedores estén listos:

```bash
./run.sh load-data
```

**¿Qué hace este comando?**
1. Verifica que Oracle esté lista
2. Copia `synthetic_addresses.csv` al contenedor
3. Ejecuta SQL*Loader para cargar 800K registros
4. Muestra estadísticas

**Tiempo estimado:** 5-10 minutos

**Output esperado:**
```
✓ Contenedor Oracle está corriendo
✓ Oracle está lista y aceptando conexiones
✓ Archivo encontrado: ../synthetic_addresses.csv
✓ Copiando archivo al contenedor...
✓ Ejecutando SQL*Loader...
✓ CARGA COMPLETADA EXITOSAMENTE
  Registros cargados: 800000
```

---

## Verificación Post-Instalación

### 1. Verificar Conexiones a Bases de Datos

```bash
./run.sh test
```

**Output esperado:**
```
✓ Oracle Instant Client configurado correctamente

Probando conexiones...

[Oracle]
  ✔ Conexión exitosa
  ✔ Registros en SRI_INV_BIEN_INMUEBLE: 800,000

[PostgreSQL]
  ✔ Conexión exitosa
  ✔ Tablas encontradas: golden_address, golden_address_map
```

### 2. Verificar Datos en Oracle

```bash
docker exec -it golden-record-oracle sqlplus SYSTEM/OraclePass123@XEPDB1 <<EOF
SELECT COUNT(*) as total_records FROM SRI_INV_BIEN_INMUEBLE;
SELECT COUNT(DISTINCT CODPAI) as countries FROM SRI_INV_BIEN_INMUEBLE;
SELECT COUNT(DISTINCT NORM_DIRECCION) as unique_addresses FROM SRI_INV_BIEN_INMUEBLE;
EXIT;
EOF
```

Debe mostrar:
- `TOTAL_RECORDS`: 800,000
- `COUNTRIES`: 4
- `UNIQUE_ADDRESSES`: ~218,966

### 3. Verificar Tablas en PostgreSQL

```bash
docker exec -it golden-record-postgres psql -U postgres -d golden_record -c "\dt"
```

Debe mostrar:
```
              List of relations
 Schema |        Name         | Type  |  Owner
--------+---------------------+-------+----------
 public | golden_address      | table | postgres
 public | golden_address_map  | table | postgres
```

### 4. Checklist de Verificación Completa

- [ ] Podman/Docker instalado y corriendo
- [ ] Poetry instalado (`poetry --version`)
- [ ] Oracle Instant Client instalado (`ls /opt/oracle/instantclient_21_9/libclntsh.so`)
- [ ] Variable `LD_LIBRARY_PATH` configurada (`echo $LD_LIBRARY_PATH`)
- [ ] Contenedores levantados y healthy (`./run.sh status`)
- [ ] Datos cargados en Oracle (800K registros)
- [ ] Tablas creadas en PostgreSQL
- [ ] Conexiones Python funcionando (`./run.sh test`)
- [ ] `config.yaml` existe y tiene credenciales correctas
- [ ] Puertos 1521 y 5432 libres

---

## Solución de Problemas Comunes

### Error: Oracle Instant Client No Encontrado

**Síntoma:**
```
DPI-1047: Cannot locate a 64-bit Oracle Client library: "libclntsh.so: cannot open shared object file"
```

**Solución:**
```bash
# Verificar instalación
ls -la /opt/oracle/instantclient_21_9/libclntsh.so

# Configurar variable
export LD_LIBRARY_PATH=/opt/oracle/instantclient_21_9:$LD_LIBRARY_PATH

# Añadir a shell RC
echo 'export LD_LIBRARY_PATH=/opt/oracle/instantclient_21_9:$LD_LIBRARY_PATH' >> ~/.zshrc
source ~/.zshrc
```

### Error: libaio.so.1 No Encontrado (Ubuntu 24.04)

**Síntoma:**
```
DPI-1047: Cannot locate a 64-bit Oracle Client library: "libaio.so.1: cannot open shared object file"
```

**Solución:**
```bash
# Ubuntu 24.04 usa libaio.so.1t64 en lugar de libaio.so.1
sudo ln -s /usr/lib/x86_64-linux-gnu/libaio.so.1t64 /usr/lib/x86_64-linux-gnu/libaio.so.1
```

### Oracle Tarda Mucho en Iniciar

**Solución:**
```bash
# Ver logs para monitorear progreso
podman logs golden-record-oracle -f

# Espera hasta ver:
# DATABASE IS READY TO USE!
```

**Primera ejecución:** Oracle puede tardar 2-3 minutos en inicializar la base de datos.

### Puertos 1521 o 5432 Ya en Uso

**Síntoma:**
```
Error: bind: address already in use
```

**Solución:**
```bash
# Ver qué está usando el puerto
sudo lsof -i :1521
sudo lsof -i :5432

# Opción 1: Detener el servicio conflictivo
sudo systemctl stop postgresql

# Opción 2: Cambiar puertos en docker-compose.yml
# Editar sección ports:
#   - "1522:1521"  # Usar puerto 1522 en el host
#   - "5433:5432"  # Usar puerto 5433 en el host
```

### Permisos de Podman (Rootless)

Este proyecto usa **volúmenes nombrados** en lugar de bind mounts para evitar problemas de permisos con Podman rootless.

**Los datos se almacenan en:**
- `golden-record-oracle-data` (volumen Podman)
- `golden-record-postgres-data` (volumen Podman)

**Ver ubicación real:**
```bash
podman volume inspect golden-record-oracle-data | grep Mountpoint
```

**Hacer backup:**
```bash
# Oracle
podman run --rm \
  -v golden-record-oracle-data:/source:ro \
  -v $(pwd):/backup \
  alpine tar czf /backup/oracle-backup.tar.gz -C /source .

# PostgreSQL
podman run --rm \
  -v golden-record-postgres-data:/source:ro \
  -v $(pwd):/backup \
  alpine tar czf /backup/postgres-backup.tar.gz -C /source .
```

### Error: Tabla SRI_INV_BIEN_INMUEBLE No Existe

**Síntoma:**
```
ORA-04043: object SRI_INV_BIEN_INMUEBLE does not exist
```

**Causa:** Scripts de inicialización no se ejecutaron automáticamente.

**Solución:**
```bash
# Ejecutar script de schema manualmente
docker exec -it golden-record-oracle sqlplus SYSTEM/OraclePass123@XEPDB1 <<EOF
@/docker-entrypoint-initdb.d/01-create-schema.sql
EXIT;
EOF
```

### Contenedores No Inician

**Solución:**
```bash
# Ver logs detallados
./run.sh logs

# Reintentar
./run.sh stop
./run.sh start

# Si persiste, reiniciar desde cero
./run.sh nuke
./run.sh start
```

---

## Podman vs Docker

Este proyecto es compatible con ambos, pero tiene diferencias:

### Podman (Usado en este Proyecto)

**Ventajas:**
- Rootless (más seguro)
- No requiere daemon
- Compatible con Docker

**Consideraciones:**
- Usa volúmenes nombrados (no bind mounts)
- Comandos: `podman-compose` en lugar de `docker-compose`
- El wrapper `run.sh` detecta automáticamente Podman

### Docker

Si usas Docker, todos los comandos funcionan igual:
```bash
./run.sh start   # Funciona con Docker y Podman
./run.sh test    # Funciona con ambos
./run.sh run     # Funciona con ambos
```

---

## Estructura de Datos

### Volúmenes Persistentes

Los datos persisten entre reinicios en estos volúmenes:

```bash
# Listar volúmenes
podman volume ls | grep golden-record

# golden-record-oracle-data    - Datos de Oracle (tablespaces, datafiles)
# golden-record-postgres-data  - Datos de PostgreSQL (tablas, índices)
```

### Directorios del Proyecto

```
citco/
├── docker/
│   ├── init-oracle/           # Scripts de inicialización Oracle
│   │   └── 01-create-schema.sql
│   ├── init-postgres/         # Scripts de inicialización PostgreSQL
│   │   └── 01-create-schema.sql
│   └── load-data.sh           # Script de carga de datos
├── config.yaml                # Configuración (no en git)
├── synthetic_addresses.csv    # Datos sintéticos (generado)
├── load_addresses.ctl         # Control file SQL*Loader
└── pyproject.toml             # Dependencias Poetry
```

---

## Credenciales por Defecto

**Oracle:**
- Host: `localhost`
- Puerto: `1521`
- Service: `XEPDB1`
- Usuario: `SYSTEM`
- Password: `OraclePass123`

**PostgreSQL:**
- Host: `localhost`
- Puerto: `5432`
- Database: `golden_record`
- Usuario: `postgres`
- Password: `PostgresPass123`

**⚠️ IMPORTANTE:** Estas credenciales son para desarrollo local. En producción, usa credenciales seguras y gestión de secretos apropiada.

---

## Siguiente Paso

Una vez completada la instalación y verificación, consulta [USAGE.md](USAGE.md) para aprender a ejecutar el proceso de deduplicación.

**Comando rápido para ejecutar:**
```bash
./run.sh run
```

---

**Última actualización:** 2025-12-10
