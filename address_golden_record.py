import psycopg2
from psycopg2.extras import RealDictCursor
from rapidfuzz import fuzz
import unicodedata
import re
from collections import defaultdict

# ---------------------------------------------------------
# 1) Normalizador de direcciones
# ---------------------------------------------------------
def normalize(s):
    if not s:
        return ""
    s = unicodedata.normalize('NFKD', s).encode('ascii', 'ignore').decode('ascii')
    s = s.lower()
    s = re.sub(r'[^a-z0-9 ]', ' ', s)
    s = re.sub(r'\s+', ' ', s).strip()

    # Estandarización de palabras comunes
    replacements = {
        r'\bc\/\b': 'calle',
        r'\bcl\b': 'calle',
        r'\bav\b': 'avenida',
        r'\bavda\b': 'avenida'
    }
    for pat, rep in replacements.items():
        s = re.sub(pat, rep, s)

    return s


# ---------------------------------------------------------
# 2) Claves de "blocking"
# ---------------------------------------------------------
def blocking_key(address):
    tokens = address.split()
    if not tokens:
        return ""
    key = tokens[0][:10]  # primeras 10 letras del nombre de vía
    number = ""
    for t in tokens:
        if t.isdigit():
            number = t
            break
    return key + "_" + number


# ---------------------------------------------------------
# 3) Main process
# ---------------------------------------------------------
def process_addresses():
    conn = psycopg2.connect(
        dbname="postgres",
        user="postgres",
        password="postgres",
        host="localhost",
        port=5432
    )
    cur = conn.cursor(cursor_factory=RealDictCursor)

    # -----------------------------------------------------
    # 1. Leer todas las direcciones origen
    # -----------------------------------------------------
    cur.execute("""
        SELECT CODIGO, CODPED, NORM_DIRECCION, CPO, CODPAI, CODLOC
        FROM SRI_INV_BIEN_INMUEBLE
        ORDER BY CODIGO
    """)
    rows = cur.fetchall()

    # Map: blocking_key → lista de direcciones del mismo bloque
    blocks = defaultdict(list)

    for r in rows:
        norm = normalize(r["norm_direccion"])
        r["norm_clean"] = norm
        bkey = blocking_key(norm)
        blocks[bkey].append(r)

    golden_id_counter = 0
    golden_records = []
    mapping_records = []

    # -----------------------------------------------------
    # 2. Para cada bloque, aplicar fuzzy clustering
    # -----------------------------------------------------
    for bkey, items in blocks.items():

        clusters = []  # lista de clusters, cada uno lista de ítems

        for item in items:
            assigned = False

            for cluster in clusters:
                # comparar con el primer elemento del cluster (representante)
                rep = cluster[0]
                score = fuzz.token_sort_ratio(item["norm_clean"], rep["norm_clean"])
                if score >= 90:   # umbral configurable
                    cluster.append(item)
                    assigned = True
                    break

            if not assigned:
                clusters.append([item])

        # -------------------------------------------------
        # 3. Crear golden record por cada cluster
        # -------------------------------------------------
        for cluster in clusters:
            golden_id_counter += 1

            # elegir dirección "canónica"
            canonical = max(
                cluster,
                key=lambda c: len(c["norm_clean"])
            )["norm_clean"]

            # algún valor típico para CPO, CODPAI, CODLOC
            cpo = cluster[0]["cpo"]
            codpai = cluster[0]["codpai"]
            codloc = cluster[0]["codloc"]

            golden_records.append((golden_id_counter, canonical, cpo, codpai, codloc))

            for item in cluster:
                mapping_records.append((
                    golden_id_counter,
                    item["codigo"],
                    item["codped"],
                    item["norm_direccion"],
                    item["norm_clean"]
                ))

    # -----------------------------------------------------
    # 4. Insertar en tablas PostgreSQL
    # -----------------------------------------------------
    cur.execute("TRUNCATE TABLE GOLDEN_ADDRESS RESTART IDENTITY CASCADE")
    cur.execute("TRUNCATE TABLE GOLDEN_ADDRESS_MAP RESTART IDENTITY CASCADE")

    cur.executemany("""
        INSERT INTO GOLDEN_ADDRESS (golden_id, canonical_address, cpo, codpai, codloc)
        VALUES (%s, %s, %s, %s, %s)
    """, golden_records)

    cur.executemany("""
        INSERT INTO GOLDEN_ADDRESS_MAP (golden_id, codigo, codped, original_address, normalized_address)
        VALUES (%s, %s, %s, %s, %s)
    """, mapping_records)

    conn.commit()
    cur.close()
    conn.close()

    print("✔ Proceso finalizado.")
    print(f"Golden records generados: {len(golden_records)}")
    print(f"Registros mapeados: {len(mapping_records)}")


if __name__ == "__main__":
    process_addresses()

