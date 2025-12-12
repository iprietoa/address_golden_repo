# Próximos Pasos - Golden Record PL/Python

## ✅ Completado

- [x] Migración a PL/Python completada
- [x] Dockerfile PostgreSQL con oracle_fdw, PL/Python3u, rapidfuzz
- [x] Clase `GoldenRecordProcessor` implementada
- [x] 12 funciones PL/Python creadas y probadas
- [x] oracle_fdw instalado y configurado
- [x] Scripts wrapper (`run.sh`, `rebuild-postgres.sh`)
- [x] Documentación actualizada (README.md, CLAUDE.md)
- [x] **Scripts de testing automatizados creados (2025-12-11):**
  - `clean-all.sh` - Limpieza completa del entorno
  - `validate-env.sh` - Validación rápida del entorno
  - `test-report.sh` - Generador de reportes de testing
  - `full-test-suite.sh` - Suite completa de 21 pasos automatizados

## 🔄 Siguientes Pasos Inmediatos

### 1. Probar con Oracle Corriendo

**Requisito:** Contenedor Oracle debe estar corriendo con datos cargados

```bash
# Verificar Oracle está corriendo
podman ps | grep oracle

# Si no está corriendo, levantarlo
./scripts/ops/run.sh start
sleep 60  # Esperar a que Oracle inicialice

# Cargar datos si no están cargados
./scripts/ops/run.sh load-data
```

**Probar oracle_fdw:**
```bash
podman exec golden-record-postgres psql -U postgres -d golden_record <<EOF
-- Verificar conexión
SELECT * FROM fdw_connection_status();

-- Contar registros en Oracle
SELECT COUNT(*) FROM ora_addresses;

-- Preview primeras 5 direcciones
SELECT codigo, norm_direccion FROM ora_addresses LIMIT 5;
EOF
```

### 2. Ejecutar Proceso Completo PL/Python

```bash
# Ejecutar con parámetros default (threshold=90)
./scripts/ops/run.sh run-plpython

# O con threshold personalizado
./scripts/ops/run.sh run-plpython --threshold 85 --key-length 12
```

**Verificar resultados:**
```sql
-- Ver estadísticas
SELECT * FROM gr_get_statistics();

-- Top 10 golden records con más duplicados
SELECT
    ga.canonical_address,
    COUNT(*) as num_duplicates
FROM GOLDEN_ADDRESS ga
JOIN GOLDEN_ADDRESS_MAP gam ON ga.golden_id = gam.golden_id
GROUP BY ga.golden_id, ga.canonical_address
ORDER BY num_duplicates DESC
LIMIT 10;
```

### 3. Comparar con Implementación Python Externa

**Ejecutar ambas implementaciones y comparar:**

```bash
# Limpiar tablas
./scripts/ops/run.sh clean

# Ejecutar PL/Python
./scripts/ops/run.sh run-plpython
podman exec golden-record-postgres psql -U postgres -d golden_record -c \
  "SELECT COUNT(*) as golden_plpython FROM GOLDEN_ADDRESS;"

# Limpiar y ejecutar Python externo
./scripts/ops/run.sh clean
./scripts/ops/run.sh run
podman exec golden-record-postgres psql -U postgres -d golden_record -c \
  "SELECT COUNT(*) as golden_external FROM GOLDEN_ADDRESS;"
```

**Validar que ambos producen resultados idénticos:**
- Mismo número de golden records
- Mismo ratio de compresión
- Mismos clusters (puede haber diferencias mínimas por orden de procesamiento)

## 🚀 Optimizaciones Futuras

### 4. Performance Tuning

**Ajustar parámetros según dataset:**

```sql
-- Experimentar con diferentes thresholds
SELECT * FROM gr_process_golden_records(95, 10, 5000);  -- Más estricto
SELECT * FROM gr_process_golden_records(85, 10, 5000);  -- Más permisivo

-- Ajustar blocking key length
SELECT * FROM gr_process_golden_records(90, 15, 5000);  -- Bloques más pequeños, más rápido
SELECT * FROM gr_process_golden_records(90, 5, 5000);   -- Bloques más grandes, más exhaustivo

-- Batch size para inserts
SELECT * FROM gr_process_golden_records(90, 10, 10000); -- Batches más grandes
```

**Monitorear performance:**
```bash
# Ver tiempo de ejecución
podman exec golden-record-postgres psql -U postgres -d golden_record -c \
  "SELECT execution_time_ms FROM gr_process_golden_records();"

# Monitorear recursos del contenedor
podman stats golden-record-postgres
```

### 5. Agregar Índices para Queries Frecuentes

```sql
-- Índices en GOLDEN_ADDRESS_MAP para búsquedas rápidas
CREATE INDEX IF NOT EXISTS idx_gam_codigo ON GOLDEN_ADDRESS_MAP(codigo);
CREATE INDEX IF NOT EXISTS idx_gam_golden_id ON GOLDEN_ADDRESS_MAP(golden_id);
CREATE INDEX IF NOT EXISTS idx_gam_normalized ON GOLDEN_ADDRESS_MAP USING gin(to_tsvector('spanish', normalized_address));

-- Índice en GOLDEN_ADDRESS para búsquedas por dirección
CREATE INDEX IF NOT EXISTS idx_ga_canonical ON GOLDEN_ADDRESS USING gin(to_tsvector('spanish', canonical_address));
```

### 6. Paralelización (Opcional)

**Para datasets muy grandes (millones de registros):**

```sql
-- Crear función que procesa por lotes en paralelo
CREATE OR REPLACE FUNCTION gr_process_parallel(
    num_workers int DEFAULT 4,
    threshold int DEFAULT 90
)
RETURNS TABLE(worker_id int, records_processed bigint)
LANGUAGE plpgsql
AS $$
BEGIN
    -- Dividir dataset en chunks
    -- Procesar cada chunk en paralelo
    -- Combinar resultados
    -- (Implementación pendiente)
END;
$$;
```

### 7. Logging y Auditoría

```sql
-- Crear tabla de auditoría
CREATE TABLE IF NOT EXISTS gr_audit_log (
    log_id SERIAL PRIMARY KEY,
    execution_timestamp TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    threshold_used INT,
    records_processed BIGINT,
    golden_records_created BIGINT,
    execution_time_ms BIGINT,
    compression_ratio NUMERIC,
    user_name TEXT DEFAULT CURRENT_USER
);

-- Modificar gr_process_golden_records para insertar en audit log
```

## 📊 Testing y Validación

### 8. Tests de Integración Completos

```bash
# Crear dataset de prueba pequeño con casos conocidos
podman exec golden-record-postgres psql -U postgres -d golden_record <<EOF
-- Insertar casos de prueba con duplicados conocidos
-- Ejecutar procesamiento
-- Validar que duplicados se agrupan correctamente
EOF
```

### 9. Tests de Regresión

```bash
# Guardar resultados de referencia
podman exec golden-record-postgres psql -U postgres -d golden_record -c \
  "COPY (SELECT * FROM GOLDEN_ADDRESS ORDER BY golden_id) TO STDOUT" > golden_baseline.csv

# Después de cambios, comparar
podman exec golden-record-postgres psql -U postgres -d golden_record -c \
  "COPY (SELECT * FROM GOLDEN_ADDRESS ORDER BY golden_id) TO STDOUT" > golden_new.csv

diff golden_baseline.csv golden_new.csv
```

## 🔧 Mejoras de Código

### 10. Mejorar Manejo de Errores

```python
# En golden_record_processor.py
class GoldenRecordProcessor:
    def process(self, rows_data):
        try:
            # Validar input
            if not rows_data:
                raise ValueError("No data provided")

            # Procesar con try-catch por bloque
            # Logging de errores
            # Métricas de calidad
        except Exception as e:
            # Log error
            raise
```

### 11. Añadir Métricas de Calidad

```sql
-- Función para calcular métricas de calidad
CREATE OR REPLACE FUNCTION gr_quality_metrics()
RETURNS TABLE(
    metric_name TEXT,
    metric_value NUMERIC,
    interpretation TEXT
)
LANGUAGE sql
AS $$
    -- % de direcciones sin normalizar (vacías)
    SELECT 'empty_normalized_pct',
           100.0 * COUNT(*) FILTER (WHERE normalized_address = '') / COUNT(*),
           'Lower is better'
    FROM GOLDEN_ADDRESS_MAP

    UNION ALL

    -- Distribución de tamaños de cluster
    SELECT 'avg_cluster_size',
           AVG(cluster_size),
           'Typical: 2-5'
    FROM (SELECT COUNT(*) as cluster_size FROM GOLDEN_ADDRESS_MAP GROUP BY golden_id) sub;
$$;
```

## 📝 Documentación Adicional

### 12. Crear Guía de Usuario

Crear `USER_GUIDE.md` con:
- Casos de uso comunes
- Interpretación de resultados
- Troubleshooting paso a paso
- FAQs

### 13. Crear Diagramas de Arquitectura

```bash
# Instalar diagrams library
pip install diagrams

# Crear diagrama de flujo PL/Python
# Crear diagrama de arquitectura de contenedores
# Crear diagrama de schema de base de datos
```

## 🌐 Producción

### 14. Preparar para Producción

**Seguridad:**
```yaml
# Cambiar contraseñas en producción
# Usar Docker secrets o vault
# SSL/TLS para conexiones de BD
# Restringir permisos de usuario PostgreSQL
```

**Configuración:**
```bash
# Ajustar límites de recursos en docker-compose.yml
# Configurar backups automáticos
# Monitoreo con Prometheus/Grafana
# Alertas para fallos
```

**CI/CD:**
```yaml
# GitHub Actions para:
# - Tests automáticos en PR
# - Build de imágenes Docker
# - Deploy a staging/production
```

### 15. Migración de Datos Real

```bash
# 1. Backup de datos existentes
podman exec golden-record-postgres pg_dump -U postgres golden_record > backup.sql

# 2. Ejecutar en horario de mantenimiento
# 3. Validar resultados
# 4. Rollback plan si es necesario
```

## 📚 Recursos Adicionales

- **oracle_fdw docs**: https://github.com/laurenz/oracle_fdw
- **PL/Python docs**: https://www.postgresql.org/docs/current/plpython.html
- **rapidfuzz docs**: https://rapidfuzz.github.io/RapidFuzz/

---

## ¿Por Dónde Empezar?

**Recomendación de orden:**

1. ✅ **Paso 1-2**: Probar con Oracle y ejecutar proceso completo
2. ✅ **Paso 3**: Comparar con Python externo (validación)
3. ⚙️ **Paso 4**: Performance tuning según resultados
4. 🔍 **Paso 8-9**: Tests de integración y regresión
5. 📊 **Paso 5-7**: Optimizaciones avanzadas (si es necesario)
6. 🌐 **Paso 14-15**: Preparación para producción

**Estado Actual:** ✅ Implementación completada y funcionando. Listo para pasos 1-3.
