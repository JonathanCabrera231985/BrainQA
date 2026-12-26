# 📜 Historial de Creación, Migraciones y Despliegues — `SIPE_AGENT_BRAIN` (`BrainSipecom`)

Este documento consolida toda la trazabilidad técnica desde la concepción de **`SIPE_AGENT_BRAIN`** hasta su despliegue productivo en **`C50QWFRESE1MEDI`** y la separación definitiva respecto al proyecto cliente **`BAMA`**.

---

## 1. Infraestructura Productiva
- **Servidor:** `C50QWFRESE1MEDI` (Windows Server con IIS `W3SVC`, WinRM y SMB habilitados).
- **Motor de Base de Datos:** Microsoft SQL Server 2017 (`14.00.1000.169`), Base `SIPE_AGENT_BRAIN`.
- **Runtime .NET en Servidor:** `Microsoft.AspNetCore.App 8.0.14` (el proyecto DEBE compilar en `net8.0`, nunca `net9.0`).
- **Sitio IIS:** `SipeAgentBrain` en `C:\inetpub\SipeAgentBrain`
  - **HTTPS (Principal / Seguro):** `https://C50QWFRESE1MEDI:5443/` (CA interna `CN=SIPECOM Internal Brain Root CA, O=SIPECOM S.A.` + certificado TLS `CN=C50QWFRESE1MEDI.DOMSIPECOM.COM` con SANs `C50QWFRESE1MEDI`, `C50QWFRESE1MEDI.DOMSIPECOM.COM`, `10.30.1.97`, `localhost`, válido hasta `21/03/2029`)
  - **HTTP (Compatibilidad MCP/API + Redirect navegador):** `http://C50QWFRESE1MEDI:5180/` (redirige automáticamente navegadores web hacia `https://C50QWFRESE1MEDI:5443/`)
  - **Identidad AppPool:** `IIS APPPOOL\SipeAgentBrain` con roles `db_datareader`, `db_datawriter` y `GRANT EXECUTE` sobre `SIPE_AGENT_BRAIN`.
- **Carpeta compartida de Onboarding:** `\\C50QWFRESE1MEDI\c$\inetpub\SipeAgentBrain\onboarding`

---

## 2. Línea de Tiempo de Creación y Despliegues

### Fase 1 — Diseño y Creación de la Base de Datos (`2026-12-08`)
- Se diseñó la arquitectura centralizada multi-proyecto ([arquitectura_brain_centralizado_sql.md](file:///C:/Users/jcabrera/BrainSipecom/directives/arquitectura_brain_centralizado_sql.md)) con 6 esquemas (`sec`, `core`, `prompt`, `brain`, `qa`, `ops`).
- Se ejecutó [01_SIPE_AGENT_BRAIN_DDL.sql](file:///C:/Users/jcabrera/BrainSipecom/execution/brain_db/01_SIPE_AGENT_BRAIN_DDL.sql) y [02_SIPE_AGENT_BRAIN_SPS.sql](file:///C:/Users/jcabrera/BrainSipecom/execution/brain_db/02_SIPE_AGENT_BRAIN_SPS.sql) en `C50QWFRESE1MEDI` con Autenticación Windows (`DOMSIPECOM\jcabrera`).
- Se cargaron los **2 primeros Prompts Maestros Globales**:
  1. `AGENTICO_3CAPAS` (`v1.0.0`) — Metodología agéntica de 3 capas.
  2. `QA_SENIOR_TEST_GEN` (`v1.1.0`) — Auditoría, creación y estimación de matrices QA.

### Fase 2 — Migración Masiva de 13 Proyectos Históricos (`2026-12-08`)
- Se creó [migrar_proyecto_md_a_sql.ps1](file:///C:/Users/jcabrera/BrainSipecom/execution/brain_db/migrar_proyecto_md_a_sql.ps1) y [migrar_todos_los_proyectos.ps1](file:///C:/Users/jcabrera/BrainSipecom/execution/brain_db/migrar_todos_los_proyectos.ps1).
- Se migraron **13 proyectos** (`BAMA`, `PROPAC-FE`, `FRESENIUS`, `UNACEM`, `DURAGAS-FE`, `CER-CARNICOS`, `CER-EMPLEO`, `CER-PROVEEDORES`, `CER-MATRIX`, `FORTIUS`, `GRUPO-ROMERO`, `LATINA-QA`, `PROYECTO-SUITE`), más hallazgos `BUG-01..BUG-13` y el RCA del Ticket `33111` de `BAMA`.
- **Correcciones técnicas aplicadas durante la migración:**
  - Ampliación de `qa.CasoPrueba.HerramientaAuto` a `NVARCHAR(100)` y truncamiento seguro en SQL/C#.
  - Manejo de repositorios Git vacíos en PowerShell (`$ErrorActionPreference = "Continue"` alrededor de `git`).
  - Reconocimiento de variantes de carpeta de casos de prueba (`Casos de Prueba`, `CasosdePruebas`, `Casos de Pruebas`, `Documentación`).

### Fase 3 — Despliegue v1 del Servidor MCP / API REST / Portal Web (`2026-12-08`)
- Se construyó `SipeAgentBrain.Server` (.NET 8.0) con **12 tools MCP**, API REST, Portal Web (`wwwroot/`) y exportador OpenXML `.xlsx` (`QaExcelExporter.cs`).
- Se resolvió la restricción del proxy corporativo (`NU1301: PartialChain` contra `api.nuget.org`) compilando y publicando 100% offline contra la caché NuGet local con `Microsoft.Data.SqlClient 5.1.6` y `Microsoft.IdentityModel.JsonWebTokens 8.10.0`.
- Se creó [desplegar_en_c50.ps1](file:///C:/Users/jcabrera/BrainSipecom/execution/brain_server/desplegar_en_c50.ps1) (WinRM + SMB + IIS + Firewall + permisos SQL) y el kit de onboarding [configurar_mcp_equipo.ps1](file:///C:/Users/jcabrera/BrainSipecom/execution/brain_onboarding/configurar_mcp_equipo.ps1).

### Fase 4 — Despliegue v2: Escritura de Matrices QA, Repositorios y Migración Completa `DURAGAS-FE` (`2026-12-09`)
- A raíz de la actualización de `main` en `DURAGAS-FE`, se amplió `SipeAgentBrain.Server` de 12 a **15 tools MCP**:
  - `save_qa_suite` (`POST /api/projects/{code}/qa/suite`)
  - `upsert_qa_cases` (`POST /api/projects/{code}/qa/cases`)
  - `sync_repositories` (`POST /api/projects/{code}/repositories`)
- Se migró el workspace activo `C:\Users\jcabrera\Downloads\Duragas` cargando sus **110 casos QA**, **12 checklists** y **4 repositorios** en `DURAGAS-FE`.
- Se agregó en [sipe-brain-rules.md](file:///C:/Users/jcabrera/BrainSipecom/execution/brain_onboarding/sipe-brain-rules.md) la regla obligatoria #4: **Evaluación de mejora de `QA_SENIOR_TEST_GEN` con confirmación del usuario** tras cada actualización de `main`.

### Fase 5 — Despliegue v3: Agente Ejecutor QA (`QA_TEST_EXECUTOR`), Entornos e Informe Word SIPECOM (`2026-12-13`)
- Basado en `C:\Users\jcabrera\agente_QA_TesterDuragas` y los informes oficiales `QA - IPA` de SIPECOM (logo oficial extraído `logo_sipecom.png` de 4,037 bytes).
- Se ejecutó [03_SIPE_AGENT_BRAIN_QA_EXECUTION.sql](file:///C:/Users/jcabrera/BrainSipecom/execution/brain_db/03_SIPE_AGENT_BRAIN_QA_EXECUTION.sql):
  - Nuevas tablas `qa.EjecucionPrueba` y `qa.ResultadoCasoEjecucion` (**21 tablas totales**).
  - Nuevo Prompt Maestro Global **`QA_TEST_EXECUTOR` (`v1.0.0`)** (**3 prompts vigentes**).
  - Seed de `core.ConfiguracionAmbiente` (sin contraseñas) para `DURAGAS-FE` y `BAMA`.
- Se amplió `SipeAgentBrain.Server` de 15 a **18 tools MCP** + exportador Word corporativo [SipecomWordReportExporter.cs](file:///C:/Users/jcabrera/BrainSipecom/execution/brain_server/Services/SipecomWordReportExporter.cs):
  - `get_project_environment` (`GET /api/projects/{code}/environment`)
  - `upsert_project_environment` (`POST /api/projects/{code}/environment`)
  - `log_qa_execution` (`POST /api/projects/{code}/qa/executions` + descarga `GET /api/projects/{code}/qa/executions/{id}/report.docx`)
- Se creó el kit `execution/qa_executor/` (`qa-env.template.env`, `verificar_entorno_proyecto.ps1`, `generar_informe_word_sipecom.ps1`, `SipecomWordReporter.ts`, `envConfig.ts`) y el skill global **`sipe-qa-executor`**, integrado al instalador 1-clic del equipo.

### Fase 6 — Separación Arquitectónica de `BAMA` hacia `C:\Users\jcabrera\BrainSipecom` (`2026-12-17`)
- Se separaron completamente todos los componentes de infraestructura/plataforma del Brain hacia `C:\Users\jcabrera\BrainSipecom`.
- `c:\Users\jcabrera\BAMA` quedó limpio como un proyecto cliente estándar (MTRA Banco Machala), equivalente a `Propac FE`, `Fresenius`, `UNACEM` y `Duragas`.

### Fase 7 — QA Ejecutor Paso a Paso (`v1.1.0`) + Portal HTTPS Seguro (`2026-12-17`)
- Se actualizó el prompt maestro **`QA_TEST_EXECUTOR`** a la versión **`1.1.0`** en `SIPE_AGENT_BRAIN`, junto con el skill `sipe-qa-executor` y `sipe-brain-rules.md`:
  - Capturas PNG detalladas obligatorias en cada sub-paso (pantalla inicial, datos diligenciados, interacciones intermedias y resultado final).
  - Documento Word SIPECOM generado paso a paso (`Paso 1..N` con esperado vs. observado, pie de figura y cuadro de resultado final) + sección de casos actualizados.
  - Actualización obligatoria de casos de prueba en `SIPE_AGENT_BRAIN` mediante `upsert_qa_cases` cuando el flujo real legítimo requiera ajuste (sin ocultar defectos reales).
- Se endureció el portal `SipeAgentBrain` para eliminar la advertencia "No es seguro":
  - Se creó la CA interna `SIPECOM Internal Brain Root CA` y un certificado TLS firmado con SANs válidos (`C50QWFRESE1MEDI`, `C50QWFRESE1MEDI.DOMSIPECOM.COM`, `10.30.1.97`, `localhost`) enlazado al puerto `5443` en IIS (reemplazando el cert GUID de Entra).
  - Se agregaron encabezados de seguridad (`HSTS`, `X-Content-Type-Options`, `X-Frame-Options`, `Referrer-Policy`) y redirección automática de navegadores desde HTTP `:5180` hacia HTTPS `:5443`.
  - Se exportó `sipecom-brain-root-ca.cer` al kit de onboarding e instalador 1-clic (`configurar_mcp_equipo.ps1`) para confianza automática en los equipos del equipo.

### Fase 8 — Ciclo AgentOps de 6 Etapas, Orquestador de Repositorios y Endurecimiento de Portal (`2026-12-25`)
> **Estado:** Documentación y arquitectura completadas; endurecimiento del portal e integración del skill `sipe-repo-orchestrator` en curso de validación antes de despliegue productivo. *(No se registran resultados de pruebas ni despliegue en `C50QWFRESE1MEDI` hasta completar verificación independiente.)*
- **Directiva de AgentOps (`6 Etapas`):** Se creó [agentops_ciclo_6_etapas.md](file:///C:/Users/jcabrera/BrainSipecom/directives/agentops_ciclo_6_etapas.md) definiendo el ciclo cerrado (*Diseño y Planificación → Desarrollo e Ingeniería de Prompts → Pruebas y Evaluación → Despliegue y Publicación → Monitoreo y Observabilidad → Mejora Continua y Gobernanza*), diagrama Mermaid, *Quality Gates*, KPIs, responsables y checklist operativo.
- **Migración RBAC del Portal (`04`):** Se documentó la referencia a [04_SIPE_AGENT_BRAIN_PORTAL_RBAC.sql](file:///C:/Users/jcabrera/BrainSipecom/execution/brain_db/04_SIPE_AGENT_BRAIN_PORTAL_RBAC.sql) (`sec.SesionPortal`, `PasswordHash` PBKDF2-SHA256 y roles `ADMIN` / `VIEWER`).
- **Endurecimiento de Seguridad del Portal Web (En validación):** Auditoría OWASP ejecutada sobre `execution/brain_server/` (`SEC-01..SEC-20`) cubriendo autenticación/RBAC en endpoints REST y `/mcp`, eliminación de clave por defecto embebida, protección XSS/CSRF, rate limiting, CORS estricto, cabeceras de seguridad (CSP, `Permissions-Policy`, `Cache-Control: no-store`), política de contraseñas y enmascaramiento de secretos.
- **Agente / Skill `sipe-repo-orchestrator` (En validación):** Incorporación del skill reutilizable en `execution/brain_onboarding/skills/sipe-repo-orchestrator/` para sustituir los scripts heredados `ExtraccionDeRepositorio.ps1` por proyecto, con actualización de `configurar_mcp_equipo.ps1`, `sipe-brain-rules.md` y `README_EQUIPO.md`.
- **Documentación Operativa:** Se actualizó [README.md](file:///C:/Users/jcabrera/BrainSipecom/README.md) para reflejar el portal endurecido (`RBAC ADMIN/VIEWER`), `sipe-repo-orchestrator`, la migración `04` y la directiva de las 6 etapas de AgentOps.

---

## 3. Catálogo de los 18 Tools MCP Activos (`http://C50QWFRESE1MEDI:5180/mcp`)

| # | Tool MCP | Propósito |
| :-: | :--- | :--- |
| 1 | `list_projects` | Lista todos los proyectos activos en `SIPE_AGENT_BRAIN`. |
| 2 | `get_project_brain` | Carga ficha, repos, directivas, hallazgos abiertos y aprendizajes del proyecto + globales. |
| 3 | `get_prompt` | Obtiene el prompt maestro vigente (`AGENTICO_3CAPAS`, `QA_SENIOR_TEST_GEN`, `QA_TEST_EXECUTOR`) + bloques de dominio. |
| 4 | `add_learning` | Registra aprendizajes (de proyecto o globales) con deduplicación SHA-256. |
| 5 | `get_qa_suite_summary` | Devuelve resumen, esfuerzo estimado y checklists de la suite QA vigente. |
| 6 | `search_qa_cases` | Busca/filtra casos QA por texto, tipo de prueba o criticidad. |
| 7 | `log_rca_incident` | Registra diagnósticos de Mesa de Ayuda (`ops.IncidenteRCA`). |
| 8 | `upsert_project` | Crea o actualiza clientes y proyectos en `core.Cliente` / `core.Proyecto`. |
| 9 | `upsert_directive` | Versiona directivas técnicas del proyecto (`brain.Directiva`). |
| 10 | `upsert_finding` | Registra o actualiza hallazgos/defectos `BUG-XX` (`brain.HallazgoTecnico`). |
| 11 | `update_prompt_version` | Publica nueva versión SemVer de un prompt maestro (manteniendo historial). |
| 12 | `export_qa_excel` | Devuelve la URL de descarga del Excel `.xlsx` consolidado (2 hojas). |
| 13 | `save_qa_suite` | Crea nueva versión vigente de suite QA con casos, checklists y recálculo automático de horas. |
| 14 | `upsert_qa_cases` | Alta/edición incremental de casos QA (por `CodigoTC`) y checklists en la suite vigente. |
| 15 | `sync_repositories` | Sincroniza inventario Git (rama, commit HEAD, mensaje, ramas no fusionadas). |
| 16 | `get_project_environment` | Devuelve rutas de portales, BD (sin contraseñas), servicios Windows y punteros `.env`. |
| 17 | `upsert_project_environment` | Actualiza metadatos de ambiente bloqueando secretos en texto plano. |
| 18 | `log_qa_execution` | Persiste corrida QA + resultados por caso, actualiza `EstadoCaso` y entrega URL del Informe Word SIPECOM (`.docx`). |
