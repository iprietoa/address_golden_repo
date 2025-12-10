#!/usr/bin/env python3
"""
Golden Record Generator - Oracle to PostgreSQL
Procesa direcciones desde Oracle y genera golden records en PostgreSQL.

Requisitos:
    poetry install
    o
    pip install cx_Oracle psycopg2-binary rapidfuzz pyyaml

Configuración:
    1. Copiar config.yaml.example a config.yaml
    2. Actualizar credenciales en config.yaml
    3. Configurar Oracle Instant Client:
       https://www.oracle.com/database/technologies/instant-client/downloads.html
"""

import cx_Oracle
import psycopg2
from psycopg2.extras import execute_batch
from rapidfuzz import fuzz
import unicodedata
import re
from collections import defaultdict
from datetime import datetime
import sys
import yaml
from pathlib import Path


# =====================================================
# CARGA DE CONFIGURACIÓN DESDE YAML
# =====================================================

def load_config(config_path='config.yaml'):
    """
    Carga configuración desde archivo YAML.
    Si no existe config.yaml, intenta cargar config.yaml.example como fallback.
    """
    config_file = Path(config_path)

    if not config_file.exists():
        # Intentar con el archivo de ejemplo
        example_file = Path('config.yaml.example')
        if example_file.exists():
            print(f"⚠ Advertencia: {config_path} no encontrado, usando {example_file}")
            print(f"⚠ Por favor, copia {example_file} a {config_path} y actualiza las credenciales")
            config_file = example_file
        else:
            print(f"✗ Error: No se encontró {config_path} ni config.yaml.example")
            print(f"  Crea un archivo {config_path} con la configuración necesaria")
            sys.exit(1)

    try:
        with open(config_file, 'r', encoding='utf-8') as f:
            config = yaml.safe_load(f)
        return config
    except yaml.YAMLError as e:
        print(f"✗ Error al parsear {config_file}: {e}")
        sys.exit(1)
    except Exception as e:
        print(f"✗ Error al leer {config_file}: {e}")
        sys.exit(1)


# Cargar configuración
CONFIG = load_config()

# Extraer configuraciones específicas
ORACLE_CONFIG = CONFIG['oracle']
POSTGRES_CONFIG = CONFIG['postgresql']

# Parámetros del algoritmo
FUZZY_THRESHOLD = CONFIG.get('algorithm', {}).get('fuzzy_threshold', 90)
BLOCKING_KEY_LENGTH = CONFIG.get('algorithm', {}).get('blocking_key_length', 10)
BATCH_SIZE = CONFIG.get('algorithm', {}).get('batch_size', 5000)


# =====================================================
# FUNCIONES DE NORMALIZACIÓN
# =====================================================

def normalize(s):
    """
    Normaliza una dirección para comparación.
    - Elimina acentos
    - Convierte a minúsculas
    - Elimina caracteres especiales
    - Estandariza abreviaturas comunes
    """
    if not s:
        return ""

    # Eliminar acentos
    s = unicodedata.normalize('NFKD', s).encode('ascii', 'ignore').decode('ascii')

    # Convertir a minúsculas
    s = s.lower()

    # Eliminar caracteres especiales (mantener solo alfanuméricos y espacios)
    s = re.sub(r'[^a-z0-9 ]', ' ', s)

    # Normalizar espacios múltiples
    s = re.sub(r'\s+', ' ', s).strip()

    # Estandarización de palabras comunes en español
    replacements = {
        r'\bc\/\b': 'calle',
        r'\bcl\b': 'calle',
        r'\bcalle\b': 'calle',
        r'\bav\b': 'avenida',
        r'\bavda\b': 'avenida',
        r'\bavenida\b': 'avenida',
        r'\bpl\b': 'plaza',
        r'\bplaza\b': 'plaza',
        r'\bps\b': 'paseo',
        r'\bpaseo\b': 'paseo',
        r'\brda\b': 'ronda',
        r'\bronda\b': 'ronda',
        # Portugués
        r'\br\b': 'rua',
        r'\brua\b': 'rua',
        r'\bpr\b': 'praca',
        r'\bpraca\b': 'praca',
        # Francés
        r'\brue\b': 'rue',
        r'\bave\b': 'avenue',
        r'\bavenue\b': 'avenue',
        r'\bbd\b': 'boulevard',
        r'\bboulevard\b': 'boulevard',
        # Inglés
        r'\bst\b': 'street',
        r'\bstreet\b': 'street',
        r'\bave\b': 'avenue',
        r'\brd\b': 'road',
        r'\bdr\b': 'drive',
    }

    for pat, rep in replacements.items():
        s = re.sub(pat, rep, s)

    return s


def blocking_key(address):
    """
    Genera clave de bloqueo para reducir espacio de comparaciones.
    Combina:
    - Primeras N letras del nombre de vía
    - Primer número encontrado en la dirección

    Esto agrupa direcciones similares para comparación más eficiente.
    """
    tokens = address.split()
    if not tokens:
        return ""

    # Tomar primeras letras del primer token
    key = tokens[0][:BLOCKING_KEY_LENGTH]

    # Buscar primer número
    number = ""
    for t in tokens:
        if t.isdigit():
            number = t
            break

    return f"{key}_{number}"


# =====================================================
# PROCESO PRINCIPAL
# =====================================================

def process_addresses():
    """
    Proceso principal de generación de golden records.
    """
    print("=" * 70)
    print("PROCESO DE GOLDEN RECORD - ORACLE TO POSTGRESQL")
    print("=" * 70)

    start_time = datetime.now()

    # ------------------------------------------------
    # 1. Conectar a Oracle
    # ------------------------------------------------
    print("\n[1/6] Conectando a Oracle...")
    try:
        oracle_conn = cx_Oracle.connect(
            user=ORACLE_CONFIG['user'],
            password=ORACLE_CONFIG['password'],
            dsn=ORACLE_CONFIG['dsn'],
            encoding=ORACLE_CONFIG['encoding']
        )
        oracle_cur = oracle_conn.cursor()
        print("  ✔ Conexión Oracle establecida")
    except cx_Oracle.Error as e:
        print(f"  ✘ Error conectando a Oracle: {e}")
        sys.exit(1)

    # ------------------------------------------------
    # 2. Leer direcciones desde Oracle
    # ------------------------------------------------
    print("\n[2/6] Leyendo direcciones desde Oracle...")
    query = """
        SELECT
            CODIGO,
            CODPED,
            NVL(NORM_DIRECCION, DIRECCION) as NORM_DIRECCION,
            CPO,
            CODPAI,
            CODLOC
        FROM SRI_INV_BIEN_INMUEBLE
        ORDER BY CODIGO
    """

    try:
        oracle_cur.execute(query)
        print("  ✔ Consultando tabla SRI_INV_BIEN_INMUEBLE...")

        # Convertir a diccionarios
        columns = [col[0].lower() for col in oracle_cur.description]
        rows = []

        batch_count = 0
        for row in oracle_cur:
            record = dict(zip(columns, row))
            rows.append(record)

            if len(rows) % 100000 == 0:
                print(f"    Leídos {len(rows):,} registros...")

        print(f"  ✔ Total registros leídos: {len(rows):,}")

    except cx_Oracle.Error as e:
        print(f"  ✘ Error leyendo datos: {e}")
        oracle_cur.close()
        oracle_conn.close()
        sys.exit(1)

    finally:
        oracle_cur.close()
        oracle_conn.close()
        print("  ✔ Conexión Oracle cerrada")

    # ------------------------------------------------
    # 3. Normalizar y crear bloques
    # ------------------------------------------------
    print("\n[3/6] Normalizando direcciones y creando bloques...")

    blocks = defaultdict(list)

    for i, r in enumerate(rows):
        if i % 100000 == 0 and i > 0:
            print(f"    Procesados {i:,} registros...")

        # Normalizar dirección
        norm = normalize(r.get("norm_direccion", ""))
        r["norm_clean"] = norm

        # Generar clave de bloqueo
        bkey = blocking_key(norm)
        blocks[bkey].append(r)

    print(f"  ✔ Bloques creados: {len(blocks):,}")
    print(f"  ✔ Promedio de registros por bloque: {len(rows) / len(blocks):.1f}")

    # ------------------------------------------------
    # 4. Clustering fuzzy por bloque
    # ------------------------------------------------
    print("\n[4/6] Aplicando clustering fuzzy...")

    golden_id_counter = 0
    golden_records = []
    mapping_records = []

    blocks_processed = 0
    for bkey, items in blocks.items():
        blocks_processed += 1
        if blocks_processed % 10000 == 0:
            print(f"    Procesados {blocks_processed:,}/{len(blocks):,} bloques...")

        clusters = []  # Lista de clusters, cada uno contiene lista de items

        # Agrupar items similares en clusters
        for item in items:
            assigned = False

            # Intentar asignar a un cluster existente
            for cluster in clusters:
                # Comparar con el representante del cluster (primer elemento)
                rep = cluster[0]
                score = fuzz.token_sort_ratio(
                    item["norm_clean"],
                    rep["norm_clean"]
                )

                if score >= FUZZY_THRESHOLD:
                    cluster.append(item)
                    assigned = True
                    break

            # Si no encaja en ningún cluster, crear uno nuevo
            if not assigned:
                clusters.append([item])

        # Crear golden record por cada cluster
        for cluster in clusters:
            golden_id_counter += 1

            # Elegir dirección canónica (la más larga = más completa)
            canonical = max(
                cluster,
                key=lambda c: len(c.get("norm_clean", ""))
            ).get("norm_clean", "")

            # Tomar valores de referencia del primer elemento
            first_item = cluster[0]
            cpo = first_item.get("cpo")
            codpai = first_item.get("codpai")
            codloc = first_item.get("codloc")

            golden_records.append({
                'golden_id': golden_id_counter,
                'canonical_address': canonical,
                'cpo': cpo,
                'codpai': codpai,
                'codloc': codloc
            })

            # Crear mapeos para todos los items del cluster
            for item in cluster:
                mapping_records.append({
                    'golden_id': golden_id_counter,
                    'codigo': item.get("codigo"),
                    'codped': item.get("codped"),
                    'original_address': item.get("norm_direccion"),
                    'normalized_address': item.get("norm_clean")
                })

    print(f"  ✔ Golden records generados: {len(golden_records):,}")
    print(f"  ✔ Mapeos generados: {len(mapping_records):,}")
    print(f"  ✔ Ratio de compresión: {len(mapping_records)/len(golden_records):.2f}:1")

    # ------------------------------------------------
    # 5. Conectar a PostgreSQL
    # ------------------------------------------------
    print("\n[5/6] Conectando a PostgreSQL...")
    try:
        pg_conn = psycopg2.connect(**POSTGRES_CONFIG)
        pg_cur = pg_conn.cursor()
        print("  ✔ Conexión PostgreSQL establecida")
    except psycopg2.Error as e:
        print(f"  ✘ Error conectando a PostgreSQL: {e}")
        sys.exit(1)

    # ------------------------------------------------
    # 6. Insertar en PostgreSQL
    # ------------------------------------------------
    print("\n[6/6] Insertando datos en PostgreSQL...")

    try:
        # Limpiar tablas existentes
        print("  · Limpiando tablas...")
        pg_cur.execute("TRUNCATE TABLE GOLDEN_ADDRESS RESTART IDENTITY CASCADE")
        pg_conn.commit()

        # Insertar golden records en lotes
        print(f"  · Insertando {len(golden_records):,} golden records...")
        golden_insert_sql = """
            INSERT INTO GOLDEN_ADDRESS (golden_id, canonical_address, cpo, codpai, codloc)
            VALUES (%(golden_id)s, %(canonical_address)s, %(cpo)s, %(codpai)s, %(codloc)s)
        """

        for i in range(0, len(golden_records), BATCH_SIZE):
            batch = golden_records[i:i + BATCH_SIZE]
            execute_batch(pg_cur, golden_insert_sql, batch)
            pg_conn.commit()

            if (i + BATCH_SIZE) % 50000 == 0:
                print(f"    Insertados {i + BATCH_SIZE:,} golden records...")

        print(f"  ✔ Golden records insertados: {len(golden_records):,}")

        # Insertar mapeos en lotes
        print(f"  · Insertando {len(mapping_records):,} mapeos...")
        mapping_insert_sql = """
            INSERT INTO GOLDEN_ADDRESS_MAP
                (golden_id, codigo, codped, original_address, normalized_address)
            VALUES
                (%(golden_id)s, %(codigo)s, %(codped)s, %(original_address)s, %(normalized_address)s)
        """

        for i in range(0, len(mapping_records), BATCH_SIZE):
            batch = mapping_records[i:i + BATCH_SIZE]
            execute_batch(pg_cur, mapping_insert_sql, batch)
            pg_conn.commit()

            if (i + BATCH_SIZE) % 100000 == 0:
                print(f"    Insertados {i + BATCH_SIZE:,} mapeos...")

        print(f"  ✔ Mapeos insertados: {len(mapping_records):,}")

    except psycopg2.Error as e:
        print(f"  ✘ Error insertando datos: {e}")
        pg_conn.rollback()
        pg_cur.close()
        pg_conn.close()
        sys.exit(1)

    finally:
        pg_cur.close()
        pg_conn.close()
        print("  ✔ Conexión PostgreSQL cerrada")

    # ------------------------------------------------
    # Resumen final
    # ------------------------------------------------
    end_time = datetime.now()
    duration = end_time - start_time

    print("\n" + "=" * 70)
    print("PROCESO COMPLETADO")
    print("=" * 70)
    print(f"Registros origen:      {len(rows):,}")
    print(f"Golden records:        {len(golden_records):,}")
    print(f"Registros mapeados:    {len(mapping_records):,}")
    print(f"Ratio de compresión:   {len(mapping_records)/len(golden_records):.2f}:1")
    print(f"Tiempo total:          {duration}")
    print("=" * 70)


# =====================================================
# FUNCIONES DE UTILIDAD
# =====================================================

def test_connections():
    """Prueba las conexiones a Oracle y PostgreSQL."""
    print("Probando conexiones...\n")

    # Test Oracle
    print("[Oracle]")
    try:
        conn = cx_Oracle.connect(
            user=ORACLE_CONFIG['user'],
            password=ORACLE_CONFIG['password'],
            dsn=ORACLE_CONFIG['dsn']
        )
        cur = conn.cursor()
        cur.execute("SELECT COUNT(*) FROM SRI_INV_BIEN_INMUEBLE")
        count = cur.fetchone()[0]
        print(f"  ✔ Conexión exitosa")
        print(f"  ✔ Registros en SRI_INV_BIEN_INMUEBLE: {count:,}")
        cur.close()
        conn.close()
    except Exception as e:
        print(f"  ✘ Error: {e}")

    # Test PostgreSQL
    print("\n[PostgreSQL]")
    try:
        conn = psycopg2.connect(**POSTGRES_CONFIG)
        cur = conn.cursor()
        cur.execute("""
            SELECT table_name
            FROM information_schema.tables
            WHERE table_name IN ('golden_address', 'golden_address_map')
        """)
        tables = [row[0] for row in cur.fetchall()]
        print(f"  ✔ Conexión exitosa")
        print(f"  ✔ Tablas encontradas: {', '.join(tables) if tables else 'ninguna'}")
        cur.close()
        conn.close()
    except Exception as e:
        print(f"  ✘ Error: {e}")


# =====================================================
# MAIN
# =====================================================

if __name__ == "__main__":
    import argparse

    parser = argparse.ArgumentParser(
        description='Golden Record Generator - Oracle to PostgreSQL'
    )
    parser.add_argument(
        '--test',
        action='store_true',
        help='Probar conexiones sin ejecutar el proceso'
    )
    parser.add_argument(
        '--threshold',
        type=int,
        default=FUZZY_THRESHOLD,
        help=f'Umbral de similitud fuzzy (default: {FUZZY_THRESHOLD})'
    )

    args = parser.parse_args()

    if args.test:
        test_connections()
    else:
        # Actualizar threshold si se especificó
        FUZZY_THRESHOLD = args.threshold

        print(f"\nConfiguración:")
        print(f"  Fuzzy threshold: {FUZZY_THRESHOLD}")
        print(f"  Blocking key length: {BLOCKING_KEY_LENGTH}")
        print(f"  Batch size: {BATCH_SIZE}")
        print()

        process_addresses()
