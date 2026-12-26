# Directiva de Arquitectura: Las Seis Etapas del Ciclo de AgentOps — `SIPE_AGENT_BRAIN`

> **Versión:** `1.0.0`  
> **Fecha:** `2026-12-25`  
> **Ámbito:** Plataforma Corporativa **`SIPE_AGENT_BRAIN`** (`C50QWFRESE1MEDI`), Portal Web con RBAC (`ADMIN` / `VIEWER`), Servidor MCP (18 tools), Skills globales **`sipe-qa-executor` (v1.1.0)** y **`sipe-repo-orchestrator`**.  
> **Relación:** Complementa a [arquitectura_brain_centralizado_sql.md](file:///C:/Users/jcabrera/BrainSipecom/directives/arquitectura_brain_centralizado_sql.md) (modelo ER y arquitectura de 4 capas).

---

## 1. Propósito

**AgentOps** aplica disciplina de ingeniería operativa al ciclo de vida completo de agentes de IA en SIPECOM: desde que se define un objetivo de negocio y se carga el contexto del proyecto, hasta que se despliegan cambios en producción, se observan sus métricas/auditoría y se retroalimenta el conocimiento global sin perder trazabilidad ni seguridad.

Esta directiva estandariza **Las Seis Etapas del Ciclo de AgentOps** en un lazo cerrado y auditable sobre **`SIPE_AGENT_BRAIN`**, asegurando que tanto los agentes IA (Antigravity, Claude, Gemini vía MCP) como los equipos humanos (QA, Desarrollo, Infraestructura/DevOps, Mesa de Ayuda) operen bajo las mismas compuertas de calidad (*Quality Gates*), controles RBAC y reglas de higiene de credenciales.

---

## 2. Diagrama del Ciclo Cerrado de AgentOps (6 Etapas)

```mermaid
flowchart TD
    E1["1. Diseño y Planificación<br/>get_project_brain · RBAC · Guardrails"]
    E2["2. Desarrollo e Ingeniería de Prompts<br/>SemVer + SHA-256 · 3 Capas · Skills"]
    E3["3. Pruebas y Evaluación<br/>sipe-qa-executor v1.1.0 · PNG paso a paso"]
    E4["4. Despliegue y Publicación<br/>dotnet publish offline · desplegar_en_c50.ps1"]
    E5["5. Monitoreo y Observabilidad<br/>/health · sec.AuditoriaEvento · RCA"]
    E6["6. Mejora Continua y Gobernanza<br/>add_learning · Revisión Prompts · Auditoría"]

    E1 -->|"Gate 1: Alcance, Roles y Riesgos aprobados"| E2
    E2 -->|"Gate 2: Prompt versionado + Skills válidos"| E3
    E3 -->|"Gate 3: Evidencia completa + Cero críticos"| E4
    E4 -->|"Gate 4: TLS/CA + Migraciones + Onboarding OK"| E5
    E5 -->|"Gate 5: SLA /health + Auditoría sin anomalías"| E6
    E6 -->|"Lazo de retroalimentación: Aprendizajes y nuevas reglas"| E1

    E3 -.->|"FALLIDO / Hallazgo BUG-XX"| E2
    E5 -.->|"Incidente RCA (log_rca_incident)"| E2
    E5 -.->|"Rollback controlado si falla healthcheck"| E4
```

> **Principio de Lazo Cerrado:** Ningún defecto (`upsert_finding`), incidente de Mesa de Ayuda (`log_rca_incident`) o descubrimiento técnico (`add_learning`) queda aislado en carpetas locales o chats. Todo vuelve a alimentar **`SIPE_AGENT_BRAIN`** para mejorar la siguiente iteración de la Etapa 1 y la Etapa 2.

---

## 3. Detalle Operativo de las Seis Etapas

### Etapa 1 — Diseño y Planificación (*Design & Planning*)

**Objetivo:** Establecer el contexto real del proyecto, delimitar el alcance y los riesgos, asignar permisos mínimos (RBAC) y definir las barreras de seguridad (*guardrails*) antes de modificar código, prompts o ambientes.

- **Entradas:** Solicitud de negocio/ticket, código de proyecto (`list_projects`), historial de repositorios.
- **Acciones clave en `SIPE_AGENT_BRAIN`:**
  1. **Carga obligatoria de contexto:** Ejecutar `get_project_brain(codigoProyecto)` para recuperar ficha, repositorios, rama productiva confirmada, directivas vigentes, hallazgos abiertos y aprendizajes (de proyecto + globales).
  2. **Sincronización de repositorios:** Si se trata de un proyecto nuevo o una actualización de fuentes, invocar el skill **`sipe-repo-orchestrator`** para descubrir ramas/commits y alinear la estructura de 3 capas (`directives/`, `execution/`, `Informes/`, `.tmp/`, `.gitignore`) sin scripts `ExtraccionDeRepositorio.ps1` duplicados por proyecto.
  3. **Clasificación de riesgo y alcance:** Determinar si el cambio afecta:
     - Solo documentación/matriz QA (riesgo bajo).
     - Prompts maestros globales (`prompt.PromptMaestro`) o skills compartidos (riesgo medio-alto: impacta todos los proyectos).
     - Esquema SQL, `SipeAgentBrain.Server`, TLS o RBAC (riesgo alto: requiere ventana de mantenimiento y plan de rollback).
  4. **Definición de roles RBAC (Principio de Mínimo Privilegio):**
     - **`ADMIN`**: Gobierno total del portal, gestión de usuarios/accesos (`sec.UsuarioProyectoRol`), eliminación controlada de proyectos y aprobación de cambios globales.
     - **`VIEWER`**: Rol de solo lectura para consulta de proyectos, matriz QA, hallazgos, prompts y Wiki sin permisos de escritura, eliminación ni administración.
     - Roles técnicos del modelo ER (`QA_SENIOR`, `QA_ANALYST`, `DEV`, `MESA_AYUDA`, `AGENT_SERVICE`) acotados al proyecto cuando aplique.
  5. **Guardrails obligatorios:**
     - Prohibición estricta de almacenar contraseñas, PATs o tokens en texto plano en `SIPE_AGENT_BRAIN`, Markdown o Git.
     - Confirmación humana explícita antes de actualizar prompts globales (`update_prompt_version`) o ejecutar acciones destructivas (eliminación de proyectos, cambios en producción).
- **Herramientas / Archivos:** `list_projects`, `get_project_brain`, `upsert_project`, `sipe-repo-orchestrator`, `sec.Rol` / `sec.UsuarioProyectoRol` ([04_SIPE_AGENT_BRAIN_PORTAL_RBAC.sql](file:///C:/Users/jcabrera/BrainSipecom/execution/brain_db/04_SIPE_AGENT_BRAIN_PORTAL_RBAC.sql)).
- **Quality Gate 1 (Criterio de salida):** Contexto cargado vía MCP, rama productiva confirmada, alcance/riesgos documentados, responsables y roles RBAC asignados, criterios de éxito y rollback definidos.
- **Responsables (Owners):** Líder Técnico / Arquitecto + Product Owner / Líder QA.
- **KPIs:** `% de tareas iniciadas con get_project_brain`, `Tiempo de onboarding de proyecto nuevo (h)`, `0 incidentes por suposición de rama equivocada`.

---

### Etapa 2 — Desarrollo e Ingeniería de Prompts (*Development & Prompt Engineering*)

**Objetivo:** Construir o actualizar capacidades de agentes, código de plataforma y prompts centralizados bajo versionado inmutable, separación estricta de responsabilidades (3 capas) y reutilización entre proyectos.

- **Entradas:** Plan aprobado en Gate 1, directiva técnica vigente (`brain.Directiva`), hallazgos previos (`brain.HallazgoTecnico`).
- **Acciones clave en `SIPE_AGENT_BRAIN`:**
  1. **Prompts Maestros Centralizados (NO duplicar `.md` locales):**
     - `AGENTICO_3CAPAS` — Metodología agéntica de 3 capas (Directivas → Orquestación → Ejecución).
     - `QA_SENIOR_TEST_GEN` — Auditoría, diseño y estimación determinista de matrices QA.
     - `QA_TEST_EXECUTOR` (`v1.1.0`) — Ejecución determinista paso a paso y emisión de Informes Word SIPECOM (`QA - IPA`).
     - Bloques modulares por dominio (`prompt.PromptBloqueDominio`) para reglas específicas (`MFT_BANCARIO`, `FACTURACION_ELECTRONICA`, `B2B_MULTIPAIS`, `MANUFACTURA_SAP`).
  2. **Versionado SemVer + Integridad SHA-256:**
     - Toda modificación a un prompt maestro se publica mediante `update_prompt_version` manteniendo el historial inmutable en `prompt.PromptVersion` (versión semántica `MAJOR.MINOR.PATCH` + hash `SHA-256`).
     - *Regla de alcance:* Detalles de un solo cliente van en `upsert_directive`, `upsert_finding` o `add_learning`; únicamente patrones transversales justifican cambiar un prompt global.
  3. **Separación de 3 Capas:**
     - **Capa 1 — Directivas (`directives/`):** Qué hacer, arquitectura, criterios de negocio y reglas operativas en Markdown.
     - **Capa 2 — Orquestación (Agente IA vía MCP):** Razonamiento, carga de contexto, selección de tools MCP, manejo de errores y comunicación con el usuario.
     - **Capa 3 — Ejecución (`execution/`):** Scripts PowerShell, código .NET 8 (`SipeAgentBrain.Server`), SQL idempotentes (`01..04`), Playwright y exportadores OpenXML deterministas.
  4. **Creación y mantenimiento de Skills globales (`execution/brain_onboarding/skills/`):**
     - **`sipe-qa-executor` (v1.1.0):** Ejecución Web/Playwright, SOAP/REST, SQL read-only (`WITH (NOLOCK)`), Servicios Windows e Informe Word paso a paso.
     - **`sipe-repo-orchestrator`:** Orquestación Git/Azure DevOps (clone/fetch/pull, detección de rama activa/HEAD/ramas no fusionadas, bootstrap de estructura de 3 capas y `sync_repositories`) con manejo seguro de credenciales locales (cero PATs hardcodeados).
  5. **Seguridad desde el diseño (*Secure by Design*):** Consultas SQL parametrizadas, codificación segura en vistas HTML/JS contra XSS, contraseñas con `PBKDF2-SHA256`, tokens de sesión almacenados solo como hash `SHA-256` en `sec.SesionPortal`, encabezados HTTP de seguridad y rate limiting.
- **Herramientas / Archivos:** `get_prompt`, `update_prompt_version`, `upsert_directive`, `sync_repositories`, `execution/brain_onboarding/sipe-brain-rules.md`, `execution/brain_server/`.
- **Quality Gate 2 (Criterio de salida):** Prompt publicado con SemVer + SHA-256 (con confirmación humana si es global), cero secretos/PATs en código o SQL, skills documentados y consistentes con `sipe-brain-rules.md`, código compilable localmente.
- **Responsables (Owners):** Ingeniero IA / Prompt Engineer + Desarrollador Plataforma (.NET / PowerShell / SQL).
- **KPIs:** `Tasa de reutilización de prompts centrales (meta 100%)`, `Número de archivos .md duplicados por cliente (meta 0)`, `Deriva de versión de skills entre equipos`.

---

### Etapa 3 — Pruebas y Evaluación (*Testing & Evaluation*)

**Objetivo:** Verificar de forma determinista y auditable que el código, los prompts y los flujos de negocio cumplen los criterios de seguridad, funcionalidad y regresión antes de publicar.

- **Entradas:** Artefactos construidos en Gate 2, archivo local `qa-env.<CODIGO>.env` (no versionado), casos vigentes en `SIPE_AGENT_BRAIN`.
- **Acciones clave en `SIPE_AGENT_BRAIN`:**
  1. **Verificaciones estáticas, de sintaxis y de seguridad:**
     - Backend .NET 8: `dotnet publish` en Release (offline contra caché NuGet local por proxy corporativo).
     - Frontend Portal Web: `node --check` sobre `wwwroot/app.js` y `wwwroot/wiki.js`.
     - Scripts PowerShell: Validación AST con `[System.Management.Automation.Language.Parser]::ParseFile`.
     - Revisión de seguridad OWASP Top 10 (XSS, SQLi, AuthN/AuthZ, CSRF, cabeceras, secretos).
  2. **Pre-chequeo de entorno (`verificar_entorno_proyecto.ps1`):**
     - Verifica portales HTTP/HTTPS, conectividad SQL Server y estado de servicios Windows/IIS sin imprimir contraseñas.
     - Genera matriz semáforo de servicios para incluir en el informe final.
  3. **Ejecución determinista paso a paso (`sipe-qa-executor` v1.1.0):**
     - Modo serial respetando dependencias.
     - **Evidencia PNG obligatoria en cada sub-paso** (`.tmp/evidencias_qa/<CodigoTC>/`):
       1. Pantalla inicial / navegación al módulo (URL y título visibles).
       2. Formularios/filtros diligenciados antes de enviar (sin exponer contraseñas).
       3. Interacciones intermedias (modales, desplegables, validaciones).
       4. Resultado final (confirmación, grilla actualizada, XML/PDF o error exacto).
     - Validaciones SQL estrictamente de solo lectura (`WITH (NOLOCK)`).
  4. **Regla estricta `FALLIDO` vs `BLOQUEADO`:**
     - **`FALLIDO`:** Defecto real de aserción, UI, API, cálculo o lógica de negocio. **NUNCA** se altera el resultado esperado para ocultar el defecto; se registra en `qa.ResultadoCasoEjecucion` y se abre/actualiza en `brain.HallazgoTecnico` con **`upsert_finding`**.
     - **`BLOQUEADO` / `OMITIDO`:** Imposibilidad de ejecución por dependencia externa, ambiente/servicio caído, o sesión `RECAPTCHA`/`MFA`/`SSO_ENTRA` expirada. **No** se clasifica como falso defecto funcional.
  5. **Diferenciación `upsert_qa_cases` vs `upsert_finding`:**
     - **`upsert_qa_cases`:** Se usa cuando el flujo real *legítimo* de la aplicación cambió (nuevos campos, rutas actualizadas, pasos incompletos) preservando `CodigoTC`.
     - **`upsert_finding`:** Se usa exclusivamente para documentar defectos reales (`BUG-XX`), severidad, impacto y evidencia.
  6. **Criterios de regresión y entregables:**
     - Registro de corrida con `log_qa_execution` (`qa.EjecucionPrueba` + `qa.ResultadoCasoEjecucion`).
     - Generación del Informe Oficial Word SIPECOM (`QA - IPA`, `.docx`) con capturas PNG paso a paso y dictamen (`APROBADO` | `APROBADO_CON_OBS` | `RECHAZADO`).
     - Validación de no-regresión en funcionalidades críticas del Portal: HTTPS redirect, descarga `.cer`, Login/Logout, RBAC `ADMIN`/`VIEWER`, eliminación de proyecto, gestión de usuarios, Wiki, Prompts Maestros, Auditoría y MCP `/mcp`.
- **Herramientas / Archivos:** `sipe-qa-executor`, `verificar_entorno_proyecto.ps1`, `generar_informe_word_sipecom.ps1`, `log_qa_execution`, `upsert_qa_cases`, `upsert_finding`, `export_qa_excel`.
- **Quality Gate 3 (Criterio de salida):** Sintaxis y compilación offline OK, cero vulnerabilidades `CRITICAL`/`HIGH` abiertas, 100% de casos críticos ejecutados con evidencia PNG paso a paso, defectos reales registrados vía `upsert_finding` y dictamen `APROBADO` o `APROBADO_CON_OBS` aceptado.
- **Responsables (Owners):** Analista QA / Líder QA + Verificador Independiente / Auditor de Seguridad.
- **KPIs:** `Tasa de aprobación por corrida (%)`, `Ratio de casos BLOQUEADOS vs FALLIDOS`, `% de casos con evidencia PNG paso a paso completa (meta 100%)`, `Hallazgos críticos escapados a producción (meta 0)`.

---

### Etapa 4 — Despliegue y Publicación (*Deployment & Release*)

**Objetivo:** Publicar cambios de servidor, base de datos, portal web y kit de onboarding en **`C50QWFRESE1MEDI`** de manera controlada, repetible, cifrada (HTTPS) y con rollback probado.

- **Entradas:** Paquete `publish/` validado en Gate 3, scripts SQL idempotentes, kit de onboarding actualizado.
- **Acciones clave en `SIPE_AGENT_BRAIN`:**
  1. **Publicación offline controlada (.NET 8.0):**
     - Compilar y publicar en modo `Release` usando únicamente caché NuGet local (debido al proxy corporativo):
       ```powershell
       dotnet publish "C:\Users\jcabrera\BrainSipecom\execution\brain_server\SipeAgentBrain.Server.csproj" `
         -c Release `
         -o "C:\Users\jcabrera\BrainSipecom\execution\brain_server\publish" `
         --source "C:\Users\jcabrera\.nuget\packages" `
         --source "C:\Program Files (x86)\Microsoft SDKs\NuGetPackages"
       ```
  2. **Migraciones SQL idempotentes (`01..04`):**
     - Ejecutar mediante `ejecutar_sql_script.ps1` (Autenticación Windows) únicamente scripts idempotentes con guardas `IF OBJECT_ID`, `IF COL_LENGTH` y `MERGE`:
       - `01_SIPE_AGENT_BRAIN_DDL.sql` (6 esquemas, tablas base)
       - `02_SIPE_AGENT_BRAIN_SPS.sql` (Stored Procedures)
       - `03_SIPE_AGENT_BRAIN_QA_EXECUTION.sql` (Ejecución QA + `QA_TEST_EXECUTOR`)
       - `04_SIPE_AGENT_BRAIN_PORTAL_RBAC.sql` (RBAC `ADMIN`/`VIEWER`, `PasswordHash`, `sec.SesionPortal`)
  3. **Despliegue remoto automatizado (`desplegar_en_c50.ps1`):**
     - Publicación vía WinRM/SMB hacia `C:\inetpub\SipeAgentBrain` en `C50QWFRESE1MEDI` (AppPool `IIS APPPOOL\SipeAgentBrain`).
     - Verificar que el paquete `publish/` no contiene `*.env`, secretos locales ni archivos temporales de prueba.
  4. **HTTPS TLS / CA Corporativa y Cache-Busting:**
     - Binding HTTPS en puerto **`5443`** con certificado TLS firmado por `SIPECOM Internal Brain Root CA` (SANs válidos para `C50QWFRESE1MEDI`, FQDN, IP y `localhost`).
     - Redirección automática de navegadores desde HTTP `:5180` hacia HTTPS `:5443`.
     - Incrementar query string de cache-busting en `wwwroot/index.html` (ej. `?v=YYYYMMDD...`) en cada publicación de frontend para evitar JS/CSS obsoletos en caché de cliente.
  5. **Sincronización del Kit de Onboarding:**
     - Copiar `execution/brain_onboarding/*` hacia `\\C50QWFRESE1MEDI\c$\inetpub\SipeAgentBrain\onboarding` (incluyendo `configurar_mcp_equipo.ps1`, `sipe-brain-rules.md`, `README_EQUIPO.md`, skills y certificado `.cer`).
  6. **Plan de Rollback:**
     - Mantener respaldo de la carpeta `C:\inetpub\SipeAgentBrain` previa al despliegue.
     - En caso de fallo del smoke test o `/health`, detener el AppPool, restaurar binarios anteriores y reiniciar IIS. Las migraciones SQL aditivas (`01..04`) mantienen compatibilidad hacia atrás.
- **Herramientas / Archivos:** `SipeAgentBrain.Server.csproj`, `desplegar_en_c50.ps1`, `ejecutar_sql_script.ps1`, `configurar_mcp_equipo.ps1`, `\\C50QWFRESE1MEDI\c$\inetpub\SipeAgentBrain\onboarding`.
- **Quality Gate 4 (Criterio de salida):** Migraciones SQL aplicadas sin error, `/health` responde `200 OK` en HTTPS `:5443`, certificado TLS válido sin advertencia de navegador, cache-busting actualizado, kit de onboarding sincronizado y respaldo previo confirmado.
- **Responsables (Owners):** Administrador de Plataforma / DevOps + DBA (cuando hay DDL).
- **KPIs:** `Tasa de éxito de despliegue (%)`, `Tiempo de despliegue/rollback (min)`, `% de estaciones de trabajo con CA/onboarding actualizado`.

---

### Etapa 5 — Monitoreo y Observabilidad (*Monitoring & Observability*)

**Objetivo:** Vigilar de forma continua la disponibilidad del servidor, el uso real de herramientas MCP/API, la seguridad de sesiones y la salud operativa de los proyectos gestionados.

- **Entradas:** Plataforma publicada en `C50QWFRESE1MEDI`, tráfico de agentes MCP y usuarios del portal.
- **Acciones clave en `SIPE_AGENT_BRAIN`:**
  1. **Salud del servicio (`GET /health`):**
     - Verificación continua de disponibilidad del runtime .NET 8.0 en IIS y conectividad SQL hacia `SIPE_AGENT_BRAIN`.
  2. **Auditoría de acciones (`sec.AuditoriaEvento`):**
     - Trazabilidad de eventos ejecutados por usuarios humanos y por agentes (`AGENT_SERVICE`) sobre proyectos, prompts, hallazgos, ejecuciones QA y administración de usuarios.
     - Revisión periódica de eventos anómalos (intentos fallidos repetidos de login, eliminaciones, escalamientos de rol o cambios masivos).
  3. **Gobierno de sesiones (`sec.SesionPortal`):**
     - Monitoreo de sesiones activas, expiración (`FechaExpiracionUtc`) y revocación inmediata (`Revocada = 1`) al cerrar sesión o dar de baja a un usuario.
  4. **KPIs de ejecución y calidad por proyecto:**
     - Seguimiento en el Portal Web de corridas (`qa.EjecucionPrueba`), tasa de éxito/fallo/bloqueo, cobertura de casos automatizados y esfuerzo estimado vs. real.
  5. **Salud de infraestructura y servicios Windows:**
     - Chequeos periódicos mediante `verificar_entorno_proyecto.ps1` para portales, BD y servicios Windows/IIS de cada proyecto cliente.
  6. **Gestión de incidentes y análisis de causa raíz (`log_rca_incident`):**
     - Todo ticket de Mesa de Ayuda o incidente operativo se registra en `ops.IncidenteRCA` con línea de tiempo, causa raíz, mitigación sin redespliegue, hotfix y vínculo con hallazgos QA previos (`ops.IncidenteHallazgo`).
- **Herramientas / Archivos:** `https://C50QWFRESE1MEDI:5443/health`, Portal Web (pestaña **Auditoría**), `sec.AuditoriaEvento`, `sec.SesionPortal`, `qa.EjecucionPrueba`, `log_rca_incident`.
- **Quality Gate 5 (Criterio de salida):** `/health` estable, sin errores críticos no atendidos en eventos de auditoría, sesiones revocables operativas y cualquier incidente de producción registrado con RCA completo.
- **Responsables (Owners):** Operaciones / Mesa de Ayuda + Administrador de Plataforma.
- **KPIs:** `Disponibilidad /health (%)`, `MTTR de incidentes RCA (h)`, `Eventos de seguridad anómalos detectados/resueltos`, `% de tickets con RCA registrado en SIPE_AGENT_BRAIN`.

---

### Etapa 6 — Mejora Continua y Gobernanza (*Continuous Improvement & Governance*)

**Objetivo:** Cerrar el ciclo convirtiendo incidentes, hallazgos y lecciones aprendidas en activos reutilizables, manteniendo los prompts optimizados y asegurando cumplimiento continuo de seguridad y RBAC.

- **Entradas:** Métricas de Etapa 5, `ops.IncidenteRCA`, `brain.HallazgoTecnico`, resultados de corridas QA.
- **Acciones clave en `SIPE_AGENT_BRAIN`:**
  1. **Lazos de aprendizaje deduplicados (`add_learning`):**
     - Todo patrón técnico, restricción de entorno o resolución no trivial se persiste con `add_learning(...)` (con `codigoProyecto: null` cuando aplica de forma transversal a todos los proyectos).
     - La plataforma deduplica automáticamente por hash **SHA-256** para evitar ruido y mantener alta calidad de contexto en `get_project_brain`.
  2. **Revisión periódica de Prompts Maestros (Regla #4 de `sipe-brain-rules.md`):**
     - Tras cada actualización de `main` o auditoría QA importante, evaluar explícitamente si **`QA_SENIOR_TEST_GEN`** (o `QA_TEST_EXECUTOR` / `AGENTICO_3CAPAS`) requiere mejora por patrones reutilizables entre proyectos.
     - Presentar la propuesta exacta y obtener **confirmación del usuario** antes de publicar una nueva versión SemVer con `update_prompt_version`.
  3. **Gobernanza RBAC y ciclo de vida de accesos:**
     - Revisión trimestral de usuarios con rol **`ADMIN`** y **`VIEWER`** en `sec.UsuarioProyectoRol`.
     - Revocación inmediata de accesos y sesiones (`sec.SesionPortal`) para personal inactivo o rotado.
  4. **Higiene de credenciales y secretos:**
     - Auditoría de que no existan PATs, contraseñas ni claves en texto plano en `SIPE_AGENT_BRAIN` (`core.ConfiguracionAmbiente`), repositorios Git, directivas `.md` ni informes Word.
     - Rotación periódica de credenciales locales en archivos `qa-env.<CODIGO>.env` y renovación planificada de la CA/certificado TLS (vigente hasta `21/03/2029`).
  5. **Auditorías periódicas de seguridad y deuda técnica:**
     - Revisiones periódicas OWASP del Portal Web, endpoints REST y `/mcp`.
     - Depuración de hallazgos obsoletos y actualización de Wiki y documentación operativa (`README.md`, `HISTORIAL_CREACION_Y_DESPLIEGUES.md`).
- **Herramientas / Archivos:** `add_learning`, `update_prompt_version`, `sipe-brain-rules.md`, Portal Web (**Gestión de Usuarios**, **Prompts Maestros**, **Wiki**), `HISTORIAL_CREACION_Y_DESPLIEGUES.md`.
- **Quality Gate 6 (Criterio de salida):** Aprendizajes clave persistidos (sin duplicados), decisión documentada (`Sí/No`) sobre evolución de prompts globales, accesos RBAC revisados y hallazgos de auditoría con dueño y fecha objetivo.
- **Responsables (Owners):** Comité Técnico / Arquitecto + Líder QA + Responsable de Seguridad.
- **KPIs:** `Aprendizajes globales reutilizados/trimestre`, `Revisiones de prompt completadas tras update de main (%)`, `Cuentas inactivas con acceso activo (meta 0)`, `Cumplimiento de higiene de credenciales (meta 100%)`.

---

## 4. Matriz Resumen de Gobernanza

| Etapa | Artefacto / Tool Principal | Quality Gate (Salida) | Owner Principal | KPI Clave |
| :--- | :--- | :--- | :--- | :--- |
| **1. Diseño y Planificación** | `get_project_brain`, `sipe-repo-orchestrator`, RBAC | Contexto, rama, alcance y roles confirmados | Líder Técnico / PO | 100% inicio con contexto MCP |
| **2. Desarrollo y Prompts** | `update_prompt_version`, 3 capas, Skills | SemVer + SHA-256, cero secretos, build local OK | Ingeniero IA / Dev | 0 `.md` duplicados de prompts |
| **3. Pruebas y Evaluación** | `sipe-qa-executor` v1.1.0, `log_qa_execution`, `upsert_finding` | PNG paso a paso, `FALLIDO`≠`BLOQUEADO`, 0 críticos | Líder QA / Verificador | 100% evidencia PNG por paso |
| **4. Despliegue y Publicación** | `dotnet publish` offline, `desplegar_en_c50.ps1`, SQL `01..04` | TLS `:5443`, `/health` OK, cache-busting, onboarding | DevOps / DBA | 100% rollback probado |
| **5. Monitoreo y Observabilidad** | `/health`, `sec.AuditoriaEvento`, `sec.SesionPortal`, `log_rca_incident` | Sin anomalías, RCAs registrados | Operaciones / Mesa Ayuda | Disponibilidad `/health` y MTTR |
| **6. Mejora Continua y Gobernanza** | `add_learning`, Regla #4, revisión RBAC | Aprendizajes deduplicados, higiene de secretos | Arquitecto / Seguridad | 0 cuentas inactivas / 0 secretos |

---

## 5. Checklist Operativo Rápido (Copiar por Iteración / Release)

### Antes de empezar (Etapa 1)
- [ ] Ejecuté `get_project_brain("<CODIGO>")` y confirmé la rama productiva.
- [ ] Sincronicé repositorios/estructura 3 capas con `sipe-repo-orchestrator` (si aplica).
- [ ] Definí alcance, riesgos, plan de rollback y permisos RBAC mínimos (`ADMIN` / `VIEWER`).

### Durante desarrollo (Etapa 2)
- [ ] Respeté separación de 3 capas (`directives/`, orquestación MCP, `execution/`).
- [ ] Confirmé cero contraseñas, PATs o tokens en código, SQL o Markdown.
- [ ] Si propuse cambios a un prompt maestro global, obtuve confirmación humana y usé `update_prompt_version` (SemVer + SHA-256).

### Antes de liberar (Etapa 3)
- [ ] Ejecuté `dotnet publish` offline (Release) sin errores (si cambió backend).
- [ ] Ejecuté `node --check` sobre JS del portal y validación AST de `.ps1` modificados.
- [ ] Ejecuté casos QA con `sipe-qa-executor` (v1.1.0), capturas PNG en cada sub-paso y distinción correcta `FALLIDO` vs `BLOQUEADO`.
- [ ] Actualicé casos legítimamente cambiados con `upsert_qa_cases` y defectos reales con `upsert_finding`.
- [ ] Registré corrida con `log_qa_execution` y generé Informe Word SIPECOM (`.docx`).

### Durante y después del despliegue (Etapa 4 y 5)
- [ ] Apliqué migraciones SQL idempotentes (`01..04`) que correspondan.
- [ ] Incrementé cache-busting en `wwwroot/index.html` si cambió frontend.
- [ ] Respaldé `C:\inetpub\SipeAgentBrain` y ejecuté `desplegar_en_c50.ps1`.
- [ ] Sincronicé `execution/brain_onboarding/*` hacia `\\C50QWFRESE1MEDI\c$\inetpub\SipeAgentBrain\onboarding`.
- [ ] Verifiqué `https://C50QWFRESE1MEDI:5443/health`, redirección HTTPS, descarga `.cer`, Login/RBAC y `/mcp`.
- [ ] Confirmé registro correcto en `sec.AuditoriaEvento` y ausencia de errores críticos.

### Cierre y mejora continua (Etapa 6)
- [ ] Registré aprendizajes reutilizables con `add_learning` (sin duplicar, SHA-256).
- [ ] Evalué y respondí explícitamente si `QA_SENIOR_TEST_GEN` requiere mejora (`Sí/No` + justificación).
- [ ] Actualicé `HISTORIAL_CREACION_Y_DESPLIEGUES.md` y documentación afectada.
