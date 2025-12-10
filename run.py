#!/usr/bin/env python3
"""
Wrapper Python para ejecutar el proceso de Golden Record.
Alternativa al script bash run.sh con la misma funcionalidad.
"""

import os
import sys
import subprocess
import time
import argparse
from pathlib import Path

# Colores ANSI
class Colors:
    RED = '\033[0;31m'
    GREEN = '\033[0;32m'
    YELLOW = '\033[1;33m'
    BLUE = '\033[0;34m'
    NC = '\033[0m'  # No Color

# Configuración
PROJECT_DIR = Path("/home/jiprieto/projects/citco")
POETRY_BIN = Path.home() / ".local" / "bin" / "poetry"
PYTHON_SCRIPT = "address_golden_record_oracle_pg.py"

def print_colored(message, color=Colors.NC):
    """Imprime mensaje con color."""
    print(f"{color}{message}{Colors.NC}")

def print_header(message):
    """Imprime encabezado con línea separadora."""
    print_colored("=" * 78, Colors.BLUE)
    print_colored(message, Colors.BLUE)
    print_colored("=" * 78, Colors.BLUE)
    print()

def check_directory():
    """Verifica y cambia al directorio del proyecto."""
    if Path.cwd() != PROJECT_DIR:
        print_colored(f"Cambiando al directorio del proyecto...", Colors.YELLOW)
        os.chdir(PROJECT_DIR)

def check_dependencies():
    """Verifica que las dependencias estén instaladas."""
    # Verificar podman-compose o docker-compose
    compose_cmd = None

    if subprocess.run(["which", "podman-compose"], capture_output=True).returncode == 0:
        compose_cmd = "podman-compose"
    elif subprocess.run(["which", "docker-compose"], capture_output=True).returncode == 0:
        compose_cmd = "docker-compose"
    elif subprocess.run(["docker", "compose", "version"], capture_output=True).returncode == 0:
        compose_cmd = "docker compose"

    if not compose_cmd:
        print_colored("✗ Error: No se encontró podman-compose ni docker-compose", Colors.RED)
        sys.exit(1)

    # Verificar Poetry
    if not POETRY_BIN.exists():
        print_colored(f"✗ Error: Poetry no encontrado en {POETRY_BIN}", Colors.RED)
        sys.exit(1)

    return compose_cmd

def run_command(cmd, shell=False, check=True):
    """Ejecuta un comando y retorna el resultado."""
    if isinstance(cmd, list):
        cmd_str = " ".join(cmd)
    else:
        cmd_str = cmd

    try:
        if shell:
            result = subprocess.run(cmd_str, shell=True, check=check)
        else:
            result = subprocess.run(cmd, check=check)
        return result
    except subprocess.CalledProcessError as e:
        print_colored(f"✗ Error al ejecutar: {cmd_str}", Colors.RED)
        sys.exit(1)

def start_containers(compose_cmd):
    """Levanta los contenedores."""
    print_header("Levantando contenedores...")

    run_command(f"{compose_cmd} up -d", shell=True)

    print()
    print_colored("Esperando a que los contenedores estén listos...", Colors.YELLOW)
    print_colored("Oracle puede tardar hasta 60 segundos", Colors.YELLOW)
    print()

    time.sleep(5)
    run_command(f"{compose_cmd} ps", shell=True)

    print()
    print_colored("✓ Contenedores iniciados", Colors.GREEN)
    print_colored("Espera ~60 segundos para que Oracle esté completamente lista", Colors.YELLOW)
    print_colored("Luego ejecuta: ./run.py load-data", Colors.YELLOW)

def stop_containers(compose_cmd):
    """Para los contenedores."""
    print_colored("Parando contenedores (los datos se mantendrán)...", Colors.YELLOW)
    run_command(f"{compose_cmd} stop", shell=True)
    print_colored("✓ Contenedores parados", Colors.GREEN)

def restart_containers(compose_cmd):
    """Reinicia los contenedores."""
    print_colored("Reiniciando contenedores...", Colors.YELLOW)
    run_command(f"{compose_cmd} restart", shell=True)
    print()
    print_colored("✓ Contenedores reiniciados", Colors.GREEN)
    time.sleep(3)
    run_command(f"{compose_cmd} ps", shell=True)

def show_status(compose_cmd):
    """Muestra el estado de los contenedores."""
    print_colored("Estado de contenedores:", Colors.BLUE)
    print()
    run_command(f"{compose_cmd} ps", shell=True)
    print()

    # Ver uso de recursos si docker está disponible
    if subprocess.run(["which", "docker"], capture_output=True).returncode == 0:
        print_colored("Uso de recursos:", Colors.BLUE)
        run_command(
            "docker stats --no-stream golden-record-oracle golden-record-postgres",
            shell=True,
            check=False
        )

def show_logs(compose_cmd):
    """Muestra los logs de los contenedores."""
    print_colored("Mostrando logs (Ctrl+C para salir)...", Colors.BLUE)
    print()
    run_command(f"{compose_cmd} logs -f", shell=True, check=False)

def load_data():
    """Carga los datos en Oracle."""
    print_header("Cargando datos en Oracle...")

    if not (PROJECT_DIR / "synthetic_addresses.csv").exists():
        print_colored("✗ Error: No se encontró synthetic_addresses.csv", Colors.RED)
        print_colored("Genera los datos primero con:", Colors.YELLOW)
        print_colored(f"  {POETRY_BIN} run python generate_synthetic_data.py", Colors.YELLOW)
        sys.exit(1)

    os.chdir(PROJECT_DIR / "docker")
    run_command("./load-data.sh", shell=True)
    os.chdir(PROJECT_DIR)

    print()
    print_colored("✓ Datos cargados", Colors.GREEN)
    print_colored("Ahora puedes ejecutar: ./run.py test", Colors.YELLOW)

def test_connections():
    """Prueba las conexiones a las bases de datos."""
    print_header("Probando conexiones a bases de datos...")

    run_command([str(POETRY_BIN), "run", "python", PYTHON_SCRIPT, "--test"])

    print()
    print_colored("✓ Conexiones verificadas", Colors.GREEN)
    print_colored("Ahora puedes ejecutar: ./run.py run", Colors.YELLOW)

def run_process(threshold=None):
    """Ejecuta el proceso de Golden Record."""
    print_header("Ejecutando proceso de Golden Record")

    if threshold:
        print_colored(f"Threshold: {threshold}", Colors.BLUE)
        print_colored("=" * 78, Colors.BLUE)
        print()
        cmd = [str(POETRY_BIN), "run", "python", PYTHON_SCRIPT, "--threshold", str(threshold)]
    else:
        print_colored("Threshold: 90 (default)", Colors.BLUE)
        print_colored("=" * 78, Colors.BLUE)
        print()
        cmd = [str(POETRY_BIN), "run", "python", PYTHON_SCRIPT]

    run_command(cmd)

    print()
    print_colored("=" * 78, Colors.GREEN)
    print_colored("✓ Proceso completado", Colors.GREEN)
    print_colored("=" * 78, Colors.GREEN)
    print()
    print_colored("Para ver resultados, ejecuta:", Colors.YELLOW)
    print_colored('  docker exec -it golden-record-postgres psql -U postgres -d golden_record -c "SELECT COUNT(*) FROM golden_address;"', Colors.YELLOW)

def clean_postgres():
    """Limpia las tablas de PostgreSQL."""
    print_colored("=" * 78, Colors.YELLOW)
    print_colored("¿Estás seguro de que quieres limpiar las tablas de PostgreSQL?", Colors.YELLOW)
    print_colored("Esto eliminará todos los golden records y mapeos.", Colors.YELLOW)
    print_colored("=" * 78, Colors.YELLOW)
    print()

    confirmation = input("Escribe 'yes' para confirmar: ")

    if confirmation != "yes":
        print_colored("Operación cancelada", Colors.YELLOW)
        return

    print()
    print_colored("Limpiando tablas de PostgreSQL...", Colors.YELLOW)

    sql_commands = """
TRUNCATE TABLE GOLDEN_ADDRESS_MAP CASCADE;
TRUNCATE TABLE GOLDEN_ADDRESS CASCADE;
"""

    cmd = f'docker exec -i golden-record-postgres psql -U postgres -d golden_record <<EOF\n{sql_commands}\nEOF'
    run_command(cmd, shell=True)

    print()
    print_colored("✓ Tablas limpiadas", Colors.GREEN)
    print_colored("Ahora puedes ejecutar: ./run.py run", Colors.YELLOW)

def nuke_all(compose_cmd):
    """Elimina todo (contenedores, volúmenes, datos)."""
    print_colored("=" * 78, Colors.RED)
    print_colored("⚠️  ADVERTENCIA: Esto eliminará TODO", Colors.RED)
    print_colored("=" * 78, Colors.RED)
    print()
    print_colored("Se eliminarán:", Colors.RED)
    print_colored("  - Contenedores", Colors.RED)
    print_colored("  - Volúmenes Docker", Colors.RED)
    print_colored("  - Datos en ./data/oracle y ./data/postgres", Colors.RED)
    print()
    print_colored("Tendrás que volver a cargar los datos con ./run.py load-data", Colors.RED)
    print()

    confirmation = input("Escribe 'NUKE' para confirmar: ")

    if confirmation != "NUKE":
        print_colored("Operación cancelada", Colors.YELLOW)
        return

    print()
    print_colored("Eliminando contenedores y volúmenes...", Colors.RED)
    run_command(f"{compose_cmd} down -v", shell=True)

    print_colored("Eliminando directorios de datos...", Colors.RED)
    if (PROJECT_DIR / "data").exists():
        import shutil
        shutil.rmtree(PROJECT_DIR / "data")

    print()
    print_colored("✓ Todo eliminado", Colors.GREEN)
    print_colored("Para empezar de nuevo:", Colors.YELLOW)
    print_colored("  1. ./run.py start", Colors.YELLOW)
    print_colored("  2. Espera 60 segundos", Colors.YELLOW)
    print_colored("  3. ./run.py load-data", Colors.YELLOW)
    print_colored("  4. ./run.py run", Colors.YELLOW)

def main():
    """Función principal."""
    parser = argparse.ArgumentParser(
        description="Wrapper para ejecutar el proceso de Golden Record",
        formatter_class=argparse.RawDescriptionHelpFormatter,
        epilog="""
Comandos:
  start           Levantar contenedores Docker/Podman
  stop            Parar contenedores (mantiene datos)
  restart         Reiniciar contenedores
  status          Ver estado de contenedores
  logs            Ver logs de contenedores
  load-data       Cargar datos en Oracle (ejecutar solo una vez)
  test            Probar conexiones a bases de datos
  run             Ejecutar proceso de Golden Record
  clean           Limpiar tablas de PostgreSQL
  nuke            Eliminar TODO (contenedores + volúmenes + datos)

Ejemplos:
  ./run.py start              # Levantar contenedores
  ./run.py load-data          # Cargar datos en Oracle
  ./run.py test               # Probar conexiones
  ./run.py run                # Ejecutar proceso con threshold 90
  ./run.py run --threshold 85 # Ejecutar con threshold 85
  ./run.py clean              # Limpiar PostgreSQL
  ./run.py stop               # Parar contenedores
        """
    )

    parser.add_argument(
        "command",
        choices=["start", "stop", "restart", "status", "logs", "load-data",
                 "test", "run", "clean", "nuke"],
        help="Comando a ejecutar"
    )

    parser.add_argument(
        "--threshold",
        type=int,
        help="Threshold de fuzzy matching (solo para comando 'run')"
    )

    args = parser.parse_args()

    check_directory()
    compose_cmd = check_dependencies()

    # Ejecutar comando
    if args.command == "start":
        start_containers(compose_cmd)
    elif args.command == "stop":
        stop_containers(compose_cmd)
    elif args.command == "restart":
        restart_containers(compose_cmd)
    elif args.command == "status":
        show_status(compose_cmd)
    elif args.command == "logs":
        show_logs(compose_cmd)
    elif args.command == "load-data":
        load_data()
    elif args.command == "test":
        test_connections()
    elif args.command == "run":
        run_process(args.threshold)
    elif args.command == "clean":
        clean_postgres()
    elif args.command == "nuke":
        nuke_all(compose_cmd)

if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        print()
        print_colored("Operación interrumpida por el usuario", Colors.YELLOW)
        sys.exit(0)
