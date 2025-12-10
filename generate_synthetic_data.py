#!/usr/bin/env python3
"""
Generador de datos sintéticos para pruebas de Golden Record de direcciones.
Genera 800K registros con ~25% de duplicados con variaciones realistas.
Salida: CSV para carga masiva en Oracle.
"""

import csv
import random
from datetime import datetime, timedelta
from typing import List, Dict, Tuple
import unicodedata


# =====================================================
# DATOS BASE POR PAÍS
# =====================================================

SPAIN_STREETS = {
    'types': ['Calle', 'Avenida', 'Plaza', 'Paseo', 'Ronda', 'Travesía'],
    'type_abbrev': {
        'Calle': ['C/', 'Cl', 'C'],
        'Avenida': ['Av', 'Avda', 'Av.'],
        'Plaza': ['Pl', 'Plz', 'Pl.'],
        'Paseo': ['Ps', 'Pº', 'P.'],
    },
    'names': ['Mayor', 'Real', 'Sol', 'Gran Vía', 'Constitución', 'España',
              'San Juan', 'Santa María', 'Del Carmen', 'De la Paz', 'Libertad',
              'República Argentina', 'Alcalá', 'Diagonal', 'Rosselló', 'Balmes'],
    'postal_prefix': ['28', '08', '41', '46', '29', '50', '47', '48', '39'],
    'codpai': 34,
    'codloc_range': (1000, 1500)
}

PORTUGAL_STREETS = {
    'types': ['Rua', 'Avenida', 'Praça', 'Largo', 'Travessa'],
    'type_abbrev': {
        'Rua': ['R.', 'R', 'Rua'],
        'Avenida': ['Av.', 'Av', 'Avenida'],
        'Praça': ['Pr.', 'Pç', 'Praça'],
    },
    'names': ['da República', 'de Lisboa', 'do Comércio', 'dos Aliados',
              'da Liberdade', 'de São Bento', 'da Sé', 'do Infante', 'Garrett',
              'Heróis de França', 'Santa Catarina', 'Mouzinho da Silveira'],
    'postal_prefix': ['1', '4', '2', '3'],
    'codpai': 351,
    'codloc_range': (2000, 2200)
}

FRANCE_STREETS = {
    'types': ['Rue', 'Avenue', 'Boulevard', 'Place', 'Impasse', 'Allée'],
    'type_abbrev': {
        'Rue': ['R.', 'Rue', 'r.'],
        'Avenue': ['Av.', 'Ave', 'Av'],
        'Boulevard': ['Bd', 'Bld', 'Bd.'],
        'Place': ['Pl.', 'Place'],
    },
    'names': ['de la République', 'Victor Hugo', 'Jean Jaurès', 'Gambetta',
              'de la Liberté', 'du Général de Gaulle', 'Saint-Michel', 'Voltaire',
              'des Champs-Élysées', 'Montmartre', 'de Rivoli', 'La Fayette'],
    'postal_prefix': ['75', '69', '13', '31', '44', '33', '59'],
    'codpai': 33,
    'codloc_range': (3000, 3200)
}

UK_USA_STREETS = {
    'types': ['Street', 'Avenue', 'Road', 'Drive', 'Lane', 'Boulevard'],
    'type_abbrev': {
        'Street': ['St', 'St.', 'Str'],
        'Avenue': ['Ave', 'Ave.', 'Av'],
        'Road': ['Rd', 'Rd.'],
        'Drive': ['Dr', 'Dr.'],
    },
    'names': ['Main', 'High', 'Park', 'Church', 'Station', 'Market',
              'Oxford', 'Baker', 'Abbey', 'King', 'Queen', 'Victoria',
              'Washington', 'Lincoln', 'Madison', 'Broadway'],
    'postal_prefix': ['SW', 'W1', 'E1', 'NW', '100', '200', '300'],
    'codpai': 44,  # UK
    'codloc_range': (4000, 4200)
}

COUNTRIES = [SPAIN_STREETS, PORTUGAL_STREETS, FRANCE_STREETS, UK_USA_STREETS]
COUNTRY_WEIGHTS = [0.4, 0.2, 0.2, 0.2]  # 40% España, 20% cada uno

TIPO_INMUEBLE_CODES = list(range(1, 21))  # Códigos 1-20
TIPO_VIA_CODES = list(range(1, 11))  # Códigos 1-10


# =====================================================
# FUNCIONES DE GENERACIÓN
# =====================================================

def random_date(start_year=2015, end_year=2024) -> datetime:
    """Genera fecha aleatoria entre start_year y end_year."""
    start = datetime(start_year, 1, 1)
    end = datetime(end_year, 12, 31)
    delta = end - start
    random_days = random.randint(0, delta.days)
    return start + timedelta(days=random_days)


def generate_base_address(country_data: Dict) -> Tuple[str, str, str, int, int]:
    """
    Genera una dirección base.
    Returns: (direccion, norm_direccion, cpo, codpai, codloc)
    """
    street_type = random.choice(country_data['types'])
    street_name = random.choice(country_data['names'])
    number = random.randint(1, 300)

    # Dirección original (puede tener formato completo)
    direccion = f"{street_type} {street_name}, {number}"

    # Dirección normalizada (formato más estándar)
    norm_direccion = f"{street_type} {street_name} {number}"

    # Código postal
    prefix = random.choice(country_data['postal_prefix'])
    if country_data['codpai'] in [34, 33]:  # España, Francia: 5 dígitos
        cpo = f"{prefix}{random.randint(0, 999):03d}"
    elif country_data['codpai'] == 351:  # Portugal: 4 dígitos
        cpo = f"{prefix}{random.randint(0, 99):02d}"
    else:  # UK/USA: formato mixto
        cpo = f"{prefix} {random.randint(0, 99):02d}A"

    codpai = country_data['codpai']
    codloc = random.randint(*country_data['codloc_range'])

    return direccion, norm_direccion, cpo, codpai, codloc


def create_variation(direccion: str, norm_direccion: str, country_data: Dict) -> Tuple[str, str]:
    """
    Crea variación realista de una dirección.
    Retorna: (direccion_variada, norm_direccion_variada)
    """
    variations = []

    # Tipo 1: Cambiar abreviatura del tipo de vía
    for full_type, abbrevs in country_data.get('type_abbrev', {}).items():
        if full_type in norm_direccion:
            new_abbrev = random.choice(abbrevs)
            var_norm = norm_direccion.replace(full_type, new_abbrev, 1)
            var_dir = direccion.replace(full_type, new_abbrev, 1)
            variations.append((var_dir, var_norm))

    # Tipo 2: Cambiar mayúsculas/minúsculas
    if random.random() < 0.3:
        variations.append((direccion.upper(), norm_direccion.upper()))

    # Tipo 3: Añadir/quitar espacios extra
    if random.random() < 0.2:
        var_norm = norm_direccion.replace(' ', '  ')
        var_dir = direccion.replace(' ', '  ')
        variations.append((var_dir, var_norm))

    # Tipo 4: Pequeños errores tipográficos
    if random.random() < 0.15:
        chars = list(norm_direccion)
        if len(chars) > 5:
            pos = random.randint(0, len(chars) - 1)
            if chars[pos].isalpha():
                # Cambiar una letra por otra cercana en el teclado
                typo_map = {'a': 's', 'e': 'r', 'o': 'p', 'i': 'o', 's': 'a'}
                chars[pos] = typo_map.get(chars[pos].lower(), chars[pos])
                var_norm = ''.join(chars)
                variations.append((direccion, var_norm))

    # Tipo 5: Reordenar formato (número antes que tipo de vía)
    if random.random() < 0.1:
        parts = norm_direccion.split()
        if len(parts) >= 3 and parts[-1].isdigit():
            number = parts[-1]
            rest = ' '.join(parts[:-1])
            var_norm = f"{number} {rest}"
            variations.append((direccion, var_norm))

    if variations:
        return random.choice(variations)
    else:
        # Si no se generó variación, devolver original
        return direccion, norm_direccion


def generate_records(total_records: int = 800000, duplicate_rate: float = 0.25) -> List[Dict]:
    """
    Genera registros sintéticos con duplicados realistas.
    """
    records = []
    unique_count = int(total_records * (1 - duplicate_rate))
    duplicate_count = total_records - unique_count

    print(f"Generando {unique_count:,} registros únicos...")
    print(f"Generando {duplicate_count:,} duplicados con variaciones...")

    # Generar códigos de peticionario (algunos repetidos)
    peticionarios = list(range(1, 50000))  # Pool de ~50K peticionarios

    # Paso 1: Generar registros únicos
    base_records = []
    for i in range(unique_count):
        if i % 50000 == 0:
            print(f"  Progreso únicos: {i:,}/{unique_count:,}")

        country_data = random.choices(COUNTRIES, weights=COUNTRY_WEIGHTS)[0]
        direccion, norm_direccion, cpo, codpai, codloc = generate_base_address(country_data)

        record = {
            'CODIGO': i + 1,
            'CODPED': random.choice(peticionarios),
            'EXTERNO': f"EXT-{i+1:07d}",
            'CODTIPBIEINM': random.choice(TIPO_INMUEBLE_CODES),
            'CODTIPVIA': random.choice(TIPO_VIA_CODES),
            'DIRECCION': direccion,
            'NORM_DIRECCION': norm_direccion,
            'CPO': cpo,
            'CODPAI': codpai,
            'CODLOC': codloc,
            'FECHA_APERTURA': random_date().strftime('%Y-%m-%d %H:%M:%S'),
            'FECHA_ACTUALIZACION': random_date(2020, 2024).strftime('%Y-%m-%d %H:%M:%S'),
            'FLAG_BUSQUEDA': random.choice([0, 1])
        }
        records.append(record)
        base_records.append(record)

    # Paso 2: Generar duplicados con variaciones
    print(f"\nGenerando duplicados...")
    for i in range(duplicate_count):
        if i % 50000 == 0:
            print(f"  Progreso duplicados: {i:,}/{duplicate_count:,}")

        # Seleccionar un registro base aleatorio para duplicar
        base = random.choice(base_records)

        # Determinar el país del registro base
        country_data = None
        for c in COUNTRIES:
            if c['codpai'] == base['CODPAI']:
                country_data = c
                break

        if not country_data:
            country_data = SPAIN_STREETS

        # Crear variación de la dirección
        var_dir, var_norm = create_variation(
            base['DIRECCION'],
            base['NORM_DIRECCION'],
            country_data
        )

        # Crear nuevo registro duplicado con variación
        record = {
            'CODIGO': unique_count + i + 1,
            'CODPED': base['CODPED'] if random.random() < 0.7 else random.choice(peticionarios),
            'EXTERNO': f"EXT-{unique_count + i + 1:07d}",
            'CODTIPBIEINM': base['CODTIPBIEINM'],
            'CODTIPVIA': base['CODTIPVIA'],
            'DIRECCION': var_dir,
            'NORM_DIRECCION': var_norm,
            'CPO': base['CPO'],
            'CODPAI': base['CODPAI'],
            'CODLOC': base['CODLOC'],
            'FECHA_APERTURA': random_date().strftime('%Y-%m-%d %H:%M:%S'),
            'FECHA_ACTUALIZACION': random_date(2020, 2024).strftime('%Y-%m-%d %H:%M:%S'),
            'FLAG_BUSQUEDA': random.choice([0, 1])
        }
        records.append(record)

    print(f"\n✔ Total registros generados: {len(records):,}")
    return records


def write_csv(records: List[Dict], filename: str = 'synthetic_addresses.csv'):
    """Escribe registros a CSV."""
    print(f"\nEscribiendo CSV: {filename}...")

    fieldnames = [
        'CODIGO', 'CODPED', 'EXTERNO', 'CODTIPBIEINM', 'CODTIPVIA',
        'DIRECCION', 'NORM_DIRECCION', 'CPO', 'CODPAI', 'CODLOC',
        'FECHA_APERTURA', 'FECHA_ACTUALIZACION', 'FLAG_BUSQUEDA'
    ]

    with open(filename, 'w', newline='', encoding='utf-8') as csvfile:
        writer = csv.DictWriter(csvfile, fieldnames=fieldnames, delimiter='|')
        writer.writeheader()

        for i, record in enumerate(records):
            if i % 100000 == 0:
                print(f"  Escritas {i:,} filas...")
            writer.writerow(record)

    print(f"✔ CSV generado: {filename}")
    print(f"  Total filas: {len(records):,}")


def write_oracle_ctl(filename: str = 'load_addresses.ctl'):
    """Genera archivo de control para Oracle SQL*Loader."""
    ctl_content = """LOAD DATA
INFILE 'synthetic_addresses.csv'
APPEND
INTO TABLE SRI_INV_BIEN_INMUEBLE
FIELDS TERMINATED BY '|'
OPTIONALLY ENCLOSED BY '"'
TRAILING NULLCOLS
(
    CODIGO,
    CODPED,
    EXTERNO,
    CODTIPBIEINM,
    CODTIPVIA,
    DIRECCION,
    NORM_DIRECCION,
    CPO,
    CODPAI,
    CODLOC,
    FECHA_APERTURA TIMESTAMP "YYYY-MM-DD HH24:MI:SS",
    FECHA_ACTUALIZACION TIMESTAMP "YYYY-MM-DD HH24:MI:SS",
    FLAG_BUSQUEDA
)
"""

    with open(filename, 'w') as f:
        f.write(ctl_content)

    print(f"\n✔ Archivo de control generado: {filename}")
    print(f"\nPara cargar en Oracle, ejecutar:")
    print(f"  sqlldr userid=usuario/password@ORACLE_SID control={filename} log=load.log")


# =====================================================
# MAIN
# =====================================================

if __name__ == "__main__":
    print("=" * 60)
    print("GENERADOR DE DATOS SINTÉTICOS - GOLDEN RECORD")
    print("=" * 60)

    # Generar registros
    records = generate_records(total_records=800000, duplicate_rate=0.25)

    # Escribir CSV
    write_csv(records, 'synthetic_addresses.csv')

    # Generar archivo de control SQL*Loader
    write_oracle_ctl('load_addresses.ctl')

    print("\n" + "=" * 60)
    print("PROCESO COMPLETADO")
    print("=" * 60)
    print("\nArchivos generados:")
    print("  1. synthetic_addresses.csv  - Datos para cargar")
    print("  2. load_addresses.ctl       - Control file para SQL*Loader")
