# 🔧 Troubleshooting - Golden Record Address Deduplication System

Esta guía proporciona soluciones a problemas comunes que puedes encontrar al usar el sistema.

## 📋 Tabla de Contenidos

- [Problemas de Oracle Instant Client](#problemas-de-oracle-instant-client)
- [Problemas de Contenedores](#problemas-de-contenedores)
- [Problemas de Conexión a Bases de Datos](#problemas-de-conexión-a-bases-de-datos)
- [Problemas con Podman](#problemas-con-podman)
- [Problemas de Permisos](#problemas-de-permisos)
- [Problemas de Rendimiento](#problemas-de-rendimiento)
- [Problemas con Poetry y Dependencias](#problemas-con-poetry-y-dependencias)
- [Problemas al Cargar Datos](#problemas-al-cargar-datos)
- [Comandos de Diagnóstico](#comandos-de-diagnóstico)

---

## Problemas de Oracle Instant Client

### Error: Cannot locate Oracle Client library "libclntsh.so"

**Síntoma:**
```
DPI-1047: Cannot locate a 64-bit Oracle Client library: "libclntsh.so: cannot open shared object file: No such file or directory"
```

**Causa:** Oracle Instant Client no está instalado o la variable `LD_LIBRARY_PATH` no está configurada.

**Solución:**

```bash
# 1. Verificar si está instalado
ls -la /opt/oracle/instantclient_21_9/libclntsh.so

# Si no existe, instalar:
sudo ./install-oracle-client.sh

# 2. Configurar variable de entorno
export LD_LIBRARY_PATH=/opt/oracle/instantclient_21_9:$LD_LIBRARY_PATH

# 3. Añadir a tu shell RC para que persista
echo 'export LD_LIBRARY_PATH=/opt/oracle/instantclient_21_9:$LD_LIBRARY_PATH' >> ~/.zshrc
source ~/.zshrc

# 4. Verificar
echo $LD_LIBRARY_PATH
./run.sh test
```

### Error: Cannot locate Oracle Client library "libaio.so.1" (Ubuntu 24.04)

**Síntoma:**
```
DPI-1047: Cannot locate a 64-bit Oracle Client library: "libaio.so.1: cannot open shared object file: No such file or directory"
```

**Causa:** Ubuntu 24.04 usa `libaio.so.1t64` en lugar de `libaio.so.1`.

**Solución:**

```bash
# Crear symlink
sudo ln -s /usr/lib/x86_64-linux-gnu/libaio.so.1t64 /usr/lib/x86_64-linux-gnu/libaio.so.1

# Verificar
ls -la /usr/lib/x86_64-linux-gnu/libaio.so.1

# Probar de nuevo
./run.sh test
```

### Error: cx_Oracle ImportError

**Síntoma:**
```python
ImportError: No module named 'cx_Oracle'
```

**Causa:** El paquete cx_Oracle no está instalado en el entorno virtual.

**Solución:**

```bash
# Reinstalar dependencias
poetry install

# Verificar instalación
poetry run python -c "import cx_Oracle; print('✓ cx_Oracle:', cx_Oracle.version)"
```

---

## Problemas de Contenedores

### Oracle Tarda Mucho en Iniciar

**Síntoma:** El contenedor de Oracle permanece en estado "starting" por más de 2-3 minutos.

**Causa:** Oracle necesita inicializar la base de datos, especialmente en el primer arranque.

**Solución:**

```bash
# Ver logs para monitorear progreso
./run.sh logs

# O solo Oracle
podman logs golden-record-oracle -f

# Buscar esta línea:
# DATABASE IS READY TO USE!

# Tiempo esperado:
# - Primera vez: 2-3 minutos
# - Arranques posteriores: 60-90 segundos
```

**Si después de 5 minutos sigue sin iniciar:**

```bash
# Ver últimas 50 líneas de logs
podman logs golden-record-oracle --tail 50

# Reiniciar contenedor
./run.sh restart

# Si persiste, eliminar y recrear
./run.sh nuke
./run.sh start
```

### Contenedores No Inician

**Síntoma:**
```
Error: bind: address already in use
```

**Causa:** Los puertos 1521 o 5432 están siendo usados por otro servicio.

**Solución:**

```bash
# Identificar qué está usando los puertos
sudo lsof -i :1521
sudo lsof -i :5432

# Opción 1: Detener el servicio conflictivo
sudo systemctl stop postgresql  # Si es PostgreSQL local
sudo systemctl stop oracle      # Si es Oracle local

# Opción 2: Cambiar puertos en docker-compose.yml
# Editar la sección ports:
#   oracle:
#     ports:
#       - "1522:1521"  # Usar puerto 1522 en el host
#   postgres:
#     ports:
#       - "5433:5432"  # Usar puerto 5433 en el host

# Luego actualizar config.yaml con los nuevos puertos
# y reiniciar
./run.sh nuke
./run.sh start
```

### Contenedor en Estado "Unhealthy"

**Síntoma:**
```
NAME                    STATUS
golden-record-oracle    Up (unhealthy)
```

**Solución:**

```bash
# Ver logs del contenedor
./run.sh logs

# Ver health check específico
docker inspect golden-record-oracle | grep -A 10 Health

# Reiniciar contenedor
./run.sh restart

# Si persiste, verificar recursos
docker stats
# Asegúrate de tener suficiente RAM disponible
```

### Error: No space left on device

**Síntoma:**
```
Error: write /var/lib/containers/...: no space left on device
```

**Causa:** Disco lleno o volúmenes de Podman/Docker ocupan mucho espacio.

**Solución:**

```bash
# Ver espacio en disco
df -h

# Ver uso de volúmenes
podman volume ls
podman system df

# Limpiar volúmenes no usados
podman volume prune

# Limpiar todo el sistema Podman (cuidado!)
podman system prune -a --volumes

# Eliminar volúmenes del proyecto y recrear
./run.sh nuke
./run.sh start
```

---

## Problemas de Conexión a Bases de Datos

### Error: ORA-12541: TNS:no listener

**Síntoma:**
```
cx_Oracle.DatabaseError: ORA-12541: TNS:no listener
```

**Causa:** Oracle no está escuchando en el puerto 1521 o el contenedor no está corriendo.

**Solución:**

```bash
# Verificar que el contenedor esté corriendo
./run.sh status

# Si no está corriendo
./run.sh start

# Verificar logs de Oracle
podman logs golden-record-oracle --tail 30

# Probar conexión directa
docker exec -it golden-record-oracle sqlplus SYSTEM/OraclePass123@XEPDB1

# Si no funciona, reiniciar
./run.sh restart
```

### Error: ORA-04043: object does not exist

**Síntoma:**
```
ORA-04043: object SRI_INV_BIEN_INMUEBLE does not exist
```

**Causa:** La tabla no fue creada o no se cargaron los datos.

**Solución:**

```bash
# Opción 1: Verificar si la tabla existe
docker exec -it golden-record-oracle sqlplus SYSTEM/OraclePass123@XEPDB1 <<EOF
SELECT table_name FROM user_tables WHERE table_name = 'SRI_INV_BIEN_INMUEBLE';
EXIT;
EOF

# Si no existe, crear schema manualmente
docker exec -it golden-record-oracle sqlplus SYSTEM/OraclePass123@XEPDB1 <<EOF
@/docker-entrypoint-initdb.d/01-create-schema.sql
EXIT;
EOF

# Opción 2: Eliminar y recrear contenedores
./run.sh nuke
./run.sh start
sleep 60
./run.sh load-data
```

### Error: PostgreSQL Connection Refused

**Síntoma:**
```
psycopg2.OperationalError: could not connect to server: Connection refused
```

**Causa:** PostgreSQL no está escuchando o el contenedor no está corriendo.

**Solución:**

```bash
# Verificar estado
./run.sh status

# Ver logs de PostgreSQL
podman logs golden-record-postgres --tail 30

# Buscar:
# "database system is ready to accept connections"

# Reiniciar PostgreSQL
podman-compose restart postgres

# Probar conexión directa
docker exec -it golden-record-postgres psql -U postgres -d golden_record -c "SELECT 1;"
```

### Error: Password authentication failed

**Síntoma:**
```
psycopg2.OperationalError: FATAL: password authentication failed for user "postgres"
```

**Causa:** Credenciales incorrectas en `config.yaml`.

**Solución:**

```bash
# Verificar credenciales en config.yaml
cat config.yaml

# Deben coincidir con docker-compose.yml
cat docker-compose.yml | grep -A 5 POSTGRES_PASSWORD

# Si las cambiaste, debes recrear los contenedores
./run.sh nuke
./run.sh start
```

---

## Problemas con Podman

### Error: podman-compose: command not found

**Síntoma:**
```
bash: podman-compose: command not found
```

**Causa:** podman-compose no está instalado.

**Solución:**

```bash
# Instalar podman-compose
pip3 install podman-compose

# O usar el gestor de paquetes
sudo apt-get install podman-compose  # Ubuntu/Debian
sudo dnf install podman-compose      # Fedora

# Verificar instalación
podman-compose --version

# El wrapper run.sh detecta automáticamente el comando disponible
./run.sh start
```

### Error: Permission Denied al Usar Volúmenes

**Síntoma:**
```
ERROR: Cannot create folder : errno=13 : Permission denied : /opt/oracle/oradata/XE
```

**Causa:** Problema de permisos en Podman rootless con bind mounts.

**Solución:** El proyecto ya usa volúmenes nombrados para evitar este problema.

```bash
# Verificar que docker-compose.yml usa volúmenes nombrados
cat docker-compose.yml | grep -A 2 "volumes:"

# Debe mostrar:
#   - oracle-data:/opt/oracle/oradata
#   - postgres-data:/var/lib/postgresql/data

# Si tienes bind mounts antiguos (./data/oracle), actualizar:
# 1. Hacer backup
cp -r data/ data_backup_$(date +%Y%m%d)/

# 2. Eliminar y recrear
./run.sh nuke
./run.sh start
```

### Error: Short-Name Resolution

**Síntoma:**
```
Error: short-name "container-registry.oracle.com/database/express" did not resolve to an alias
```

**Causa:** Podman requiere registry completamente calificado.

**Solución:** El docker-compose.yml ya tiene los nombres completos. Verificar:

```bash
# Ver imágenes en docker-compose.yml
cat docker-compose.yml | grep image:

# Deben incluir el registry completo:
# container-registry.oracle.com/database/express:21.3.0-xe
# postgres:15-alpine
```

---

## Problemas de Permisos

### Error: Cannot execute binary file

**Síntoma:**
```
bash: ./run.sh: cannot execute binary file
```

**Causa:** El archivo no tiene permisos de ejecución.

**Solución:**

```bash
# Dar permisos de ejecución
chmod +x run.sh
chmod +x docker/load-data.sh

# Verificar
ls -la run.sh

# Ejecutar
./run.sh start
```

### Error: Permission Denied al Acceder a /opt/oracle

**Síntoma:**
```
ls: cannot access '/opt/oracle/instantclient_21_9': Permission denied
```

**Causa:** Permisos incorrectos en el directorio de Oracle Instant Client.

**Solución:**

```bash
# Dar permisos de lectura
sudo chmod -R 755 /opt/oracle/instantclient_21_9

# Verificar
ls -la /opt/oracle/instantclient_21_9/libclntsh.so

# Debe mostrar permisos de lectura para todos
```

---

## Problemas de Rendimiento

### El Proceso Es Muy Lento

**Síntoma:** El proceso tarda más de 30 minutos para 800K registros.

**Causas Posibles:**
1. Recursos insuficientes (RAM/CPU)
2. Threshold muy bajo (muchas comparaciones)
3. Blocking key length muy corta

**Solución:**

```bash
# 1. Verificar recursos disponibles
docker stats golden-record-oracle golden-record-postgres

# Debe tener:
# - Oracle: 2GB+ RAM disponible
# - PostgreSQL: 512MB+ RAM disponible

# 2. Aumentar threshold para reducir comparaciones
./run.sh clean
./run.sh run --threshold 95  # Más rápido, menos duplicados detectados

# 3. Ajustar blocking_key_length en config.yaml
# Cambiar de 10 a 15 (bloques más pequeños = más rápido)

# 4. Aumentar batch_size en config.yaml
# Cambiar de 5000 a 10000 (menos inserciones)
```

### Oracle Se Queda Sin Memoria

**Síntoma:**
```
ORA-04031: unable to allocate memory
```

**Solución:**

```bash
# Aumentar memoria para Oracle en docker-compose.yml
# Editar sección:
#   oracle:
#     deploy:
#       resources:
#         limits:
#           memory: 4G  # Aumentar de 2G a 4G

# Reiniciar
./run.sh nuke
./run.sh start
```

---

## Problemas con Poetry y Dependencias

### Error: Poetry not found

**Síntoma:**
```
bash: poetry: command not found
```

**Solución:**

```bash
# Verificar ubicación de Poetry
ls -la ~/.local/bin/poetry

# Si no existe, instalar
curl -sSL https://install.python-poetry.org | python3 -

# Añadir al PATH
echo 'export PATH="$HOME/.local/bin:$PATH"' >> ~/.zshrc
source ~/.zshrc

# Verificar
poetry --version
```

### Error al Instalar Dependencias

**Síntoma:**
```
Poetry could not find a pyproject.toml file
```

**Solución:**

```bash
# Asegurarse de estar en el directorio correcto
cd /home/jiprieto/projects/citco

# Verificar que existe pyproject.toml
ls -la pyproject.toml

# Instalar dependencias
poetry install

# Si persiste, limpiar y reinstalar
rm -rf .venv poetry.lock
poetry install
```

### Error: ModuleNotFoundError

**Síntoma:**
```python
ModuleNotFoundError: No module named 'rapidfuzz'
```

**Solución:**

```bash
# Reinstalar dependencias
poetry install

# Verificar que están instaladas
poetry show

# Ejecutar con poetry run
poetry run python address_golden_record_oracle_pg.py --test

# O activar el entorno virtual
poetry shell
python address_golden_record_oracle_pg.py --test
```

---

## Problemas al Cargar Datos

### Error: synthetic_addresses.csv Not Found

**Síntoma:**
```
Error: No se encontró synthetic_addresses.csv
```

**Solución:**

```bash
# Generar datos sintéticos
poetry run python generate_synthetic_data.py

# Verificar que se creó el archivo
ls -lh synthetic_addresses.csv

# Debe mostrar ~99MB

# Cargar datos
./run.sh load-data
```

### SQL*Loader Falla

**Síntoma:**
```
SQL*Loader-500: Unable to open file (synthetic_addresses.csv)
```

**Solución:**

```bash
# Verificar que el archivo existe
ls -lh synthetic_addresses.csv

# Verificar permisos
chmod 644 synthetic_addresses.csv

# Ejecutar script de carga manualmente
cd docker
./load-data.sh

# Ver logs detallados
cat logs/load_addresses.log
```

### Carga Se Detiene a Mitad

**Síntoma:** La carga muestra "50000 registros..." pero se detiene.

**Solución:**

```bash
# Ver logs de Oracle
podman logs golden-record-oracle --tail 100

# Verificar espacio en disco
df -h

# Reiniciar y recargar
./run.sh restart
sleep 30
./run.sh load-data
```

---

## Comandos de Diagnóstico

### Verificación Completa del Sistema

```bash
#!/bin/bash
echo "===== DIAGNÓSTICO DEL SISTEMA ====="
echo ""

echo "1. Verificar Podman/Docker:"
podman --version || docker --version
podman-compose --version || docker-compose --version
echo ""

echo "2. Verificar Python y Poetry:"
python3 --version
poetry --version
echo ""

echo "3. Verificar Oracle Instant Client:"
ls -la /opt/oracle/instantclient_21_9/libclntsh.so
echo "LD_LIBRARY_PATH=$LD_LIBRARY_PATH"
echo ""

echo "4. Verificar Contenedores:"
podman ps || docker ps
echo ""

echo "5. Verificar Volúmenes:"
podman volume ls | grep golden-record || docker volume ls | grep golden-record
echo ""

echo "6. Verificar Conexiones:"
./run.sh test
echo ""

echo "7. Verificar Recursos:"
free -h
df -h | grep -E "Filesystem|/$"
echo ""

echo "===== FIN DEL DIAGNÓSTICO ====="
```

Guardar como `diagnose.sh`, dar permisos y ejecutar:

```bash
chmod +x diagnose.sh
./diagnose.sh
```

### Ver Información Detallada de un Contenedor

```bash
# Información completa
docker inspect golden-record-oracle

# Solo estado
docker inspect golden-record-oracle | grep -A 10 State

# Solo health check
docker inspect golden-record-oracle | grep -A 10 Health

# Solo volúmenes
docker inspect golden-record-oracle | grep -A 10 Mounts
```

### Logs Detallados

```bash
# Ver logs con timestamps
podman logs golden-record-oracle --timestamps

# Ver logs desde hace 10 minutos
podman logs golden-record-oracle --since 10m

# Seguir logs en tiempo real
podman logs golden-record-oracle -f

# Guardar logs a archivo
podman logs golden-record-oracle > oracle-logs-$(date +%Y%m%d).txt
```

---

## Soluciones Rápidas (Cheat Sheet)

| Problema | Comando Rápido |
|----------|----------------|
| Oracle IC no encontrado | `sudo ./install-oracle-client.sh` |
| LD_LIBRARY_PATH no configurado | `export LD_LIBRARY_PATH=/opt/oracle/instantclient_21_9:$LD_LIBRARY_PATH` |
| Contenedores no inician | `./run.sh nuke && ./run.sh start` |
| Oracle tarda mucho | `podman logs golden-record-oracle -f` (espera "DATABASE IS READY") |
| Puerto en uso | `sudo lsof -i :1521` o `sudo lsof -i :5432` |
| Tabla no existe | `./run.sh nuke && ./run.sh start && ./run.sh load-data` |
| Sin espacio en disco | `podman system prune -a --volumes` |
| Poetry no encontrado | `curl -sSL https://install.python-poetry.org \| python3 -` |
| Dependencias faltantes | `poetry install` |
| Proceso muy lento | `./run.sh run --threshold 95` |
| libaio.so.1 no encontrado (Ubuntu 24.04) | `sudo ln -s /usr/lib/x86_64-linux-gnu/libaio.so.1t64 /usr/lib/x86_64-linux-gnu/libaio.so.1` |

---

## Obtener Ayuda Adicional

Si ninguna de estas soluciones funciona:

1. **Ver logs detallados:**
   ```bash
   ./run.sh logs > full-logs.txt
   ```

2. **Ejecutar diagnóstico completo:**
   ```bash
   ./diagnose.sh > diagnostic-report.txt
   ```

3. **Revisar documentación:**
   - [SETUP.md](SETUP.md) - Instalación
   - [USAGE.md](USAGE.md) - Guía de uso
   - [CLAUDE.md](CLAUDE.md) - Detalles técnicos

4. **Crear un issue en GitHub** con:
   - Salida de `./diagnose.sh`
   - Logs relevantes
   - Descripción del problema
   - Pasos para reproducir

---

**Última actualización:** 2025-12-10
