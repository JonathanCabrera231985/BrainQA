---
name: sipe-repo-orchestrator
description: Agente Orquestador de Repositorios de SIPECOM S.A. Reemplaza los scripts heredados por proyecto (ExtraccionDeRepositorio.ps1) eliminando PATs embebidos. Lee metadatos desde SIPE_AGENT_BRAIN, crea la estructura estándar de 3 capas, clona o actualiza repositorios de Azure DevOps/Git con credenciales locales seguras, construye el inventario Git completo y sincroniza directo con sync_repositories.
---

# Agente Orquestador de Repositorios SIPECOM (`sipe-repo-orchestrator`)

Activa este agente cuando el usuario solicite **clonar o actualizar repositorios de un proyecto**, **dar de alta un proyecto nuevo desde Azure DevOps/Git**, **sincronizar el inventario de código/commits con `SIPE_AGENT_BRAIN`**, o **reemplazar un script heredado `ExtraccionDeRepositorio.ps1`**.

> **Objetivo arquitectónico:** Los proyectos nuevos de SIPECOM **NO** deben crear copias locales de `ExtraccionDeRepositorio.ps1` con PATs en texto plano. Toda la extracción, inventario y sincronización se orquesta desde este skill reutilizable.

## Reglas de Seguridad Obligatorias

1. **Cero secretos embebidos:** Nunca escribas PATs, contraseñas ni headers `Authorization` en scripts `.ps1`, Markdown, Git ni en `SIPE_AGENT_BRAIN`.
2. **Fuentes válidas de credencial (en orden de prioridad):**
   - Variable de entorno de sesión: `$env:SIPE_AZDEVOPS_PAT` o `$env:AZDEVOPS_PAT`.
   - Archivo local ignorado por Git (`qa-env.<CODIGO>.env` o `.env`, clave `AZDEVOPS_PAT`).
   - Prompt interactivo seguro (`Read-Host -AsSecureString`) cuando no exista variable ni credencial cacheada.
   - Git Credential Manager / autenticación integrada si ya está configurada en el equipo.
3. **Nunca persistir `http.extraHeader` en `.git/config`:** A diferencia de los scripts heredados, este agente **prohíbe** ejecutar `git config http.extraHeader ...` dentro de los repos clonados. Las credenciales se pasan únicamente de forma transitoria por comando (`-c http.extraHeader=...`) y se limpian de memoria al finalizar.

## Flujo Obligatorio de 6 Pasos (AgentOps)

### Paso 1 — Cargar Metadatos desde `SIPE_AGENT_BRAIN`
1. Si no conoces el código exacto del proyecto, llama a `list_projects`.
2. Llama a `get_project_brain(codigoProyecto)` para obtener:
   - `servidorAzureDevOps` (URL base o colección Azure DevOps).
   - `ramaProductiva` confirmada (ej. `main`, `master`).
   - Repositorios ya registrados en `core.Repositorio` para comparar cambios de commit.
3. Si el proyecto es **nuevo** (no existe en el Brain), solicita o confirma con el usuario:
   - `codigoCliente`, `nombreCliente`, `codigoProyecto`, `nombreAplicacion`, `dominioNegocio`, `servidorAzureDevOps` y `ramaProductiva`.
   - Regístralo inmediatamente llamando a `upsert_project`.

### Paso 2 — Inicializar la Estructura Estándar de 3 Capas (si es proyecto nuevo o faltan carpetas)
Ejecuta el helper con `-InitStructure` (o verifica manualmente) para asegurar:
- `directives/` — SOPs, arquitectura y reglas de negocio (sincronizadas con `upsert_directive`).
- `execution/` — Scripts deterministas (Playwright, SQL, APIs, PS1).
- `Informes/` — Entregables oficiales Word/Excel SIPECOM.
- `.tmp/` — Artefactos temporales, logs de sincronización e inventario JSON (ignorado por Git).
- `Repositorios/` — Carpeta destino de repositorios clonados (si el proyecto usa esa convención o `FuentesMain/Repositorios`).
- `.gitignore` — Excluyendo obligatoriamente `*.env`, `qa-env.*.env`, `session-state.json`, `.tmp/`, `bin/`, `obj/`, `node_modules/`.

### Paso 3 — Validar Prerrequisitos y Cadena de Confianza Corporativa (Pre-Flight Hook)
El script auxiliar `sincronizar_repos_sipecom.ps1`:
1. Verifica que `git` esté disponible en `PATH`.
2. Construye el bundle CA corporativo en `.tmp/ca-bundle-sipecom.pem` combinando `C:\Program Files\Git\usr\ssl\certs\ca-bundle.crt` con los certificados de `Cert:\CurrentUser\Root` y `Cert:\CurrentUser\CA` (solo en el entorno de ejecución, sin modificar la configuración global de Git).
3. Resuelve el PAT de forma segura (env var o `Read-Host -AsSecureString`) y **nunca lo imprime en pantalla ni en el JSON de salida**.

### Paso 4 — Descubrimiento, Clonación/Actualización e Inventario Determinista
Ejecuta el script auxiliar determinista:

```powershell
& "$env:USERPROFILE\.gemini\config\skills\sipe-repo-orchestrator\scripts\sincronizar_repos_sipecom.ps1" `
  -CodigoProyecto "<CODIGO_PROYECTO>" `
  -ServidorAzureDevOps "https://azdevops1.sipecom.com/SIPEProyectos" `
  -ProyectoAzureDevOps "<PROYECTO_AZDEVOPS>" `
  -CarpetaDestino ".\Repositorios" `
  -RamaObjetivo "main" `
  -InitStructure `
  -OutputJsonPath ".tmp\repo_sync_<CODIGO_PROYECTO>.json"
```

*(Si los repositorios no están en Azure DevOps Server o se trata de repos Git individuales, usa `-RepoUrls "https://...repo1.git","https://...repo2.git"` en lugar de `-ServidorAzureDevOps`/`-ProyectoAzureDevOps`.)*

Capacidades que ejecuta automáticamente por cada repositorio:
- Descubre repositorios vía API REST de Azure DevOps (`_apis/git/repositories?api-version=6.0`) con escape de URL (`[uri]::EscapeDataString`).
- Si el repo **no existe localmente**: lo clona pasando la credencial de forma transitoria.
- Si el repo **ya existe localmente**: verifica que no tenga cambios sin commitear (`git status --porcelain`). Si está limpio, hace `git fetch --all --prune`, cambia a `ramaObjetivo` si existe en remoto y ejecuta `git pull --ff-only`; si tiene cambios locales, omite el `checkout/pull` para evitar pérdida de trabajo y registra la advertencia en el JSON.
- Detecta rama activa, fallback automático cuando no existe `main` (mantiene rama actual / `master` / default HEAD).
- Extrae el inventario requerido por `SIPE_AGENT_BRAIN`:
  - `nombreRepo`
  - `tipoCapa` (heurística automática por nombre: `API`, `WEB`, `WORKER`, `BD`, `MOBILE`, `CORE`, `OTRO`)
  - `ramaActiva`
  - `ultimoCommitHash` (hash completo y corto en log)
  - `ultimoCommitMensaje`
  - `totalArchivos` (archivos versionados vía `git ls-files`, excluyendo `.git`)
  - `ramasNoFusionadasJson` (ramas remotas/locales no fusionadas en la rama activa, en formato JSON string)

### Paso 5 — Sincronizar Inventario en `SIPE_AGENT_BRAIN`
Lee el archivo `.tmp/repo_sync_<CODIGO_PROYECTO>.json` generado por el script y:
1. Llama a **`sync_repositories`** pasando:
   - `codigoProyecto`: código exacto del proyecto.
   - `repositorios`: arreglo de objetos `{nombreRepo, tipoCapa, ramaActiva, ultimoCommitHash, ultimoCommitMensaje, totalArchivos, ramasNoFusionadasJson}`.
2. Si es un **proyecto nuevo** o detectaste cambios arquitectónicos relevantes, crea o actualiza la directiva inicial llamando a **`upsert_directive`**.
3. Si hubo hallazgos de seguridad en scripts heredados (ej. `ExtraccionDeRepositorio.ps1` con PAT en texto plano), regístralos con **`upsert_finding`** (`severidad: "ALTA"` o `"CRITICA"`, `categoria: "SEGURIDAD"`).
4. Si descubriste una restricción de red, rama no estándar o decisión técnica relevante, regístrala con **`add_learning`**.

### Paso 6 — Cierre AgentOps (Logging, Validación y Rollback/Reintento Seguro)
1. Verifica que cada repositorio reportado en `.tmp/repo_sync_<CODIGO_PROYECTO>.json` tenga `estado` en `ACTUALIZADO`, `CLONADO`, `SIN_CAMBIOS`, o documenta explícitamente cualquier `OMITIDO_DIRTY` / `ERROR`.
2. **Aislamiento de fallos:** Un error al clonar o actualizar un repositorio nunca aborta el resto de repositorios del proyecto.
3. **Reintento seguro:** Ante errores transitorios de red/SSL, reintenta únicamente los repositorios en `ERROR` pasando `-OnlyRepos "RepoA","RepoB"`.
4. **Higiene:** No subas `.tmp/repo_sync_*.json` ni `.tmp/ca-bundle-sipecom.pem` a Git. Limpia `$env:SIPE_AZDEVOPS_PAT` de la sesión cuando ya no se necesite.
5. **Reporte al usuario:** Presenta una tabla resumen con repositorio, capa, rama, commit HEAD, archivos, ramas sin fusionar y estado de sincronización en `SIPE_AGENT_BRAIN`.
