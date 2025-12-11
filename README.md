# Golden Record - Address Deduplication System

Sistema de deduplicación de direcciones mediante algoritmos de fuzzy matching y clustering. Procesa direcciones desde Oracle 19 y genera registros únicos canónicos (Golden Records) en PostgreSQL.

**✨ Dos implementaciones disponibles:**
- **PL/Python** (Recomendado) - Procesamiento dentro de PostgreSQL con stored procedures
- **Python External** (Legacy) - Script Python externo

## 🎯 Características

- **Fuente de datos:** Oracle 19 (tabla `SRI_INV_BIEN_INMUEBLE`)
- **Destino:** PostgreSQL (tablas `GOLDEN_ADDRESS` y `GOLDEN_ADDRESS_MAP`)
- **Algoritmo:** Normalización + Blocking + Fuzzy Clustering (rapidfuzz)
- **Capacidad:** Probado con 800,000 registros
- **Idiomas:** Español, Portugués, Francés, Inglés
- **Ratio de compresión:** ~6:1 (800K → 128K golden records)

## ⚡ Quick Start

### Opción A: PL/Python (Recomendado)

```bash
# 1. Construir imagen PostgreSQL con PL/Python
./scripts/setup/rebuild-postgres.sh --clean-volume

# 2. Levantar Oracle (si aún no está corriendo)
./scripts/ops/run.sh start

# 3. Cargar datos de prueba
./scripts/ops/run.sh load-data

# 4. Ejecutar proceso PL/Python
./scripts/ops/run.sh run-plpython
```

### Opción B: Python External (Legacy)

```bash
# 1. Instalar Oracle Instant Client
sudo ./install-oracle-client.sh
export LD_LIBRARY_PATH=/opt/oracle/instantclient_21_9:$LD_LIBRARY_PATH

# 2. Levantar contenedores
./scripts/ops/run.sh start

# 3. Cargar datos de prueba
./scripts/ops/run.sh load-data

# 4. Ejecutar proceso Python externo
./scripts/ops/run.sh run
```

## 📊 Resultados Típicos

- **Registros origen:** 800,000
- **Golden records generados:** ~128,000
- **Ratio de compresión:** 6.21:1
- **Tiempo de ejecución:** ~1 minuto
- **Threshold por defecto:** 90%

## 🏗️ Arquitectura

```
┌─────────────┐
│  Oracle 19  │  ← 800K direcciones
│ (SRI_INV_)  │
└──────┬──────┘
       │ cx_Oracle
       ↓
┌──────────────────────┐
│  Python Processing   │
│  - Normalización     │
│  - Blocking          │
│  - Fuzzy Clustering  │
└──────┬───────────────┘
       │ psycopg2
       ↓
┌──────────────────────┐
│  PostgreSQL 15       │
│  - GOLDEN_ADDRESS    │
│  - GOLDEN_ADDRESS_   │
│    MAP               │
└──────────────────────┘
```

## 🛠️ Tecnologías

- **Python 3.9+** con Poetry
- **Oracle XE 21c** en contenedor (Podman/Docker)
- **PostgreSQL 15** en contenedor
- **cx_Oracle** para conectividad Oracle
- **psycopg2** para conectividad PostgreSQL
- **rapidfuzz** para fuzzy string matching

## 📚 Documentación

- **[SETUP.md](SETUP.md)** - Instalación y configuración completa
- **[USAGE.md](USAGE.md)** - Guía de uso y comandos
- **[TROUBLESHOOTING.md](TROUBLESHOOTING.md)** - Solución de problemas
- **[CLAUDE.md](CLAUDE.md)** - Guía técnica para Claude Code

## 🚀 Comandos del Wrapper

El proyecto incluye un wrapper bash (`run.sh`) para simplificar todas las operaciones:

```bash
./scripts/ops/run.sh start       # Levantar contenedores
./scripts/ops/run.sh stop        # Parar contenedores (mantiene datos)
./scripts/ops/run.sh status      # Ver estado
./scripts/ops/run.sh logs        # Ver logs
./scripts/ops/run.sh load-data   # Cargar datos en Oracle
./scripts/ops/run.sh test        # Probar conexiones
./scripts/ops/run.sh run         # Ejecutar proceso
./scripts/ops/run.sh clean       # Limpiar PostgreSQL
./scripts/ops/run.sh nuke        # Eliminar todo
./scripts/ops/run.sh help        # Ver ayuda completa
```

## 🔧 Configuración

Edita `config.yaml` para personalizar:

```yaml
oracle:
  user: "SYSTEM"
  password: "OraclePass123"
  dsn: "localhost:1521/FREEPDB1"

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

## 📈 Ejemplos de Uso

### Ejecutar con threshold diferente

```bash
# Más permisivo (detecta más duplicados)
./scripts/ops/run.sh run --threshold 85

# Más estricto (menos duplicados)
./scripts/ops/run.sh run --threshold 95
```

### Ver resultados

```bash
# Estadísticas generales
docker exec -it golden-record-postgres psql -U postgres -d golden_record -c "
SELECT COUNT(*) as total_golden_records FROM GOLDEN_ADDRESS;
SELECT COUNT(*) as total_mappings FROM GOLDEN_ADDRESS_MAP;"

# Top 10 direcciones con más duplicados
docker exec -it golden-record-postgres psql -U postgres -d golden_record -c "
SELECT ga.canonical_address, COUNT(*) as num_duplicates
FROM GOLDEN_ADDRESS ga
JOIN GOLDEN_ADDRESS_MAP gam ON ga.golden_id = gam.golden_id
GROUP BY ga.golden_id, ga.canonical_address
ORDER BY num_duplicates DESC
LIMIT 10;"
```

## 🧪 Generar Datos Sintéticos

El proyecto incluye un generador de datos sintéticos:

```bash
poetry run python generate_synthetic_data.py
```

Genera 800,000 direcciones con:
- 20-30% de duplicados realistas
- Variaciones de abreviaciones, mayúsculas, espacios, typos
- Múltiples países (España, Portugal, Francia, UK/USA)

## 🐳 Gestión de Contenedores

**Nota:** El proyecto usa Podman (compatible con Docker).

```bash
# Ver contenedores
podman-compose ps

# Ver volúmenes persistentes
podman volume ls | grep golden

# Backup de volumen
podman run --rm -v golden-record-oracle-data:/source:ro \
  -v $(pwd):/backup alpine \
  tar czf /backup/oracle-backup.tar.gz -C /source .
```

## 📝 Estructura del Proyecto

```
citco/
├── run.sh                              # Wrapper principal
├── run.py                              # Wrapper Python (alternativo)
├── config.yaml                         # Configuración (no en git)
├── docker-compose.yml                  # Orquestación contenedores
├── address_golden_record_oracle_pg.py  # Script principal
├── generate_synthetic_data.py          # Generador de datos
├── test_validation.py                  # Tests unitarios
├── install-oracle-client.sh            # Instalador Oracle IC
├── docker/
│   ├── init-oracle/                   # Scripts init Oracle
│   ├── init-postgres/                 # Scripts init PostgreSQL
│   └── load-data.sh                   # Cargador de datos
└── docs → README.md, SETUP.md, USAGE.md, TROUBLESHOOTING.md, CLAUDE.md
```

## ✅ Verificación Post-Instalación

```bash
# 1. Verificar Oracle Instant Client
ls -la /opt/oracle/instantclient_21_9/libclntsh.so
echo $LD_LIBRARY_PATH

# 2. Verificar contenedores
./scripts/ops/run.sh status

# 3. Verificar conexiones
./scripts/ops/run.sh test

# 4. Ejecutar proceso
./scripts/ops/run.sh run
```

## 🤝 Contribuir

Este es un proyecto de ejemplo/demostración. Para adaptarlo a tu caso:

1. Modifica los schemas en `docker/init-*/`
2. Actualiza `config.yaml` con tus credenciales
3. Ajusta el threshold según tus necesidades
4. Personaliza la normalización en `normalize()` para tus idiomas

## 📄 Licencia

Este proyecto es de código abierto para propósitos educativos.

## 🔗 Enlaces Útiles

- [Oracle Instant Client](https://www.oracle.com/database/technologies/instant-client/downloads.html)
- [Podman Documentation](https://podman.io/docs)
- [rapidfuzz Documentation](https://maxbachmann.github.io/RapidFuzz/)
- [Poetry Documentation](https://python-poetry.org/docs/)

---

**Estado del Proyecto:** ✅ Producción - Probado con 800K registros

**Última actualización:** 2025-12-10
