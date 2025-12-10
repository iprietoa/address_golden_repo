# 🚀 Guía de Uso - Golden Record Address Deduplication System

Esta guía proporciona instrucciones detalladas sobre cómo usar el sistema de deduplicación de direcciones.

## 📋 Tabla de Contenidos

- [Uso del Wrapper run.sh](#uso-del-wrapper-runsh)
- [Flujo de Trabajo Completo](#flujo-de-trabajo-completo)
- [Comandos Disponibles](#comandos-disponibles)
- [Ejemplos de Uso](#ejemplos-de-uso)
- [Configuración del Algoritmo](#configuración-del-algoritmo)
- [Consultas de Resultados](#consultas-de-resultados)
- [Operaciones Comunes](#operaciones-comunes)
- [Uso Avanzado](#uso-avanzado)

---

## Uso del Wrapper run.sh

El proyecto incluye un wrapper bash que simplifica todas las operaciones. Es la forma recomendada de usar el sistema.

### Ver Ayuda

```bash
./run.sh help
```

### Verificar Estado

```bash
./run.sh status
```

Muestra:
- Estado de contenedores (running/stopped/healthy)
- Uso de recursos (CPU, memoria)
- Puertos expuestos

---

## Flujo de Trabajo Completo

### Primera Ejecución (Setup Inicial)

```bash
# 1. Levantar contenedores
./run.sh start

# 2. Esperar a que Oracle esté lista (~60 segundos)
# Ver logs: ./run.sh logs

# 3. Cargar datos de prueba (800K registros)
./run.sh load-data

# 4. Probar conexiones
./run.sh test

# 5. Ejecutar proceso de deduplicación
./run.sh run
```

**Tiempo total estimado:** ~25-30 minutos
- Levantar contenedores: 1-2 minutos
- Cargar datos: 5-10 minutos
- Ejecutar proceso: 15-20 minutos

### Ejecuciones Posteriores

Si ya tienes los datos cargados y solo quieres reejecutar el proceso:

```bash
# Verificar estado
./run.sh status

# Si los contenedores están parados, levantarlos
./run.sh start

# Limpiar resultados anteriores (opcional)
./run.sh clean

# Ejecutar proceso
./run.sh run
```

### Comando Todo-en-Uno (Primera Vez)

```bash
./run.sh start && sleep 60 && ./run.sh load-data && ./run.sh test && ./run.sh run
```

---

## Comandos Disponibles

### Gestión de Contenedores

| Comando | Descripción | Tiempo |
|---------|-------------|--------|
| `./run.sh start` | Levantar contenedores | 1-2 min |
| `./run.sh stop` | Parar contenedores (mantiene datos) | 10 seg |
| `./run.sh restart` | Reiniciar contenedores | 1-2 min |
| `./run.sh status` | Ver estado y recursos | Instantáneo |
| `./run.sh logs` | Ver logs en tiempo real | Continuo |

### Gestión de Datos

| Comando | Descripción | Tiempo |
|---------|-------------|--------|
| `./run.sh load-data` | Cargar 800K registros en Oracle | 5-10 min |
| `./run.sh test` | Probar conexiones a ambas BD | 5 seg |
| `./run.sh clean` | Limpiar tablas de PostgreSQL | 5 seg |
| `./run.sh nuke` | Eliminar TODO (requiere confirmación) | 30 seg |

### Ejecución del Proceso

| Comando | Descripción | Tiempo |
|---------|-------------|--------|
| `./run.sh run` | Ejecutar con threshold default (90) | 15-20 min |
| `./run.sh run --threshold 85` | Ejecutar con threshold 85 (más permisivo) | 15-20 min |
| `./run.sh run --threshold 95` | Ejecutar con threshold 95 (más estricto) | 15-20 min |

---

## Ejemplos de Uso

### Ejemplo 1: Primera Instalación Completa

```bash
# Paso a paso con verificaciones
cd ~/projects/citco

# Levantar contenedores
./run.sh start

# Ver logs hasta que Oracle esté lista
./run.sh logs
# Buscar: "DATABASE IS READY TO USE!"
# Presiona Ctrl+C cuando lo veas

# Cargar datos
./run.sh load-data
# Output: ✓ CARGA COMPLETADA EXITOSAMENTE - Registros cargados: 800000

# Probar conexiones
./run.sh test
# Output: ✔ Conexión exitosa para Oracle y PostgreSQL

# Ejecutar proceso
./run.sh run
# Output: ✓ Proceso completado (128,754 golden records generados)
```

### Ejemplo 2: Reejecutar con Threshold Diferente

```bash
# Limpiar resultados anteriores
./run.sh clean
# Confirmación: Escribe 'yes' para confirmar: yes

# Ejecutar con threshold más permisivo
./run.sh run --threshold 85

# Ver resultados
docker exec -it golden-record-postgres psql -U postgres -d golden_record -c "
SELECT COUNT(*) as golden_records FROM GOLDEN_ADDRESS;
"
```

### Ejemplo 3: Comparar Diferentes Thresholds

```bash
# Función para comparar thresholds
compare_thresholds() {
    for threshold in 85 90 95; do
        echo "========== Threshold $threshold =========="
        ./run.sh clean <<< "yes"
        ./run.sh run --threshold $threshold

        docker exec -it golden-record-postgres psql -U postgres -d golden_record -c "
        SELECT
            $threshold as threshold,
            COUNT(DISTINCT golden_id) as golden_records,
            COUNT(*) as total_mappings,
            ROUND(COUNT(*) / COUNT(DISTINCT golden_id)::numeric, 2) as avg_dups
        FROM GOLDEN_ADDRESS_MAP;
        "
        echo ""
    done
}

compare_thresholds
```

### Ejemplo 4: Monitoreo en Tiempo Real

```bash
# Terminal 1: Ejecutar proceso
./run.sh run

# Terminal 2: Ver logs
./run.sh logs

# Terminal 3: Ver recursos
watch -n 5 'docker stats --no-stream golden-record-oracle golden-record-postgres'
```

### Ejemplo 5: Backup y Restore

```bash
# Hacer backup de volúmenes
podman run --rm \
  -v golden-record-oracle-data:/source:ro \
  -v $(pwd):/backup \
  alpine tar czf /backup/oracle-backup-$(date +%Y%m%d).tar.gz -C /source .

podman run --rm \
  -v golden-record-postgres-data:/source:ro \
  -v $(pwd):/backup \
  alpine tar czf /backup/postgres-backup-$(date +%Y%m%d).tar.gz -C /source .

# Restaurar desde backup (contenedores deben estar parados)
./run.sh stop

podman run --rm \
  -v golden-record-postgres-data:/dest \
  -v $(pwd):/backup \
  alpine tar xzf /backup/postgres-backup-20251210.tar.gz -C /dest

./run.sh start
```

### Ejemplo 6: Uso en Producción con Cron

```bash
# Editar crontab
crontab -e

# Añadir línea para ejecutar cada noche a las 2am
0 2 * * * cd /home/jiprieto/projects/citco && ./run.sh clean <<< "yes" && ./run.sh run >> /var/log/golden-record.log 2>&1
```

---

## Configuración del Algoritmo

### Archivo config.yaml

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
  fuzzy_threshold: 90        # Ajustar entre 80-95
  blocking_key_length: 10    # Caracteres para blocking
  batch_size: 5000          # Registros por lote
```

### Parámetro fuzzy_threshold

Controla qué tan similares deben ser dos direcciones para considerarse duplicados:

| Threshold | Comportamiento | Casos de Uso |
|-----------|----------------|--------------|
| **80-85** | Muy permisivo - Detecta más duplicados, puede incluir falsos positivos | Testing, exploración inicial |
| **90** | **Balanceado - Recomendado para producción** | Uso general |
| **95-100** | Muy estricto - Solo duplicados exactos, puede perder verdaderos duplicados | Cuando se requiere alta precisión |

**Ejemplos de matching:**

Con threshold 90:
- ✅ "Calle Mayor 25" ≈ "C/ MAYOR 25" (match)
- ✅ "Avenida Libertad" ≈ "Av Libertad" (match)
- ❌ "Calle Mayor 25" ≠ "Calle Menor 25" (no match)

### Parámetro blocking_key_length

Número de caracteres usados para crear bloques:

| Longitud | Efecto |
|----------|--------|
| **5** | Bloques grandes - Más comparaciones, más lento, puede detectar más variantes |
| **10** | **Balanceado - Recomendado** |
| **15** | Bloques pequeños - Menos comparaciones, más rápido, puede perder algunas variantes |

### Parámetro batch_size

Registros procesados por lote al insertar en PostgreSQL:

| Tamaño | Efecto |
|--------|--------|
| **1000** | Inserciones más frecuentes, menor uso de memoria |
| **5000** | **Balanceado - Recomendado** |
| **10000** | Menos inserciones, mayor uso de memoria, más rápido |

---

## Consultas de Resultados

### Estadísticas Generales

```bash
docker exec -it golden-record-postgres psql -U postgres -d golden_record -c "
SELECT
    COUNT(DISTINCT golden_id) as golden_records,
    COUNT(*) as total_mappings,
    ROUND(COUNT(*) / COUNT(DISTINCT golden_id)::numeric, 2) as avg_dups_per_golden
FROM GOLDEN_ADDRESS_MAP;
"
```

### Top 10 Direcciones con Más Duplicados

```bash
docker exec -it golden-record-postgres psql -U postgres -d golden_record -c "
SELECT
    ga.canonical_address,
    COUNT(*) as num_duplicates
FROM GOLDEN_ADDRESS ga
JOIN GOLDEN_ADDRESS_MAP gam ON ga.golden_id = gam.golden_id
GROUP BY ga.golden_id, ga.canonical_address
ORDER BY num_duplicates DESC
LIMIT 10;
"
```

### Distribución de Duplicados

```bash
docker exec -it golden-record-postgres psql -U postgres -d golden_record -c "
SELECT
    num_dups,
    COUNT(*) as num_golden_records,
    ROUND(COUNT(*) * 100.0 / SUM(COUNT(*)) OVER (), 2) as percentage
FROM (
    SELECT golden_id, COUNT(*) as num_dups
    FROM GOLDEN_ADDRESS_MAP
    GROUP BY golden_id
) sub
GROUP BY num_dups
ORDER BY num_dups DESC
LIMIT 15;
"
```

### Estadísticas por País

```bash
docker exec -it golden-record-postgres psql -U postgres -d golden_record -c "
SELECT
    codpai,
    COUNT(DISTINCT golden_id) as golden_records,
    COUNT(*) as total_addresses,
    ROUND(COUNT(*) / COUNT(DISTINCT golden_id)::numeric, 2) as compression_ratio
FROM GOLDEN_ADDRESS_MAP gam
JOIN GOLDEN_ADDRESS ga ON gam.golden_id = ga.golden_id
GROUP BY codpai
ORDER BY total_addresses DESC;
"
```

### Buscar Dirección Específica por CODIGO

```bash
# Reemplaza 12345 con el CODIGO que buscas
docker exec -it golden-record-postgres psql -U postgres -d golden_record -c "
SELECT
    gam.codigo,
    gam.original_address,
    ga.canonical_address,
    ga.golden_id
FROM GOLDEN_ADDRESS_MAP gam
JOIN GOLDEN_ADDRESS ga ON gam.golden_id = ga.golden_id
WHERE gam.codigo = 12345;
"
```

### Ver Todas las Variantes de un Golden Record

```bash
# Reemplaza 100 con el golden_id que quieres ver
docker exec -it golden-record-postgres psql -U postgres -d golden_record -c "
SELECT
    ga.golden_id,
    ga.canonical_address,
    COUNT(*) as num_variations,
    ARRAY_AGG(DISTINCT SUBSTRING(gam.original_address, 1, 50)) as variations
FROM GOLDEN_ADDRESS ga
JOIN GOLDEN_ADDRESS_MAP gam ON ga.golden_id = gam.golden_id
WHERE ga.golden_id = 100
GROUP BY ga.golden_id, ga.canonical_address;
"
```

---

## Operaciones Comunes

### Parar al Final del Día

```bash
./run.sh stop
```

Los datos persisten en volúmenes de Podman.

### Reiniciar al Día Siguiente

```bash
./run.sh start

# Verificar que todo esté corriendo
./run.sh status
```

### Limpiar y Reejecutar

```bash
# Limpiar solo PostgreSQL (mantiene datos en Oracle)
./run.sh clean
# Confirmación: Escribe 'yes' para confirmar: yes

# Reejecutar
./run.sh run
```

### Empezar Completamente de Cero

```bash
# ADVERTENCIA: Esto elimina TODO
./run.sh nuke
# Confirmación: Escribe 'NUKE' para confirmar: NUKE

# Empezar de nuevo
./run.sh start
sleep 60
./run.sh load-data
./run.sh run
```

### Ver Logs de un Contenedor Específico

```bash
# Oracle
podman logs golden-record-oracle -f

# PostgreSQL
podman logs golden-record-postgres -f

# Ambos (con el wrapper)
./run.sh logs
```

---

## Uso Avanzado

### Ejecutar sin el Wrapper

Si prefieres usar los comandos directamente:

```bash
# Levantar contenedores
podman-compose up -d

# Cargar datos
cd docker && ./load-data.sh

# Probar conexiones
poetry run python address_golden_record_oracle_pg.py --test

# Ejecutar proceso
poetry run python address_golden_record_oracle_pg.py

# Con threshold personalizado
poetry run python address_golden_record_oracle_pg.py --threshold 85
```

### Usar el Entorno Virtual de Poetry

```bash
# Activar entorno virtual
poetry shell

# Ahora puedes ejecutar comandos sin 'poetry run'
python address_golden_record_oracle_pg.py --test
python address_golden_record_oracle_pg.py
python generate_synthetic_data.py

# Salir del entorno virtual
exit
```

### Generar Datos Sintéticos Personalizados

Edita `generate_synthetic_data.py` para personalizar:

```python
# Líneas 15-20: Número de registros
NUM_ADDRESSES = 800000  # Cambiar aquí

# Líneas 22-25: Tasa de duplicados
DUPLICATE_RATE = 0.25  # 25% duplicados

# Líneas 100-150: Patrones de direcciones por país
```

Luego ejecuta:

```bash
poetry run python generate_synthetic_data.py
```

### Conectarse Directamente a las Bases de Datos

**Oracle:**
```bash
docker exec -it golden-record-oracle sqlplus SYSTEM/OraclePass123@XEPDB1
```

**PostgreSQL:**
```bash
docker exec -it golden-record-postgres psql -U postgres -d golden_record
```

### Exportar Resultados a CSV

```bash
# Exportar golden records
docker exec -it golden-record-postgres psql -U postgres -d golden_record -c "
COPY (
    SELECT * FROM GOLDEN_ADDRESS
) TO STDOUT WITH CSV HEADER;
" > golden_records.csv

# Exportar mapeos
docker exec -it golden-record-postgres psql -U postgres -d golden_record -c "
COPY (
    SELECT * FROM GOLDEN_ADDRESS_MAP
) TO STDOUT WITH CSV HEADER;
" > golden_address_map.csv
```

### Análisis de Calidad del Algoritmo

```bash
# Crear script de análisis
cat > analyze_quality.sh <<'EOF'
#!/bin/bash

echo "===== ANÁLISIS DE CALIDAD DEL ALGORITMO ====="
echo ""

echo "1. Estadísticas Generales:"
docker exec -it golden-record-postgres psql -U postgres -d golden_record -c "
SELECT
    COUNT(DISTINCT golden_id) as golden_records,
    COUNT(*) as total_mappings,
    ROUND(COUNT(*) / COUNT(DISTINCT golden_id)::numeric, 2) as compression_ratio
FROM GOLDEN_ADDRESS_MAP;
"

echo ""
echo "2. Distribución de Duplicados:"
docker exec -it golden-record-postgres psql -U postgres -d golden_record -c "
SELECT
    CASE
        WHEN num_dups = 1 THEN 'Sin duplicados'
        WHEN num_dups BETWEEN 2 AND 5 THEN '2-5 duplicados'
        WHEN num_dups BETWEEN 6 AND 10 THEN '6-10 duplicados'
        WHEN num_dups > 10 THEN 'Más de 10 duplicados'
    END as categoria,
    COUNT(*) as num_golden_records,
    ROUND(COUNT(*) * 100.0 / SUM(COUNT(*)) OVER (), 2) as porcentaje
FROM (
    SELECT golden_id, COUNT(*) as num_dups
    FROM GOLDEN_ADDRESS_MAP
    GROUP BY golden_id
) sub
GROUP BY categoria
ORDER BY
    CASE categoria
        WHEN 'Sin duplicados' THEN 1
        WHEN '2-5 duplicados' THEN 2
        WHEN '6-10 duplicados' THEN 3
        WHEN 'Más de 10 duplicados' THEN 4
    END;
"

echo ""
echo "3. Ejemplos de Agrupaciones:"
docker exec -it golden-record-postgres psql -U postgres -d golden_record -c "
SELECT
    ga.canonical_address,
    COUNT(*) as num_variations,
    ARRAY_AGG(DISTINCT SUBSTRING(gam.original_address, 1, 40) ORDER BY gam.original_address) as sample_variations
FROM GOLDEN_ADDRESS ga
JOIN GOLDEN_ADDRESS_MAP gam ON ga.golden_id = gam.golden_id
GROUP BY ga.golden_id, ga.canonical_address
HAVING COUNT(*) BETWEEN 5 AND 10
ORDER BY RANDOM()
LIMIT 5;
"
EOF

chmod +x analyze_quality.sh
./analyze_quality.sh
```

---

## Tips y Mejores Prácticas

### 1. Crear Alias para Comandos Frecuentes

```bash
# Añadir a ~/.bashrc o ~/.zshrc
alias grs='cd ~/projects/citco && ./run.sh'
alias grp='cd ~/projects/citco && poetry run python address_golden_record_oracle_pg.py'
```

Uso:
```bash
grs start
grs run
grp --test
```

### 2. Monitorear Recursos Durante Ejecución

```bash
# En otra terminal
watch -n 5 'docker stats --no-stream golden-record-oracle golden-record-postgres'
```

### 3. Guardar Logs de Ejecución

```bash
./run.sh run 2>&1 | tee golden-record-$(date +%Y%m%d-%H%M%S).log
```

### 4. Comparar Resultados de Diferentes Ejecuciones

```bash
# Crear tabla de comparación
docker exec -it golden-record-postgres psql -U postgres -d golden_record <<EOF
CREATE TABLE IF NOT EXISTS execution_history (
    execution_id SERIAL PRIMARY KEY,
    execution_date TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    threshold INT,
    golden_records INT,
    total_mappings INT,
    compression_ratio NUMERIC(10,2)
);

-- Insertar resultado actual
INSERT INTO execution_history (threshold, golden_records, total_mappings, compression_ratio)
SELECT
    90,
    COUNT(DISTINCT golden_id),
    COUNT(*),
    ROUND(COUNT(*) / COUNT(DISTINCT golden_id)::numeric, 2)
FROM GOLDEN_ADDRESS_MAP;

-- Ver historial
SELECT * FROM execution_history ORDER BY execution_date DESC;
EOF
```

---

## Preguntas Frecuentes

### ¿Cuántas veces debo ejecutar load-data?

Solo una vez. Los datos persisten en el volumen de Oracle.

### ¿Puedo ejecutar el proceso múltiples veces?

Sí. Usa `./run.sh clean` antes de cada ejecución para limpiar los resultados anteriores de PostgreSQL.

### ¿Cómo cambio las credenciales?

Edita `config.yaml` y `docker-compose.yml`, luego ejecuta `./run.sh nuke` y `./run.sh start`.

### ¿Qué threshold debo usar?

Empieza con 90 (default). Si ves muchos duplicados no detectados, baja a 85. Si ves falsos positivos, sube a 95.

### ¿Puedo interrumpir el proceso a mitad de camino?

Sí (Ctrl+C). Los datos ya insertados en PostgreSQL se mantendrán. Usa `./run.sh clean` antes de reejecutar.

### ¿Cómo veo el progreso del proceso?

En otra terminal, ejecuta `./run.sh logs` para ver los logs en tiempo real.

---

## Siguientes Pasos

- Consulta [TROUBLESHOOTING.md](TROUBLESHOOTING.md) si encuentras problemas
- Lee [CLAUDE.md](CLAUDE.md) para entender los detalles técnicos del algoritmo
- Revisa [SETUP.md](SETUP.md) para configuración avanzada

---

**Última actualización:** 2025-12-10
