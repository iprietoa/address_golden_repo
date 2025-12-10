"""
Archivo de configuración de ejemplo.
Copiar este archivo a 'config.py' y actualizar con tus credenciales.
"""

# Configuración Oracle
ORACLE_CONFIG = {
    'user': 'sri_user',
    'password': 'your_password',
    'dsn': 'oracle_host:1521/ORCL',  # formato: host:port/service_name
    'encoding': 'UTF-8'
}

# Configuración PostgreSQL
POSTGRES_CONFIG = {
    'dbname': 'golden_records',
    'user': 'postgres',
    'password': 'your_password',
    'host': 'localhost',
    'port': 5432
}

# Parámetros del algoritmo
FUZZY_THRESHOLD = 90          # Umbral de similitud (0-100). Mayor = más estricto
BLOCKING_KEY_LENGTH = 10      # Longitud de clave de bloqueo
BATCH_SIZE = 5000             # Registros por lote en inserciones
