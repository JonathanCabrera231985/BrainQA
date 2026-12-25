/* ============================================================================
   SIPE_AGENT_BRAIN — Script DDL Completo e Idempotente (SQL Server / Azure SQL)
   Propósito : Base de datos centralizada para Prompts Unificados, Directivas,
               Aprendizajes, Matrices QA, Hallazgos de Código y RCAs multi-proyecto.
   Versión   : 1.0.0 (2026-12-08)
   Nota      : En Azure SQL crear primero la BD SIPE_AGENT_BRAIN y ejecutar desde
               la sección de esquemas. En SQL Server on-premise puede ejecutarse
               completo.
   ============================================================================ */

SET NOCOUNT ON;
SET XACT_ABORT ON;

IF DB_ID(N'SIPE_AGENT_BRAIN') IS NULL
BEGIN
    CREATE DATABASE [SIPE_AGENT_BRAIN];
END
GO

USE [SIPE_AGENT_BRAIN];
GO

-- ============================================================================
-- 1. ESQUEMAS
-- ============================================================================
IF NOT EXISTS (SELECT 1 FROM sys.schemas WHERE name = N'sec')    EXEC(N'CREATE SCHEMA [sec];');
IF NOT EXISTS (SELECT 1 FROM sys.schemas WHERE name = N'core')   EXEC(N'CREATE SCHEMA [core];');
IF NOT EXISTS (SELECT 1 FROM sys.schemas WHERE name = N'prompt') EXEC(N'CREATE SCHEMA [prompt];');
IF NOT EXISTS (SELECT 1 FROM sys.schemas WHERE name = N'brain')  EXEC(N'CREATE SCHEMA [brain];');
IF NOT EXISTS (SELECT 1 FROM sys.schemas WHERE name = N'qa')     EXEC(N'CREATE SCHEMA [qa];');
IF NOT EXISTS (SELECT 1 FROM sys.schemas WHERE name = N'ops')    EXEC(N'CREATE SCHEMA [ops];');
GO

-- ============================================================================
-- 2. ESQUEMA [sec]: SEGURIDAD, RBAC Y AUDITORÍA
-- ============================================================================
IF OBJECT_ID(N'sec.Rol', N'U') IS NULL
CREATE TABLE sec.Rol (
    IdRol           INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_sec_Rol PRIMARY KEY,
    CodigoRol       VARCHAR(30)       NOT NULL CONSTRAINT UQ_sec_Rol_Codigo UNIQUE,
    NombreRol       NVARCHAR(100)     NOT NULL,
    Descripcion     NVARCHAR(300)     NULL,
    Activo          BIT               NOT NULL CONSTRAINT DF_sec_Rol_Activo DEFAULT (1)
);
GO

IF OBJECT_ID(N'sec.Usuario', N'U') IS NULL
CREATE TABLE sec.Usuario (
    IdUsuario           INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_sec_Usuario PRIMARY KEY,
    LoginCorporativo    NVARCHAR(150)     NOT NULL CONSTRAINT UQ_sec_Usuario_Login UNIQUE, -- UPN Entra ID o DOMSIPECOM\usuario
    NombreCompleto      NVARCHAR(150)     NOT NULL,
    Correo              NVARCHAR(150)     NULL,
    AuthProvider        VARCHAR(30)       NOT NULL CONSTRAINT CK_sec_Usuario_Provider CHECK (AuthProvider IN ('ENTRA_ID','ACTIVE_DIRECTORY','API_KEY','SYSTEM')),
    ExternalObjectId    NVARCHAR(100)     NULL, -- OID de Entra ID o SID de AD
    Activo              BIT               NOT NULL CONSTRAINT DF_sec_Usuario_Activo DEFAULT (1),
    FechaCreacionUtc    DATETIME2(0)      NOT NULL CONSTRAINT DF_sec_Usuario_Fecha DEFAULT (SYSUTCDATETIME())
);
GO

-- ============================================================================
-- 3. ESQUEMA [core]: CLIENTES, PROYECTOS, REPOSITORIOS Y AMBIENTES
-- ============================================================================
IF OBJECT_ID(N'core.Cliente', N'U') IS NULL
CREATE TABLE core.Cliente (
    IdCliente           INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_core_Cliente PRIMARY KEY,
    CodigoCliente       VARCHAR(30)       NOT NULL CONSTRAINT UQ_core_Cliente_Codigo UNIQUE,
    NombreCliente       NVARCHAR(150)     NOT NULL,
    Pais                VARCHAR(50)       NULL,
    Activo              BIT               NOT NULL CONSTRAINT DF_core_Cliente_Activo DEFAULT (1),
    FechaCreacionUtc    DATETIME2(0)      NOT NULL CONSTRAINT DF_core_Cliente_Fecha DEFAULT (SYSUTCDATETIME())
);
GO

IF OBJECT_ID(N'core.Proyecto', N'U') IS NULL
CREATE TABLE core.Proyecto (
    IdProyecto                  INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_core_Proyecto PRIMARY KEY,
    IdCliente                   INT               NOT NULL CONSTRAINT FK_core_Proyecto_Cliente REFERENCES core.Cliente(IdCliente),
    CodigoProyecto              VARCHAR(50)       NOT NULL CONSTRAINT UQ_core_Proyecto_Codigo UNIQUE, -- Ej: BAMA, PROPAC-FE, FRESENIUS
    NombreAplicacion            NVARCHAR(150)     NOT NULL,                                          -- Ej: Monitor Transaccional MTRA
    DominioNegocio              VARCHAR(40)       NOT NULL CONSTRAINT CK_core_Proyecto_Dominio CHECK (DominioNegocio IN ('MFT_BANCARIO','FACTURACION_ELECTRONICA','B2B_MULTIPAIS','MANUFACTURA_SAP','GENERICO')),
    ServidorAzureDevOps         NVARCHAR(300)     NULL,                                              -- Ej: https://azdevops1.sipecom.com/SIPEProyectos
    ProyectoAzureDevOps         NVARCHAR(100)     NULL,
    RamaProductivaConfirmada    NVARCHAR(120)     NULL,                                              -- Ej: main o htx-7913-...
    Estado                      VARCHAR(20)       NOT NULL CONSTRAINT DF_core_Proyecto_Estado DEFAULT ('ACTIVO') CHECK (Estado IN ('ACTIVO','EN_MIGRACION','ARCHIVADO')),
    FechaCreacionUtc            DATETIME2(0)      NOT NULL CONSTRAINT DF_core_Proyecto_Fecha DEFAULT (SYSUTCDATETIME()),
    ActualizadoPor              INT               NULL CONSTRAINT FK_core_Proyecto_Usuario REFERENCES sec.Usuario(IdUsuario),
    FechaActualizacionUtc       DATETIME2(0)      NULL
);
GO

IF OBJECT_ID(N'sec.UsuarioProyectoRol', N'U') IS NULL
CREATE TABLE sec.UsuarioProyectoRol (
    IdUsuarioProyectoRol INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_sec_UsuarioProyectoRol PRIMARY KEY,
    IdUsuario            INT               NOT NULL CONSTRAINT FK_sec_UPR_Usuario REFERENCES sec.Usuario(IdUsuario),
    IdRol                INT               NOT NULL CONSTRAINT FK_sec_UPR_Rol REFERENCES sec.Rol(IdRol),
    IdProyecto           INT               NULL     CONSTRAINT FK_sec_UPR_Proyecto REFERENCES core.Proyecto(IdProyecto), -- NULL = acceso global
    Activo               BIT               NOT NULL CONSTRAINT DF_sec_UPR_Activo DEFAULT (1),
    FechaAsignacionUtc   DATETIME2(0)      NOT NULL CONSTRAINT DF_sec_UPR_Fecha DEFAULT (SYSUTCDATETIME())
);
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = 'UX_sec_UPR_Unico' AND object_id = OBJECT_ID('sec.UsuarioProyectoRol'))
    CREATE UNIQUE INDEX UX_sec_UPR_Unico ON sec.UsuarioProyectoRol(IdUsuario, IdRol, IdProyecto);
GO

IF OBJECT_ID(N'sec.AuditoriaEvento', N'U') IS NULL
CREATE TABLE sec.AuditoriaEvento (
    IdAuditoria     BIGINT IDENTITY(1,1) NOT NULL CONSTRAINT PK_sec_Auditoria PRIMARY KEY,
    IdUsuario       INT                  NULL CONSTRAINT FK_sec_Auditoria_Usuario REFERENCES sec.Usuario(IdUsuario),
    IdProyecto      INT                  NULL CONSTRAINT FK_sec_Auditoria_Proyecto REFERENCES core.Proyecto(IdProyecto),
    Origen          VARCHAR(20)          NOT NULL CONSTRAINT CK_sec_Auditoria_Origen CHECK (Origen IN ('MCP','API','CLI_MIGRACION','WEB','SQL')),
    Entidad         VARCHAR(80)          NOT NULL,
    IdEntidad       VARCHAR(80)          NULL,
    Accion          VARCHAR(20)          NOT NULL CHECK (Accion IN ('INSERT','UPDATE','DELETE','SYNC','MIGRATION','EXPORT')),
    Resumen         NVARCHAR(400)        NULL,
    PayloadJson     NVARCHAR(MAX)        NULL,
    FechaUtc        DATETIME2(0)         NOT NULL CONSTRAINT DF_sec_Auditoria_Fecha DEFAULT (SYSUTCDATETIME())
);
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = 'IX_sec_Auditoria_Proyecto_Fecha' AND object_id = OBJECT_ID('sec.AuditoriaEvento'))
    CREATE INDEX IX_sec_Auditoria_Proyecto_Fecha ON sec.AuditoriaEvento(IdProyecto, FechaUtc DESC);
GO

IF OBJECT_ID(N'core.Repositorio', N'U') IS NULL
CREATE TABLE core.Repositorio (
    IdRepositorio           INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_core_Repositorio PRIMARY KEY,
    IdProyecto              INT               NOT NULL CONSTRAINT FK_core_Repo_Proyecto REFERENCES core.Proyecto(IdProyecto),
    NombreRepo              NVARCHAR(120)     NOT NULL,
    TipoCapa                VARCHAR(20)       NOT NULL CHECK (TipoCapa IN ('DB','WEB','SERVICIOS','MOBILE','API','MONOREPO','OTRO')),
    UrlGit                  NVARCHAR(400)     NULL,
    RamaActiva              NVARCHAR(120)     NOT NULL CONSTRAINT DF_core_Repo_Rama DEFAULT (N'main'),
    UltimoCommitHash        VARCHAR(40)       NULL,
    UltimoCommitMensaje     NVARCHAR(300)     NULL,
    FechaUltimoCommit       DATETIME2(0)      NULL,
    TotalArchivos           INT               NULL,
    EsFuenteDeVerdad        BIT               NOT NULL CONSTRAINT DF_core_Repo_Verdad DEFAULT (1),
    RamasNoFusionadasJson   NVARCHAR(MAX)     NULL, -- JSON con ramas pendientes de merge
    FechaSincronizacionUtc  DATETIME2(0)      NOT NULL CONSTRAINT DF_core_Repo_Sync DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT UQ_core_Repositorio_Proyecto_Nombre UNIQUE (IdProyecto, NombreRepo)
);
GO

IF OBJECT_ID(N'core.ConfiguracionAmbiente', N'U') IS NULL
CREATE TABLE core.ConfiguracionAmbiente (
    IdConfigAmbiente    INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_core_ConfigAmbiente PRIMARY KEY,
    IdProyecto          INT               NOT NULL CONSTRAINT FK_core_Cfg_Proyecto REFERENCES core.Proyecto(IdProyecto),
    Ambiente            VARCHAR(20)       NOT NULL CHECK (Ambiente IN ('DEV','QA','STAGING','PROD')),
    Componente          NVARCHAR(120)     NOT NULL, -- Ej: Web.Mtra, Wcf.Mtra, wServicioTransmision
    ClaveConfig         NVARCHAR(120)     NOT NULL, -- Ej: Url_WsSeguridad, MaxPool, MaxThread
    ValorConfig         NVARCHAR(500)     NULL,     -- NUNCA guardar contraseñas en texto plano
    EsSecreto           BIT               NOT NULL CONSTRAINT DF_core_Cfg_Secreto DEFAULT (0),
    ReferenciaVault     NVARCHAR(250)     NULL,     -- Referencia a Azure Key Vault / CyberArk si EsSecreto=1
    Observacion         NVARCHAR(300)     NULL,
    FechaActualizacionUtc DATETIME2(0)    NOT NULL CONSTRAINT DF_core_Cfg_Fecha DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT UQ_core_Cfg_Unica UNIQUE (IdProyecto, Ambiente, Componente, ClaveConfig)
);
GO

-- ============================================================================
-- 4. ESQUEMA [prompt]: PROMPTS UNIFICADOS Y VERSIONADOS PARA TODO EL EQUIPO
-- ============================================================================
IF OBJECT_ID(N'prompt.PromptMaestro', N'U') IS NULL
CREATE TABLE prompt.PromptMaestro (
    IdPrompt            INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_prompt_Maestro PRIMARY KEY,
    CodigoPrompt        VARCHAR(60)       NOT NULL CONSTRAINT UQ_prompt_Codigo UNIQUE, -- Ej: AGENTICO_3CAPAS, QA_SENIOR_TEST_GEN
    Nombre              NVARCHAR(150)     NOT NULL,
    Categoria           VARCHAR(30)       NOT NULL CHECK (Categoria IN ('ORQUESTACION','QA','ARQUITECTURA','RCA','SEGURIDAD','DEVOPS')),
    Alcance             VARCHAR(20)       NOT NULL CHECK (Alcance IN ('GLOBAL','DOMINIO','PROYECTO')),
    DominioNegocio      VARCHAR(40)       NULL,
    IdProyecto          INT               NULL CONSTRAINT FK_prompt_Proyecto REFERENCES core.Proyecto(IdProyecto),
    Activo              BIT               NOT NULL CONSTRAINT DF_prompt_Activo DEFAULT (1),
    FechaCreacionUtc    DATETIME2(0)      NOT NULL CONSTRAINT DF_prompt_Fecha DEFAULT (SYSUTCDATETIME())
);
GO

IF OBJECT_ID(N'prompt.PromptVersion', N'U') IS NULL
CREATE TABLE prompt.PromptVersion (
    IdPromptVersion     INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_prompt_Version PRIMARY KEY,
    IdPrompt            INT               NOT NULL CONSTRAINT FK_prompt_Ver_Maestro REFERENCES prompt.PromptMaestro(IdPrompt),
    NumeroVersion       VARCHAR(20)       NOT NULL, -- SemVer: 1.0.0, 1.1.0
    ContenidoMarkdown   NVARCHAR(MAX)     NOT NULL,
    Sha256Hash          CHAR(64)          NOT NULL,
    EsVigente           BIT               NOT NULL CONSTRAINT DF_prompt_Ver_Vigente DEFAULT (0),
    NotasCambio         NVARCHAR(500)     NULL,
    CreadoPor           INT               NULL CONSTRAINT FK_prompt_Ver_Usuario REFERENCES sec.Usuario(IdUsuario),
    FechaCreacionUtc    DATETIME2(0)      NOT NULL CONSTRAINT DF_prompt_Ver_Fecha DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT UQ_prompt_Version UNIQUE (IdPrompt, NumeroVersion)
);
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = 'UX_prompt_Version_Vigente' AND object_id = OBJECT_ID('prompt.PromptVersion'))
    CREATE UNIQUE INDEX UX_prompt_Version_Vigente ON prompt.PromptVersion(IdPrompt) WHERE EsVigente = 1;
GO

IF OBJECT_ID(N'prompt.PromptBloqueDominio', N'U') IS NULL
CREATE TABLE prompt.PromptBloqueDominio (
    IdBloque            INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_prompt_Bloque PRIMARY KEY,
    IdPrompt            INT               NOT NULL CONSTRAINT FK_prompt_Bloque_Maestro REFERENCES prompt.PromptMaestro(IdPrompt),
    DominioNegocio      VARCHAR(40)       NOT NULL,
    TituloBloque        NVARCHAR(150)     NOT NULL,
    ContenidoMarkdown   NVARCHAR(MAX)     NOT NULL,
    OrdenEnsamblaje     INT               NOT NULL CONSTRAINT DF_prompt_Bloque_Orden DEFAULT (10),
    Activo              BIT               NOT NULL CONSTRAINT DF_prompt_Bloque_Activo DEFAULT (1),
    FechaActualizacionUtc DATETIME2(0)    NOT NULL CONSTRAINT DF_prompt_Bloque_Fecha DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT UQ_prompt_Bloque UNIQUE (IdPrompt, DominioNegocio, TituloBloque)
);
GO

-- ============================================================================
-- 5. ESQUEMA [brain]: DIRECTIVAS, APRENDIZAJES Y HALLAZGOS DE CÓDIGO
-- ============================================================================
IF OBJECT_ID(N'brain.Directiva', N'U') IS NULL
CREATE TABLE brain.Directiva (
    IdDirectiva             INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_brain_Directiva PRIMARY KEY,
    IdProyecto              INT               NOT NULL CONSTRAINT FK_brain_Dir_Proyecto REFERENCES core.Proyecto(IdProyecto),
    CodigoDirectiva         VARCHAR(60)       NOT NULL, -- Ej: ARQ_QA_MTRA
    Titulo                  NVARCHAR(200)     NOT NULL,
    TipoDirectiva           VARCHAR(30)       NOT NULL CHECK (TipoDirectiva IN ('ARQUITECTURA_QA','DESPLIEGUE','EXTRACCION','OPERACION','OTRA')),
    RamaAnalizada           NVARCHAR(120)     NULL,
    CommitBase              VARCHAR(40)       NULL,
    ContenidoMarkdown       NVARCHAR(MAX)     NOT NULL,
    DiagramaMermaid         NVARCHAR(MAX)     NULL,
    Version                 INT               NOT NULL CONSTRAINT DF_brain_Dir_Ver DEFAULT (1),
    Sha256Hash              CHAR(64)          NOT NULL,
    EsVigente               BIT               NOT NULL CONSTRAINT DF_brain_Dir_Vigente DEFAULT (1),
    ActualizadoPor          INT               NULL CONSTRAINT FK_brain_Dir_Usuario REFERENCES sec.Usuario(IdUsuario),
    FechaActualizacionUtc   DATETIME2(0)      NOT NULL CONSTRAINT DF_brain_Dir_Fecha DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT UQ_brain_Directiva_Ver UNIQUE (IdProyecto, CodigoDirectiva, Version)
);
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = 'UX_brain_Directiva_Vigente' AND object_id = OBJECT_ID('brain.Directiva'))
    CREATE UNIQUE INDEX UX_brain_Directiva_Vigente ON brain.Directiva(IdProyecto, CodigoDirectiva) WHERE EsVigente = 1;
GO

IF OBJECT_ID(N'brain.Aprendizaje', N'U') IS NULL
CREATE TABLE brain.Aprendizaje (
    IdAprendizaje           INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_brain_Aprendizaje PRIMARY KEY,
    IdProyecto              INT               NULL CONSTRAINT FK_brain_Apr_Proyecto REFERENCES core.Proyecto(IdProyecto), -- NULL = transversal/global
    FechaRegistro           DATE              NOT NULL,
    TemaCorto               NVARCHAR(200)     NOT NULL,
    Descripcion             NVARCHAR(MAX)     NOT NULL,
    PorQueImporta           NVARCHAR(1000)    NOT NULL,
    Categoria               VARCHAR(30)       NOT NULL CONSTRAINT DF_brain_Apr_Cat DEFAULT ('ARQUITECTURA') CHECK (Categoria IN ('ARQUITECTURA','QA','RCA','DEVOPS','SEGURIDAD','ENTORNO','PROCESO')),
    Estado                  VARCHAR(20)       NOT NULL CONSTRAINT DF_brain_Apr_Est DEFAULT ('ACTIVO') CHECK (Estado IN ('ACTIVO','CONSOLIDADO','OBSOLETO')),
    IdDirectivaPromovida    INT               NULL CONSTRAINT FK_brain_Apr_Directiva REFERENCES brain.Directiva(IdDirectiva),
    Sha256Hash              CHAR(64)          NOT NULL CONSTRAINT UQ_brain_Aprendizaje_Hash UNIQUE,
    Origen                  VARCHAR(20)       NOT NULL CONSTRAINT DF_brain_Apr_Origen DEFAULT ('MCP'),
    CreadoPor               INT               NULL CONSTRAINT FK_brain_Apr_Usuario REFERENCES sec.Usuario(IdUsuario),
    FechaCreacionUtc        DATETIME2(0)      NOT NULL CONSTRAINT DF_brain_Apr_Fecha DEFAULT (SYSUTCDATETIME())
);
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = 'IX_brain_Aprendizaje_Proyecto_Fecha' AND object_id = OBJECT_ID('brain.Aprendizaje'))
    CREATE INDEX IX_brain_Aprendizaje_Proyecto_Fecha ON brain.Aprendizaje(IdProyecto, Estado, FechaRegistro DESC);
GO

IF OBJECT_ID(N'brain.HallazgoTecnico', N'U') IS NULL
CREATE TABLE brain.HallazgoTecnico (
    IdHallazgo              INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_brain_Hallazgo PRIMARY KEY,
    IdProyecto              INT               NOT NULL CONSTRAINT FK_brain_Hal_Proyecto REFERENCES core.Proyecto(IdProyecto),
    CodigoHallazgo          VARCHAR(30)       NOT NULL, -- Ej: BUG-01
    IdRepositorio           INT               NULL CONSTRAINT FK_brain_Hal_Repo REFERENCES core.Repositorio(IdRepositorio),
    ComponenteArchivoLinea  NVARCHAR(300)     NOT NULL,
    Severidad               VARCHAR(20)       NOT NULL CHECK (Severidad IN ('CRITICA','ALTA','MEDIA','BAJA')),
    Categoria               VARCHAR(30)       NOT NULL CHECK (Categoria IN ('SEGURIDAD','CONCURRENCIA','BD_ROLLBACK','ARQUITECTURA','FUNCIONAL','DEVOPS','GOBIERNO_QA')),
    DescripcionTecnica      NVARCHAR(MAX)     NOT NULL,
    Estado                  VARCHAR(20)       NOT NULL CONSTRAINT DF_brain_Hal_Est DEFAULT ('ABIERTO') CHECK (Estado IN ('ABIERTO','MITIGADO','RESUELTO','ACEPTADO')),
    CommitDeteccion         VARCHAR(40)       NULL,
    FechaDeteccionUtc       DATETIME2(0)      NOT NULL CONSTRAINT DF_brain_Hal_Fecha DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT UQ_brain_Hallazgo_Proyecto_Codigo UNIQUE (IdProyecto, CodigoHallazgo)
);
GO

-- ============================================================================
-- 6. ESQUEMA [qa]: SUITES, CASOS DE PRUEBA Y CHECKLISTS OPERATIVOS
-- ============================================================================
IF OBJECT_ID(N'qa.SuitePrueba', N'U') IS NULL
CREATE TABLE qa.SuitePrueba (
    IdSuite                 INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_qa_Suite PRIMARY KEY,
    IdProyecto              INT               NOT NULL CONSTRAINT FK_qa_Suite_Proyecto REFERENCES core.Proyecto(IdProyecto),
    NombreSuite             NVARCHAR(150)     NOT NULL,
    RamaCodigoBase          NVARCHAR(120)     NOT NULL,
    VersionSuite            VARCHAR(20)       NOT NULL CONSTRAINT DF_qa_Suite_Ver DEFAULT ('1.0'),
    CasosOriginales         INT               NOT NULL CONSTRAINT DF_qa_Suite_Orig DEFAULT (0),
    DuplicadosEliminados    INT               NOT NULL CONSTRAINT DF_qa_Suite_Dup DEFAULT (0),
    CasosBaseSaneados       INT               NOT NULL CONSTRAINT DF_qa_Suite_Base DEFAULT (0),
    CasosNuevos             INT               NOT NULL CONSTRAINT DF_qa_Suite_Nuevos DEFAULT (0),
    TotalCasos              AS (CasosBaseSaneados + CasosNuevos) PERSISTED,
    CasosAutomatizables     INT               NOT NULL CONSTRAINT DF_qa_Suite_Auto DEFAULT (0),
    EscenariosCarga         INT               NOT NULL CONSTRAINT DF_qa_Suite_Carga DEFAULT (0),
    HorasDiseno             DECIMAL(8,2)      NOT NULL CONSTRAINT DF_qa_Suite_HDis DEFAULT (0),
    HorasEjecucion          DECIMAL(8,2)      NOT NULL CONSTRAINT DF_qa_Suite_HEje DEFAULT (0),
    HorasAutoFuncional      DECIMAL(8,2)      NOT NULL CONSTRAINT DF_qa_Suite_HAuto DEFAULT (0),
    HorasAutoCarga          DECIMAL(8,2)      NOT NULL CONSTRAINT DF_qa_Suite_HCarga DEFAULT (0),
    HorasTotalCombinado     AS (HorasDiseno + HorasEjecucion + HorasAutoFuncional + HorasAutoCarga) PERSISTED,
    ArchivoExcelExportado   NVARCHAR(260)     NULL,
    EsVigente               BIT               NOT NULL CONSTRAINT DF_qa_Suite_Vigente DEFAULT (1),
    CreadoPor               INT               NULL CONSTRAINT FK_qa_Suite_Usuario REFERENCES sec.Usuario(IdUsuario),
    FechaGeneracionUtc      DATETIME2(0)      NOT NULL CONSTRAINT DF_qa_Suite_Fecha DEFAULT (SYSUTCDATETIME())
);
GO

IF OBJECT_ID(N'qa.CasoPrueba', N'U') IS NULL
CREATE TABLE qa.CasoPrueba (
    IdCaso                  INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_qa_Caso PRIMARY KEY,
    IdSuite                 INT               NOT NULL CONSTRAINT FK_qa_Caso_Suite REFERENCES qa.SuitePrueba(IdSuite),
    CodigoTC                VARCHAR(40)       NOT NULL, -- Ej: TC-SEC-BAC-001
    Escenario               NVARCHAR(250)     NOT NULL,
    NombreCaso              NVARCHAR(300)     NOT NULL,
    TipoCaso                VARCHAR(30)       NOT NULL, -- Local, Integración, Seguridad, Regresión
    TipoPrueba              VARCHAR(20)       NOT NULL CHECK (TipoPrueba IN ('Positivo(+)','Negativo(-)')),
    Modulo                  NVARCHAR(100)     NOT NULL,
    Criticidad              VARCHAR(10)       NOT NULL CHECK (Criticidad IN ('Alta','Media','Baja')),
    TipoUsuario             NVARCHAR(60)      NOT NULL,
    EstadoCaso              VARCHAR(20)       NOT NULL CONSTRAINT DF_qa_Caso_Est DEFAULT ('Pendiente'),
    Pasos                   NVARCHAR(MAX)     NOT NULL,
    Validaciones            NVARCHAR(MAX)     NOT NULL,
    ResultadoEsperado       NVARCHAR(MAX)     NOT NULL,
    Observaciones           NVARCHAR(MAX)     NULL,
    EsNuevo                 BIT               NOT NULL CONSTRAINT DF_qa_Caso_Nuevo DEFAULT (0),
    EsAutomatizable         BIT               NOT NULL CONSTRAINT DF_qa_Caso_Auto DEFAULT (0),
    HerramientaAuto         NVARCHAR(100)     NULL,     -- Playwright, SoapUI, Postman/Newman, SQL, JMeter/K6
    EsCarga                 BIT               NOT NULL CONSTRAINT DF_qa_Caso_Carga DEFAULT (0),
    EsBrechaEvolutiva       BIT               NOT NULL CONSTRAINT DF_qa_Caso_Brecha DEFAULT (0),
    IdHallazgoAsociado      INT               NULL CONSTRAINT FK_qa_Caso_Hallazgo REFERENCES brain.HallazgoTecnico(IdHallazgo),
    CONSTRAINT UQ_qa_Caso_Suite_Codigo UNIQUE (IdSuite, CodigoTC)
);
IF COL_LENGTH('qa.CasoPrueba', 'HerramientaAuto') < 200
    ALTER TABLE qa.CasoPrueba ALTER COLUMN HerramientaAuto NVARCHAR(100) NULL;
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = 'IX_qa_Caso_Suite_Tipo' AND object_id = OBJECT_ID('qa.CasoPrueba'))
    CREATE INDEX IX_qa_Caso_Suite_Tipo ON qa.CasoPrueba(IdSuite, TipoPrueba, Criticidad);
GO

IF OBJECT_ID(N'qa.ChecklistOperativo', N'U') IS NULL
CREATE TABLE qa.ChecklistOperativo (
    IdChecklist             INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_qa_Checklist PRIMARY KEY,
    IdSuite                 INT               NOT NULL CONSTRAINT FK_qa_Chk_Suite REFERENCES qa.SuitePrueba(IdSuite),
    FaseTemporal            VARCHAR(25)       NOT NULL CHECK (FaseTemporal IN ('PRE_EJECUCION','DURANTE_EJECUCION','POST_EJECUCION')),
    OrdenItem               INT               NOT NULL CONSTRAINT DF_qa_Chk_Orden DEFAULT (1),
    ItemControl             NVARCHAR(200)     NOT NULL,
    Estado                  VARCHAR(20)       NOT NULL CONSTRAINT DF_qa_Chk_Est DEFAULT ('Pendiente') CHECK (Estado IN ('Pendiente','Completado','Bloqueado','N/A')),
    CriterioVerificacion    NVARCHAR(MAX)     NOT NULL,
    ActualizadoPor          INT               NULL CONSTRAINT FK_qa_Chk_Usuario REFERENCES sec.Usuario(IdUsuario),
    FechaActualizacionUtc   DATETIME2(0)      NOT NULL CONSTRAINT DF_qa_Chk_Fecha DEFAULT (SYSUTCDATETIME())
);
GO

-- ============================================================================
-- 7. ESQUEMA [ops]: TROUBLESHOOTING MESA DE AYUDA (RCA)
-- ============================================================================
IF OBJECT_ID(N'ops.IncidenteRCA', N'U') IS NULL
CREATE TABLE ops.IncidenteRCA (
    IdIncidente             INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_ops_Incidente PRIMARY KEY,
    IdProyecto              INT               NOT NULL CONSTRAINT FK_ops_Inc_Proyecto REFERENCES core.Proyecto(IdProyecto),
    NumeroTicket            VARCHAR(40)       NOT NULL,
    ComponenteAfectado      NVARCHAR(150)     NOT NULL,
    FechaIncidente          DATETIME2(0)      NULL,
    ResumenEjecutivo        NVARCHAR(1000)    NOT NULL,
    LineaTiempoJson         NVARCHAR(MAX)     NULL,
    CausasRaizMarkdown      NVARCHAR(MAX)     NOT NULL,
    MitigacionInmediata     NVARCHAR(MAX)     NULL,
    HotfixDefinitivo        NVARCHAR(MAX)     NULL,
    RutaEvidencias          NVARCHAR(400)     NULL,
    Estado                  VARCHAR(20)       NOT NULL CONSTRAINT DF_ops_Inc_Est DEFAULT ('DIAGNOSTICADO') CHECK (Estado IN ('ABIERTO','DIAGNOSTICADO','MITIGADO','CERRADO')),
    AnalizadoPor            INT               NULL CONSTRAINT FK_ops_Inc_Usuario REFERENCES sec.Usuario(IdUsuario),
    FechaRegistroUtc        DATETIME2(0)      NOT NULL CONSTRAINT DF_ops_Inc_Fecha DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT UQ_ops_Incidente_Ticket UNIQUE (IdProyecto, NumeroTicket)
);
GO

IF OBJECT_ID(N'ops.IncidenteHallazgo', N'U') IS NULL
CREATE TABLE ops.IncidenteHallazgo (
    IdIncidente     INT NOT NULL CONSTRAINT FK_ops_IH_Incidente REFERENCES ops.IncidenteRCA(IdIncidente),
    IdHallazgo      INT NOT NULL CONSTRAINT FK_ops_IH_Hallazgo  REFERENCES brain.HallazgoTecnico(IdHallazgo),
    CONSTRAINT PK_ops_IncidenteHallazgo PRIMARY KEY (IdIncidente, IdHallazgo)
);
GO

-- ============================================================================
-- 8. DATOS SEMILLA (ROLES CORPORATIVOS Y USUARIO SISTEMA)
-- ============================================================================
MERGE sec.Rol AS tgt
USING (VALUES
    ('ADMIN',         N'Administrador Plataforma', N'Gobierno total de proyectos, prompts maestros y RBAC'),
    ('QA_SENIOR',     N'QA Senior / Arquitecto QA',N'Aprueba suites, prompts QA, directivas y estimaciones'),
    ('QA_ANALYST',    N'Analista QA',              N'Ejecuta casos, actualiza checklists y registra aprendizajes'),
    ('DEV',           N'Desarrollador',            N'Consulta hallazgos, actualiza directivas y corrige hotfixes'),
    ('MESA_AYUDA',    N'Ingeniero Mesa de Ayuda',  N'Registra RCAs, consulta configuraciones y aprendizajes'),
    ('AGENT_SERVICE', N'Agente IA (MCP Service)',  N'Identidad de servicio auditada para lectura/escritura vía MCP')
) AS src (CodigoRol, NombreRol, Descripcion)
ON tgt.CodigoRol = src.CodigoRol
WHEN NOT MATCHED THEN
    INSERT (CodigoRol, NombreRol, Descripcion) VALUES (src.CodigoRol, src.NombreRol, src.Descripcion);
GO

IF NOT EXISTS (SELECT 1 FROM sec.Usuario WHERE LoginCorporativo = N'SYSTEM\MIGRATION')
BEGIN
    INSERT INTO sec.Usuario (LoginCorporativo, NombreCompleto, AuthProvider)
    VALUES (N'SYSTEM\MIGRATION', N'Proceso de Migración Inicial', 'SYSTEM');
END
GO
