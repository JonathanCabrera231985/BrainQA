/* ============================================================================
   SIPE_AGENT_BRAIN — Migración 06: Recuperación Segura de Usuario y Contraseña
   Propósito : Agrega sec.TokenRecuperacion (hashes SHA-256 de tokens de 256 bits,
               un solo uso, expiración 15 min) y sec.SolicitudRecuperacion para
               aprobación controlada por Administrador o despacho SMTP seguro.
   ============================================================================ */

USE [SIPE_AGENT_BRAIN];
GO

SET NOCOUNT ON;
SET XACT_ABORT ON;

IF OBJECT_ID(N'sec.TokenRecuperacion', N'U') IS NULL
CREATE TABLE sec.TokenRecuperacion (
    TokenHash           CHAR(64)       NOT NULL CONSTRAINT PK_sec_TokenRecuperacion PRIMARY KEY,
    IdUsuario           INT            NOT NULL CONSTRAINT FK_sec_TokenRec_Usuario REFERENCES sec.Usuario(IdUsuario),
    CreadoPor           INT            NULL     CONSTRAINT FK_sec_TokenRec_Creador REFERENCES sec.Usuario(IdUsuario),
    IpSolicitante       NVARCHAR(64)   NULL,
    FechaCreacionUtc    DATETIME2(0)   NOT NULL CONSTRAINT DF_sec_TokenRec_Creacion DEFAULT (SYSUTCDATETIME()),
    FechaExpiracionUtc  DATETIME2(0)   NOT NULL,
    Usado               BIT            NOT NULL CONSTRAINT DF_sec_TokenRec_Usado DEFAULT (0),
    FechaUsoUtc         DATETIME2(0)   NULL
);
GO

IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = 'IX_sec_TokenRec_Usuario' AND object_id = OBJECT_ID('sec.TokenRecuperacion'))
    CREATE INDEX IX_sec_TokenRec_Usuario ON sec.TokenRecuperacion(IdUsuario, Usado, FechaExpiracionUtc);
GO

IF OBJECT_ID(N'sec.SolicitudRecuperacion', N'U') IS NULL
CREATE TABLE sec.SolicitudRecuperacion (
    IdSolicitud         INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_sec_SolicitudRecuperacion PRIMARY KEY,
    IdUsuario           INT               NOT NULL CONSTRAINT FK_sec_SolRec_Usuario REFERENCES sec.Usuario(IdUsuario),
    TipoSolicitud       VARCHAR(20)       NOT NULL CONSTRAINT CK_sec_SolRec_Tipo CHECK (TipoSolicitud IN ('PASSWORD','USERNAME')),
    IpSolicitante       NVARCHAR(64)      NULL,
    Estado              VARCHAR(20)       NOT NULL CONSTRAINT DF_sec_SolRec_Estado DEFAULT ('PENDIENTE') CHECK (Estado IN ('PENDIENTE','ATENDIDA','RECHAZADA','EXPIRADA')),
    FechaSolicitudUtc   DATETIME2(0)      NOT NULL CONSTRAINT DF_sec_SolRec_Fecha DEFAULT (SYSUTCDATETIME()),
    AtendidoPor         INT               NULL     CONSTRAINT FK_sec_SolRec_Admin REFERENCES sec.Usuario(IdUsuario),
    FechaAtencionUtc    DATETIME2(0)      NULL
);
GO

IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = 'IX_sec_SolRec_Estado' AND object_id = OBJECT_ID('sec.SolicitudRecuperacion'))
    CREATE INDEX IX_sec_SolRec_Estado ON sec.SolicitudRecuperacion(Estado, FechaSolicitudUtc DESC);
GO

PRINT N'OK: Migración 06 (Recuperación Segura de Usuario y Contraseña) aplicada correctamente.';
GO
