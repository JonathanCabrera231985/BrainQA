# Guía de Onboarding del Equipo — SIPE Agent Brain (MCP)

Conecta tu Antigravity (o IDE compatible con MCP HTTP) al **Brain Centralizado de SIPECOM** (`https://C50QWFRESE1MEDI:5443`) en **10 segundos**, sin instalar SQL Server ni copiar archivos `.md` en tu equipo.

## Instalación en 1 clic
Abre PowerShell y ejecuta:
```powershell
powershell -ExecutionPolicy Bypass -File "\\C50QWFRESE1MEDI\c$\inetpub\SipeAgentBrain\onboarding\configurar_mcp_equipo.ps1"
```
*(O ejecuta directamente `configurar_mcp_equipo.ps1` desde la carpeta compartida del equipo.)*

### Qué hace el instalador
1. Instala automáticamente el certificado raíz interno SIPECOM (`sipecom-brain-root-ca.cer`) para que el portal web y MCP operen sobre **HTTPS seguro** sin advertencias del navegador.
2. Verifica conectividad en vivo contra `https://C50QWFRESE1MEDI:5443/health`.
3. Registra `"sipe-agent-brain": { "url": "https://C50QWFRESE1MEDI:5443/mcp" }` en `%USERPROFILE%\.gemini\config\mcp_config.json` (sin borrar tus otros MCPs).
4. Instala la regla global `%USERPROFILE%\.gemini\config\rules\sipe-brain-rules.md`.
5. Instala el agente **`sipe-qa-executor`** (`%USERPROFILE%\.gemini\config\skills\sipe-qa-executor\`), incluyendo el verificador de portales/BD/servicios, la plantilla de credenciales por proyecto (`qa-env.template.env`), el logo oficial SIPECOM y el generador de Informe Word SIPECOM paso a paso (`.docx`).
6. Instala el agente **`sipe-repo-orchestrator`** (`%USERPROFILE%\.gemini\config\skills\sipe-repo-orchestrator\`), que reemplaza los scripts heredados `ExtraccionDeRepositorio.ps1` por proyecto: crea la estructura de 3 capas, clona/actualiza repositorios con credenciales seguras (sin PATs embebidos ni persistidos en `.git/config`) y sincroniza el inventario Git con `sync_repositories`.

## Cómo usarlo en el día a día (ejemplos de prompts)
- **Al iniciar trabajo en un proyecto existente:**
  > *"Carga el Brain del proyecto `BAMA` (o `PROPAC-FE`, `FRESENIUS`, `UNACEM`, `DURAGAS-FE`) usando `sipe-agent-brain` y resúmeme los hallazgos críticos abiertos."*
- **Al clonar/actualizar repositorios o dar de alta un proyecto nuevo (reemplaza `ExtraccionDeRepositorio.ps1`):**
  > *"Usa el agente `sipe-repo-orchestrator` para inicializar la estructura de 3 capas de `MI-PROYECTO`, clonar/actualizar sus repositorios desde Azure DevOps con credencial segura y sincronizar el inventario con `sync_repositories`."*
- **Al diseñar o auditar casos de prueba QA:**
  > *"Obtén el prompt `QA_SENIOR_TEST_GEN` y el resumen de la suite vigente de `FRESENIUS` desde `sipe-agent-brain`."*
- **Al ejecutar pruebas QA y generar el Informe Word SIPECOM:**
  > *"Usa el agente `sipe-qa-executor` para verificar el entorno de `DURAGAS-FE` con mi archivo `qa-env.DURAGAS-FE.env`, ejecutar los casos de prueba pendientes, registrar la corrida en `SIPE_AGENT_BRAIN` y generar el Informe Word en formato SIPECOM."*
- **Al registrar un aprendizaje para todo el equipo:**
  > *"Guarda este aprendizaje en `sipe-agent-brain` para `PROPAC-FE`: ..."*
- **Al cerrar un ticket de Mesa de Ayuda:**
  > *"Registra el RCA del ticket `33111` de `BAMA` usando `log_rca_incident`."*
