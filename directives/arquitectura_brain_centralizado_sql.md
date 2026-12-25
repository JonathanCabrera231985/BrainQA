# Directiva de Arquitectura: Brain Centralizado Multi-Proyecto en SQL Server (`SIPE_AGENT_BRAIN`)

> **Fecha:** 2026-12-08  
> **Alcance:** Plataforma corporativa unificada para centralizar Prompts, Directivas, Memoria Continua (Aprendizajes), Matrices QA, Hallazgos de Código y RCAs de Mesa de Ayuda de todos los proyectos en Azure DevOps (`BAMA`, `PROPAC-FE`, `Fresenius`, `UNACEM`, `CER-CARNICOS`, etc.).  
> **Stack Confirmado:** Microsoft SQL Server (on-premise o Azure SQL) + Servidor MCP / API REST (.NET 8) + Autenticación Corporativa (Entra ID / Active Directory) con RBAC por proyecto y auditoría completa.

---

## 1. Problema que Resuelve y Arquitectura Objetivo

Actualmente cada proyecto (`BAMA`, `Propac FE`, `Fresenius`) vive aislado en carpetas locales con archivos `.md` sincronizados manualmente (`Prompt Agentico.md`, `CLAUDE.md`, `AGENTS.md`, `GEMINI.md`, `Prompt Crea Casos de Pruebas.md`, `directives/*.md`). Esto provoca:
- Fragmentación del conocimiento en los equipos de cada técnico.
- Duplicación y deriva de prompts compartidos al iniciar un proyecto nuevo.
- Dificultad para consultar aprendizajes transversales (ej. lecciones de IIS/SQL de `Propac FE` aplicables a `BAMA`).

### Arquitectura de 4 Capas (BD Centralizada + MCP / API REST)

```mermaid
flowchart LR
    subgraph CLIENTS["Clientes (Equipos y Agentes IA)"]
        AGY[Antigravity / Claude / Gemini<br/>via MCP Client]
        DEV[Técnicos QA / Dev / Mesa de Ayuda<br/>via CLI / Futuro Portal Web]
        MIG[Script Migrador<br/>migrar_proyecto_md_a_sql.ps1]
    end

    subgraph AUTH["Identidad Corporativa"]
        IDP[Entra ID / Active Directory<br/>JWT / Windows Auth + RBAC]
    end

    subgraph SVC["Capa de Servicios Unificada (.NET 8)"]
        MCP[Servidor MCP Corporativo<br/>Tools: get_project_brain,<br/>get_prompt, add_learning,<br/>save_qa_suite, log_rca]
        API[API REST / OpenAPI<br/>Control de acceso + Auditoría]
    end

    subgraph DB["Base de Datos Central (SQL Server: SIPE_AGENT_BRAIN)"]
        SEC[(sec.*<br/>Usuarios, Roles, Auditoría)]
        CORE[(core.*<br/>Clientes, Proyectos, Repos, Ambientes)]
        PRM[(prompt.*<br/>Prompts Maestros, Versiones, Bloques)]
        BRN[(brain.*<br/>Directivas, Aprendizajes, Hallazgos)]
        QA[(qa.*<br/>Suites, Casos, Checklists)]
        OPS[(ops.*<br/>Incidentes RCA, Vínculos)]
    end

    AGY --> IDP --> MCP
    DEV --> IDP --> API
    MIG -->|SQL / API| DB
    MCP --> SEC & CORE & PRM & BRN & QA & OPS
    API --> SEC & CORE & PRM & BRN & QA & OPS
```

> **Cómo desaparece la duplicación de `.md`:** En cada workspace local solo queda una configuración ligera de conexión al **Servidor MCP Corporativo**. Al abrir un proyecto (ej. `BAMA`), el agente ejecuta `get_project_brain("BAMA")` y obtiene en una sola llamada los prompts vigentes, la directiva activa, los hallazgos abiertos y los aprendizajes globales/del proyecto. Los `.md` o `.xlsx` pasan a ser **exportaciones bajo demanda**, no la fuente de verdad.

---

## 2. Modelo Entidad-Relación (ER) — `SIPE_AGENT_BRAIN`

```mermaid
erDiagram
    CLIENTE ||--o{ PROYECTO : "posee"
    PROYECTO ||--o{ REPOSITORIO : "contiene"
    PROYECTO ||--o{ CONFIGURACION_AMBIENTE : "despliega_en"
    PROYECTO ||--o{ DIRECTIVA : "documenta"
    PROYECTO ||--o{ APRENDIZAJE : "genera"
    PROYECTO ||--o{ HALLAZGO_TECNICO : "presenta"
    PROYECTO ||--o{ SUITE_PRUEBA : "certifica_con"
    PROYECTO ||--o{ INCIDENTE_RCA : "atiende"

    PROMPT_MAESTRO ||--o{ PROMPT_VERSION : "versiona"
    PROMPT_MAESTRO ||--o{ PROMPT_BLOQUE_DOMINIO : "compone"

    REPOSITORIO ||--o{ HALLAZGO_TECNICO : "localiza"
    DIRECTIVA ||--o{ APRENDIZAJE : "promueve"

    SUITE_PRUEBA ||--o{ CASO_PRUEBA : "contiene"
    SUITE_PRUEBA ||--o{ CHECKLIST_OPERATIVO : "controla"
    HALLAZGO_TECNICO ||--o{ CASO_PRUEBA : "valida"

    INCIDENTE_RCA ||--o{ INCIDENTE_HALLAZGO : "vincula"
    HALLAZGO_TECNICO ||--o{ INCIDENTE_HALLAZGO : "confirma"

    USUARIO ||--o{ USUARIO_PROYECTO_ROL : "tiene"
    ROL ||--o{ USUARIO_PROYECTO_ROL : "otorga"
    PROYECTO ||--o{ USUARIO_PROYECTO_ROL : "delimita"
    USUARIO ||--o{ AUDITORIA_EVENTO : "registra"
```

### Resumen de Esquemas y Tablas (18 Tablas en 6 Esquemas)

| Esquema | Tablas | Responsabilidad |
| :--- | :--- | :--- |
| **`sec`** | `Rol`, `Usuario`, `UsuarioProyectoRol`, `AuditoriaEvento` | Autenticación AD/Entra ID, RBAC global o por proyecto (`ADMIN`, `QA_SENIOR`, `QA_ANALYST`, `DEV`, `MESA_AYUDA`, `AGENT_SERVICE`) y trazabilidad de cada cambio (humano o agente). |
| **`core`** | `Cliente`, `Proyecto`, `Repositorio`, `ConfiguracionAmbiente` | Catálogo de clientes/proyectos Azure DevOps, repositorios con rama productiva confirmada vs. ramas no fusionadas, y metadatos de ambientes (sin secretos en texto plano). |
| **`prompt`** | `PromptMaestro`, `PromptVersion`, `PromptBloqueDominio` | **Prompts unificados para todo el equipo** con versionado semántico inmutable (`1.0.0`, `1.1.0`), hash SHA-256 y bloques modulares por dominio (`MFT_BANCARIO`, `FACTURACION_ELECTRONICA`, `B2B_MULTIPAIS`, `MANUFACTURA_SAP`). |
| **`brain`** | `Directiva`, `Aprendizaje`, `HallazgoTecnico` | Reemplaza `directives/*.md` y la sección de aprendizajes de `CLAUDE.md`/`AGENTS.md`/`GEMINI.md`. Soporta aprendizajes **globales** (`IdProyecto IS NULL`) y **por proyecto**, además del catálogo vivo de `BUG-XX`. |
| **`qa`** | `SuitePrueba`, `CasoPrueba`, `ChecklistOperativo` | Almacena suites, los 12 campos corporativos de cada caso de prueba, métricas de estimación fija (diseño/ejecución/automatización/carga) y checklists Pre/Durante/Post vinculados a cada actualización de fuentes. |
| **`ops`** | `IncidenteRCA`, `IncidenteHallazgo` | Registra diagnósticos de Mesa de Ayuda (ej. Ticket `33111`), línea de tiempo forense, causas raíz, mitigación sin redespliegue, hotfix y vínculo con hallazgos previos de QA. |

---

## 3. Contrato del Servidor MCP / API REST (Recomendado en .NET 8)

Al exponer estas operaciones como **Tools MCP** (para Antigravity, Claude, Gemini) y **Endpoints REST** (para CLI/Portal):

| Tool MCP / Endpoint REST | Procedimiento SQL | Rol Mínimo | Propósito |
| :--- | :--- | :--- | :--- |
| `get_project_brain(codigoProyecto)` / `GET /api/projects/{code}/brain` | `brain.usp_ObtenerContextoProyecto` | Cualquier rol asignado | Carga en una llamada: metadatos del proyecto, repositorios, directiva vigente, aprendizajes (proyecto + globales) y hallazgos abiertos. |
| `get_prompt(codigoPrompt, dominio)` / `GET /api/prompts/{code}` | `prompt.usp_ObtenerPromptVigente` | Cualquier rol | Devuelve la versión vigente del prompt unificado + los bloques de dominio aplicables (ej. `QA_SENIOR_TEST_GEN` + `MFT_BANCARIO`). |
| `add_learning(...)` / `POST /api/learnings` | `brain.usp_RegistrarAprendizaje` | `QA_ANALYST`, `DEV`, `MESA_AYUDA`, `AGENT_SERVICE` | Registra un aprendizaje nuevo con auditoría automática (sin editar 4 archivos `.md`). |
| `upsert_directive(...)` / `PUT /api/projects/{code}/directives/{dirCode}` | `brain.usp_GuardarDirectiva` | `QA_SENIOR`, `DEV`, `ADMIN` | Versiona la directiva técnica del proyecto tras una extracción de `FuentesMain/`. |
| `get_qa_suite_summary(idSuite)` / `GET /api/qa/suites/{id}/summary` | `qa.usp_ObtenerResumenSuite` | `QA_ANALYST`+ | Calcula automáticamente las 4 secciones de `'Resumen y Estimación QA'` y habilita exportación a `.xlsx`. |
| `log_rca_incident(...)` / `POST /api/ops/incidents` | `ops.usp_RegistrarIncidenteRCA` | `MESA_AYUDA`, `DEV`, `QA_SENIOR` | Persiste el diagnóstico de un ticket de Mesa de Ayuda y lo enlaza a hallazgos técnicos. |

---

## 4. Plan de Migración de Proyectos Anteriores (`BAMA`, `Propac FE`, `Fresenius`, etc.)

La migración se ejecuta en **4 fases deterministas** usando los scripts en `execution/brain_db/`:

1. **Fase 1 — Provisión de Base de Datos:**
   - Ejecutar `execution/brain_db/01_SIPE_AGENT_BRAIN_DDL.sql` en SQL Server (crea BD, 6 esquemas, 18 tablas, índices, vistas y roles semilla).
   - Ejecutar `execution/brain_db/02_SIPE_AGENT_BRAIN_SPS.sql` (crea los Stored Procedures de consumo MCP/API).
2. **Fase 2 — Carga de Prompts Maestros Unificados (una sola vez):**
   - Importar `Prompt Agentico.md` → `AGENTICO_3CAPAS` (`v1.0.0`) y `Prompt Crea Casos de Pruebas.md` → `QA_SENIOR_TEST_GEN` (`v1.0.0`), separando los bloques de dominio (`FACTURACION_ELECTRONICA`, `B2B_MULTIPAIS`, `MANUFACTURA_SAP`, `MFT_BANCARIO`).
3. **Fase 3 — Migración Automatizada por Proyecto Existente:**
   - Ejecutar `execution/brain_db/migrar_proyecto_md_a_sql.ps1` apuntando a cada carpeta histórica (`c:\Users\jcabrera\BAMA`, `c:\Users\jcabrera\Propac FE`, `c:\Users\jcabrera\Fresenius`, etc.):
     - Parsea `Prompt Agentico.md` → clasifica y carga aprendizajes evitando duplicados por `Sha256Hash` (`TemaCorto + Fecha`).
     - Parsea `directives/*.md` → carga en `brain.Directiva`.
     - Inspecciona `FuentesMain/Repositorios/*` (vía `git rev-parse`, `git branch -r`) → registra repos, commits y ramas no fusionadas en `core.Repositorio`.
     - Lee las matrices `.xlsx` de `Documentacion/Casos de Prueba/` (vía `.NET ZipFile`) → carga `qa.SuitePrueba`, `qa.CasoPrueba` y `qa.ChecklistOperativo`.
   - Genera un script SQL idempotente (`MERGE`) por proyecto en `.tmp/migracion_<CODIGO>.sql` para revisión DBA y ejecución segura.
4. **Fase 4 — Encendido del MCP y Retiro de `.md` Locales:**
   - Desplegar el Servidor MCP / API REST apuntando a `SIPE_AGENT_BRAIN`.
   - Configurar los clientes Antigravity/IDE del equipo con el MCP corporativo; mantener un comando de exportación `export_markdown` solo si se requiere entregar documentación offline al cliente.
