---
description: Reglas corporativas SIPECOM para operar con el Brain Centralizado en SQL Server (MCP sipe-agent-brain).
---

# Regla Global — SIPE Agent Brain (`sipe-agent-brain`)

Todos los proyectos de SIPECOM comparten memoria persistente, prompts unificados, directivas, hallazgos de código, matrices QA y RCAs en la base central **`SIPE_AGENT_BRAIN`** (`C50QWFRESE1MEDI`) a través del servidor MCP **`sipe-agent-brain`**.

## Protocolo Obligatorio para el Agente

1. **Cargar contexto al iniciar cualquier tarea:**
   - Si no conoces el código exacto del proyecto, llama primero a `list_projects`.
   - Llama a `get_project_brain(codigoProyecto)` para obtener la ficha del proyecto, repositorios, rama productiva confirmada, directivas vigentes, hallazgos abiertos y aprendizajes (del proyecto + globales).
2. **Usar siempre Prompts Unificados desde la BD (NO duplicar `.md` locales):**
   - Para metodología agéntica 3 capas: `get_prompt("AGENTICO_3CAPAS")`.
   - Para auditoría o creación de casos de prueba QA: `get_prompt("QA_SENIOR_TEST_GEN", dominioNegocio)`.
   - Para ejecución de pruebas QA e informe Word corporativo SIPECOM: `get_prompt("QA_TEST_EXECUTOR", dominioNegocio)` (y activar el skill `sipe-qa-executor`).
3. **Consultar y actualizar QA, Entornos, Hallazgos y Repositorios en la BD central:**
   - Usa `get_qa_suite_summary(codigoProyecto)` y `search_qa_cases(codigoProyecto, ...)` para revisar cobertura, estimación y checklists vigentes.
   - Al actualizar la rama `main` de un proyecto, **NO** crees ni uses copias locales de `ExtraccionDeRepositorio.ps1` con PATs embebidos: activa el skill **`sipe-repo-orchestrator`** para clonar/actualizar repositorios de forma segura (sin persistir credenciales en `.git/config`) y sincronizar commits con `sync_repositories`. Actualiza la directiva con `upsert_directive`, los defectos con `upsert_finding`, y persiste la matriz QA con `save_qa_suite` (nueva versión completa) o `upsert_qa_cases` (alta/edición incremental de casos y checklists). En proyectos de **`FACTURACION_ELECTRONICA`**, al analizar el código fuente es **obligatorio** actualizar los casos de prueba por **cada tipo de comprobante electrónico** (`01` Factura, `03` Liquidación de Compra, `04` Nota de Crédito, `05` Nota de Débito, `06` Guía de Remisión, `07` Retención v1.0.0/v2.0.0 ATS) validando **todas las alternativas y reglas vigentes de la Ficha Técnica del SRI** (Clave de Acceso Módulo 11, XSD, firma XAdES-BES, reembolsos, exportación, RIMPE, Agente de Retención, estados Offline SRI y RIDE). Usa `export_qa_excel(codigoProyecto)` para obtener el enlace de descarga del Excel consolidado.
   - Al ejecutar casos de prueba de un proyecto, carga el archivo local `qa-env.<CODIGO>.env` (portales, BD, servicios y credenciales locales — nunca subir contraseñas a SQL ni Git), sincroniza metadatos no sensibles con `upsert_project_environment`, captura **evidencia visual detallada paso a paso** (UI: pantalla inicial, datos diligenciados, interacciones y resultado final; **APIs en SoapUI/Postman/Swagger u otra herramienta:** configuración, payload, ejecución, respuesta y aserciones; **SQL/BD:** captura de pantalla de la consulta con su ejecución y **análisis técnico de la consulta SQL**; **Facturación Electrónica:** pruebas de carga y estrés con **Apache JMeter** para medir la **tasa de autorización de comprobantes electrónicos** con capturas detalladas y análisis bajo buenas prácticas **ISTQB**), **actualiza los casos de prueba con `upsert_qa_cases`** cuando el flujo real legítimo o los pasos requieran ajuste (sin ocultar defectos reales), registra la corrida con `log_qa_execution` y entrega el **Informe Word paso a paso en formato SIPECOM (`.docx`)**.
4. **Evaluación obligatoria de mejora del Prompt QA (con confirmación):**
   - Al concluir cualquier auditoría o actualización de `main` (tras recalcular la matriz y `'Resumen y Estimación QA'`), evalúa siempre si el análisis reveló **patrones reutilizables entre proyectos** (nuevas fórmulas/métricas de estimación, reglas de validación por dominio, controles de seguridad transversales o criterios técnicos generales).
   - **No** propongas cambios al prompt global por detalles o bugs específicos de un solo cliente (esos van en `upsert_directive`, `upsert_finding` y `add_learning`).
   - En tu respuesta final indica explícitamente si `QA_SENIOR_TEST_GEN` requiere actualización (`Sí/No` y justificación). Si aplica, presenta la propuesta exacta de mejora y **espera confirmación del usuario** antes de ejecutar `update_prompt_version`.
5. **Registrar todo aprendizaje no trivial y todo RCA en la BD central:**
   - Al resolver un error, descubrir un patrón, restricción de entorno o decisión técnica relevante, llama a `add_learning(...)` (usa `codigoProyecto: null` si el aprendizaje aplica a todos los proyectos).
   - Al diagnosticar un ticket de Mesa de Ayuda, registra el resultado con `log_rca_incident(...)`.
6. **Seguridad:**
   - Nunca almacenar contraseñas, PATs ni claves en texto plano en `SIPE_AGENT_BRAIN`, scripts `.ps1`, `.git/config` ni archivos Markdown. Para clonar/actualizar repositorios usa siempre `sipe-repo-orchestrator` con credenciales de sesión o prompt seguro.
