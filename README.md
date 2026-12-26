# 🧠 BrainSipecom — Plataforma Corporativa `SIPE_AGENT_BRAIN`

Repositorio independiente de la plataforma centralizada de **Memoria Agéntica, Prompts Unificados, Matrices QA, Ejecución de Pruebas e Informes Word SIPECOM**.

> **Servidor Productivo:** `C50QWFRESE1MEDI`  
> **Base de Datos:** SQL Server 2017 (`14.00.1000`) — `SIPE_AGENT_BRAIN` (6 esquemas, 22 tablas, 4 SPs)  
> **Portal Web y API REST (HTTPS Seguro + RBAC):** `https://C50QWFRESE1MEDI:5443/` *(HTTP `:5180` redirige automáticamente el navegador a HTTPS; acceso por roles `ADMIN` / `VIEWER`)*  
> **Servidor MCP (18 tools):** `https://C50QWFRESE1MEDI:5443/mcp` *(compatible también con `http://C50QWFRESE1MEDI:5180/mcp`)*  
> **Kit de Onboarding del Equipo:** `\\C50QWFRESE1MEDI\c$\inetpub\SipeAgentBrain\onboarding`

---

## Estructura del Proyecto

```text
C:\Users\jcabrera\BrainSipecom\
├── README.md                                        # Este archivo (guía operativa rápida)
├── HISTORIAL_CREACION_Y_DESPLIEGUES.md              # Bitácora completa desde creación hasta despliegues actuales
├── .gitignore                                       # Exclusiones (.tmp/, bin/, obj/, publish/, *.env)
├── directives/
│   ├── arquitectura_brain_centralizado_sql.md       # Arquitectura 4 capas y Modelo ER de SIPE_AGENT_BRAIN
│   └── agentops_ciclo_6_etapas.md                   # Directiva de Las Seis Etapas del Ciclo de AgentOps
├── execution/
│   ├── brain_db/                                    # DDL, Stored Procedures y migradores multi-proyecto
│   │   ├── 01_SIPE_AGENT_BRAIN_DDL.sql              # Esquemas sec, core, prompt, brain, qa, ops (19 tablas)
│   │   ├── 02_SIPE_AGENT_BRAIN_SPS.sql              # 4 Stored Procedures de consumo MCP/API
│   │   ├── 03_SIPE_AGENT_BRAIN_QA_EXECUTION.sql     # Tablas qa.EjecucionPrueba/ResultadoCaso + Prompt QA_TEST_EXECUTOR
│   │   ├── 04_SIPE_AGENT_BRAIN_PORTAL_RBAC.sql      # Autenticación Portal Web (PBKDF2), sec.SesionPortal y RBAC ADMIN/VIEWER
│   │   ├── ejecutar_sql_script.ps1                  # Ejecutor seguro con Autenticación Windows
│   │   ├── migrar_proyecto_md_a_sql.ps1             # Migrador individual de workspaces cliente (.md/.xlsx/git -> SQL)
│   │   └── migrar_todos_los_proyectos.ps1           # Migrador masivo de proyectos SIPECOM
│   ├── brain_server/                                # Servidor MCP + API REST + Portal Web endurecido (.NET 8.0 / IIS)
│   │   ├── SipeAgentBrain.Server.csproj             # Target net8.0 (copia Assets/logo_sipecom.png)
│   │   ├── Program.cs                               # Endpoints REST, RBAC, /mcp, /health, export .xlsx y report .docx
│   │   ├── Data/BrainRepository.cs                  # Capa de acceso SQL Server (operaciones parametrizadas)
│   │   ├── Mcp/McpHandler.cs                        # Protocolo MCP Streamable HTTP JSON-RPC 2.0 (18 tools)
│   │   ├── Services/PortalAuthService.cs            # Hash PBKDF2-SHA256 y gestión de sesiones Portal Web
│   │   ├── Services/QaExcelExporter.cs              # Exportador OpenXML .xlsx (2 hojas corporativas)
│   │   ├── Services/SipecomWordReportExporter.cs    # Exportador OpenXML .docx (formato QA - IPA SIPECOM)
│   │   ├── Assets/logo_sipecom.png                  # Logo oficial SIPECOM (4,037 bytes)
│   │   ├── wwwroot/                                 # Portal Web UI (index.html, app.js, wiki.js, styles.css)
│   │   └── desplegar_en_c50.ps1                     # Despliegue remoto WinRM/SMB a IIS C50QWFRESE1MEDI
│   ├── brain_onboarding/                            # Instalador 1-clic y reglas globales del equipo
│   │   ├── configurar_mcp_equipo.ps1                # Configura mcp_config.json, reglas y skills globales
│   │   ├── sipe-brain-rules.md                      # Reglas globales obligatorias para agentes IA
│   │   ├── README_EQUIPO.md                         # Guía rápida para QA, Dev y Mesa de Ayuda
│   │   └── skills/
│   │       ├── sipe-qa-executor/                    # Skill global del Agente Ejecutor QA (v1.1.0) + scripts + logo
│   │       └── sipe-repo-orchestrator/              # Skill global Orquestador de Repositorios (reemplaza ExtraccionDeRepositorio.ps1)
│   └── qa_executor/                                 # Kit Ejecutor Multi-Proyecto (independiente de cliente)
│       ├── qa-env.template.env                      # Plantilla universal de credenciales, portales, BD y servicios
│       ├── verificar_entorno_proyecto.ps1           # Validador HTTP/SQL/Servicios Windows + -InitFromBrain
│       ├── generar_informe_word_sipecom.ps1         # Generador local .docx OpenXML formato SIPECOM
│       ├── assets/logo_sipecom.png                  # Logo oficial SIPECOM
│       └── playwright-template/                     # SipecomWordReporter.ts y envConfig.ts para Playwright
└── .tmp/                                            # Scripts SQL generados y archivos temporales de prueba
```

---

## Gobierno AgentOps y Documentación Clave

- **[Las Seis Etapas del Ciclo de AgentOps](file:///C:/Users/jcabrera/BrainSipecom/directives/agentops_ciclo_6_etapas.md):** Estándar operativo de lazo cerrado (Diseño y Planificación → Desarrollo y Prompts → Pruebas y Evaluación → Despliegue y Publicación → Monitoreo y Observabilidad → Mejora Continua y Gobernanza), con diagrama Mermaid, *Quality Gates*, KPIs y checklist por release.
- **[Arquitectura del Brain Centralizado](file:///C:/Users/jcabrera/BrainSipecom/directives/arquitectura_brain_centralizado_sql.md):** Modelo ER (6 esquemas), capa de servicios MCP/REST y estrategia multi-proyecto.
- **Orquestación de Repositorios (`sipe-repo-orchestrator`):** Sustituye los scripts heredados `ExtraccionDeRepositorio.ps1` por proyecto; gestiona clone/fetch/pull seguro (sin PATs hardcodeados), estructura de 3 capas y sincronización `sync_repositories`.
- **Portal Web Endurecido (`RBAC ADMIN / VIEWER`):** Autenticación con contraseñas cifradas (`PBKDF2-SHA256`), sesiones revocables (`sec.SesionPortal`), cabeceras de seguridad HTTPS/TLS (`:5443`) y auditoría en `sec.AuditoriaEvento`.

---

## Comandos Operativos Frecuentes

### 1. Compilar, Publicar Offline y Redesplegar en `C50QWFRESE1MEDI`
> **Importante:** Por el proxy corporativo, usar siempre caché NuGet local (`--source`).
```powershell
dotnet publish "C:\Users\jcabrera\BrainSipecom\execution\brain_server\SipeAgentBrain.Server.csproj" `
  -c Release `
  -o "C:\Users\jcabrera\BrainSipecom\execution\brain_server\publish" `
  --source "C:\Users\jcabrera\.nuget\packages" `
  --source "C:\Program Files (x86)\Microsoft SDKs\NuGetPackages"

& "C:\Users\jcabrera\BrainSipecom\execution\brain_server\desplegar_en_c50.ps1"
```

### 2. Sincronizar Kit de Onboarding hacia el Servidor
```powershell
Copy-Item "C:\Users\jcabrera\BrainSipecom\execution\brain_onboarding\*" `
  "\\C50QWFRESE1MEDI\c$\inetpub\SipeAgentBrain\onboarding" -Recurse -Force
```

### 3. Instalar en el Equipo de un Nuevo Integrante (1 clic)
```powershell
powershell -ExecutionPolicy Bypass -File "\\C50QWFRESE1MEDI\c$\inetpub\SipeAgentBrain\onboarding\configurar_mcp_equipo.ps1"
```

### 4. Migrar un Proyecto Cliente Nuevo hacia `SIPE_AGENT_BRAIN`
```powershell
& "C:\Users\jcabrera\BrainSipecom\execution\brain_db\migrar_proyecto_md_a_sql.ps1" `
  -ProjectPath "C:\Ruta\ProyectoCliente" `
  -CodigoCliente "CLI" -NombreCliente "Nombre Cliente" `
  -CodigoProyecto "CLI-APP" -NombreAplicacion "Aplicación" `
  -DominioNegocio "FACTURACION_ELECTRONICA" `
  -OutputSqlPath "C:\Users\jcabrera\BrainSipecom\.tmp\migracion_CLI-APP.sql"

& "C:\Users\jcabrera\BrainSipecom\execution\brain_db\ejecutar_sql_script.ps1" `
  -ServerInstance "C50QWFRESE1MEDI" -InitialDatabase "SIPE_AGENT_BRAIN" `
  -ScriptPaths @("C:\Users\jcabrera\BrainSipecom\.tmp\migracion_CLI-APP.sql")
```
