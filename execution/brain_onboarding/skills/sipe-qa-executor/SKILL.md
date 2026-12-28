---
name: sipe-qa-executor
description: Agente Ejecutor de Pruebas QA de SIPECOM S.A. Ejecuta los casos de prueba de cualquier proyecto (Web/Playwright, SOAP/REST, SQL Server, Servicios Windows y XML/PDF) usando el archivo local de credenciales/entorno del proyecto (qa-env.<CODIGO>.env), registra resultados en SIPE_AGENT_BRAIN y genera el Informe de Pruebas de Aceptación (QA - IPA) en formato Word corporativo SIPECOM (.docx).
---

# Agente Ejecutor de Pruebas QA SIPECOM (`sipe-qa-executor`)

Activa este agente cuando el usuario solicite **ejecutar casos de prueba QA**, **validar el ambiente/servicios/BD de un proyecto**, o **generar el Informe de Pruebas de Aceptación en Word (formato SIPECOM)**.

## Flujo Obligatorio de 6 Pasos

### Paso 1 — Cargar Prompt Maestro, Brain y Entorno desde `SIPE_AGENT_BRAIN`
1. Llama a `get_prompt("QA_TEST_EXECUTOR", dominioNegocio)` para cargar las reglas vigentes del agente ejecutor.
2. Llama a `get_project_brain(codigoProyecto)`, `get_project_environment(codigoProyecto)` y `get_qa_suite_summary(codigoProyecto)` (más `search_qa_cases(codigoProyecto)` para obtener los casos objetivo).
3. Si el usuario entregó un Excel puntual `.xlsx`, léelo como fuente complementaria; de lo contrario, usa los casos vigentes de `SIPE_AGENT_BRAIN`.

### Paso 2 — Verificar/Crear el Archivo de Credenciales y Entorno del Proyecto
Cada proyecto DEBE tener su archivo local `qa-env.<CODIGO_PROYECTO>.env` (o `.env`) **ignorado por Git** con:
- **Portales Web:** `PORTAL_BASE_URL`, `PORTAL_LOGIN_URL`, `PORTAL_EXTRA_URLS`, `PORTAL_AUTH_MODE` (`FORM`, `RECAPTCHA`, `SSO_ENTRA`, `MFA`), `PORTAL_USER`, `PORTAL_PASS`, `PORTAL_INVALID_USER`, `PORTAL_INVALID_PASS`, usuario secundario.
- **Base de Datos SQL Server:** `DB_AUTH_MODE` (`SQL`/`WINDOWS`), `DB_SERVER`, `DB_CATALOG`, `DB_USER`, `DB_PASS`.
- **Servicios Windows e IIS:** `SERVICES_HOST`, `WINDOWS_SERVICES` (`NombreServicio|DescripciónRol,...`), `IIS_APP_POOLS`.
- **Web Services / APIs:** `SOAP_WSDL_URL`, `SOAP_USER`, `SOAP_PASS`, `REST_API_BASE_URL`, `REST_API_TOKEN_URL`, `REST_API_USER`, `REST_API_PASS`.

> **REGLA DE SEGURIDAD CRÍTICA:** Nunca guardes contraseñas, claves ni tokens en `SIPE_AGENT_BRAIN`, Git ni en el Informe Word. Si el archivo `qa-env.<CODIGO>.env` no existe todavía en el workspace, inicialízalo ejecutando:
> ```powershell
> & "$env:USERPROFILE\.gemini\config\skills\sipe-qa-executor\scripts\verificar_entorno_proyecto.ps1" -InitFromBrain -CodigoProyecto "<CODIGO>"
> ```
> y solicita al usuario completar únicamente las contraseñas en ese archivo local antes de ejecutar. Si el usuario actualiza rutas de portales, BD o servicios (no sensibles), sincronízalas en BD con `upsert_project_environment`.

### Paso 3 — Pre-Chequeo de Infraestructura (Portales, BD y Servicios Windows)
Ejecuta el verificador determinista (sin imprimir contraseñas):
```powershell
& "$env:USERPROFILE\.gemini\config\skills\sipe-qa-executor\scripts\verificar_entorno_proyecto.ps1" `
  -EnvFile "qa-env.<CODIGO>.env" `
  -OutputJsonPath ".tmp/entorno_<CODIGO>.json"
```
- Si algún servicio Windows crítico está detenido o inaccesible, documéntalo en la tabla semáforo de servicios del informe sin abortar pruebas independientes.
- Si `PORTAL_AUTH_MODE=RECAPTCHA` o `MFA`/`SSO_ENTRA`, verifica si existe `session-state.json` vigente; si expiró, indica al usuario renovarlo y marca los casos dependientes como `BLOQUEADO`/`OMITIDO` (nunca como falso defecto funcional).

### Paso 4 — Ejecución REAL de Casos de Prueba con Captura Detallada Paso a Paso y Actualización de Casos
Ejecuta los casos en **modo serial** respetando dependencias y documentando **el recorrido completo paso a paso hasta llegar al resultado final**:
- **REGLA CRÍTICA — PROHIBIDO DEJAR CASOS COMO `PENDIENTE` CON PASOS TEÓRICOS SIN CAPTURAS:** cuando se solicite ejecutar casos Web/UI (ej. generación de comprobantes `01`, `03`, `04`, `05`, `06`, `07`), **DEBE abrirse el navegador real** (Playwright o subagente `browser`), navegar a las pantallas reales y capturar archivos PNG en `.tmp/evidencias_qa/<CodigoTC>/paso_01_*.png`, `paso_02_*.png`, etc. **Nunca** copies pasos teóricos desde `FuentesMain` diciendo *"Pendiente de ejecución"* sin capturas. Si una salvaguarda (ej. no consumir correos SMTP) impide el clic final de envío, **ejecuta y captura en vivo todos los pasos previos** (Login → Menú → Formulario del comprobante → Selección de datos → Validaciones) y detente únicamente antes del clic bloqueado.
- **MARCADO VISUAL PASO A PASO EN PANTALLAS (OBLIGATORIO en comprobantes electrónicos):** antes de tomar cada captura con Playwright, resalta en rojo el control interactuado (`outline: 3px solid #DC2626`) con una etiqueta flotante numerada (`Paso N: <acción>`) y/o pasa `marcas: [{ x, y, width, height, numero, etiqueta }]` en el JSON del paso (`generar_informe_word_sipecom.ps1` además estampa automáticamente la barra superior `PASO N — <acción> [OK/FALLIDO]` y los recuadros rojos):
  ```ts
  // Helper rápido en Playwright para marcar el control antes de capturar:
  async function markAndShot(page, selector, num, label, outPath) {
    await page.evaluate(({ sel, n, txt }) => {
      const el = document.querySelector(sel);
      if (!el) return;
      el.scrollIntoView({ block: 'center' });
      el.dataset._prevOutline = el.style.outline;
      el.style.outline = '3px solid #DC2626';
      const r = el.getBoundingClientRect();
      const b = document.createElement('div');
      b.id = '__qa_step_badge';
      b.textContent = `Paso ${n}: ${txt}`;
      b.style.cssText = `position:fixed;z-index:999999;left:${Math.max(8,r.left)}px;top:${Math.max(8,r.top-28)}px;background:#DC2626;color:#fff;font:bold 12px Segoe UI;padding:4px 8px;border-radius:4px;box-shadow:0 2px 6px rgba(0,0,0,.35)`;
      document.body.appendChild(b);
    }, { sel: selector, n: num, txt: label });
    await page.screenshot({ path: outPath });
    await page.evaluate(({ sel }) => {
      document.getElementById('__qa_step_badge')?.remove();
      const el = document.querySelector(sel);
      if (el) el.style.outline = el.dataset._prevOutline || '';
    }, { sel: selector });
  }
  ```
- **Pruebas Web/UI (Capturas detalladas obligatorias en CADA sub-paso):** usa Playwright (aprovechando `SipecomWordReporter.ts` / `envConfig.ts` si el proyecto tiene suite Playwright) o el subagente `browser`, guardando capturas PNG numeradas por paso en `.tmp/evidencias_qa/<CodigoTC>/` (ej. `paso_01_login.png`, `paso_02_formulario_lleno.png`, `paso_03_confirmacion.png`, `paso_04_resultado_final.png`). **NO entregues solo una captura final**; captura obligatoriamente:
  1. Pantalla inicial / navegación al módulo (URL y título visibles).
  2. Formulario/filtros diligenciados con los datos de prueba **antes** de enviar/guardar (sin exponer contraseñas).
  3. Interacciones intermedias relevantes (modales, desplegables, validaciones inline, cambios de estado).
  4. Resultado final en pantalla (mensaje de confirmación/toast, grilla actualizada, descarga XML/PDF o error exacto).
- **Explicación muy detallada obligatoria por caso (`explicacionDetallada`):** en cada caso de prueba incluye `explicacionDetallada` explicando con profundidad qué funcionalidad/regla de negocio se valida, qué datos y precondiciones se configuraron, qué validaciones técnicas se aplicaron y el sustento del resultado final.
- **Codificación UTF-8 limpia (CERO mojibake):** escribe siempre el JSON de entrada con `[System.IO.File]::WriteAllText($ruta, $json, [System.Text.UTF8Encoding]::new($false))` para evitar caracteres corruptos (`Ã©`, `Ã¡`, `Ãº`) al mezclar español e inglés.
- **Estructura paso a paso por caso:** para cada paso registra `numero`, `paso` (acción exacta), `resultadoEsperado`, `resultadoObservado`, `resultado` (`OK` | `FALLIDO` | `INFO`), `screenshotPath` (o `screenshotBase64`) y `caption` (pie de captura), culminando en el `resultadoEsperado` vs. `resultadoObtenido` final del caso.
- **Pruebas de consumo de API (SoapUI, Postman, Swagger, REST Client, curl u otra herramienta):** explica **paso a paso** y adjunta **capturas PNG en cada paso** dentro de `analisisApi.pasos` (y `analisisApi.requestPayload`/`responsePayload`/`headers`/`validacion`):
  1. **Paso API 1 — Configuración:** pantalla mostrando herramienta, método/operación, URL/endpoint/WSDL, parámetros y headers (**enmascarando tokens/secretos**).
  2. **Paso API 2 — Payload de envío:** explicación de campos clave y captura del XML/JSON de entrada antes de enviar.
  3. **Paso API 3 — Ejecución:** captura del envío/petición/runner.
  4. **Paso API 4 — Respuesta recibida:** captura completa con código HTTP (o `SOAP Fault`), tiempo de respuesta y cuerpo XML/JSON explicando etiquetas clave.
  5. **Paso API 5 — Validación y resultado final:** aserciones de contrato (esperado vs. observado) y consistencia en BD/portal. *(Si se ejecuta vía CLI sin GUI abierta, `generar_informe_word_sipecom.ps1` genera automáticamente tarjetas visuales PNG de Request y Response para que ningún consumo API quede sin capturas.)*
- **Ejecución de Scripts / Consultas de Base de Datos (SQL Server / SSMS / Azure Data Studio / CLI):** ejecuta consultas de solo lectura (`WITH (NOLOCK)`) contra `DB_SERVER`/`DB_CATALOG` y **documenta obligatoriamente**:
  1. **Captura de pantalla PNG de la consulta con su ejecución** (mostrando claramente la sentencia SQL, la grilla de resultados, el conteo de filas y el mensaje de ejecución/tiempo).
  2. **Texto exacto de la consulta SQL** (sin credenciales).
  3. **Análisis de la consulta SQL:** objetivo de la validación, tablas/filtros clave, valores/conteos obtenidos, coherencia con el escenario UI/API y conclusión técnica. En el JSON del informe puedes incluir además el objeto `analisisSql` (`motor`, `consulta`, `resultadoResumen`, `analisis`, `screenshotPath` / `screenshotBase64`).
- **Pruebas de Carga y Estrés con Apache JMeter (Facturación Electrónica — ISTQB):** cuando aplique a emisión/autorización de comprobantes electrónicos:
  1. **Perfil de carga ISTQB:** tipo (`Load` / `Stress` / `Spike` / `Soak`), SLA objetivo (TPS, p90/p95/p99, % error, **tasa de autorización FE objetivo**), rampa (*ramp-up*), meseta y CSV único de secuenciales/claves de acceso.
  2. **Capturas detalladas en JMeter:** Thread Group / CSV, Sampler SOAP/HTTP + Aserciones (sin secretos), ejecución Non-GUI (`jmeter -n -t ... -l ... -e -o ...`), Dashboard HTML (Summary/Aggregate, TPS, Response Times Over Time, Active Threads, Errors) y **conciliación SQL** de comprobantes por estado (`AUTORIZADO`, `RECHAZADO`, `DEVUELTA`, `EN PROCESO`, `ERROR`).
  3. **Análisis ISTQB y Tasa de Autorización FE:** calcular `(AUTORIZADOS / Enviados) × 100`, latencias (Avg, Mediana, p90, p95, p99), pérdida de datos = 0% en recepción fiscal, punto de quiebre, cuellos de botella y dictamen (`CUMPLE SLA` | `CUMPLE CON OBSERVACIONES` | `NO CUMPLE SLA`).
  4. **Estructura Oficial de 7 Secciones del Informe de Rendimiento y Estrés FE (`informeRendimientoFE` en `generar_informe_word_sipecom.ps1`):**
     1. **Resumen Ejecutivo:** objetivo, veredicto general (`Aprobado` | `Aprobado con observaciones` | `Rechazado`) y hallazgos clave (capacidad máxima en comprobantes/s y cuello de botella principal).
     2. **Alcance y Arquitectura Evaluada:** flujo probado (recepción inicial vs. flujo completo XSD/firma/BD/autoridad tributaria), infraestructura (CPU, RAM, nodos, BD, RabbitMQ/Kafka, balanceadores) y dependencias/mocks.
     3. **Escenarios y Metodología de Prueba:** herramienta (JMeter, k6, Gatling, etc.) y tabla de escenarios (`Carga Base/Baseline`, `Estrés/Stress`, `Picos/Spike`, `Resistencia/Soak`).
     4. **Métricas Clave y Resultados (KPIs vs. SLA):** Throughput (TPS/RPS), Latencia (Promedio, P95, P99), Tasa de Errores (% con 0% pérdida de datos fiscales), Tasa de Autorización FE (%) y Uso de Recursos (CPU, RAM, I/O disco, pool BD).
     5. **Análisis de Cuellos de Botella:** Capa de Aplicación (firma XML, parseo pesado), Capa de Datos (contención auditoría/logs, índices en claves de acceso, pool) y Mensajería/Colas (lag asíncrono).
     6. **Recomendaciones y Plan de Acción:** Corto plazo (configuración/pools/JVM-.NET-Node/timeouts), Mediano plazo (colas asíncronas, SQL, particionamiento) e Infraestructura (autoescalado HPA/ASG por CPU o profundidad de cola).
     7. **Anexos:** gráficas de correlación (Throughput vs. Latencia vs. VUs), capturas de monitoreo (Grafana/Datadog/Zabbix) y logs representativos del punto de quiebre.
     > **OBLIGATORIO en el JSON de entrada (`.tmp/resultados_ejecucion_<CODIGO>.json`):** siempre que haya pruebas de carga/estrés/rendimiento FE, poblar el objeto `informeRendimientoFE` (además, `generar_informe_word_sipecom.ps1` lo auto-genera como respaldo si detecta casos `TC-PERF-*`, `Carga`, `Estrés` o `JMeter`):
     > ```json
     > "informeRendimientoFE": {
     >   "objetivoPrueba": "...", "veredictoGeneral": "Aprobado | Aprobado con observaciones | Rechazado",
     >   "capacidadMaxima": "X comprobantes/seg", "cuelloBotellaPrincipal": "...",
     >   "flujoProbado": "...", "infraestructura": "CPU/RAM/nodos/BD/colas/balanceador", "dependenciasMocks": "Reales o Mocked",
     >   "herramienta": "Apache JMeter",
     >   "escenarios": [{ "tipo": "Carga Base (Baseline)", "objetivo": "...", "configuracion": "..." }],
     >   "kpis": [{ "metrica": "Throughput (TPS)", "sla": ">= 50 TPS", "obtenido": "62 TPS", "estado": "CUMPLE" }],
     >   "cuellosBotella": { "aplicacion": "...", "datos": "...", "mensajeria": "..." },
     >   "recomendaciones": { "cortoPlazo": "...", "medianoPlazo": "...", "infraestructura": "..." },
     >   "anexos": { "graficasCorrelacion": [{ "screenshotPath": "...", "caption": "..." }], "capturasMonitoreo": [{ "screenshotPath": "...", "caption": "..." }], "logsErrores": "..." }
     > }
     > ```
- **Actualización de casos de prueba cuando sea necesario (`upsert_qa_cases`):** si durante la ejecución detectas que un caso en `SIPE_AGENT_BRAIN` está desactualizado respecto al flujo real legítimo de la aplicación (nuevos campos, cambio de pantalla/ruta, pasos incompletos, precondiciones o datos obsoletos, o nuevos escenarios relevantes), **actualiza el caso en `SIPE_AGENT_BRAIN` llamando a `upsert_qa_cases`** preservando su `CodigoTC` y documenta qué casos fueron actualizados. *(Si la discrepancia es un defecto funcional real, NO alteres el resultado esperado para ocultar el bug: marca `FALLIDO` y regístralo con `upsert_finding`.)*
- **Aislamiento de errores:** si un caso falla por aserción o UI, captura la evidencia exacta del fallo, registra `estadoResultado = "FALLIDO"` con `mensajeError` exacto y continúa con el resto de los casos.

### Paso 5 — Persistir Resultados en `SIPE_AGENT_BRAIN`
Llama a **`log_qa_execution`** con:
- `codigoProyecto`, `ambiente`, `alcancePrueba`, `versionInforme`, `ejecutorNombre`, `revisorNombre`, `estadoServiciosJson`, `conclusionEjecutiva`, `dictamen` (`APROBADO` | `APROBADO_CON_OBS` | `RECHAZADO`).
- `resultados`: arreglo por caso (`codigoTC`, `escenario`, `funcionalidad`, `tipoPrueba`, `criticidad`, `precondiciones`, `datosRequeridos`, `estadoResultado`, `detallePasosJson`, `mensajeError`, `xmlEvidencia`, `observaciones`).
- Si actualizaste casos durante la corrida, asegúrate de haber ejecutado `upsert_qa_cases` y listarlos en `conclusionEjecutiva` / sección de casos actualizados del informe.
- Si aparecen defectos nuevos reales, regístralos con `upsert_finding`. Si surge un patrón reutilizable o restricción de entorno, regístralo con `add_learning`.

### Paso 6 — Generar el Informe Oficial Paso a Paso en Word Formato SIPECOM (`.docx`)
Tienes dos vías equivalentes (ambas producen el formato oficial SIPECOM `QA - IPA` con logo oficial SIPECOM en encabezado, portada, Historial de Elaboración/Revisión, Resumen Ejecutivo KPI, tabla de Entorno/Servicios, recorrido **paso a paso numerado con capturas PNG embebidas hasta el resultado final** y detalle de casos actualizados):
1. **Generación local con capturas PNG embebidas (Recomendado cuando hay capturas en disco):**
   ```powershell
   & "$env:USERPROFILE\.gemini\config\skills\sipe-qa-executor\scripts\generar_informe_word_sipecom.ps1" `
     -InputJsonPath ".tmp/resultados_ejecucion_<CODIGO>.json" `
     -OutputDocxPath "Informes/QA-IPA-<CODIGO>-<YYYYMMDD>.docx" `
     -SplitByStatus
   ```
   *(El modificador `-SplitByStatus` además genera `QA-REPORTE-EXITOSAS-*.docx` y `QA-REPORTE-NO-EXITOSAS-*.docx` al estilo `agente_QA_TesterDuragas`.)*
2. **Descarga directa desde el servidor `SIPE_AGENT_BRAIN` (HTTPS):**
   Utiliza la `wordReportUrl` devuelta por `log_qa_execution`:
   `https://C50QWFRESE1MEDI:5443/api/projects/<CODIGO>/qa/executions/<ID>/report.docx`
