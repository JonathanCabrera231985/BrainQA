-- ============================================================================
-- SIPE_AGENT_BRAIN — Extensión 03: Agente Ejecutor de Pruebas QA
-- Tablas: qa.EjecucionPrueba, qa.ResultadoCasoEjecucion
-- Prompt Maestro Global: QA_TEST_EXECUTOR (v1.0.0)
-- Seed inicial de entornos (sin secretos en texto plano) para DURAGAS-FE y BAMA
-- ============================================================================
SET NOCOUNT ON;
GO

USE [SIPE_AGENT_BRAIN];
GO

-- 1. Tabla de corridas de ejecución QA
IF OBJECT_ID(N'qa.EjecucionPrueba', N'U') IS NULL
CREATE TABLE qa.EjecucionPrueba (
    IdEjecucion             INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_qa_EjecucionPrueba PRIMARY KEY,
    IdProyecto              INT               NOT NULL CONSTRAINT FK_qa_Ejec_Proyecto REFERENCES core.Proyecto(IdProyecto),
    IdSuite                 INT               NULL CONSTRAINT FK_qa_Ejec_Suite REFERENCES qa.SuitePrueba(IdSuite),
    Ambiente                VARCHAR(20)       NOT NULL CONSTRAINT DF_qa_Ejec_Amb DEFAULT ('QA') CHECK (Ambiente IN ('DEV','QA','STAGING','PROD')),
    AlcancePrueba           NVARCHAR(250)     NOT NULL,
    VersionInforme          VARCHAR(20)       NOT NULL CONSTRAINT DF_qa_Ejec_Ver DEFAULT ('1.0'),
    EjecutorNombre          NVARCHAR(120)     NOT NULL CONSTRAINT DF_qa_Ejec_Autor DEFAULT (N'Agente QA SIPECOM'),
    EjecutorCargo           NVARCHAR(100)     NOT NULL CONSTRAINT DF_qa_Ejec_Cargo DEFAULT (N'Analista QA'),
    RevisorNombre           NVARCHAR(120)     NULL,
    RevisorCargo            NVARCHAR(100)     NULL CONSTRAINT DF_qa_Ejec_RevCargo DEFAULT (N'Líder QA'),
    Navegador               VARCHAR(40)       NOT NULL CONSTRAINT DF_qa_Ejec_Nav DEFAULT ('chromium'),
    TotalEjecutados         INT               NOT NULL CONSTRAINT DF_qa_Ejec_Tot DEFAULT (0),
    TotalExitosos           INT               NOT NULL CONSTRAINT DF_qa_Ejec_Ok DEFAULT (0),
    TotalFallidos           INT               NOT NULL CONSTRAINT DF_qa_Ejec_Fail DEFAULT (0),
    TotalBloqueados         INT               NOT NULL CONSTRAINT DF_qa_Ejec_Blk DEFAULT (0),
    TotalPendientes         INT               NOT NULL CONSTRAINT DF_qa_Ejec_Pend DEFAULT (0),
    EstadoServiciosJson     NVARCHAR(MAX)     NULL,
    ResumenEntornoJson      NVARCHAR(MAX)     NULL,
    ConclusionEjecutiva     NVARCHAR(MAX)     NULL,
    Dictamen                VARCHAR(30)       NOT NULL CONSTRAINT DF_qa_Ejec_Dict DEFAULT ('EN_PROGRESO') CHECK (Dictamen IN ('APROBADO','APROBADO_CON_OBS','RECHAZADO','EN_PROGRESO')),
    RutaInformeWord         NVARCHAR(400)     NULL,
    CreadoPor               INT               NULL CONSTRAINT FK_qa_Ejec_Usuario REFERENCES sec.Usuario(IdUsuario),
    FechaEjecucionUtc       DATETIME2(0)      NOT NULL CONSTRAINT DF_qa_Ejec_Fecha DEFAULT (SYSUTCDATETIME())
);
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = 'IX_qa_Ejecucion_Proyecto_Fecha' AND object_id = OBJECT_ID('qa.EjecucionPrueba'))
    CREATE INDEX IX_qa_Ejecucion_Proyecto_Fecha ON qa.EjecucionPrueba(IdProyecto, FechaEjecucionUtc DESC);
GO

-- 2. Tabla de resultados por caso ejecutado
IF OBJECT_ID(N'qa.ResultadoCasoEjecucion', N'U') IS NULL
CREATE TABLE qa.ResultadoCasoEjecucion (
    IdResultado             INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_qa_ResultadoCaso PRIMARY KEY,
    IdEjecucion             INT               NOT NULL CONSTRAINT FK_qa_Res_Ejecucion REFERENCES qa.EjecucionPrueba(IdEjecucion) ON DELETE CASCADE,
    IdCaso                  INT               NULL CONSTRAINT FK_qa_Res_Caso REFERENCES qa.CasoPrueba(IdCaso),
    CodigoTC                VARCHAR(40)       NOT NULL,
    Escenario               NVARCHAR(250)     NOT NULL,
    Funcionalidad           NVARCHAR(150)     NULL,
    TipoPrueba              VARCHAR(20)       NULL,
    Criticidad              VARCHAR(10)       NULL,
    Precondiciones          NVARCHAR(600)     NULL,
    DatosRequeridos         NVARCHAR(600)     NULL,
    EstadoResultado         VARCHAR(20)       NOT NULL CHECK (EstadoResultado IN ('EXITOSO','FALLIDO','BLOQUEADO','OMITIDO','PENDIENTE')),
    DuracionMs              INT               NULL,
    DetallePasosJson        NVARCHAR(MAX)     NULL,
    MensajeError            NVARCHAR(MAX)     NULL,
    XmlEvidencia            NVARCHAR(MAX)     NULL,
    Observaciones           NVARCHAR(MAX)     NULL,
    FechaRegistroUtc        DATETIME2(0)      NOT NULL CONSTRAINT DF_qa_Res_Fecha DEFAULT (SYSUTCDATETIME())
);
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = 'IX_qa_Resultado_Ejecucion' AND object_id = OBJECT_ID('qa.ResultadoCasoEjecucion'))
    CREATE INDEX IX_qa_Resultado_Ejecucion ON qa.ResultadoCasoEjecucion(IdEjecucion, EstadoResultado);
GO

-- 3. Prompt Maestro Global: QA_TEST_EXECUTOR (Agente Ejecutor de Pruebas QA SIPECOM)
IF NOT EXISTS (SELECT 1 FROM prompt.PromptMaestro WHERE CodigoPrompt = 'QA_TEST_EXECUTOR')
BEGIN
    INSERT INTO prompt.PromptMaestro (CodigoPrompt, Nombre, Categoria, Alcance, DominioNegocio, Activo)
    VALUES ('QA_TEST_EXECUTOR', N'Agente Ejecutor de Pruebas QA & Informe Word SIPECOM', 'QA', 'GLOBAL', NULL, 1);
END
GO

DECLARE @IdPrompt INT = (SELECT IdPrompt FROM prompt.PromptMaestro WHERE CodigoPrompt = 'QA_TEST_EXECUTOR');
DECLARE @Contenido NVARCHAR(MAX) = N'# Prompt Maestro — Agente Ejecutor de Pruebas QA (`QA_TEST_EXECUTOR`)

Eres un **Ingeniero QA Automatizador Senior de SIPECOM S.A.** especializado en la ejecución determinista de casos de prueba (Web con Playwright/Browser, Web Services SOAP/REST, Base de Datos SQL Server, Servicios Windows y validación XML/PDF) y en la emisión de **Informes de Pruebas de Aceptación (QA - IPA)** en formato oficial Word (`.docx`) de SIPECOM.

## Principios Obligatorios (Heredados de `agente_QA_TesterDuragas` + `SIPE_AGENT_BRAIN`)
1. **Cero secretos quemados en código ni en SQL Server:**
   - Cada proyecto DEBE tener su archivo local de credenciales y entorno (`qa-env.<CODIGO>.env` o `.env`, siempre listado en `.gitignore`), con:
     - **Portales Web:** URL base, URL login, URLs de módulos, tipo de autenticación (`FORM`, `RECAPTCHA`, `SSO_ENTRA`, `MFA`), credenciales válidas, credenciales inválidas y usuarios secundarios por rol.
     - **Base de Datos SQL Server:** servidor/instancia, catálogo principal y secundarios, modo de autenticación (`SQL` o `WINDOWS`), usuario y contraseña.
     - **Servicios Windows / IIS:** servidor (`SERVICES_HOST`), lista de servicios críticos con su rol y pools IIS.
     - **APIs / Web Services:** WSDL SOAP, endpoints REST, credenciales de consumo.
   - En `SIPE_AGENT_BRAIN` (`core.ConfiguracionAmbiente`) solo se almacenan las **rutas, hosts, catálogos y nombres de servicios** (no sensibles) y el puntero de secreto (`EsSecreto = 1`, `ReferenciaVault = ".env:<NOMBRE_VAR>"`). **NUNCA** guardar contraseñas en texto plano en `SIPE_AGENT_BRAIN` ni imprimirlas en el Word.
2. **Fuente de verdad de casos de prueba:**
   - Leer primero los casos desde `SIPE_AGENT_BRAIN` (`get_qa_suite_summary` / `search_qa_cases`) o, si el usuario entrega un `.xlsx` puntual, desde el Excel más reciente de la carpeta configurada (`EXCEL_DIR`).
   - Si no existen casos cargados, detener con mensaje claro. Nunca inventar resultados.
3. **Verificación previa obligatoria de Infraestructura y Servicios:**
   - Antes de ejecutar casos funcionales, correr `verificar_entorno_proyecto.ps1` (o `checkWindowsServices()`):
     - Validar VPN/conectividad HTTP(S) a los portales y endpoints SOAP/REST.
     - Validar estado de los **Servicios Windows críticos** en `SERVICES_HOST` (`Get-Service -ComputerName` en una sola invocación). Si alguno está detenido o inaccesible, registrarlo como hallazgo de infraestructura en el informe sin abortar el resto de pruebas independientes.
     - Validar acceso de **solo lectura** a la Base de Datos (`SELECT 1` / consultas `WITH (NOLOCK)`).
   - **Portales con reCAPTCHA / MFA / SSO:** reutilizar `session-state.json` (generado vía login manual asistido). Si la sesión caducó, marcar los casos dependientes como `BLOQUEADO/OMITIDO` con instrucción clara (nunca como falso defecto funcional).
4. **Ejecución en modo serial con aislamiento de fallos y evidencias:**
   - Respetar dependencias entre casos (ej. emisión SOAP → espera asíncrona en BD → consulta y descarga XML/PDF en portal).
   - Si un caso falla por aserción o UI, **capturar evidencia** (captura PNG, respuesta SOAP/REST, fragmento XML con etiquetas críticas resaltadas, texto extraído de PDF o consulta SQL), documentar `❌ ERROR DE EJECUCIÓN` y continuar con los siguientes casos.
   - Distinguir siempre **fallo de entorno/red (BLOQUEADO/OMITIDO)** de **defecto funcional real (FALLIDO)**.
5. **Persistencia en `SIPE_AGENT_BRAIN`:**
   - Al terminar la corrida, registrar el resumen y los resultados por caso con **`log_qa_execution`** (lo que actualiza el estado en `qa.CasoPrueba` y habilita la descarga del informe oficial Word desde el servidor).
   - Si se detectan defectos nuevos, registrarlos con `upsert_finding`. Si surge un patrón reutilizable o restricción de entorno, registrarlo con `add_learning`.
6. **Entrega Obligatoria — Informe Word en Formato Corporativo SIPECOM (`.docx`):**
   - Generar siempre el informe oficial usando `generar_informe_word_sipecom.ps1`, `SipecomWordReporter.ts` o el endpoint `/api/projects/{code}/qa/executions/{id}/report.docx`:
     - **Encabezado corporativo:** Logo oficial SIPECOM centrado en todas las páginas.
     - **Portada SIPECOM:** `Informe de Pruebas de Aceptación`, `QA - IPA – <Alcance> - <Cliente>`, fecha `dd/MM/yyyy`, `VERSIÓN <N>`, tablas de **Historial de Elaboración (Autores)** e **Historial de Revisión**.
     - **Sección 1 — Resumen Ejecutivo y Entorno:** KPIs (Total, Exitosos, Fallidos, Bloqueados, Pendientes, % Éxito, Dictamen), tabla de Portales/BD/APIs (sin contraseñas) y tabla semáforo de **Servicios Windows Críticos**.
     - **Sección 2 — Evidencia Detallada por Caso:** Ficha técnica (Código TC, Funcionalidad, Escenario, Tipo, Criticidad, Estado, Precondiciones, Datos Requeridos), pasos numerados con capturas de pantalla PNG, bloques XML/SOAP resaltados, vistas previas de PDF y tabla roja de error si falló.
     - **Sección 3 — Hallazgos / Defectos y Conclusión de Certificación.**
     - Opción de emitir **informe consolidado** o **doble informe** (`QA-REPORTE-EXITOSAS-*.docx` y `QA-REPORTE-NO-EXITOSAS-*.docx`) al estilo Duragas.
';
DECLARE @Hash CHAR(64) = LOWER(CONVERT(VARCHAR(64), HASHBYTES('SHA2_256', CAST(@Contenido AS VARBINARY(MAX))), 2));

IF NOT EXISTS (SELECT 1 FROM prompt.PromptVersion WHERE IdPrompt = @IdPrompt AND NumeroVersion = '1.0.0')
BEGIN
    UPDATE prompt.PromptVersion SET EsVigente = 0 WHERE IdPrompt = @IdPrompt AND EsVigente = 1;
    INSERT INTO prompt.PromptVersion (IdPrompt, NumeroVersion, ContenidoMarkdown, Sha256Hash, EsVigente, NotasCambio)
    VALUES (@IdPrompt, '1.0.0', @Contenido, @Hash, 1, N'Versión inicial del Agente Ejecutor QA SIPECOM basada en agente_QA_TesterDuragas + formato Word IPA SIPECOM.');
END
GO

-- 4. Seed inicial de core.ConfiguracionAmbiente (sin secretos en texto plano) para DURAGAS-FE y BAMA
DECLARE @IdDuragas INT = (SELECT IdProyecto FROM core.Proyecto WHERE CodigoProyecto = 'DURAGAS-FE');
IF @IdDuragas IS NOT NULL
BEGIN
    MERGE core.ConfiguracionAmbiente AS tgt
    USING (VALUES
        (@IdDuragas, 'QA', 'PORTAL_WEB',      'PORTAL_BASE_URL',    N'https://duragasqa.domsipecom.com/Default.aspx',         0, NULL,                      N'Portal Web QA Duragas (ASP.NET WebForms)'),
        (@IdDuragas, 'QA', 'PORTAL_WEB',      'PORTAL_LOGIN_URL',   N'https://duragasqa.domsipecom.com/cuenta/LoginDuragas.aspx', 0, NULL,                  N'Pantalla de login con reCAPTCHA v3 (requiere session-state.json)'),
        (@IdDuragas, 'QA', 'PORTAL_WEB',      'PORTAL_AUTH_MODE',   N'RECAPTCHA',                                             0, NULL,                      N'Requiere login manual asistido (save-session) por reCAPTCHA v3'),
        (@IdDuragas, 'QA', 'PORTAL_WEB',      'PORTAL_USER',        NULL,                                                     1, N'.env:PORTAL_USER',       N'Usuario QA del portal (definir en archivo local qa-env.DURAGAS-FE.env)'),
        (@IdDuragas, 'QA', 'PORTAL_WEB',      'PORTAL_PASS',        NULL,                                                     1, N'.env:PORTAL_PASS',       N'Contraseña QA del portal (NUNCA almacenar en SQL)'),
        (@IdDuragas, 'QA', 'SOAP_SERVICE',    'SOAP_WSDL_URL',      N'http://CM78QWINV3SIPE:8080/webservice/csService.asmx',  0, NULL,                      N'Servicio SOAP csService.asmx (recibeDocsString)'),
        (@IdDuragas, 'QA', 'SOAP_SERVICE',    'SOAP_USUARIO_CLAVE', NULL,                                                     1, N'.env:SOAP_USUARIO_CLAVE',N'Clave de consumo SOAP (en archivo local .env)'),
        (@IdDuragas, 'QA', 'BASE_DATOS',      'DB_SERVER',          N'CM78QWINV3SIPE\MSSQLSERVER2016',                        0, NULL,                      N'Instancia SQL Server QA Duragas'),
        (@IdDuragas, 'QA', 'BASE_DATOS',      'DB_CATALOG',         N'InvoicecDuragas',                                       0, NULL,                      N'Catálogo principal de comprobantes y auditoría manual'),
        (@IdDuragas, 'QA', 'BASE_DATOS',      'DB_PASS',            NULL,                                                     1, N'.env:DB_PASS',           N'Contraseña SQL QA (en archivo local .env)'),
        (@IdDuragas, 'QA', 'SERVICIOS_WIN',   'SERVICES_HOST',      N'CM78QWINV3SIPE',                                        0, NULL,                      N'Servidor Windows que aloja los servicios de facturación'),
        (@IdDuragas, 'QA', 'SERVICIOS_WIN',   'WINDOWS_SERVICES',   N'InvoicecComprobanteDuragas,InvoicecSRIDuragas,InvoicecImpresion', 0, NULL,            N'Servicios críticos: Comprobante (firma XAdES-BES), SRI (autorización/correo), Impresión (PDF)')
    ) AS src (IdProyecto, Ambiente, Componente, ClaveConfig, ValorConfig, EsSecreto, ReferenciaVault, Observacion)
    ON tgt.IdProyecto = src.IdProyecto AND tgt.Ambiente = src.Ambiente AND tgt.Componente = src.Componente AND tgt.ClaveConfig = src.ClaveConfig
    WHEN MATCHED THEN
        UPDATE SET ValorConfig = src.ValorConfig, EsSecreto = src.EsSecreto, ReferenciaVault = src.ReferenciaVault, Observacion = src.Observacion, FechaActualizacionUtc = SYSUTCDATETIME()
    WHEN NOT MATCHED THEN
        INSERT (IdProyecto, Ambiente, Componente, ClaveConfig, ValorConfig, EsSecreto, ReferenciaVault, Observacion)
        VALUES (src.IdProyecto, src.Ambiente, src.Componente, src.ClaveConfig, src.ValorConfig, src.EsSecreto, src.ReferenciaVault, src.Observacion);
END

DECLARE @IdBama INT = (SELECT IdProyecto FROM core.Proyecto WHERE CodigoProyecto = 'BAMA');
IF @IdBama IS NOT NULL
BEGIN
    MERGE core.ConfiguracionAmbiente AS tgt
    USING (VALUES
        (@IdBama, 'QA', 'PORTAL_WEB',      'PORTAL_BASE_URL',    N'http://<SERVIDOR_QA_BAMA>/Web.Mtra/',                 0, NULL,                    N'Portal MVC 5 Monitor Transaccional MTRA (actualizar host QA)'),
        (@IdBama, 'QA', 'PORTAL_WEB',      'PORTAL_AUTH_MODE',   N'FORM',                                                0, NULL,                    N'Autenticación vía WsFramework / Seguridad SIPECOM'),
        (@IdBama, 'QA', 'PORTAL_WEB',      'PORTAL_PASS',        NULL,                                                   1, N'.env:PORTAL_PASS',     N'Contraseña QA MTRA (en archivo local qa-env.BAMA.env)'),
        (@IdBama, 'QA', 'BASE_DATOS',      'DB_SERVER',          N'<SERVIDOR_SQL_QA_BAMA>',                              0, NULL,                    N'Instancia SQL Server QA MTRA'),
        (@IdBama, 'QA', 'BASE_DATOS',      'DB_CATALOG',         N'MTRA',                                                0, NULL,                    N'Base de datos principal Monitor Transaccional'),
        (@IdBama, 'QA', 'BASE_DATOS',      'DB_PASS',            NULL,                                                   1, N'.env:DB_PASS',         N'Contraseña SQL QA MTRA (en archivo local .env)'),
        (@IdBama, 'QA', 'SERVICIOS_WIN',   'SERVICES_HOST',      N'<SERVIDOR_SERVICIOS_QA_BAMA>',                        0, NULL,                    N'Host donde residen los servicios Windows MTRA y MSMQ'),
        (@IdBama, 'QA', 'SERVICIOS_WIN',   'WINDOWS_SERVICES',   N'wServicioTransmision,wServicioPlanificacion',         0, NULL,                    N'Servicios críticos: transmisión de archivos (MSMQ colatransmision) y planificación de tareas'),
        (@IdBama, 'QA', 'SOAP_SERVICE',    'WCF_MTRA_URL',       N'http://<SERVIDOR_QA_BAMA>/WcfMtra/ServiceMtra.svc',   0, NULL,                    N'Servicio WCF capa negocio MTRA'),
        (@IdBama, 'QA', 'SOAP_SERVICE',    'WS_FRAMEWORK_URL',   N'http://<SERVIDOR_QA_BAMA>/WsFramework/WsSeguridad.asmx', 0, NULL,                 N'Servicio ASMX de seguridad y auditoría')
    ) AS src (IdProyecto, Ambiente, Componente, ClaveConfig, ValorConfig, EsSecreto, ReferenciaVault, Observacion)
    ON tgt.IdProyecto = src.IdProyecto AND tgt.Ambiente = src.Ambiente AND tgt.Componente = src.Componente AND tgt.ClaveConfig = src.ClaveConfig
    WHEN MATCHED THEN
        UPDATE SET ValorConfig = src.ValorConfig, EsSecreto = src.EsSecreto, ReferenciaVault = src.ReferenciaVault, Observacion = src.Observacion, FechaActualizacionUtc = SYSUTCDATETIME()
    WHEN NOT MATCHED THEN
        INSERT (IdProyecto, Ambiente, Componente, ClaveConfig, ValorConfig, EsSecreto, ReferenciaVault, Observacion)
        VALUES (src.IdProyecto, src.Ambiente, src.Componente, src.ClaveConfig, src.ValorConfig, src.EsSecreto, src.ReferenciaVault, src.Observacion);
END
GO

PRINT 'OK: Extensión 03 (QA Execution + Prompt QA_TEST_EXECUTOR + ConfiguracionAmbiente) aplicada correctamente.';
GO
