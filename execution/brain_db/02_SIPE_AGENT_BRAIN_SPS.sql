/* ============================================================================
   SIPE_AGENT_BRAIN — Stored Procedures Core para Servidor MCP y API REST
   Versión   : 1.0.0 (2026-12-08)
   ============================================================================ */

USE [SIPE_AGENT_BRAIN];
GO

-- ============================================================================
-- 1. prompt.usp_ObtenerPromptVigente
--    Retorna el prompt maestro vigente + bloques de dominio ordenados para
--    ensamblar el prompt unificado en cualquier proyecto nuevo.
-- ============================================================================
CREATE OR ALTER PROCEDURE prompt.usp_ObtenerPromptVigente
    @CodigoPrompt   VARCHAR(60),
    @DominioNegocio VARCHAR(40) = NULL
AS
BEGIN
    SET NOCOUNT ON;

    -- ResultSet 1: Prompt base vigente
    SELECT
        m.IdPrompt,
        m.CodigoPrompt,
        m.Nombre,
        m.Categoria,
        m.Alcance,
        v.NumeroVersion,
        v.Sha256Hash,
        v.ContenidoMarkdown,
        v.FechaCreacionUtc
    FROM prompt.PromptMaestro m
    INNER JOIN prompt.PromptVersion v ON v.IdPrompt = m.IdPrompt AND v.EsVigente = 1
    WHERE m.CodigoPrompt = @CodigoPrompt
      AND m.Activo = 1;

    -- ResultSet 2: Bloques modulares del dominio solicitado (o todos si @DominioNegocio IS NULL)
    SELECT
        b.IdBloque,
        b.DominioNegocio,
        b.TituloBloque,
        b.OrdenEnsamblaje,
        b.ContenidoMarkdown
    FROM prompt.PromptMaestro m
    INNER JOIN prompt.PromptBloqueDominio b ON b.IdPrompt = m.IdPrompt AND b.Activo = 1
    WHERE m.CodigoPrompt = @CodigoPrompt
      AND (@DominioNegocio IS NULL OR b.DominioNegocio = @DominioNegocio)
    ORDER BY b.OrdenEnsamblaje, b.IdBloque;
END
GO

-- ============================================================================
-- 2. brain.usp_ObtenerContextoProyecto
--    Punto de entrada único para el Tool MCP `get_project_brain(codigoProyecto)`.
--    Devuelve en 5 ResultSets el Brain completo del proyecto + aprendizajes globales.
-- ============================================================================
CREATE OR ALTER PROCEDURE brain.usp_ObtenerContextoProyecto
    @CodigoProyecto VARCHAR(50),
    @MaxAprendizajes INT = 25
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @IdProyecto INT;
    SELECT @IdProyecto = IdProyecto FROM core.Proyecto WHERE CodigoProyecto = @CodigoProyecto;

    IF @IdProyecto IS NULL
    BEGIN
        RAISERROR(N'Proyecto no encontrado en SIPE_AGENT_BRAIN: %s', 16, 1, @CodigoProyecto);
        RETURN;
    END

    -- ResultSet 1: Ficha del proyecto y cliente
    SELECT
        p.IdProyecto, c.CodigoCliente, c.NombreCliente, p.CodigoProyecto,
        p.NombreAplicacion, p.DominioNegocio, p.ServidorAzureDevOps,
        p.ProyectoAzureDevOps, p.RamaProductivaConfirmada, p.Estado
    FROM core.Proyecto p
    INNER JOIN core.Cliente c ON c.IdCliente = p.IdCliente
    WHERE p.IdProyecto = @IdProyecto;

    -- ResultSet 2: Repositorios registrados
    SELECT
        IdRepositorio, NombreRepo, TipoCapa, RamaActiva, UltimoCommitHash,
        FechaUltimoCommit, TotalArchivos, EsFuenteDeVerdad, RamasNoFusionadasJson
    FROM core.Repositorio
    WHERE IdProyecto = @IdProyecto
    ORDER BY TipoCapa, NombreRepo;

    -- ResultSet 3: Directivas vigentes
    SELECT
        IdDirectiva, CodigoDirectiva, Titulo, TipoDirectiva, RamaAnalizada,
        CommitBase, Version, Sha256Hash, ContenidoMarkdown, FechaActualizacionUtc
    FROM brain.Directiva
    WHERE IdProyecto = @IdProyecto AND EsVigente = 1
    ORDER BY TipoDirectiva, CodigoDirectiva;

    -- ResultSet 4: Aprendizajes activos (del proyecto + globales)
    SELECT TOP (@MaxAprendizajes)
        IdAprendizaje,
        CASE WHEN IdProyecto IS NULL THEN 'GLOBAL' ELSE @CodigoProyecto END AS Alcance,
        FechaRegistro, TemaCorto, Descripcion, PorQueImporta, Categoria
    FROM brain.Aprendizaje
    WHERE Estado = 'ACTIVO'
      AND (IdProyecto = @IdProyecto OR IdProyecto IS NULL)
    ORDER BY FechaRegistro DESC, IdAprendizaje DESC;

    -- ResultSet 5: Hallazgos técnicos abiertos o mitigados
    SELECT
        IdHallazgo, CodigoHallazgo, ComponenteArchivoLinea,
        Severidad, Categoria, Estado, DescripcionTecnica
    FROM brain.HallazgoTecnico
    WHERE IdProyecto = @IdProyecto
      AND Estado IN ('ABIERTO','MITIGADO')
    ORDER BY CASE Severidad WHEN 'CRITICA' THEN 1 WHEN 'ALTA' THEN 2 WHEN 'MEDIA' THEN 3 ELSE 4 END, CodigoHallazgo;
END
GO

-- ============================================================================
-- 3. brain.usp_RegistrarAprendizaje
--    Inserta o actualiza un aprendizaje de forma idempotente (por Sha256Hash)
--    con registro automático en sec.AuditoriaEvento.
-- ============================================================================
CREATE OR ALTER PROCEDURE brain.usp_RegistrarAprendizaje
    @CodigoProyecto     VARCHAR(50)    = NULL, -- NULL = aprendizaje global/transversal
    @FechaRegistro      DATE,
    @TemaCorto          NVARCHAR(200),
    @Descripcion        NVARCHAR(MAX),
    @PorQueImporta      NVARCHAR(1000),
    @Categoria          VARCHAR(30)    = 'ARQUITECTURA',
    @LoginCorporativo   NVARCHAR(150)  = N'SYSTEM\MIGRATION',
    @Origen             VARCHAR(20)    = 'MCP'
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @IdProyecto INT = NULL;
    DECLARE @IdUsuario  INT = NULL;
    DECLARE @Hash       CHAR(64);
    DECLARE @IdApr      INT;

    IF @CodigoProyecto IS NOT NULL
        SELECT @IdProyecto = IdProyecto FROM core.Proyecto WHERE CodigoProyecto = @CodigoProyecto;

    SELECT @IdUsuario = IdUsuario FROM sec.Usuario WHERE LoginCorporativo = @LoginCorporativo;

    SET @Hash = LOWER(CONVERT(CHAR(64), HASHBYTES('SHA2_256',
        CONCAT(ISNULL(@CodigoProyecto, 'GLOBAL'), '|', CONVERT(CHAR(10), @FechaRegistro, 23), '|', @TemaCorto)), 2));

    BEGIN TRAN;

    IF EXISTS (SELECT 1 FROM brain.Aprendizaje WHERE Sha256Hash = @Hash)
    BEGIN
        UPDATE brain.Aprendizaje
        SET Descripcion   = @Descripcion,
            PorQueImporta = @PorQueImporta,
            Categoria     = @Categoria,
            Estado        = 'ACTIVO'
        WHERE Sha256Hash = @Hash;

        SELECT @IdApr = IdAprendizaje FROM brain.Aprendizaje WHERE Sha256Hash = @Hash;

        INSERT INTO sec.AuditoriaEvento (IdUsuario, IdProyecto, Origen, Entidad, IdEntidad, Accion, Resumen)
        VALUES (@IdUsuario, @IdProyecto, @Origen, 'brain.Aprendizaje', CAST(@IdApr AS VARCHAR(80)), 'UPDATE', @TemaCorto);
    END
    ELSE
    BEGIN
        INSERT INTO brain.Aprendizaje (
            IdProyecto, FechaRegistro, TemaCorto, Descripcion, PorQueImporta,
            Categoria, Sha256Hash, Origen, CreadoPor
        )
        VALUES (
            @IdProyecto, @FechaRegistro, @TemaCorto, @Descripcion, @PorQueImporta,
            @Categoria, @Hash, @Origen, @IdUsuario
        );

        SET @IdApr = SCOPE_IDENTITY();

        INSERT INTO sec.AuditoriaEvento (IdUsuario, IdProyecto, Origen, Entidad, IdEntidad, Accion, Resumen)
        VALUES (@IdUsuario, @IdProyecto, @Origen, 'brain.Aprendizaje', CAST(@IdApr AS VARCHAR(80)), 'INSERT', @TemaCorto);
    END

    COMMIT TRAN;

    SELECT @IdApr AS IdAprendizaje, @Hash AS Sha256Hash;
END
GO

-- ============================================================================
-- 4. qa.usp_ObtenerResumenSuite
--    Devuelve las métricas exactas de 'Resumen y Estimación QA' desde la BD.
-- ============================================================================
CREATE OR ALTER PROCEDURE qa.usp_ObtenerResumenSuite
    @IdSuite INT
AS
BEGIN
    SET NOCOUNT ON;

    SELECT
        s.IdSuite, p.CodigoProyecto, s.NombreSuite, s.RamaCodigoBase, s.VersionSuite,
        s.CasosOriginales, s.DuplicadosEliminados, s.CasosBaseSaneados, s.CasosNuevos,
        s.TotalCasos, s.CasosAutomatizables, s.EscenariosCarga,
        s.HorasDiseno, s.HorasEjecucion, s.HorasAutoFuncional, s.HorasAutoCarga,
        s.HorasTotalCombinado, s.FechaGeneracionUtc
    FROM qa.SuitePrueba s
    INNER JOIN core.Proyecto p ON p.IdProyecto = s.IdProyecto
    WHERE s.IdSuite = @IdSuite;

    SELECT FaseTemporal, OrdenItem, ItemControl, Estado, CriterioVerificacion
    FROM qa.ChecklistOperativo
    WHERE IdSuite = @IdSuite
    ORDER BY CASE FaseTemporal WHEN 'PRE_EJECUCION' THEN 1 WHEN 'DURANTE_EJECUCION' THEN 2 ELSE 3 END, OrdenItem;
END
GO
