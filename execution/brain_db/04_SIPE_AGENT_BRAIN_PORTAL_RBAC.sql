/* ============================================================================
   SIPE_AGENT_BRAIN — Migración 04: Autenticación Portal Web & RBAC (ADMIN / VIEWER)
   Propósito : Habilita inicio de sesión en el Portal Web con contraseñas cifradas
               (PBKDF2-SHA256), sesiones revocables (sec.SesionPortal), rol VIEWER
               (solo lectura) y rol ADMIN con permiso de gestión de usuarios y
               eliminación controlada de proyectos.
   ============================================================================ */

USE [SIPE_AGENT_BRAIN];
GO

SET NOCOUNT ON;
SET XACT_ABORT ON;

-- 1. Asegurar rol VIEWER (Rol de Vista / Solo Lectura) en sec.Rol
MERGE sec.Rol AS tgt
USING (VALUES
    ('ADMIN',  N'Administrador Plataforma', N'Gobierno total del portal, gestión de usuarios/accesos y eliminación de proyectos'),
    ('VIEWER', N'Rol de Vista (Solo Lectura)', N'Acceso de consulta al portal, proyectos, matriz QA, hallazgos y Wiki sin permisos de eliminación ni administración')
) AS src (CodigoRol, NombreRol, Descripcion)
ON tgt.CodigoRol = src.CodigoRol
WHEN MATCHED THEN
    UPDATE SET NombreRol = src.NombreRol, Descripcion = src.Descripcion, Activo = 1
WHEN NOT MATCHED THEN
    INSERT (CodigoRol, NombreRol, Descripcion, Activo) VALUES (src.CodigoRol, src.NombreRol, src.Descripcion, 1);
GO

-- 2. Agregar columnas de credenciales locales seguras (PBKDF2) a sec.Usuario
IF COL_LENGTH('sec.Usuario', 'PasswordHash') IS NULL
    ALTER TABLE sec.Usuario ADD PasswordHash NVARCHAR(256) NULL;
GO

IF COL_LENGTH('sec.Usuario', 'DebeCambiarClave') IS NULL
    ALTER TABLE sec.Usuario ADD DebeCambiarClave BIT NOT NULL CONSTRAINT DF_sec_Usuario_DebeCambiarClave DEFAULT (0);
GO

-- 3. Tabla de sesiones del Portal Web (almacena únicamente SHA-256 del token)
IF OBJECT_ID(N'sec.SesionPortal', N'U') IS NULL
CREATE TABLE sec.SesionPortal (
    TokenHash           CHAR(64)       NOT NULL CONSTRAINT PK_sec_SesionPortal PRIMARY KEY,
    IdUsuario           INT            NOT NULL CONSTRAINT FK_sec_SesionPortal_Usuario REFERENCES sec.Usuario(IdUsuario),
    FechaCreacionUtc    DATETIME2(0)   NOT NULL CONSTRAINT DF_sec_SesionPortal_Creacion DEFAULT (SYSUTCDATETIME()),
    FechaExpiracionUtc  DATETIME2(0)   NOT NULL,
    Revocada            BIT            NOT NULL CONSTRAINT DF_sec_SesionPortal_Revocada DEFAULT (0)
);
GO

IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = 'IX_sec_SesionPortal_Usuario' AND object_id = OBJECT_ID('sec.SesionPortal'))
    CREATE INDEX IX_sec_SesionPortal_Usuario ON sec.SesionPortal(IdUsuario, Revocada, FechaExpiracionUtc);
GO

-- 4. Asegurar usuario Administrador inicial DOMSIPECOM\jcabrera con rol global ADMIN
DECLARE @IdAdmin INT;
SELECT @IdAdmin = IdUsuario FROM sec.Usuario WHERE LoginCorporativo = N'DOMSIPECOM\jcabrera';
IF @IdAdmin IS NULL
BEGIN
    INSERT INTO sec.Usuario (LoginCorporativo, NombreCompleto, Correo, AuthProvider, Activo)
    VALUES (N'DOMSIPECOM\jcabrera', N'Jonathan Cabrera', N'jcabrera@sipecom.com', 'ACTIVE_DIRECTORY', 1);
    SET @IdAdmin = SCOPE_IDENTITY();
END

DECLARE @IdRolAdmin INT = (SELECT IdRol FROM sec.Rol WHERE CodigoRol = 'ADMIN');
IF NOT EXISTS (
    SELECT 1 FROM sec.UsuarioProyectoRol
    WHERE IdUsuario = @IdAdmin AND IdRol = @IdRolAdmin AND IdProyecto IS NULL
)
BEGIN
    INSERT INTO sec.UsuarioProyectoRol (IdUsuario, IdRol, IdProyecto, Activo)
    VALUES (@IdAdmin, @IdRolAdmin, NULL, 1);
END
ELSE
BEGIN
    UPDATE sec.UsuarioProyectoRol
    SET Activo = 1
    WHERE IdUsuario = @IdAdmin AND IdRol = @IdRolAdmin AND IdProyecto IS NULL;
END
GO

PRINT N'OK: Migración 04 (Portal RBAC & Sesiones) aplicada correctamente.';
GO
