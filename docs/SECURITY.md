# 🔒 Security Guidelines - Golden Record

Este documento describe las mejores prácticas de seguridad para el proyecto Golden Record.

## 🚨 Información Sensible

### ⚠️ NUNCA Commitear a Git

Los siguientes archivos contienen información sensible y **NUNCA** deben comitearse a Git:

- ✅ `config.yaml` - Credenciales de bases de datos (YA en .gitignore)
- ✅ `.env` - Variables de entorno (YA en .gitignore)
- ✅ `*.csv` - Archivos de datos (YA en .gitignore)
- ✅ `*.log` - Logs que pueden contener datos sensibles (YA en .gitignore)
- ✅ `data/` - Directorio con datos persistentes (YA en .gitignore)

### Archivos de Ejemplo Incluidos

Estos archivos **SÍ** deben comitearse (no contienen credenciales reales):

- ✅ `config_example.yaml` - Plantilla de configuración
- ✅ `.env.example` - Plantilla de variables de entorno
- ✅ `docker-compose.yml` - Usa variables de entorno con defaults de desarrollo

## 🔐 Credenciales por Defecto

### ⚠️ IMPORTANTE: Cambiar en Producción

Las credenciales incluidas en el proyecto son **SOLO para desarrollo local**:

```yaml
# ⚠️ NO USAR EN PRODUCCIÓN
Oracle:
  Usuario: SYSTEM
  Password: OraclePass123

PostgreSQL:
  Usuario: postgres
  Password: PostgresPass123
```

## 🛡️ Configuración Segura para Producción

### Opción 1: Variables de Entorno

```bash
# 1. Crear archivo .env (no commitear)
cat > .env <<EOF
ORACLE_PASSWORD=TuPasswordSeguraAqui123!
POSTGRES_PASSWORD=OtraPasswordSegura456!
EOF

# 2. Docker Compose lee automáticamente .env
docker-compose up -d
```

### Opción 2: Docker Secrets (Recomendado para Docker Swarm)

```bash
# 1. Crear secrets
echo "password_segura_oracle" | docker secret create oracle_password -
echo "password_segura_postgres" | docker secret create postgres_password -

# 2. Modificar docker-compose.yml para usar secrets
# (ver documentación de Docker Secrets)
```

### Opción 3: Gestores de Secretos Externos

Para producción, considera usar:

- **HashiCorp Vault**
- **AWS Secrets Manager**
- **Azure Key Vault**
- **Google Secret Manager**
- **Kubernetes Secrets**

## 🔍 Verificar Antes de Commitear

### Script de Verificación

Ejecuta esto antes de `git commit`:

```bash
#!/bin/bash
echo "🔍 Verificando archivos sensibles..."

# Buscar credenciales hardcodeadas
if git diff --cached | grep -iE "password|secret|token|api_key" | grep -v "example\|template\|YOUR_"; then
    echo "❌ ADVERTENCIA: Posibles credenciales en el commit!"
    exit 1
fi

# Verificar que archivos sensibles no estén staged
SENSITIVE_FILES="config.yaml .env synthetic_addresses.csv"
for file in $SENSITIVE_FILES; do
    if git diff --cached --name-only | grep -q "^$file$"; then
        echo "❌ ERROR: Archivo sensible detectado: $file"
        exit 1
    fi
done

echo "✅ Verificación de seguridad pasada"
```

Guarda como `pre-commit-security.sh` y usa como pre-commit hook:

```bash
chmod +x pre-commit-security.sh
cp pre-commit-security.sh .git/hooks/pre-commit
```

### Verificación Manual

```bash
# Ver qué archivos se van a commitear
git status

# Ver contenido de lo que se va a commitear
git diff --cached

# Verificar que config.yaml no esté tracked
git ls-files | grep config.yaml
# No debe devolver nada

# Verificar .gitignore
cat .gitignore | grep -E "config.yaml|\.env"
```

## 🗑️ Eliminar Credenciales Comiteadas Accidentalmente

Si accidentalmente comiteaste credenciales:

### Si NO has hecho push aún

```bash
# Opción 1: Resetear el commit
git reset HEAD~1

# Opción 2: Amend el último commit
git reset HEAD config.yaml
git commit --amend --no-edit
```

### Si YA hiciste push

```bash
# ⚠️ IMPORTANTE: Esto reescribe la historia de Git
# Solo hazlo si es un repositorio personal o coordina con tu equipo

# 1. Eliminar el archivo del historial
git filter-branch --force --index-filter \
  "git rm --cached --ignore-unmatch config.yaml" \
  --prune-empty --tag-name-filter cat -- --all

# 2. Force push (coordinar con el equipo primero)
git push origin --force --all
git push origin --force --tags

# 3. CAMBIAR INMEDIATAMENTE LAS CREDENCIALES COMPROMETIDAS
```

**Alternativa moderna (recomendada):**

```bash
# Usar git-filter-repo (más rápido y seguro)
pip install git-filter-repo

git filter-repo --path config.yaml --invert-paths
git push origin --force --all
```

## 🔒 Recomendaciones de Seguridad

### Credenciales

1. ✅ **Usar contraseñas fuertes** (mínimo 16 caracteres, mixtas)
2. ✅ **Rotar contraseñas regularmente** (cada 90 días)
3. ✅ **Contraseñas únicas por entorno** (dev/test/prod diferentes)
4. ✅ **No reutilizar contraseñas** entre servicios
5. ✅ **Usar gestores de contraseñas** (1Password, LastPass, Bitwarden)

### Acceso a Bases de Datos

1. ✅ **Principio de mínimo privilegio**
   ```sql
   -- Crear usuario con permisos limitados
   CREATE USER golden_app WITH PASSWORD 'password_segura';
   GRANT SELECT, INSERT, UPDATE ON golden_address TO golden_app;
   GRANT SELECT, INSERT, UPDATE ON golden_address_map TO golden_app;
   ```

2. ✅ **No usar usuarios administradores** (SYSTEM, postgres) en aplicaciones
3. ✅ **Usar conexiones SSL/TLS** en producción
4. ✅ **Restringir acceso por IP** (whitelist)
5. ✅ **Auditar accesos** (logs de conexión)

### Docker/Podman

1. ✅ **No exponer puertos innecesarios**
   ```yaml
   # MAL - expone puerto al mundo
   ports:
     - "5432:5432"

   # BIEN - solo localhost
   ports:
     - "127.0.0.1:5432:5432"
   ```

2. ✅ **Usar networks aisladas**
3. ✅ **Actualizar imágenes regularmente**
   ```bash
   docker-compose pull
   docker-compose up -d
   ```

4. ✅ **Escanear imágenes por vulnerabilidades**
   ```bash
   docker scan golden-record-oracle
   ```

### Datos Sintéticos

1. ✅ **NO usar datos reales** para desarrollo/testing
2. ✅ Los datos sintéticos están en .gitignore por defecto
3. ✅ **Anonimizar datos reales** si es necesario usarlos

## 📋 Checklist de Seguridad

Antes de subir a producción:

- [ ] Cambiar todas las contraseñas por defecto
- [ ] Configurar variables de entorno o secrets manager
- [ ] Usar usuarios de BD con permisos limitados
- [ ] Habilitar SSL/TLS en conexiones de BD
- [ ] Restringir acceso por IP (firewall/security groups)
- [ ] Configurar logs de auditoría
- [ ] Actualizar todas las imágenes Docker
- [ ] Escanear vulnerabilidades
- [ ] Backup automático de datos
- [ ] Monitoreo de accesos no autorizados
- [ ] Plan de respuesta a incidentes
- [ ] Verificar que .gitignore funciona correctamente
- [ ] Revisar permisos de archivos (chmod 600 para config.yaml)

## 🆘 Respuesta a Incidentes

Si sospechas que las credenciales han sido comprometidas:

1. **Cambiar INMEDIATAMENTE** todas las contraseñas
2. **Revisar logs** de acceso para actividad sospechosa
3. **Auditar datos** para detectar modificaciones no autorizadas
4. **Notificar** al equipo de seguridad
5. **Documentar** el incidente

## 📚 Referencias

- [OWASP Top 10](https://owasp.org/www-project-top-ten/)
- [Docker Security Best Practices](https://docs.docker.com/engine/security/)
- [PostgreSQL Security](https://www.postgresql.org/docs/current/security.html)
- [Oracle Database Security Guide](https://docs.oracle.com/en/database/oracle/oracle-database/21/dbseg/)

---

**Última actualización:** 2025-12-10

**Responsable de Seguridad:** Definir contacto para reportar vulnerabilidades
