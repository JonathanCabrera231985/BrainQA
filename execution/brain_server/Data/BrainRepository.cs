using System.Data;
using Microsoft.Data.SqlClient;

namespace SipeAgentBrain.Server.Data;

public sealed class BrainRepository
{
    private readonly string _connectionString;

    public BrainRepository(string connectionString)
    {
        _connectionString = connectionString;
    }

    private async Task<SqlConnection> OpenAsync(CancellationToken ct)
    {
        var conn = new SqlConnection(_connectionString);
        await conn.OpenAsync(ct);
        return conn;
    }

    private static async Task<List<Dictionary<string, object?>>> ReadAllRowsAsync(SqlDataReader reader, CancellationToken ct)
    {
        var list = new List<Dictionary<string, object?>>();
        while (await reader.ReadAsync(ct))
        {
            var row = new Dictionary<string, object?>(StringComparer.OrdinalIgnoreCase);
            for (int i = 0; i < reader.FieldCount; i++)
            {
                row[reader.GetName(i)] = reader.IsDBNull(i) ? null : reader.GetValue(i);
            }
            list.Add(row);
        }
        return list;
    }

    public async Task<Dictionary<string, object?>> GetHealthAsync(CancellationToken ct = default)
    {
        await using var conn = await OpenAsync(ct);
        await using var cmd = conn.CreateCommand();
        cmd.CommandText = @"
SELECT
    @@SERVERNAME AS Servidor,
    DB_NAME() AS BaseDatos,
    (SELECT COUNT(*) FROM core.Proyecto) AS Proyectos,
    (SELECT COUNT(*) FROM core.Repositorio) AS Repositorios,
    (SELECT COUNT(*) FROM prompt.PromptVersion WHERE EsVigente = 1) AS PromptsVigentes,
    (SELECT COUNT(*) FROM brain.Directiva WHERE EsVigente = 1) AS Directivas,
    (SELECT COUNT(*) FROM brain.Aprendizaje WHERE Estado = 'ACTIVO') AS Aprendizajes,
    (SELECT COUNT(*) FROM qa.CasoPrueba) AS CasosQA;";
        await using var rdr = await cmd.ExecuteReaderAsync(ct);
        var rows = await ReadAllRowsAsync(rdr, ct);
        return rows.FirstOrDefault() ?? new Dictionary<string, object?>();
    }

    public async Task<List<Dictionary<string, object?>>> ListProjectsAsync(CancellationToken ct = default)
    {
        await using var conn = await OpenAsync(ct);
        await using var cmd = conn.CreateCommand();
        cmd.CommandText = @"
SELECT
    p.CodigoProyecto,
    c.NombreCliente,
    p.NombreAplicacion,
    p.DominioNegocio,
    p.RamaProductivaConfirmada,
    p.Estado,
    (SELECT COUNT(*) FROM core.Repositorio r WHERE r.IdProyecto = p.IdProyecto) AS TotalRepos,
    (SELECT COUNT(*) FROM brain.Directiva d WHERE d.IdProyecto = p.IdProyecto AND d.EsVigente = 1) AS TotalDirectivas,
    (SELECT ISNULL(SUM(s.TotalCasos), 0) FROM qa.SuitePrueba s WHERE s.IdProyecto = p.IdProyecto AND s.EsVigente = 1) AS TotalCasosQA
FROM core.Proyecto p
INNER JOIN core.Cliente c ON c.IdCliente = p.IdCliente
ORDER BY p.CodigoProyecto;";
        await using var rdr = await cmd.ExecuteReaderAsync(ct);
        return await ReadAllRowsAsync(rdr, ct);
    }

    public async Task<Dictionary<string, object?>> GetProjectBrainAsync(string codigoProyecto, int maxAprendizajes = 25, CancellationToken ct = default)
    {
        await using var conn = await OpenAsync(ct);
        await using var cmd = new SqlCommand("brain.usp_ObtenerContextoProyecto", conn)
        {
            CommandType = CommandType.StoredProcedure
        };
        cmd.Parameters.AddWithValue("@CodigoProyecto", codigoProyecto);
        cmd.Parameters.AddWithValue("@MaxAprendizajes", maxAprendizajes);

        await using var rdr = await cmd.ExecuteReaderAsync(ct);
        var proyecto = (await ReadAllRowsAsync(rdr, ct)).FirstOrDefault();

        await rdr.NextResultAsync(ct);
        var repositorios = await ReadAllRowsAsync(rdr, ct);

        await rdr.NextResultAsync(ct);
        var directivas = await ReadAllRowsAsync(rdr, ct);

        await rdr.NextResultAsync(ct);
        var aprendizajes = await ReadAllRowsAsync(rdr, ct);

        await rdr.NextResultAsync(ct);
        var hallazgos = await ReadAllRowsAsync(rdr, ct);

        return new Dictionary<string, object?>
        {
            ["proyecto"] = proyecto,
            ["repositorios"] = repositorios,
            ["directivas"] = directivas,
            ["aprendizajes"] = aprendizajes,
            ["hallazgos"] = hallazgos
        };
    }

    public async Task<Dictionary<string, object?>> GetPromptAsync(string codigoPrompt, string? dominioNegocio = null, CancellationToken ct = default)
    {
        await using var conn = await OpenAsync(ct);
        await using var cmd = new SqlCommand("prompt.usp_ObtenerPromptVigente", conn)
        {
            CommandType = CommandType.StoredProcedure
        };
        cmd.Parameters.AddWithValue("@CodigoPrompt", codigoPrompt);
        cmd.Parameters.AddWithValue("@DominioNegocio", (object?)dominioNegocio ?? DBNull.Value);

        await using var rdr = await cmd.ExecuteReaderAsync(ct);
        var prompt = (await ReadAllRowsAsync(rdr, ct)).FirstOrDefault();

        await rdr.NextResultAsync(ct);
        var bloques = await ReadAllRowsAsync(rdr, ct);

        return new Dictionary<string, object?>
        {
            ["prompt"] = prompt,
            ["bloquesDominio"] = bloques
        };
    }

    public async Task<Dictionary<string, object?>> AddLearningAsync(
        string? codigoProyecto,
        DateOnly fechaRegistro,
        string temaCorto,
        string descripcion,
        string porQueImporta,
        string categoria,
        string loginCorporativo,
        string origen,
        CancellationToken ct = default)
    {
        await using var conn = await OpenAsync(ct);
        await using var cmd = new SqlCommand("brain.usp_RegistrarAprendizaje", conn)
        {
            CommandType = CommandType.StoredProcedure
        };
        cmd.Parameters.AddWithValue("@CodigoProyecto", (object?)codigoProyecto ?? DBNull.Value);
        cmd.Parameters.AddWithValue("@FechaRegistro", fechaRegistro.ToDateTime(TimeOnly.MinValue));
        cmd.Parameters.AddWithValue("@TemaCorto", temaCorto);
        cmd.Parameters.AddWithValue("@Descripcion", descripcion);
        cmd.Parameters.AddWithValue("@PorQueImporta", porQueImporta);
        cmd.Parameters.AddWithValue("@Categoria", string.IsNullOrWhiteSpace(categoria) ? "ARQUITECTURA" : categoria);
        cmd.Parameters.AddWithValue("@LoginCorporativo", loginCorporativo);
        cmd.Parameters.AddWithValue("@Origen", origen);

        await using var rdr = await cmd.ExecuteReaderAsync(ct);
        var row = (await ReadAllRowsAsync(rdr, ct)).FirstOrDefault();
        return row ?? new Dictionary<string, object?>();
    }

    public async Task<Dictionary<string, object?>> GetQaSuiteSummaryAsync(string codigoProyecto, CancellationToken ct = default)
    {
        await using var conn = await OpenAsync(ct);
        await using var idCmd = conn.CreateCommand();
        idCmd.CommandText = @"
SELECT TOP 1 s.IdSuite
FROM qa.SuitePrueba s
INNER JOIN core.Proyecto p ON p.IdProyecto = s.IdProyecto
WHERE p.CodigoProyecto = @CodigoProyecto AND s.EsVigente = 1
ORDER BY s.IdSuite DESC;";
        idCmd.Parameters.AddWithValue("@CodigoProyecto", codigoProyecto);
        var idObj = await idCmd.ExecuteScalarAsync(ct);
        if (idObj is null || idObj == DBNull.Value)
        {
            return new Dictionary<string, object?> { ["suite"] = null, ["checklists"] = Array.Empty<object>() };
        }

        await using var cmd = new SqlCommand("qa.usp_ObtenerResumenSuite", conn)
        {
            CommandType = CommandType.StoredProcedure
        };
        cmd.Parameters.AddWithValue("@IdSuite", Convert.ToInt32(idObj));

        await using var rdr = await cmd.ExecuteReaderAsync(ct);
        var suite = (await ReadAllRowsAsync(rdr, ct)).FirstOrDefault();

        await rdr.NextResultAsync(ct);
        var checklists = await ReadAllRowsAsync(rdr, ct);

        return new Dictionary<string, object?>
        {
            ["suite"] = suite,
            ["checklists"] = checklists
        };
    }

    public async Task<List<Dictionary<string, object?>>> SearchQaCasesAsync(
        string codigoProyecto,
        string? texto = null,
        string? tipoPrueba = null,
        string? criticidad = null,
        int top = 50,
        CancellationToken ct = default)
    {
        await using var conn = await OpenAsync(ct);
        await using var cmd = conn.CreateCommand();
        cmd.CommandText = @"
SELECT TOP (@Top)
    c.CodigoTC, c.Escenario, c.NombreCaso, c.TipoCaso, c.TipoPrueba,
    c.Modulo, c.Criticidad, c.EstadoCaso, c.EsNuevo, c.EsAutomatizable,
    c.HerramientaAuto, c.EsCarga, c.Observaciones
FROM qa.CasoPrueba c
INNER JOIN qa.SuitePrueba s ON s.IdSuite = c.IdSuite AND s.EsVigente = 1
INNER JOIN core.Proyecto p ON p.IdProyecto = s.IdProyecto
WHERE p.CodigoProyecto = @CodigoProyecto
  AND (@TipoPrueba IS NULL OR c.TipoPrueba = @TipoPrueba)
  AND (@Criticidad IS NULL OR c.Criticidad = @Criticidad)
  AND (@Texto IS NULL OR c.Escenario LIKE @Like ESCAPE '\' OR c.NombreCaso LIKE @Like ESCAPE '\' OR c.Modulo LIKE @Like ESCAPE '\' OR c.Observaciones LIKE @Like ESCAPE '\')
ORDER BY c.IdCaso;";
        cmd.Parameters.AddWithValue("@Top", Math.Clamp(top, 1, 200));
        cmd.Parameters.AddWithValue("@CodigoProyecto", codigoProyecto);
        cmd.Parameters.AddWithValue("@TipoPrueba", (object?)tipoPrueba ?? DBNull.Value);
        cmd.Parameters.AddWithValue("@Criticidad", (object?)criticidad ?? DBNull.Value);
        cmd.Parameters.AddWithValue("@Texto", (object?)texto ?? DBNull.Value);
        var escapedLike = string.IsNullOrWhiteSpace(texto)
            ? null
            : "%" + texto.Replace("\\", "\\\\").Replace("%", "\\%").Replace("_", "\\_").Replace("[", "\\[") + "%";
        cmd.Parameters.AddWithValue("@Like", (object?)escapedLike ?? DBNull.Value);

        await using var rdr = await cmd.ExecuteReaderAsync(ct);
        return await ReadAllRowsAsync(rdr, ct);
    }

    public async Task<Dictionary<string, object?>> LogRcaIncidentAsync(
        string codigoProyecto,
        string numeroTicket,
        string componenteAfectado,
        string resumenEjecutivo,
        string causasRaizMarkdown,
        string? mitigacionInmediata,
        string? hotfixDefinitivo,
        string loginCorporativo,
        CancellationToken ct = default)
    {
        await using var conn = await OpenAsync(ct);
        await using var cmd = conn.CreateCommand();
        cmd.CommandText = @"
DECLARE @IdProyecto INT = (SELECT IdProyecto FROM core.Proyecto WHERE CodigoProyecto = @CodigoProyecto);
IF @IdProyecto IS NULL THROW 50001, 'Proyecto no encontrado', 1;
DECLARE @IdUsuario INT = (SELECT IdUsuario FROM sec.Usuario WHERE LoginCorporativo = @Login);

IF EXISTS (SELECT 1 FROM ops.IncidenteRCA WHERE IdProyecto = @IdProyecto AND NumeroTicket = @Ticket)
BEGIN
    UPDATE ops.IncidenteRCA
    SET ComponenteAfectado = @Componente,
        ResumenEjecutivo   = @Resumen,
        CausasRaizMarkdown = @Causas,
        MitigacionInmediata = @Mitigacion,
        HotfixDefinitivo    = @Hotfix
    WHERE IdProyecto = @IdProyecto AND NumeroTicket = @Ticket;
END
ELSE
BEGIN
    INSERT INTO ops.IncidenteRCA (IdProyecto, NumeroTicket, ComponenteAfectado, ResumenEjecutivo, CausasRaizMarkdown, MitigacionInmediata, HotfixDefinitivo, AnalizadoPor)
    VALUES (@IdProyecto, @Ticket, @Componente, @Resumen, @Causas, @Mitigacion, @Hotfix, @IdUsuario);
END

DECLARE @IdInc INT = (SELECT IdIncidente FROM ops.IncidenteRCA WHERE IdProyecto = @IdProyecto AND NumeroTicket = @Ticket);
INSERT INTO sec.AuditoriaEvento (IdUsuario, IdProyecto, Origen, Entidad, IdEntidad, Accion, Resumen)
VALUES (@IdUsuario, @IdProyecto, 'MCP', 'ops.IncidenteRCA', CAST(@IdInc AS VARCHAR(80)), 'SYNC', CONCAT('RCA Ticket ', @Ticket));

SELECT @IdInc AS IdIncidente, @Ticket AS NumeroTicket;";
        cmd.Parameters.AddWithValue("@CodigoProyecto", codigoProyecto);
        cmd.Parameters.AddWithValue("@Ticket", numeroTicket);
        cmd.Parameters.AddWithValue("@Componente", componenteAfectado);
        cmd.Parameters.AddWithValue("@Resumen", resumenEjecutivo);
        cmd.Parameters.AddWithValue("@Causas", causasRaizMarkdown);
        cmd.Parameters.AddWithValue("@Mitigacion", (object?)mitigacionInmediata ?? DBNull.Value);
        cmd.Parameters.AddWithValue("@Hotfix", (object?)hotfixDefinitivo ?? DBNull.Value);
        cmd.Parameters.AddWithValue("@Login", loginCorporativo);

        await using var rdr = await cmd.ExecuteReaderAsync(ct);
        return (await ReadAllRowsAsync(rdr, ct)).FirstOrDefault() ?? new Dictionary<string, object?>();
    }

    public async Task<Dictionary<string, object?>> UpsertProjectAsync(
        string codigoCliente, string nombreCliente, string codigoProyecto, string nombreAplicacion,
        string dominioNegocio, string? servidorAzureDevOps, string? ramaProductiva, string loginCorporativo, CancellationToken ct = default)
    {
        await using var conn = await OpenAsync(ct);
        await using var cmd = conn.CreateCommand();
        cmd.CommandText = @"
DECLARE @IdUsuario INT = (SELECT IdUsuario FROM sec.Usuario WHERE LoginCorporativo = @Login);
IF NOT EXISTS (SELECT 1 FROM core.Cliente WHERE CodigoCliente = @CodCli)
    INSERT INTO core.Cliente (CodigoCliente, NombreCliente) VALUES (@CodCli, @NomCli);
DECLARE @IdCli INT = (SELECT IdCliente FROM core.Cliente WHERE CodigoCliente = @CodCli);

IF EXISTS (SELECT 1 FROM core.Proyecto WHERE CodigoProyecto = @CodProj)
BEGIN
    UPDATE core.Proyecto
    SET NombreAplicacion = @NomApp, DominioNegocio = @Dominio,
        ServidorAzureDevOps = ISNULL(@SrvAz, ServidorAzureDevOps),
        RamaProductivaConfirmada = ISNULL(@Rama, RamaProductivaConfirmada),
        ActualizadoPor = @IdUsuario, FechaActualizacionUtc = SYSUTCDATETIME()
    WHERE CodigoProyecto = @CodProj;
END
ELSE
BEGIN
    INSERT INTO core.Proyecto (IdCliente, CodigoProyecto, NombreAplicacion, DominioNegocio, ServidorAzureDevOps, ProyectoAzureDevOps, RamaProductivaConfirmada, ActualizadoPor)
    VALUES (@IdCli, @CodProj, @NomApp, @Dominio, @SrvAz, @CodProj, ISNULL(@Rama, 'main'), @IdUsuario);
END

DECLARE @IdProj INT = (SELECT IdProyecto FROM core.Proyecto WHERE CodigoProyecto = @CodProj);
INSERT INTO sec.AuditoriaEvento (IdUsuario, IdProyecto, Origen, Entidad, IdEntidad, Accion, Resumen)
VALUES (@IdUsuario, @IdProj, 'MCP', 'core.Proyecto', CAST(@IdProj AS VARCHAR(80)), 'SYNC', @CodProj);
SELECT @IdProj AS IdProyecto, @CodProj AS CodigoProyecto, @Dominio AS DominioNegocio;";
        cmd.Parameters.AddWithValue("@CodCli", codigoCliente);
        cmd.Parameters.AddWithValue("@NomCli", nombreCliente);
        cmd.Parameters.AddWithValue("@CodProj", codigoProyecto);
        cmd.Parameters.AddWithValue("@NomApp", nombreAplicacion);
        cmd.Parameters.AddWithValue("@Dominio", dominioNegocio);
        cmd.Parameters.AddWithValue("@SrvAz", (object?)servidorAzureDevOps ?? DBNull.Value);
        cmd.Parameters.AddWithValue("@Rama", (object?)ramaProductiva ?? DBNull.Value);
        cmd.Parameters.AddWithValue("@Login", loginCorporativo);
        await using var rdr = await cmd.ExecuteReaderAsync(ct);
        return (await ReadAllRowsAsync(rdr, ct)).FirstOrDefault() ?? new Dictionary<string, object?>();
    }

    public async Task<Dictionary<string, object?>> UpsertDirectiveAsync(
        string codigoProyecto, string codigoDirectiva, string titulo, string tipoDirectiva,
        string? ramaAnalizada, string contenidoMarkdown, string loginCorporativo, CancellationToken ct = default)
    {
        await using var conn = await OpenAsync(ct);
        await using var cmd = conn.CreateCommand();
        cmd.CommandText = @"
DECLARE @IdProj INT = (SELECT IdProyecto FROM core.Proyecto WHERE CodigoProyecto = @CodProj);
IF @IdProj IS NULL THROW 50001, 'Proyecto no encontrado', 1;
DECLARE @IdUsuario INT = (SELECT IdUsuario FROM sec.Usuario WHERE LoginCorporativo = @Login);
DECLARE @Hash CHAR(64) = LOWER(CONVERT(CHAR(64), HASHBYTES('SHA2_256', @Contenido), 2));

IF NOT EXISTS (SELECT 1 FROM brain.Directiva WHERE IdProyecto = @IdProj AND CodigoDirectiva = @CodDir AND Sha256Hash = @Hash)
BEGIN
    DECLARE @NextVer INT = ISNULL((SELECT MAX(Version) FROM brain.Directiva WHERE IdProyecto = @IdProj AND CodigoDirectiva = @CodDir), 0) + 1;
    UPDATE brain.Directiva SET EsVigente = 0 WHERE IdProyecto = @IdProj AND CodigoDirectiva = @CodDir AND EsVigente = 1;
    INSERT INTO brain.Directiva (IdProyecto, CodigoDirectiva, Titulo, TipoDirectiva, RamaAnalizada, ContenidoMarkdown, Version, Sha256Hash, EsVigente, ActualizadoPor)
    VALUES (@IdProj, @CodDir, @Titulo, @Tipo, ISNULL(@Rama, 'main'), @Contenido, @NextVer, @Hash, 1, @IdUsuario);
    DECLARE @IdDir INT = SCOPE_IDENTITY();
    INSERT INTO sec.AuditoriaEvento (IdUsuario, IdProyecto, Origen, Entidad, IdEntidad, Accion, Resumen)
    VALUES (@IdUsuario, @IdProj, 'MCP', 'brain.Directiva', CAST(@IdDir AS VARCHAR(80)), 'INSERT', CONCAT(@CodDir, ' v', @NextVer));
END
SELECT TOP 1 IdDirectiva, CodigoDirectiva, Version, Sha256Hash, FechaActualizacionUtc
FROM brain.Directiva WHERE IdProyecto = @IdProj AND CodigoDirectiva = @CodDir AND EsVigente = 1;";
        cmd.Parameters.AddWithValue("@CodProj", codigoProyecto);
        cmd.Parameters.AddWithValue("@CodDir", codigoDirectiva);
        cmd.Parameters.AddWithValue("@Titulo", titulo);
        cmd.Parameters.AddWithValue("@Tipo", string.IsNullOrWhiteSpace(tipoDirectiva) ? "ARQUITECTURA_QA" : tipoDirectiva);
        cmd.Parameters.AddWithValue("@Rama", (object?)ramaAnalizada ?? DBNull.Value);
        cmd.Parameters.AddWithValue("@Contenido", contenidoMarkdown);
        cmd.Parameters.AddWithValue("@Login", loginCorporativo);
        await using var rdr = await cmd.ExecuteReaderAsync(ct);
        return (await ReadAllRowsAsync(rdr, ct)).FirstOrDefault() ?? new Dictionary<string, object?>();
    }

    public async Task<Dictionary<string, object?>> UpsertFindingAsync(
        string codigoProyecto, string codigoHallazgo, string componenteArchivoLinea, string severidad,
        string categoria, string descripcionTecnica, string estado, string loginCorporativo, CancellationToken ct = default)
    {
        await using var conn = await OpenAsync(ct);
        await using var cmd = conn.CreateCommand();
        cmd.CommandText = @"
DECLARE @IdProj INT = (SELECT IdProyecto FROM core.Proyecto WHERE CodigoProyecto = @CodProj);
IF @IdProj IS NULL THROW 50001, 'Proyecto no encontrado', 1;
DECLARE @IdUsuario INT = (SELECT IdUsuario FROM sec.Usuario WHERE LoginCorporativo = @Login);

IF EXISTS (SELECT 1 FROM brain.HallazgoTecnico WHERE IdProyecto = @IdProj AND CodigoHallazgo = @CodHal)
BEGIN
    UPDATE brain.HallazgoTecnico
    SET ComponenteArchivoLinea = @Comp, Severidad = @Sev, Categoria = @Cat, DescripcionTecnica = @Desc, Estado = @Est
    WHERE IdProyecto = @IdProj AND CodigoHallazgo = @CodHal;
END
ELSE
BEGIN
    INSERT INTO brain.HallazgoTecnico (IdProyecto, CodigoHallazgo, ComponenteArchivoLinea, Severidad, Categoria, DescripcionTecnica, Estado)
    VALUES (@IdProj, @CodHal, @Comp, @Sev, @Cat, @Desc, @Est);
END
DECLARE @IdHal INT = (SELECT IdHallazgo FROM brain.HallazgoTecnico WHERE IdProyecto = @IdProj AND CodigoHallazgo = @CodHal);
INSERT INTO sec.AuditoriaEvento (IdUsuario, IdProyecto, Origen, Entidad, IdEntidad, Accion, Resumen)
VALUES (@IdUsuario, @IdProj, 'MCP', 'brain.HallazgoTecnico', CAST(@IdHal AS VARCHAR(80)), 'SYNC', CONCAT(@CodHal, ' [', @Est, ']'));
SELECT @IdHal AS IdHallazgo, @CodHal AS CodigoHallazgo, @Sev AS Severidad, @Est AS Estado;";
        cmd.Parameters.AddWithValue("@CodProj", codigoProyecto);
        cmd.Parameters.AddWithValue("@CodHal", codigoHallazgo);
        cmd.Parameters.AddWithValue("@Comp", componenteArchivoLinea);
        cmd.Parameters.AddWithValue("@Sev", severidad);
        cmd.Parameters.AddWithValue("@Cat", categoria);
        cmd.Parameters.AddWithValue("@Desc", descripcionTecnica);
        cmd.Parameters.AddWithValue("@Est", string.IsNullOrWhiteSpace(estado) ? "ABIERTO" : estado);
        cmd.Parameters.AddWithValue("@Login", loginCorporativo);
        await using var rdr = await cmd.ExecuteReaderAsync(ct);
        return (await ReadAllRowsAsync(rdr, ct)).FirstOrDefault() ?? new Dictionary<string, object?>();
    }

    public async Task<Dictionary<string, object?>> UpdatePromptVersionAsync(
        string codigoPrompt, string nombre, string categoria, string numeroVersion,
        string contenidoMarkdown, string? notasCambio, string loginCorporativo, CancellationToken ct = default)
    {
        await using var conn = await OpenAsync(ct);
        await using var cmd = conn.CreateCommand();
        cmd.CommandText = @"
DECLARE @IdUsuario INT = (SELECT IdUsuario FROM sec.Usuario WHERE LoginCorporativo = @Login);
IF NOT EXISTS (SELECT 1 FROM prompt.PromptMaestro WHERE CodigoPrompt = @CodPrompt)
    INSERT INTO prompt.PromptMaestro (CodigoPrompt, Nombre, Categoria, Alcance) VALUES (@CodPrompt, @Nombre, @Cat, 'GLOBAL');
DECLARE @IdPrompt INT = (SELECT IdPrompt FROM prompt.PromptMaestro WHERE CodigoPrompt = @CodPrompt);
DECLARE @Hash CHAR(64) = LOWER(CONVERT(CHAR(64), HASHBYTES('SHA2_256', @Contenido), 2));

UPDATE prompt.PromptVersion SET EsVigente = 0 WHERE IdPrompt = @IdPrompt AND EsVigente = 1;
IF EXISTS (SELECT 1 FROM prompt.PromptVersion WHERE IdPrompt = @IdPrompt AND NumeroVersion = @Ver)
    UPDATE prompt.PromptVersion SET ContenidoMarkdown = @Contenido, Sha256Hash = @Hash, EsVigente = 1, NotasCambio = @Notas WHERE IdPrompt = @IdPrompt AND NumeroVersion = @Ver;
ELSE
    INSERT INTO prompt.PromptVersion (IdPrompt, NumeroVersion, ContenidoMarkdown, Sha256Hash, EsVigente, NotasCambio, CreadoPor)
    VALUES (@IdPrompt, @Ver, @Contenido, @Hash, 1, @Notas, @IdUsuario);

INSERT INTO sec.AuditoriaEvento (IdUsuario, Origen, Entidad, IdEntidad, Accion, Resumen)
VALUES (@IdUsuario, 'MCP', 'prompt.PromptVersion', @CodPrompt, 'SYNC', CONCAT(@CodPrompt, ' v', @Ver));
SELECT @IdPrompt AS IdPrompt, @CodPrompt AS CodigoPrompt, @Ver AS NumeroVersion, @Hash AS Sha256Hash;";
        cmd.Parameters.AddWithValue("@CodPrompt", codigoPrompt);
        cmd.Parameters.AddWithValue("@Nombre", nombre);
        cmd.Parameters.AddWithValue("@Cat", string.IsNullOrWhiteSpace(categoria) ? "QA" : categoria);
        cmd.Parameters.AddWithValue("@Ver", numeroVersion);
        cmd.Parameters.AddWithValue("@Contenido", contenidoMarkdown);
        cmd.Parameters.AddWithValue("@Notas", (object?)notasCambio ?? DBNull.Value);
        cmd.Parameters.AddWithValue("@Login", loginCorporativo);
        await using var rdr = await cmd.ExecuteReaderAsync(ct);
        return (await ReadAllRowsAsync(rdr, ct)).FirstOrDefault() ?? new Dictionary<string, object?>();
    }

    public async Task<(Dictionary<string, object?>? Project, Dictionary<string, object?>? Suite, List<Dictionary<string, object?>> Cases, List<Dictionary<string, object?>> Findings, List<Dictionary<string, object?>> Checklists)> GetQaExportDataAsync(
        string codigoProyecto, CancellationToken ct = default)
    {
        await using var conn = await OpenAsync(ct);
        await using var cmd = conn.CreateCommand();
        cmd.CommandText = @"
DECLARE @IdProj INT = (SELECT IdProyecto FROM core.Proyecto WHERE CodigoProyecto = @CodProj);
SELECT p.IdProyecto, p.CodigoProyecto, p.NombreAplicacion, c.NombreCliente
FROM core.Proyecto p INNER JOIN core.Cliente c ON c.IdCliente = p.IdCliente WHERE p.IdProyecto = @IdProj;

DECLARE @IdSuite INT = (SELECT TOP 1 IdSuite FROM qa.SuitePrueba WHERE IdProyecto = @IdProj AND EsVigente = 1 ORDER BY IdSuite DESC);
SELECT * FROM qa.SuitePrueba WHERE IdSuite = @IdSuite;
SELECT * FROM qa.CasoPrueba WHERE IdSuite = @IdSuite ORDER BY IdCaso;
SELECT CodigoHallazgo, ComponenteArchivoLinea, Severidad, Estado, DescripcionTecnica FROM brain.HallazgoTecnico WHERE IdProyecto = @IdProj ORDER BY CodigoHallazgo;
SELECT FaseTemporal, OrdenItem, ItemControl, Estado, CriterioVerificacion FROM qa.ChecklistOperativo WHERE IdSuite = @IdSuite ORDER BY CASE FaseTemporal WHEN 'PRE_EJECUCION' THEN 1 WHEN 'DURANTE_EJECUCION' THEN 2 ELSE 3 END, OrdenItem;";
        cmd.Parameters.AddWithValue("@CodProj", codigoProyecto);

        await using var rdr = await cmd.ExecuteReaderAsync(ct);
        var proj = (await ReadAllRowsAsync(rdr, ct)).FirstOrDefault();
        await rdr.NextResultAsync(ct);
        var suite = (await ReadAllRowsAsync(rdr, ct)).FirstOrDefault();
        await rdr.NextResultAsync(ct);
        var cases = await ReadAllRowsAsync(rdr, ct);
        await rdr.NextResultAsync(ct);
        var findings = await ReadAllRowsAsync(rdr, ct);
        await rdr.NextResultAsync(ct);
        var checklists = await ReadAllRowsAsync(rdr, ct);
        return (proj, suite, cases, findings, checklists);
    }

    public async Task<List<Dictionary<string, object?>>> ListPromptsAsync(CancellationToken ct = default)
    {
        await using var conn = await OpenAsync(ct);
        await using var cmd = conn.CreateCommand();
        cmd.CommandText = @"
SELECT m.CodigoPrompt, m.Nombre, m.Categoria, m.Alcance, v.NumeroVersion, v.Sha256Hash,
       LEN(v.ContenidoMarkdown) AS LongitudChars, v.FechaCreacionUtc, v.NotasCambio
FROM prompt.PromptMaestro m
INNER JOIN prompt.PromptVersion v ON v.IdPrompt = m.IdPrompt AND v.EsVigente = 1
WHERE m.Activo = 1
ORDER BY m.CodigoPrompt;";
        await using var rdr = await cmd.ExecuteReaderAsync(ct);
        return await ReadAllRowsAsync(rdr, ct);
    }

    public async Task<List<Dictionary<string, object?>>> ListIncidentsAsync(string codigoProyecto, CancellationToken ct = default)
    {
        await using var conn = await OpenAsync(ct);
        await using var cmd = conn.CreateCommand();
        cmd.CommandText = @"
SELECT i.IdIncidente, i.NumeroTicket, i.ComponenteAfectado, i.ResumenEjecutivo,
       i.CausasRaizMarkdown, i.MitigacionInmediata, i.HotfixDefinitivo, i.Estado, i.FechaRegistroUtc
FROM ops.IncidenteRCA i
INNER JOIN core.Proyecto p ON p.IdProyecto = i.IdProyecto
WHERE p.CodigoProyecto = @CodProj
ORDER BY i.FechaRegistroUtc DESC;";
        cmd.Parameters.AddWithValue("@CodProj", codigoProyecto);
        await using var rdr = await cmd.ExecuteReaderAsync(ct);
        return await ReadAllRowsAsync(rdr, ct);
    }

    public async Task<List<Dictionary<string, object?>>> ListAuditEventsAsync(int top = 30, CancellationToken ct = default)
    {
        await using var conn = await OpenAsync(ct);
        await using var cmd = conn.CreateCommand();
        cmd.CommandText = @"
SELECT TOP (@Top) a.IdAuditoria, ISNULL(u.LoginCorporativo, N'SYSTEM') AS Usuario,
       ISNULL(p.CodigoProyecto, 'GLOBAL') AS Proyecto, a.Origen, a.Entidad, a.Accion, a.Resumen, a.FechaUtc
FROM sec.AuditoriaEvento a
LEFT JOIN sec.Usuario u ON u.IdUsuario = a.IdUsuario
LEFT JOIN core.Proyecto p ON p.IdProyecto = a.IdProyecto
ORDER BY a.IdAuditoria DESC;";
        cmd.Parameters.AddWithValue("@Top", Math.Clamp(top, 1, 200));
        await using var rdr = await cmd.ExecuteReaderAsync(ct);
        return await ReadAllRowsAsync(rdr, ct);
    }

    public async Task<Dictionary<string, object?>> SyncRepositoriesAsync(
        string codigoProyecto, List<RepoItemInput> repos, string loginCorporativo, CancellationToken ct = default)
    {
        await using var conn = await OpenAsync(ct);
        await using var tx = (SqlTransaction)await conn.BeginTransactionAsync(ct);
        try
        {
            await using var pCmd = new SqlCommand("SELECT IdProyecto FROM core.Proyecto WHERE CodigoProyecto = @Cod", conn, tx);
            pCmd.Parameters.AddWithValue("@Cod", codigoProyecto);
            var idProjObj = await pCmd.ExecuteScalarAsync(ct);
            if (idProjObj is null || idProjObj == DBNull.Value) throw new InvalidOperationException($"Proyecto '{codigoProyecto}' no encontrado.");
            int idProj = Convert.ToInt32(idProjObj);

            int synced = 0;
            foreach (var r in repos)
            {
                await using var cmd = new SqlCommand(@"
MERGE core.Repositorio AS tgt USING (SELECT @IdProj AS IdProyecto, @Nom AS NombreRepo) AS src
ON tgt.IdProyecto = src.IdProyecto AND tgt.NombreRepo = src.NombreRepo
WHEN MATCHED THEN UPDATE SET TipoCapa=@Capa, RamaActiva=@Rama, UltimoCommitHash=@Hash, UltimoCommitMensaje=@Msg, TotalArchivos=ISNULL(@Tot, TotalArchivos), RamasNoFusionadasJson=ISNULL(@Ramas, RamasNoFusionadasJson), FechaSincronizacionUtc=SYSUTCDATETIME()
WHEN NOT MATCHED THEN INSERT (IdProyecto, NombreRepo, TipoCapa, RamaActiva, UltimoCommitHash, UltimoCommitMensaje, TotalArchivos, RamasNoFusionadasJson)
VALUES (@IdProj, @Nom, @Capa, @Rama, @Hash, @Msg, @Tot, @Ramas);", conn, tx);
                cmd.Parameters.AddWithValue("@IdProj", idProj);
                cmd.Parameters.AddWithValue("@Nom", r.NombreRepo);
                cmd.Parameters.AddWithValue("@Capa", string.IsNullOrWhiteSpace(r.TipoCapa) ? "OTRO" : r.TipoCapa);
                cmd.Parameters.AddWithValue("@Rama", string.IsNullOrWhiteSpace(r.RamaActiva) ? "main" : r.RamaActiva);
                cmd.Parameters.AddWithValue("@Hash", (object?)r.UltimoCommitHash ?? DBNull.Value);
                cmd.Parameters.AddWithValue("@Msg", (object?)r.UltimoCommitMensaje ?? DBNull.Value);
                cmd.Parameters.AddWithValue("@Tot", (object?)r.TotalArchivos ?? DBNull.Value);
                cmd.Parameters.AddWithValue("@Ramas", (object?)r.RamasNoFusionadasJson ?? "[]");
                await cmd.ExecuteNonQueryAsync(ct);
                synced++;
            }

            await using var aud = new SqlCommand(@"
DECLARE @IdU INT = (SELECT IdUsuario FROM sec.Usuario WHERE LoginCorporativo = @Login);
INSERT INTO sec.AuditoriaEvento (IdUsuario, IdProyecto, Origen, Entidad, Accion, Resumen)
VALUES (@IdU, @IdProj, 'MCP', 'core.Repositorio', 'SYNC', CONCAT('Repos sincronizados: ', @Cnt));", conn, tx);
            aud.Parameters.AddWithValue("@Login", loginCorporativo);
            aud.Parameters.AddWithValue("@IdProj", idProj);
            aud.Parameters.AddWithValue("@Cnt", synced);
            await aud.ExecuteNonQueryAsync(ct);

            await tx.CommitAsync(ct);
            return new Dictionary<string, object?> { ["codigoProyecto"] = codigoProyecto, ["reposSincronizados"] = synced };
        }
        catch { await tx.RollbackAsync(ct); throw; }
    }

    public async Task<Dictionary<string, object?>> UpsertQaCasesAsync(
        string codigoProyecto,
        string? nombreSuite,
        string? ramaCodigoBase,
        bool crearNuevaSuite,
        List<QaCaseInput> casos,
        List<QaChecklistInput>? checklists,
        string loginCorporativo,
        CancellationToken ct = default)
    {
        await using var conn = await OpenAsync(ct);
        await using var tx = (SqlTransaction)await conn.BeginTransactionAsync(ct);
        try
        {
            await using var pCmd = new SqlCommand("SELECT IdProyecto FROM core.Proyecto WHERE CodigoProyecto = @Cod", conn, tx);
            pCmd.Parameters.AddWithValue("@Cod", codigoProyecto);
            var idProjObj = await pCmd.ExecuteScalarAsync(ct);
            if (idProjObj is null || idProjObj == DBNull.Value) throw new InvalidOperationException($"Proyecto '{codigoProyecto}' no encontrado.");
            int idProj = Convert.ToInt32(idProjObj);

            int idSuite = 0;
            if (!crearNuevaSuite)
            {
                await using var sCmd = new SqlCommand("SELECT TOP 1 IdSuite FROM qa.SuitePrueba WHERE IdProyecto = @IdProj AND EsVigente = 1 ORDER BY IdSuite DESC;", conn, tx);
                sCmd.Parameters.AddWithValue("@IdProj", idProj);
                var sObj = await sCmd.ExecuteScalarAsync(ct);
                if (sObj is not null && sObj != DBNull.Value) idSuite = Convert.ToInt32(sObj);
            }

            if (idSuite == 0)
            {
                await using var offCmd = new SqlCommand("UPDATE qa.SuitePrueba SET EsVigente = 0 WHERE IdProyecto = @IdProj AND EsVigente = 1;", conn, tx);
                offCmd.Parameters.AddWithValue("@IdProj", idProj);
                await offCmd.ExecuteNonQueryAsync(ct);

                await using var insSuite = new SqlCommand(@"
DECLARE @IdU INT = (SELECT IdUsuario FROM sec.Usuario WHERE LoginCorporativo = @Login);
INSERT INTO qa.SuitePrueba (IdProyecto, NombreSuite, RamaCodigoBase, EsVigente, CreadoPor)
VALUES (@IdProj, @NomSuite, @Rama, 1, @IdU);
SELECT CAST(SCOPE_IDENTITY() AS INT);", conn, tx);
                insSuite.Parameters.AddWithValue("@IdProj", idProj);
                insSuite.Parameters.AddWithValue("@NomSuite", string.IsNullOrWhiteSpace(nombreSuite) ? $"Suite QA {codigoProyecto}" : nombreSuite);
                insSuite.Parameters.AddWithValue("@Rama", string.IsNullOrWhiteSpace(ramaCodigoBase) ? "main" : ramaCodigoBase);
                insSuite.Parameters.AddWithValue("@Login", loginCorporativo);
                idSuite = Convert.ToInt32(await insSuite.ExecuteScalarAsync(ct));
            }

            int upsertedCases = 0;
            foreach (var c in casos)
            {
                var tipoPr = (c.TipoPrueba ?? "").Contains("Negativo", StringComparison.OrdinalIgnoreCase) || (c.TipoPrueba ?? "").Contains('-') ? "Negativo(-)" : "Positivo(+)";
                var crit = (c.Criticidad ?? "") switch { var x when x.Contains("Alta", StringComparison.OrdinalIgnoreCase) || x.Contains("Cr", StringComparison.OrdinalIgnoreCase) => "Alta", var x when x.Contains("Baja", StringComparison.OrdinalIgnoreCase) => "Baja", _ => "Media" };
                await using var mCmd = new SqlCommand(@"
MERGE qa.CasoPrueba AS tgt USING (SELECT @IdSuite AS IdSuite, @CodTC AS CodigoTC) AS src
ON tgt.IdSuite = src.IdSuite AND tgt.CodigoTC = src.CodigoTC
WHEN MATCHED THEN UPDATE SET
    Escenario=@Esc, NombreCaso=@Nom, TipoCaso=@TipoC, TipoPrueba=@TipoP, Modulo=@Mod, Criticidad=@Crit,
    TipoUsuario=@Usr, EstadoCaso=@Est, Pasos=@Pasos, Validaciones=@Val, ResultadoEsperado=@Res,
    Observaciones=@Obs, EsNuevo=@Nuevo, EsAutomatizable=@Auto, HerramientaAuto=@Tool, EsCarga=@Carga
WHEN NOT MATCHED THEN INSERT
    (IdSuite, CodigoTC, Escenario, NombreCaso, TipoCaso, TipoPrueba, Modulo, Criticidad, TipoUsuario, EstadoCaso, Pasos, Validaciones, ResultadoEsperado, Observaciones, EsNuevo, EsAutomatizable, HerramientaAuto, EsCarga)
VALUES
    (@IdSuite, @CodTC, @Esc, @Nom, @TipoC, @TipoP, @Mod, @Crit, @Usr, @Est, @Pasos, @Val, @Res, @Obs, @Nuevo, @Auto, @Tool, @Carga);", conn, tx);
                mCmd.Parameters.AddWithValue("@IdSuite", idSuite);
                mCmd.Parameters.AddWithValue("@CodTC", c.CodigoTC.Length > 40 ? c.CodigoTC[..40] : c.CodigoTC);
                mCmd.Parameters.AddWithValue("@Esc", Trunc(c.Escenario, 250));
                mCmd.Parameters.AddWithValue("@Nom", Trunc(c.NombreCaso ?? c.Escenario, 300));
                mCmd.Parameters.AddWithValue("@TipoC", Trunc(c.TipoCaso ?? "Local", 30));
                mCmd.Parameters.AddWithValue("@TipoP", tipoPr);
                mCmd.Parameters.AddWithValue("@Mod", Trunc(c.Modulo ?? "Portal Web", 100));
                mCmd.Parameters.AddWithValue("@Crit", crit);
                mCmd.Parameters.AddWithValue("@Usr", Trunc(c.TipoUsuario ?? "Administrativo", 60));
                mCmd.Parameters.AddWithValue("@Est", Trunc(c.EstadoCaso ?? "Pendiente", 20));
                mCmd.Parameters.AddWithValue("@Pasos", c.Pasos ?? "N/A");
                mCmd.Parameters.AddWithValue("@Val", c.Validaciones ?? "N/A");
                mCmd.Parameters.AddWithValue("@Res", c.ResultadoEsperado ?? "N/A");
                mCmd.Parameters.AddWithValue("@Obs", (object?)c.Observaciones ?? DBNull.Value);
                mCmd.Parameters.AddWithValue("@Nuevo", c.EsNuevo);
                mCmd.Parameters.AddWithValue("@Auto", c.EsAutomatizable && !c.EsCarga);
                mCmd.Parameters.AddWithValue("@Tool", (object?)(c.HerramientaAuto is null ? null : Trunc(c.HerramientaAuto, 100)) ?? DBNull.Value);
                mCmd.Parameters.AddWithValue("@Carga", c.EsCarga);
                await mCmd.ExecuteNonQueryAsync(ct);
                upsertedCases++;
            }

            int upsertedChk = 0;
            if (checklists is { Count: > 0 })
            {
                await using var delChk = new SqlCommand("DELETE FROM qa.ChecklistOperativo WHERE IdSuite = @IdSuite;", conn, tx);
                delChk.Parameters.AddWithValue("@IdSuite", idSuite);
                await delChk.ExecuteNonQueryAsync(ct);
                int ord = 1;
                foreach (var k in checklists)
                {
                    var fase = (k.FaseTemporal ?? "").ToUpperInvariant() switch
                    {
                        var f when f.Contains("PRE") => "PRE_EJECUCION",
                        var f when f.Contains("DURANTE") => "DURANTE_EJECUCION",
                        _ => "POST_EJECUCION"
                    };
                    await using var iChk = new SqlCommand(@"
INSERT INTO qa.ChecklistOperativo (IdSuite, FaseTemporal, OrdenItem, ItemControl, Estado, CriterioVerificacion)
VALUES (@IdSuite, @Fase, @Ord, @Item, @Est, @Crit);", conn, tx);
                    iChk.Parameters.AddWithValue("@IdSuite", idSuite);
                    iChk.Parameters.AddWithValue("@Fase", fase);
                    iChk.Parameters.AddWithValue("@Ord", ord++);
                    iChk.Parameters.AddWithValue("@Item", Trunc(k.ItemControl, 200));
                    iChk.Parameters.AddWithValue("@Est", k.Estado is "Completado" or "Bloqueado" or "N/A" ? k.Estado : "Pendiente");
                    iChk.Parameters.AddWithValue("@Crit", k.CriterioVerificacion ?? "N/A");
                    await iChk.ExecuteNonQueryAsync(ct);
                    upsertedChk++;
                }
            }

            // Recalcular totales y esfuerzo fijo del prompt en qa.SuitePrueba
            await using var recalc = new SqlCommand(@"
DECLARE @Base INT = (SELECT COUNT(*) FROM qa.CasoPrueba WHERE IdSuite = @IdSuite AND EsNuevo = 0);
DECLARE @Nuev INT = (SELECT COUNT(*) FROM qa.CasoPrueba WHERE IdSuite = @IdSuite AND EsNuevo = 1);
DECLARE @Tot  INT = @Base + @Nuev;
DECLARE @Auto INT = (SELECT COUNT(*) FROM qa.CasoPrueba WHERE IdSuite = @IdSuite AND EsAutomatizable = 1 AND EsCarga = 0);
DECLARE @Carg INT = (SELECT COUNT(*) FROM qa.CasoPrueba WHERE IdSuite = @IdSuite AND EsCarga = 1);
UPDATE qa.SuitePrueba
SET CasosBaseSaneados   = @Base,
    CasosNuevos         = @Nuev,
    CasosAutomatizables = @Auto,
    EscenariosCarga     = @Carg,
    HorasDiseno         = CAST(@Tot * 0.50 AS DECIMAL(8,2)),
    HorasEjecucion      = CAST(@Tot * 0.25 AS DECIMAL(8,2)),
    HorasAutoFuncional  = CAST(@Auto * 1.50 AS DECIMAL(8,2)),
    HorasAutoCarga      = CAST(@Carg * 3.00 AS DECIMAL(8,2))
WHERE IdSuite = @IdSuite;

DECLARE @IdU INT = (SELECT IdUsuario FROM sec.Usuario WHERE LoginCorporativo = @Login);
INSERT INTO sec.AuditoriaEvento (IdUsuario, IdProyecto, Origen, Entidad, IdEntidad, Accion, Resumen)
VALUES (@IdU, @IdProj, 'MCP', 'qa.SuitePrueba', CAST(@IdSuite AS VARCHAR(80)), 'SYNC', CONCAT('Casos: ', @Tot, ' (upserted ', @Upd, ')'));

SELECT IdSuite, TotalCasos, CasosBaseSaneados, CasosNuevos, CasosAutomatizables, EscenariosCarga, HorasTotalCombinado
FROM qa.SuitePrueba WHERE IdSuite = @IdSuite;", conn, tx);
            recalc.Parameters.AddWithValue("@IdSuite", idSuite);
            recalc.Parameters.AddWithValue("@IdProj", idProj);
            recalc.Parameters.AddWithValue("@Login", loginCorporativo);
            recalc.Parameters.AddWithValue("@Upd", upsertedCases);

            await using var rdr = await recalc.ExecuteReaderAsync(ct);
            var summary = (await ReadAllRowsAsync(rdr, ct)).FirstOrDefault() ?? new Dictionary<string, object?>();
            await rdr.CloseAsync();
            await tx.CommitAsync(ct);

            summary["casosProcesados"] = upsertedCases;
            summary["checklistsProcesados"] = upsertedChk;
            return summary;
        }
        catch { await tx.RollbackAsync(ct); throw; }
    }

    public async Task<Dictionary<string, object?>> GetProjectEnvironmentAsync(string codigoProyecto, string? ambiente = null, CancellationToken ct = default)
    {
        await using var conn = await OpenAsync(ct);
        await using var cmd = conn.CreateCommand();
        cmd.CommandText = @"
SELECT p.IdProyecto, p.CodigoProyecto, p.NombreAplicacion, p.DominioNegocio, c.CodigoCliente, c.NombreCliente
FROM core.Proyecto p
INNER JOIN core.Cliente c ON c.IdCliente = p.IdCliente
WHERE p.CodigoProyecto = @Cod;

SELECT cfg.Ambiente, cfg.Componente, cfg.ClaveConfig,
       CASE WHEN cfg.EsSecreto = 1 THEN NULL ELSE cfg.ValorConfig END AS ValorConfig,
       cfg.EsSecreto, cfg.ReferenciaVault, cfg.Observacion, cfg.FechaActualizacionUtc
FROM core.ConfiguracionAmbiente cfg
INNER JOIN core.Proyecto p ON p.IdProyecto = cfg.IdProyecto
WHERE p.CodigoProyecto = @Cod
  AND (@Amb IS NULL OR cfg.Ambiente = @Amb)
ORDER BY cfg.Ambiente, cfg.Componente, cfg.ClaveConfig;";
        cmd.Parameters.AddWithValue("@Cod", codigoProyecto);
        cmd.Parameters.AddWithValue("@Amb", string.IsNullOrWhiteSpace(ambiente) ? DBNull.Value : ambiente.ToUpperInvariant());

        await using var rdr = await cmd.ExecuteReaderAsync(ct);
        var project = (await ReadAllRowsAsync(rdr, ct)).FirstOrDefault()
            ?? throw new InvalidOperationException($"Proyecto '{codigoProyecto}' no encontrado.");
        await rdr.NextResultAsync(ct);
        var configs = await ReadAllRowsAsync(rdr, ct);

        return new Dictionary<string, object?>
        {
            ["proyecto"] = project,
            ["archivoCredencialesLocal"] = $"qa-env.{codigoProyecto}.env",
            ["reglaSeguridad"] = "Nunca almacenar contraseñas en texto plano en SQL Server. Completar los secretos marcados con EsSecreto=1 únicamente en el archivo local .env (ignorado por Git).",
            ["configuraciones"] = configs
        };
    }

    public async Task<Dictionary<string, object?>> UpsertProjectEnvironmentAsync(
        string codigoProyecto,
        string ambiente,
        List<EnvConfigItemInput> items,
        string loginCorporativo,
        CancellationToken ct = default)
    {
        await using var conn = await OpenAsync(ct);
        await using var tx = (SqlTransaction)await conn.BeginTransactionAsync(ct);
        try
        {
            await using var pCmd = new SqlCommand("SELECT IdProyecto FROM core.Proyecto WHERE CodigoProyecto = @Cod", conn, tx);
            pCmd.Parameters.AddWithValue("@Cod", codigoProyecto);
            var idProjObj = await pCmd.ExecuteScalarAsync(ct);
            if (idProjObj is null || idProjObj == DBNull.Value) throw new InvalidOperationException($"Proyecto '{codigoProyecto}' no encontrado.");
            int idProj = Convert.ToInt32(idProjObj);
            var ambNorm = ambiente.ToUpperInvariant() is "DEV" or "QA" or "STAGING" or "PROD" ? ambiente.ToUpperInvariant() : "QA";

            int count = 0;
            foreach (var it in items)
            {
                bool isSecret = it.EsSecreto ||
                    it.ClaveConfig.Contains("PASS", StringComparison.OrdinalIgnoreCase) ||
                    it.ClaveConfig.Contains("PWD", StringComparison.OrdinalIgnoreCase) ||
                    it.ClaveConfig.Contains("CLAVE", StringComparison.OrdinalIgnoreCase) ||
                    it.ClaveConfig.Contains("SECRET", StringComparison.OrdinalIgnoreCase) ||
                    it.ClaveConfig.Contains("TOKEN", StringComparison.OrdinalIgnoreCase) ||
                    it.ClaveConfig.Contains("API_KEY", StringComparison.OrdinalIgnoreCase) ||
                    it.ClaveConfig.Contains("APIKEY", StringComparison.OrdinalIgnoreCase) ||
                    it.ClaveConfig.Contains("PRIVATE", StringComparison.OrdinalIgnoreCase) ||
                    it.ClaveConfig.Contains("CERT", StringComparison.OrdinalIgnoreCase) ||
                    it.ClaveConfig.Contains("CONN", StringComparison.OrdinalIgnoreCase) ||
                    it.ClaveConfig.Contains("PAT", StringComparison.OrdinalIgnoreCase);

                string? safeVal = isSecret ? null : (it.ValorConfig is null ? null : Trunc(it.ValorConfig, 500));
                string? refVault = isSecret
                    ? (string.IsNullOrWhiteSpace(it.ReferenciaVault) ? $".env:{it.ClaveConfig}" : Trunc(it.ReferenciaVault, 250))
                    : (it.ReferenciaVault is null ? null : Trunc(it.ReferenciaVault, 250));

                await using var mCmd = new SqlCommand(@"
MERGE core.ConfiguracionAmbiente AS tgt
USING (SELECT @IdProj AS IdProyecto, @Amb AS Ambiente, @Comp AS Componente, @Clave AS ClaveConfig) AS src
ON tgt.IdProyecto = src.IdProyecto AND tgt.Ambiente = src.Ambiente AND tgt.Componente = src.Componente AND tgt.ClaveConfig = src.ClaveConfig
WHEN MATCHED THEN UPDATE SET ValorConfig=@Val, EsSecreto=@Sec, ReferenciaVault=@Ref, Observacion=@Obs, FechaActualizacionUtc=SYSUTCDATETIME()
WHEN NOT MATCHED THEN INSERT (IdProyecto, Ambiente, Componente, ClaveConfig, ValorConfig, EsSecreto, ReferenciaVault, Observacion)
VALUES (@IdProj, @Amb, @Comp, @Clave, @Val, @Sec, @Ref, @Obs);", conn, tx);
                mCmd.Parameters.AddWithValue("@IdProj", idProj);
                mCmd.Parameters.AddWithValue("@Amb", ambNorm);
                mCmd.Parameters.AddWithValue("@Comp", Trunc(it.Componente, 120));
                mCmd.Parameters.AddWithValue("@Clave", Trunc(it.ClaveConfig, 120));
                mCmd.Parameters.AddWithValue("@Val", (object?)safeVal ?? DBNull.Value);
                mCmd.Parameters.AddWithValue("@Sec", isSecret);
                mCmd.Parameters.AddWithValue("@Ref", (object?)refVault ?? DBNull.Value);
                mCmd.Parameters.AddWithValue("@Obs", (object?)(it.Observacion is null ? null : Trunc(it.Observacion, 300)) ?? DBNull.Value);
                await mCmd.ExecuteNonQueryAsync(ct);
                count++;
            }

            await using var aud = new SqlCommand(@"
DECLARE @IdU INT = (SELECT IdUsuario FROM sec.Usuario WHERE LoginCorporativo = @Login);
INSERT INTO sec.AuditoriaEvento (IdUsuario, IdProyecto, Origen, Entidad, Accion, Resumen)
VALUES (@IdU, @IdProj, 'MCP', 'core.ConfiguracionAmbiente', 'SYNC', CONCAT('Ambiente ', @Amb, ': ', @Cnt, ' parámetros actualizados'));", conn, tx);
            aud.Parameters.AddWithValue("@Login", loginCorporativo);
            aud.Parameters.AddWithValue("@IdProj", idProj);
            aud.Parameters.AddWithValue("@Amb", ambNorm);
            aud.Parameters.AddWithValue("@Cnt", count);
            await aud.ExecuteNonQueryAsync(ct);

            await tx.CommitAsync(ct);
            return new Dictionary<string, object?> { ["codigoProyecto"] = codigoProyecto, ["ambiente"] = ambNorm, ["parametrosActualizados"] = count };
        }
        catch { await tx.RollbackAsync(ct); throw; }
    }

    public async Task<Dictionary<string, object?>> LogQaExecutionAsync(
        string codigoProyecto,
        QaExecutionInput input,
        string loginCorporativo,
        CancellationToken ct = default)
    {
        await using var conn = await OpenAsync(ct);
        await using var tx = (SqlTransaction)await conn.BeginTransactionAsync(ct);
        try
        {
            await using var pCmd = new SqlCommand("SELECT IdProyecto FROM core.Proyecto WHERE CodigoProyecto = @Cod", conn, tx);
            pCmd.Parameters.AddWithValue("@Cod", codigoProyecto);
            var idProjObj = await pCmd.ExecuteScalarAsync(ct);
            if (idProjObj is null || idProjObj == DBNull.Value) throw new InvalidOperationException($"Proyecto '{codigoProyecto}' no encontrado.");
            int idProj = Convert.ToInt32(idProjObj);

            await using var sCmd = new SqlCommand("SELECT TOP 1 IdSuite FROM qa.SuitePrueba WHERE IdProyecto = @IdProj AND EsVigente = 1 ORDER BY IdSuite DESC;", conn, tx);
            sCmd.Parameters.AddWithValue("@IdProj", idProj);
            var sObj = await sCmd.ExecuteScalarAsync(ct);
            int? idSuite = sObj is not null && sObj != DBNull.Value ? Convert.ToInt32(sObj) : null;

            var resultados = input.Resultados ?? [];
            int totOk = resultados.Count(x => string.Equals(x.EstadoResultado, "EXITOSO", StringComparison.OrdinalIgnoreCase));
            int totFail = resultados.Count(x => string.Equals(x.EstadoResultado, "FALLIDO", StringComparison.OrdinalIgnoreCase));
            int totBlk = resultados.Count(x => x.EstadoResultado is not null && (x.EstadoResultado.Equals("BLOQUEADO", StringComparison.OrdinalIgnoreCase) || x.EstadoResultado.Equals("OMITIDO", StringComparison.OrdinalIgnoreCase)));
            int totPend = resultados.Count(x => string.Equals(x.EstadoResultado, "PENDIENTE", StringComparison.OrdinalIgnoreCase));
            int totEjec = resultados.Count;

            var amb = (input.Ambiente ?? "QA").ToUpperInvariant();
            if (amb is not ("DEV" or "QA" or "STAGING" or "PROD")) amb = "QA";

            var dictamen = (input.Dictamen ?? "").ToUpperInvariant();
            if (dictamen is not ("APROBADO" or "APROBADO_CON_OBS" or "RECHAZADO" or "EN_PROGRESO"))
                dictamen = totFail > 0 ? "RECHAZADO" : (totBlk > 0 ? "APROBADO_CON_OBS" : (totOk > 0 ? "APROBADO" : "EN_PROGRESO"));

            await using var insExec = new SqlCommand(@"
DECLARE @IdU INT = (SELECT IdUsuario FROM sec.Usuario WHERE LoginCorporativo = @Login);
INSERT INTO qa.EjecucionPrueba (
    IdProyecto, IdSuite, Ambiente, AlcancePrueba, VersionInforme,
    EjecutorNombre, EjecutorCargo, RevisorNombre, RevisorCargo, Navegador,
    TotalEjecutados, TotalExitosos, TotalFallidos, TotalBloqueados, TotalPendientes,
    EstadoServiciosJson, ResumenEntornoJson, ConclusionEjecutiva, Dictamen, RutaInformeWord, CreadoPor
)
VALUES (
    @IdProj, @IdSuite, @Amb, @Alc, @Ver,
    @Autor, @AutorCargo, @Rev, @RevCargo, @Nav,
    @TotE, @TotOk, @TotFail, @TotBlk, @TotPend,
    @SvcJson, @EnvJson, @Conc, @Dict, @RutaW, @IdU
);
SELECT CAST(SCOPE_IDENTITY() AS INT);", conn, tx);

            insExec.Parameters.AddWithValue("@Login", loginCorporativo);
            insExec.Parameters.AddWithValue("@IdProj", idProj);
            insExec.Parameters.AddWithValue("@IdSuite", (object?)idSuite ?? DBNull.Value);
            insExec.Parameters.AddWithValue("@Amb", amb);
            insExec.Parameters.AddWithValue("@Alc", Trunc(string.IsNullOrWhiteSpace(input.AlcancePrueba) ? $"Certificación QA {codigoProyecto}" : input.AlcancePrueba, 250));
            insExec.Parameters.AddWithValue("@Ver", Trunc(string.IsNullOrWhiteSpace(input.VersionInforme) ? "1.0" : input.VersionInforme, 20));
            insExec.Parameters.AddWithValue("@Autor", Trunc(string.IsNullOrWhiteSpace(input.EjecutorNombre) ? loginCorporativo : input.EjecutorNombre, 120));
            insExec.Parameters.AddWithValue("@AutorCargo", Trunc(string.IsNullOrWhiteSpace(input.EjecutorCargo) ? "Analista QA" : input.EjecutorCargo, 100));
            insExec.Parameters.AddWithValue("@Rev", (object?)(input.RevisorNombre is null ? null : Trunc(input.RevisorNombre, 120)) ?? DBNull.Value);
            insExec.Parameters.AddWithValue("@RevCargo", Trunc(string.IsNullOrWhiteSpace(input.RevisorCargo) ? "Líder QA" : input.RevisorCargo, 100));
            insExec.Parameters.AddWithValue("@Nav", Trunc(string.IsNullOrWhiteSpace(input.Navegador) ? "chromium" : input.Navegador, 40));
            insExec.Parameters.AddWithValue("@TotE", totEjec);
            insExec.Parameters.AddWithValue("@TotOk", totOk);
            insExec.Parameters.AddWithValue("@TotFail", totFail);
            insExec.Parameters.AddWithValue("@TotBlk", totBlk);
            insExec.Parameters.AddWithValue("@TotPend", totPend);
            insExec.Parameters.AddWithValue("@SvcJson", (object?)input.EstadoServiciosJson ?? DBNull.Value);
            insExec.Parameters.AddWithValue("@EnvJson", (object?)input.ResumenEntornoJson ?? DBNull.Value);
            insExec.Parameters.AddWithValue("@Conc", (object?)input.ConclusionEjecutiva ?? DBNull.Value);
            insExec.Parameters.AddWithValue("@Dict", dictamen);
            insExec.Parameters.AddWithValue("@RutaW", (object?)(input.RutaInformeWord is null ? null : Trunc(input.RutaInformeWord, 400)) ?? DBNull.Value);

            int idEjec = Convert.ToInt32(await insExec.ExecuteScalarAsync(ct));

            foreach (var res in resultados)
            {
                var estNorm = (res.EstadoResultado ?? "PENDIENTE").ToUpperInvariant();
                if (estNorm is not ("EXITOSO" or "FALLIDO" or "BLOQUEADO" or "OMITIDO" or "PENDIENTE")) estNorm = "PENDIENTE";

                int? idCaso = null;
                if (idSuite.HasValue && !string.IsNullOrWhiteSpace(res.CodigoTC))
                {
                    await using var findCase = new SqlCommand("SELECT TOP 1 IdCaso FROM qa.CasoPrueba WHERE IdSuite = @IdSuite AND CodigoTC = @CodTC;", conn, tx);
                    findCase.Parameters.AddWithValue("@IdSuite", idSuite.Value);
                    findCase.Parameters.AddWithValue("@CodTC", Trunc(res.CodigoTC, 40));
                    var cObj = await findCase.ExecuteScalarAsync(ct);
                    if (cObj is not null && cObj != DBNull.Value)
                    {
                        idCaso = Convert.ToInt32(cObj);
                        var estadoCaso = estNorm switch
                        {
                            "EXITOSO" => "Aprobado",
                            "FALLIDO" => "Fallido",
                            "BLOQUEADO" or "OMITIDO" => "Bloqueado",
                            _ => "Pendiente"
                        };
                        await using var updCase = new SqlCommand("UPDATE qa.CasoPrueba SET EstadoCaso = @Est WHERE IdCaso = @IdCaso;", conn, tx);
                        updCase.Parameters.AddWithValue("@Est", estadoCaso);
                        updCase.Parameters.AddWithValue("@IdCaso", idCaso.Value);
                        await updCase.ExecuteNonQueryAsync(ct);
                    }
                }

                await using var insRes = new SqlCommand(@"
INSERT INTO qa.ResultadoCasoEjecucion (
    IdEjecucion, IdCaso, CodigoTC, Escenario, Funcionalidad, TipoPrueba, Criticidad,
    Precondiciones, DatosRequeridos, EstadoResultado, DuracionMs, DetallePasosJson,
    MensajeError, XmlEvidencia, Observaciones
)
VALUES (
    @IdEjec, @IdCaso, @CodTC, @Esc, @Func, @TipoP, @Crit,
    @Prec, @Datos, @Est, @Dur, @PasosJson,
    @Err, @XmlEv, @Obs
);", conn, tx);
                insRes.Parameters.AddWithValue("@IdEjec", idEjec);
                insRes.Parameters.AddWithValue("@IdCaso", (object?)idCaso ?? DBNull.Value);
                insRes.Parameters.AddWithValue("@CodTC", Trunc(res.CodigoTC, 40));
                insRes.Parameters.AddWithValue("@Esc", Trunc(res.Escenario, 250));
                insRes.Parameters.AddWithValue("@Func", (object?)(res.Funcionalidad is null ? null : Trunc(res.Funcionalidad, 150)) ?? DBNull.Value);
                insRes.Parameters.AddWithValue("@TipoP", (object?)(res.TipoPrueba is null ? null : Trunc(res.TipoPrueba, 20)) ?? DBNull.Value);
                insRes.Parameters.AddWithValue("@Crit", (object?)(res.Criticidad is null ? null : Trunc(res.Criticidad, 10)) ?? DBNull.Value);
                insRes.Parameters.AddWithValue("@Prec", (object?)(res.Precondiciones is null ? null : Trunc(res.Precondiciones, 600)) ?? DBNull.Value);
                insRes.Parameters.AddWithValue("@Datos", (object?)(res.DatosRequeridos is null ? null : Trunc(res.DatosRequeridos, 600)) ?? DBNull.Value);
                insRes.Parameters.AddWithValue("@Est", estNorm);
                insRes.Parameters.AddWithValue("@Dur", (object?)res.DuracionMs ?? DBNull.Value);
                insRes.Parameters.AddWithValue("@PasosJson", (object?)res.DetallePasosJson ?? DBNull.Value);
                insRes.Parameters.AddWithValue("@Err", (object?)res.MensajeError ?? DBNull.Value);
                insRes.Parameters.AddWithValue("@XmlEv", (object?)res.XmlEvidencia ?? DBNull.Value);
                insRes.Parameters.AddWithValue("@Obs", (object?)res.Observaciones ?? DBNull.Value);
                await insRes.ExecuteNonQueryAsync(ct);
            }

            await using var aud = new SqlCommand(@"
DECLARE @IdU INT = (SELECT IdUsuario FROM sec.Usuario WHERE LoginCorporativo = @Login);
INSERT INTO sec.AuditoriaEvento (IdUsuario, IdProyecto, Origen, Entidad, IdEntidad, Accion, Resumen)
VALUES (@IdU, @IdProj, 'MCP', 'qa.EjecucionPrueba', CAST(@IdEjec AS VARCHAR(80)), 'INSERT', CONCAT('Ejecución QA #', @IdEjec, ': ', @Ok, ' OK / ', @Fail, ' FAIL / ', @Blk, ' BLK (', @Dict, ')'));", conn, tx);
            aud.Parameters.AddWithValue("@Login", loginCorporativo);
            aud.Parameters.AddWithValue("@IdProj", idProj);
            aud.Parameters.AddWithValue("@IdEjec", idEjec);
            aud.Parameters.AddWithValue("@Ok", totOk);
            aud.Parameters.AddWithValue("@Fail", totFail);
            aud.Parameters.AddWithValue("@Blk", totBlk);
            aud.Parameters.AddWithValue("@Dict", dictamen);
            await aud.ExecuteNonQueryAsync(ct);

            await tx.CommitAsync(ct);
            return new Dictionary<string, object?>
            {
                ["idEjecucion"] = idEjec,
                ["codigoProyecto"] = codigoProyecto,
                ["ambiente"] = amb,
                ["dictamen"] = dictamen,
                ["totalEjecutados"] = totEjec,
                ["totalExitosos"] = totOk,
                ["totalFallidos"] = totFail,
                ["totalBloqueados"] = totBlk,
                ["totalPendientes"] = totPend,
                ["wordReportUrl"] = $"https://C50QWFRESE1MEDI:5443/api/projects/{Uri.EscapeDataString(codigoProyecto)}/qa/executions/{idEjec}/report.docx"
            };
        }
        catch { await tx.RollbackAsync(ct); throw; }
    }

    public async Task<(Dictionary<string, object?>? Project, Dictionary<string, object?>? Execution, List<Dictionary<string, object?>> Results, List<Dictionary<string, object?>> EnvConfigs)> GetQaExecutionForReportAsync(
        string codigoProyecto, int? idEjecucion, CancellationToken ct = default)
    {
        await using var conn = await OpenAsync(ct);
        await using var cmd = conn.CreateCommand();
        cmd.CommandText = @"
SELECT p.IdProyecto, p.CodigoProyecto, p.NombreAplicacion, p.DominioNegocio, c.CodigoCliente, c.NombreCliente
FROM core.Proyecto p
INNER JOIN core.Cliente c ON c.IdCliente = p.IdCliente
WHERE p.CodigoProyecto = @Cod;

DECLARE @IdProj INT = (SELECT IdProyecto FROM core.Proyecto WHERE CodigoProyecto = @Cod);
DECLARE @TargetId INT = @IdEjec;
IF @TargetId IS NULL
    SELECT TOP 1 @TargetId = IdEjecucion FROM qa.EjecucionPrueba WHERE IdProyecto = @IdProj ORDER BY IdEjecucion DESC;

SELECT * FROM qa.EjecucionPrueba WHERE IdEjecucion = @TargetId AND IdProyecto = @IdProj;

SELECT * FROM qa.ResultadoCasoEjecucion WHERE IdEjecucion = @TargetId ORDER BY IdResultado;

SELECT Ambiente, Componente, ClaveConfig, CASE WHEN EsSecreto = 1 THEN NULL ELSE ValorConfig END AS ValorConfig, EsSecreto, ReferenciaVault, Observacion
FROM core.ConfiguracionAmbiente
WHERE IdProyecto = @IdProj
ORDER BY Ambiente, Componente, ClaveConfig;";
        cmd.Parameters.AddWithValue("@Cod", codigoProyecto);
        cmd.Parameters.AddWithValue("@IdEjec", (object?)idEjecucion ?? DBNull.Value);

        await using var rdr = await cmd.ExecuteReaderAsync(ct);
        var project = (await ReadAllRowsAsync(rdr, ct)).FirstOrDefault();
        await rdr.NextResultAsync(ct);
        var exec = (await ReadAllRowsAsync(rdr, ct)).FirstOrDefault();
        await rdr.NextResultAsync(ct);
        var results = await ReadAllRowsAsync(rdr, ct);
        await rdr.NextResultAsync(ct);
        var envCfgs = await ReadAllRowsAsync(rdr, ct);
        return (project, exec, results, envCfgs);
    }

    private static string Trunc(string s, int max) => s.Length > max ? s[..max] : s;

    // ========================================================================
    // PORTAL RBAC, AUTENTICACIÓN, GESTIÓN DE USUARIOS Y ELIMINACIÓN DE PROYECTO
    // ========================================================================

    public async Task EnsureInitialAdminPasswordAsync(string adminLogin, string initialPassword, CancellationToken ct = default)
    {
        await using var conn = await OpenAsync(ct);
        await using var cmd = conn.CreateCommand();
        cmd.CommandText = @"
IF COL_LENGTH('sec.Usuario', 'PasswordHash') IS NOT NULL
BEGIN
    UPDATE sec.Usuario
    SET PasswordHash = @Hash, DebeCambiarClave = 1
    WHERE LoginCorporativo = @Login AND (PasswordHash IS NULL OR LTRIM(RTRIM(PasswordHash)) = N'');
END";
        cmd.Parameters.AddWithValue("@Hash", SipeAgentBrain.Server.Services.PortalAuthService.HashPassword(initialPassword));
        cmd.Parameters.AddWithValue("@Login", adminLogin);
        await cmd.ExecuteNonQueryAsync(ct);
    }

    public async Task<(string? RawToken, PortalUserInfo? User, string? Error)> AuthenticatePortalUserAsync(string loginInput, string password, CancellationToken ct = default)
    {
        var clean = (loginInput ?? "").Trim();
        if (string.IsNullOrWhiteSpace(clean) || string.IsNullOrWhiteSpace(password))
            return (null, null, "Ingresa usuario y contraseña.");

        await using var conn = await OpenAsync(ct);
        await using var cmd = conn.CreateCommand();
        cmd.CommandText = @"
SELECT TOP 1
    u.IdUsuario,
    u.LoginCorporativo,
    u.NombreCompleto,
    u.Correo,
    u.Activo,
    u.PasswordHash,
    u.DebeCambiarClave,
    CASE
        WHEN EXISTS (
            SELECT 1 FROM sec.UsuarioProyectoRol upr
            INNER JOIN sec.Rol r ON r.IdRol = upr.IdRol
            WHERE upr.IdUsuario = u.IdUsuario AND upr.Activo = 1 AND r.CodigoRol = 'ADMIN'
        ) THEN 'ADMIN'
        ELSE 'VIEWER'
    END AS CodigoRol
FROM sec.Usuario u
WHERE LOWER(u.LoginCorporativo) = LOWER(@Login)
   OR LOWER(u.LoginCorporativo) = LOWER(N'DOMSIPECOM\' + @Login)
   OR (u.Correo IS NOT NULL AND LOWER(u.Correo) = LOWER(@Login));";
        cmd.Parameters.AddWithValue("@Login", clean);

        await using var rdr = await cmd.ExecuteReaderAsync(ct);
        var row = (await ReadAllRowsAsync(rdr, ct)).FirstOrDefault();
        await rdr.CloseAsync();

        if (row is null)
            return (null, null, "Usuario o contraseña incorrectos.");

        if (row["Activo"] is not true)
            return (null, null, "Tu cuenta está desactivada. Contacta al Administrador.");

        var storedHash = row["PasswordHash"]?.ToString();
        if (!SipeAgentBrain.Server.Services.PortalAuthService.VerifyPassword(password, storedHash))
            return (null, null, "Usuario o contraseña incorrectos.");

        var idUsuario = Convert.ToInt32(row["IdUsuario"]);
        var (rawToken, tokenHash) = SipeAgentBrain.Server.Services.PortalAuthService.GenerateSessionToken();

        await using var ins = conn.CreateCommand();
        ins.CommandText = @"
INSERT INTO sec.SesionPortal (TokenHash, IdUsuario, FechaExpiracionUtc, Revocada)
VALUES (@Hash, @IdUsuario, DATEADD(HOUR, 12, SYSUTCDATETIME()), 0);";
        ins.Parameters.AddWithValue("@Hash", tokenHash);
        ins.Parameters.AddWithValue("@IdUsuario", idUsuario);
        await ins.ExecuteNonQueryAsync(ct);

        var rol = row["CodigoRol"]?.ToString() ?? "VIEWER";
        var user = new PortalUserInfo(
            idUsuario,
            row["LoginCorporativo"]?.ToString() ?? clean,
            row["NombreCompleto"]?.ToString() ?? clean,
            row["Correo"]?.ToString(),
            rol,
            string.Equals(rol, "ADMIN", StringComparison.OrdinalIgnoreCase),
            row["DebeCambiarClave"] is true);

        return (rawToken, user, null);
    }

    public async Task<PortalUserInfo?> GetSessionUserAsync(string? rawToken, CancellationToken ct = default)
    {
        if (string.IsNullOrWhiteSpace(rawToken)) return null;
        var tokenHash = SipeAgentBrain.Server.Services.PortalAuthService.HashToken(rawToken);

        await using var conn = await OpenAsync(ct);
        await using var cmd = conn.CreateCommand();
        cmd.CommandText = @"
SELECT TOP 1
    u.IdUsuario,
    u.LoginCorporativo,
    u.NombreCompleto,
    u.Correo,
    u.DebeCambiarClave,
    CASE
        WHEN EXISTS (
            SELECT 1 FROM sec.UsuarioProyectoRol upr
            INNER JOIN sec.Rol r ON r.IdRol = upr.IdRol
            WHERE upr.IdUsuario = u.IdUsuario AND upr.Activo = 1 AND r.CodigoRol = 'ADMIN'
        ) THEN 'ADMIN'
        ELSE 'VIEWER'
    END AS CodigoRol
FROM sec.SesionPortal s
INNER JOIN sec.Usuario u ON u.IdUsuario = s.IdUsuario
WHERE s.TokenHash = @Hash
  AND s.Revocada = 0
  AND s.FechaExpiracionUtc > SYSUTCDATETIME()
  AND u.Activo = 1;";
        cmd.Parameters.AddWithValue("@Hash", tokenHash);

        await using var rdr = await cmd.ExecuteReaderAsync(ct);
        var row = (await ReadAllRowsAsync(rdr, ct)).FirstOrDefault();
        if (row is null) return null;

        var rol = row["CodigoRol"]?.ToString() ?? "VIEWER";
        return new PortalUserInfo(
            Convert.ToInt32(row["IdUsuario"]),
            row["LoginCorporativo"]?.ToString() ?? "",
            row["NombreCompleto"]?.ToString() ?? "",
            row["Correo"]?.ToString(),
            rol,
            string.Equals(rol, "ADMIN", StringComparison.OrdinalIgnoreCase),
            row["DebeCambiarClave"] is true);
    }

    public async Task RevokeSessionAsync(string? rawToken, CancellationToken ct = default)
    {
        if (string.IsNullOrWhiteSpace(rawToken)) return;
        var tokenHash = SipeAgentBrain.Server.Services.PortalAuthService.HashToken(rawToken);
        await using var conn = await OpenAsync(ct);
        await using var cmd = conn.CreateCommand();
        cmd.CommandText = "UPDATE sec.SesionPortal SET Revocada = 1 WHERE TokenHash = @Hash;";
        cmd.Parameters.AddWithValue("@Hash", tokenHash);
        await cmd.ExecuteNonQueryAsync(ct);
    }

    public async Task<(bool Ok, string? Error)> ChangeOwnPasswordAsync(int idUsuario, string currentPassword, string newPassword, CancellationToken ct = default)
    {
        var (valid, err) = SipeAgentBrain.Server.Services.PortalAuthService.ValidatePasswordPolicy(newPassword);
        if (!valid)
            return (false, err);

        await using var conn = await OpenAsync(ct);
        await using var getCmd = conn.CreateCommand();
        getCmd.CommandText = "SELECT PasswordHash FROM sec.Usuario WHERE IdUsuario = @Id AND Activo = 1;";
        getCmd.Parameters.AddWithValue("@Id", idUsuario);
        var stored = (await getCmd.ExecuteScalarAsync(ct))?.ToString();

        if (!SipeAgentBrain.Server.Services.PortalAuthService.VerifyPassword(currentPassword, stored))
            return (false, "La contraseña actual es incorrecta.");

        var newHash = SipeAgentBrain.Server.Services.PortalAuthService.HashPassword(newPassword);
        await using var upd = conn.CreateCommand();
        upd.CommandText = @"
UPDATE sec.Usuario SET PasswordHash = @Hash, DebeCambiarClave = 0 WHERE IdUsuario = @Id;
UPDATE sec.SesionPortal SET Revocada = 1 WHERE IdUsuario = @Id;";
        upd.Parameters.AddWithValue("@Hash", newHash);
        upd.Parameters.AddWithValue("@Id", idUsuario);
        await upd.ExecuteNonQueryAsync(ct);
        return (true, null);
    }

    public async Task<List<Dictionary<string, object?>>> ListPortalUsersAsync(CancellationToken ct = default)
    {
        await using var conn = await OpenAsync(ct);
        await using var cmd = conn.CreateCommand();
        cmd.CommandText = @"
SELECT
    u.IdUsuario,
    u.LoginCorporativo,
    u.NombreCompleto,
    u.Correo,
    u.AuthProvider,
    u.Activo,
    u.DebeCambiarClave,
    CAST(CASE WHEN u.PasswordHash IS NOT NULL AND LTRIM(RTRIM(u.PasswordHash)) <> N'' THEN 1 ELSE 0 END AS BIT) AS TieneAccesoPortal,
    CASE
        WHEN EXISTS (
            SELECT 1 FROM sec.UsuarioProyectoRol upr
            INNER JOIN sec.Rol r ON r.IdRol = upr.IdRol
            WHERE upr.IdUsuario = u.IdUsuario AND upr.Activo = 1 AND r.CodigoRol = 'ADMIN'
        ) THEN 'ADMIN'
        ELSE 'VIEWER'
    END AS CodigoRol,
    u.FechaCreacionUtc
FROM sec.Usuario u
WHERE u.AuthProvider <> 'SYSTEM'
ORDER BY CASE WHEN EXISTS (
            SELECT 1 FROM sec.UsuarioProyectoRol upr
            INNER JOIN sec.Rol r ON r.IdRol = upr.IdRol
            WHERE upr.IdUsuario = u.IdUsuario AND upr.Activo = 1 AND r.CodigoRol = 'ADMIN'
        ) THEN 0 ELSE 1 END, u.LoginCorporativo;";
        await using var rdr = await cmd.ExecuteReaderAsync(ct);
        return await ReadAllRowsAsync(rdr, ct);
    }

    public async Task<Dictionary<string, object?>> CreatePortalUserAsync(
        string loginCorporativo, string nombreCompleto, string? correo, string codigoRol, string password, string actorLogin, CancellationToken ct = default)
    {
        var login = (loginCorporativo ?? "").Trim();
        var nombre = (nombreCompleto ?? "").Trim();
        var rol = string.Equals(codigoRol, "ADMIN", StringComparison.OrdinalIgnoreCase) ? "ADMIN" : "VIEWER";
        if (string.IsNullOrWhiteSpace(login) || string.IsNullOrWhiteSpace(nombre))
            throw new ArgumentException("LoginCorporativo y NombreCompleto son obligatorios.");
        var (pwdOk, pwdErr) = SipeAgentBrain.Server.Services.PortalAuthService.ValidatePasswordPolicy(password);
        if (!pwdOk)
            throw new ArgumentException(pwdErr);

        var pwdHash = SipeAgentBrain.Server.Services.PortalAuthService.HashPassword(password);

        await using var conn = await OpenAsync(ct);
        await using var tx = (SqlTransaction)await conn.BeginTransactionAsync(ct);
        try
        {
            await using var cmd = conn.CreateCommand();
            cmd.Transaction = tx;
            cmd.CommandText = @"
DECLARE @IdActor INT = (SELECT TOP 1 IdUsuario FROM sec.Usuario WHERE LoginCorporativo = @ActorLogin);
DECLARE @IdUser INT = (SELECT TOP 1 IdUsuario FROM sec.Usuario WHERE LOWER(LoginCorporativo) = LOWER(@Login));

IF @IdUser IS NULL
BEGIN
    INSERT INTO sec.Usuario (LoginCorporativo, NombreCompleto, Correo, AuthProvider, Activo, PasswordHash, DebeCambiarClave)
    VALUES (@Login, @Nombre, @Correo, 'ACTIVE_DIRECTORY', 1, @Hash, 1);
    SET @IdUser = SCOPE_IDENTITY();
END
ELSE
BEGIN
    UPDATE sec.Usuario
    SET NombreCompleto = @Nombre,
        Correo = COALESCE(@Correo, Correo),
        Activo = 1,
        PasswordHash = @Hash,
        DebeCambiarClave = 1
    WHERE IdUsuario = @IdUser;
END

DECLARE @IdRol INT = (SELECT IdRol FROM sec.Rol WHERE CodigoRol = @Rol);
UPDATE sec.UsuarioProyectoRol SET Activo = 0 WHERE IdUsuario = @IdUser AND IdProyecto IS NULL;

IF EXISTS (SELECT 1 FROM sec.UsuarioProyectoRol WHERE IdUsuario = @IdUser AND IdRol = @IdRol AND IdProyecto IS NULL)
    UPDATE sec.UsuarioProyectoRol SET Activo = 1 WHERE IdUsuario = @IdUser AND IdRol = @IdRol AND IdProyecto IS NULL;
ELSE
    INSERT INTO sec.UsuarioProyectoRol (IdUsuario, IdRol, IdProyecto, Activo) VALUES (@IdUser, @IdRol, NULL, 1);

INSERT INTO sec.AuditoriaEvento (IdUsuario, IdProyecto, Origen, Entidad, IdEntidad, Accion, Resumen)
VALUES (@IdActor, NULL, 'WEB', 'sec.Usuario', CAST(@IdUser AS VARCHAR(80)), 'INSERT', N'Acceso Portal otorgado a ' + @Login + N' con rol ' + @Rol);

SELECT @IdUser AS IdUsuario, @Login AS LoginCorporativo, @Rol AS CodigoRol;";
            cmd.Parameters.AddWithValue("@ActorLogin", actorLogin);
            cmd.Parameters.AddWithValue("@Login", Trunc(login, 150));
            cmd.Parameters.AddWithValue("@Nombre", Trunc(nombre, 150));
            cmd.Parameters.AddWithValue("@Correo", string.IsNullOrWhiteSpace(correo) ? DBNull.Value : Trunc(correo.Trim(), 150));
            cmd.Parameters.AddWithValue("@Hash", pwdHash);
            cmd.Parameters.AddWithValue("@Rol", rol);

            await using var rdr = await cmd.ExecuteReaderAsync(ct);
            var row = (await ReadAllRowsAsync(rdr, ct)).First();
            await rdr.CloseAsync();
            await tx.CommitAsync(ct);
            return row;
        }
        catch { await tx.RollbackAsync(ct); throw; }
    }

    public async Task<Dictionary<string, object?>> UpdatePortalUserAsync(
        int idUsuario, string? nombreCompleto, string? correo, string? codigoRol, bool? activo, string? newPassword, string actorLogin, CancellationToken ct = default)
    {
        if (!string.IsNullOrWhiteSpace(newPassword))
        {
            var (pwdOk, pwdErr) = SipeAgentBrain.Server.Services.PortalAuthService.ValidatePasswordPolicy(newPassword);
            if (!pwdOk)
                throw new ArgumentException(pwdErr);
        }

        var rol = string.IsNullOrWhiteSpace(codigoRol)
            ? null
            : (string.Equals(codigoRol, "ADMIN", StringComparison.OrdinalIgnoreCase) ? "ADMIN" : "VIEWER");

        var pwdHash = string.IsNullOrWhiteSpace(newPassword)
            ? null
            : SipeAgentBrain.Server.Services.PortalAuthService.HashPassword(newPassword);

        await using var conn = await OpenAsync(ct);
        await using var tx = (SqlTransaction)await conn.BeginTransactionAsync(ct);
        try
        {
            // Protección: no permitir dejar el sistema sin al menos 1 ADMIN activo
            if (activo == false || string.Equals(rol, "VIEWER", StringComparison.OrdinalIgnoreCase))
            {
                await using var chk = conn.CreateCommand();
                chk.Transaction = tx;
                chk.CommandText = @"
SELECT COUNT(DISTINCT u.IdUsuario)
FROM sec.Usuario u
INNER JOIN sec.UsuarioProyectoRol upr ON upr.IdUsuario = u.IdUsuario AND upr.Activo = 1
INNER JOIN sec.Rol r ON r.IdRol = upr.IdRol AND r.CodigoRol = 'ADMIN'
WHERE u.Activo = 1 AND u.IdUsuario <> @IdUser;";
                chk.Parameters.AddWithValue("@IdUser", idUsuario);
                var otherAdmins = Convert.ToInt32(await chk.ExecuteScalarAsync(ct));
                if (otherAdmins == 0)
                    throw new InvalidOperationException("No puedes desactivar ni degradar al único Administrador activo del portal.");
            }

            await using var cmd = conn.CreateCommand();
            cmd.Transaction = tx;
            cmd.CommandText = @"
DECLARE @IdActor INT = (SELECT TOP 1 IdUsuario FROM sec.Usuario WHERE LoginCorporativo = @ActorLogin);
DECLARE @Login NVARCHAR(150) = (SELECT LoginCorporativo FROM sec.Usuario WHERE IdUsuario = @IdUser);
IF @Login IS NULL THROW 50004, 'Usuario no encontrado.', 1;

UPDATE sec.Usuario
SET NombreCompleto   = COALESCE(@Nombre, NombreCompleto),
    Correo           = COALESCE(@Correo, Correo),
    Activo           = COALESCE(@Activo, Activo),
    PasswordHash     = COALESCE(@Hash, PasswordHash),
    DebeCambiarClave = CASE WHEN @Hash IS NOT NULL THEN 1 ELSE DebeCambiarClave END
WHERE IdUsuario = @IdUser;

IF @Rol IS NOT NULL
BEGIN
    DECLARE @IdRol INT = (SELECT IdRol FROM sec.Rol WHERE CodigoRol = @Rol);
    UPDATE sec.UsuarioProyectoRol SET Activo = 0 WHERE IdUsuario = @IdUser AND IdProyecto IS NULL;
    IF EXISTS (SELECT 1 FROM sec.UsuarioProyectoRol WHERE IdUsuario = @IdUser AND IdRol = @IdRol AND IdProyecto IS NULL)
        UPDATE sec.UsuarioProyectoRol SET Activo = 1 WHERE IdUsuario = @IdUser AND IdRol = @IdRol AND IdProyecto IS NULL;
    ELSE
        INSERT INTO sec.UsuarioProyectoRol (IdUsuario, IdRol, IdProyecto, Activo) VALUES (@IdUser, @IdRol, NULL, 1);
END

IF @Activo = 0 OR @Hash IS NOT NULL
    UPDATE sec.SesionPortal SET Revocada = 1 WHERE IdUsuario = @IdUser;

INSERT INTO sec.AuditoriaEvento (IdUsuario, IdProyecto, Origen, Entidad, IdEntidad, Accion, Resumen)
VALUES (@IdActor, NULL, 'WEB', 'sec.Usuario', CAST(@IdUser AS VARCHAR(80)), 'UPDATE', N'Usuario actualizado: ' + @Login + COALESCE(N' | Rol: ' + @Rol, N'') + CASE WHEN @Activo = 0 THEN N' | DESACTIVADO' WHEN @Activo = 1 THEN N' | ACTIVO' ELSE N'' END);

SELECT @IdUser AS IdUsuario, @Login AS LoginCorporativo;";
            cmd.Parameters.AddWithValue("@ActorLogin", actorLogin);
            cmd.Parameters.AddWithValue("@IdUser", idUsuario);
            cmd.Parameters.AddWithValue("@Nombre", string.IsNullOrWhiteSpace(nombreCompleto) ? DBNull.Value : Trunc(nombreCompleto.Trim(), 150));
            cmd.Parameters.AddWithValue("@Correo", string.IsNullOrWhiteSpace(correo) ? DBNull.Value : Trunc(correo.Trim(), 150));
            cmd.Parameters.AddWithValue("@Activo", activo.HasValue ? activo.Value : DBNull.Value);
            cmd.Parameters.AddWithValue("@Hash", (object?)pwdHash ?? DBNull.Value);
            cmd.Parameters.AddWithValue("@Rol", (object?)rol ?? DBNull.Value);

            await using var rdr = await cmd.ExecuteReaderAsync(ct);
            var row = (await ReadAllRowsAsync(rdr, ct)).First();
            await rdr.CloseAsync();
            await tx.CommitAsync(ct);
            return row;
        }
        catch { await tx.RollbackAsync(ct); throw; }
    }

    public async Task<Dictionary<string, object?>> DeleteProjectAsync(string codigoProyecto, string actorLogin, CancellationToken ct = default)
    {
        await using var conn = await OpenAsync(ct);
        await using var tx = (SqlTransaction)await conn.BeginTransactionAsync(ct);
        try
        {
            await using var cmd = conn.CreateCommand();
            cmd.Transaction = tx;
            cmd.CommandText = @"
DECLARE @IdProyecto INT = (SELECT IdProyecto FROM core.Proyecto WHERE CodigoProyecto = @Cod);
IF @IdProyecto IS NULL THROW 50004, 'Proyecto no encontrado.', 1;

DECLARE @NombreApp NVARCHAR(150) = (SELECT NombreAplicacion FROM core.Proyecto WHERE IdProyecto = @IdProyecto);
DECLARE @IdActor INT = (SELECT TOP 1 IdUsuario FROM sec.Usuario WHERE LoginCorporativo = @ActorLogin);

IF OBJECT_ID(N'qa.ResultadoCasoEjecucion', N'U') IS NOT NULL
    DELETE FROM qa.ResultadoCasoEjecucion
    WHERE IdEjecucion IN (SELECT IdEjecucion FROM qa.EjecucionPrueba WHERE IdProyecto = @IdProyecto)
       OR IdCaso IN (SELECT IdCaso FROM qa.CasoPrueba WHERE IdSuite IN (SELECT IdSuite FROM qa.SuitePrueba WHERE IdProyecto = @IdProyecto));

IF OBJECT_ID(N'qa.EjecucionPrueba', N'U') IS NOT NULL
    DELETE FROM qa.EjecucionPrueba WHERE IdProyecto = @IdProyecto;

DELETE FROM qa.ChecklistOperativo WHERE IdSuite IN (SELECT IdSuite FROM qa.SuitePrueba WHERE IdProyecto = @IdProyecto);
DELETE FROM qa.CasoPrueba WHERE IdSuite IN (SELECT IdSuite FROM qa.SuitePrueba WHERE IdProyecto = @IdProyecto);
DELETE FROM qa.SuitePrueba WHERE IdProyecto = @IdProyecto;

DELETE FROM ops.IncidenteHallazgo
WHERE IdIncidente IN (SELECT IdIncidente FROM ops.IncidenteRCA WHERE IdProyecto = @IdProyecto)
   OR IdHallazgo IN (SELECT IdHallazgo FROM brain.HallazgoTecnico WHERE IdProyecto = @IdProyecto);

DELETE FROM ops.IncidenteRCA WHERE IdProyecto = @IdProyecto;
DELETE FROM brain.HallazgoTecnico WHERE IdProyecto = @IdProyecto;
DELETE FROM brain.Aprendizaje WHERE IdProyecto = @IdProyecto;
DELETE FROM brain.Directiva WHERE IdProyecto = @IdProyecto;
DELETE FROM core.ConfiguracionAmbiente WHERE IdProyecto = @IdProyecto;
DELETE FROM core.Repositorio WHERE IdProyecto = @IdProyecto;
UPDATE prompt.PromptMaestro SET IdProyecto = NULL WHERE IdProyecto = @IdProyecto;
DELETE FROM sec.UsuarioProyectoRol WHERE IdProyecto = @IdProyecto;
UPDATE sec.AuditoriaEvento SET IdProyecto = NULL WHERE IdProyecto = @IdProyecto;
DELETE FROM core.Proyecto WHERE IdProyecto = @IdProyecto;

INSERT INTO sec.AuditoriaEvento (IdUsuario, IdProyecto, Origen, Entidad, IdEntidad, Accion, Resumen)
VALUES (@IdActor, NULL, 'WEB', 'core.Proyecto', @Cod, 'DELETE', N'Proyecto eliminado desde Portal por ADMIN: ' + @Cod + N' (' + ISNULL(@NombreApp, N'') + N')');

SELECT @Cod AS CodigoProyecto, @NombreApp AS NombreAplicacion, CAST(1 AS BIT) AS Eliminado;";
            cmd.Parameters.AddWithValue("@Cod", codigoProyecto);
            cmd.Parameters.AddWithValue("@ActorLogin", actorLogin);

            await using var rdr = await cmd.ExecuteReaderAsync(ct);
            var row = (await ReadAllRowsAsync(rdr, ct)).First();
            await rdr.CloseAsync();
            await tx.CommitAsync(ct);
            return row;
        }
        catch { await tx.RollbackAsync(ct); throw; }
    }

    // ========================================================================
    // RECUPERACIÓN SEGURA DE USUARIO Y CONTRASEÑA (OWASP ANTI-ENUMERACIÓN)
    // ========================================================================

    public async Task<(bool Found, int IdUsuario, string LoginCorporativo, string NombreCompleto, string? Correo, int IdSolicitud)> CreateRecoveryRequestAsync(
        string identifier, string tipoSolicitud, string ipSolicitante, CancellationToken ct = default)
    {
        var clean = (identifier ?? "").Trim();
        var tipo = string.Equals(tipoSolicitud, "USERNAME", StringComparison.OrdinalIgnoreCase) ? "USERNAME" : "PASSWORD";
        if (string.IsNullOrWhiteSpace(clean) || clean.Length > 150)
            return (false, 0, "", "", null, 0);

        await using var conn = await OpenAsync(ct);
        await using var cmd = conn.CreateCommand();
        cmd.CommandText = @"
SELECT TOP 1 IdUsuario, LoginCorporativo, NombreCompleto, Correo
FROM sec.Usuario
WHERE Activo = 1 AND AuthProvider <> 'SYSTEM'
  AND (
      LOWER(LoginCorporativo) = LOWER(@Ident)
      OR LOWER(LoginCorporativo) = LOWER(N'DOMSIPECOM\' + @Ident)
      OR (Correo IS NOT NULL AND LOWER(Correo) = LOWER(@Ident))
  );";
        cmd.Parameters.AddWithValue("@Ident", clean);

        await using var rdr = await cmd.ExecuteReaderAsync(ct);
        var row = (await ReadAllRowsAsync(rdr, ct)).FirstOrDefault();
        await rdr.CloseAsync();
        if (row is null)
            return (false, 0, "", "", null, 0);

        var idUsuario = Convert.ToInt32(row["IdUsuario"]);
        var login = row["LoginCorporativo"]?.ToString() ?? "";
        var nombre = row["NombreCompleto"]?.ToString() ?? "";
        var correo = row["Correo"]?.ToString();

        // Evitar duplicación por spam si ya existe una solicitud PENDIENTE reciente (< 2 min)
        await using var ins = conn.CreateCommand();
        ins.CommandText = @"
DECLARE @ExistingId INT = (
    SELECT TOP 1 IdSolicitud FROM sec.SolicitudRecuperacion
    WHERE IdUsuario = @IdUser AND TipoSolicitud = @Tipo AND Estado = 'PENDIENTE'
      AND FechaSolicitudUtc > DATEADD(MINUTE, -2, SYSUTCDATETIME())
    ORDER BY IdSolicitud DESC
);
IF @ExistingId IS NULL
BEGIN
    INSERT INTO sec.SolicitudRecuperacion (IdUsuario, TipoSolicitud, IpSolicitante, Estado)
    VALUES (@IdUser, @Tipo, @Ip, 'PENDIENTE');
    SET @ExistingId = SCOPE_IDENTITY();

    INSERT INTO sec.AuditoriaEvento (IdUsuario, IdProyecto, Origen, Entidad, IdEntidad, Accion, Resumen)
    VALUES (@IdUser, NULL, 'WEB', 'sec.SolicitudRecuperacion', CAST(@ExistingId AS VARCHAR(80)), 'INSERT',
            N'Solicitud de recuperación (' + @Tipo + N') registrada desde IP ' + ISNULL(@Ip, N'unknown'));
END
SELECT @ExistingId;";
        ins.Parameters.AddWithValue("@IdUser", idUsuario);
        ins.Parameters.AddWithValue("@Tipo", tipo);
        ins.Parameters.AddWithValue("@Ip", Trunc(ipSolicitante ?? "unknown", 64));
        var idSol = Convert.ToInt32(await ins.ExecuteScalarAsync(ct));

        return (true, idUsuario, login, nombre, correo, idSol);
    }

    public async Task<(string RawToken, string LoginCorporativo, string NombreCompleto, string? Correo, DateTime ExpiresUtc)> IssuePasswordResetTokenAsync(
        int idUsuario, int? creadoPorIdUsuario, int? idSolicitud, string ipSolicitante, string actorLogin, CancellationToken ct = default)
    {
        var (rawToken, tokenHash) = SipeAgentBrain.Server.Services.PortalAuthService.GenerateSessionToken();

        await using var conn = await OpenAsync(ct);
        await using var tx = (SqlTransaction)await conn.BeginTransactionAsync(ct);
        try
        {
            await using var cmd = conn.CreateCommand();
            cmd.Transaction = tx;
            cmd.CommandText = @"
DECLARE @Login NVARCHAR(150), @Nombre NVARCHAR(150), @Correo NVARCHAR(150), @Activo BIT;
SELECT @Login = LoginCorporativo, @Nombre = NombreCompleto, @Correo = Correo, @Activo = Activo
FROM sec.Usuario WHERE IdUsuario = @IdUser;
IF @Login IS NULL OR @Activo <> 1 THROW 50004, 'Usuario no encontrado o inactivo.', 1;

-- Invalidar tokens previos sin usar del mismo usuario
UPDATE sec.TokenRecuperacion SET Usado = 1, FechaUsoUtc = SYSUTCDATETIME()
WHERE IdUsuario = @IdUser AND Usado = 0;

DECLARE @Exp DATETIME2(0) = DATEADD(MINUTE, 15, SYSUTCDATETIME());
INSERT INTO sec.TokenRecuperacion (TokenHash, IdUsuario, CreadoPor, IpSolicitante, FechaExpiracionUtc, Usado)
VALUES (@Hash, @IdUser, @CreadoPor, @Ip, @Exp, 0);

IF @IdSol IS NOT NULL
BEGIN
    UPDATE sec.SolicitudRecuperacion
    SET Estado = 'ATENDIDA', AtendidoPor = @CreadoPor, FechaAtencionUtc = SYSUTCDATETIME()
    WHERE IdSolicitud = @IdSol AND Estado = 'PENDIENTE';
END

DECLARE @IdActor INT = COALESCE(@CreadoPor, (SELECT TOP 1 IdUsuario FROM sec.Usuario WHERE LoginCorporativo = @ActorLogin));
INSERT INTO sec.AuditoriaEvento (IdUsuario, IdProyecto, Origen, Entidad, IdEntidad, Accion, Resumen)
VALUES (@IdActor, NULL, 'WEB', 'sec.TokenRecuperacion', CAST(@IdUser AS VARCHAR(80)), 'INSERT',
        N'Enlace seguro de restablecimiento (15 min) emitido para ' + @Login);

SELECT @Login AS LoginCorporativo, @Nombre AS NombreCompleto, @Correo AS Correo, @Exp AS ExpiresUtc;";
            cmd.Parameters.AddWithValue("@IdUser", idUsuario);
            cmd.Parameters.AddWithValue("@CreadoPor", (object?)creadoPorIdUsuario ?? DBNull.Value);
            cmd.Parameters.AddWithValue("@Hash", tokenHash);
            cmd.Parameters.AddWithValue("@Ip", Trunc(ipSolicitante ?? "unknown", 64));
            cmd.Parameters.AddWithValue("@IdSol", (object?)idSolicitud ?? DBNull.Value);
            cmd.Parameters.AddWithValue("@ActorLogin", actorLogin);

            await using var rdr = await cmd.ExecuteReaderAsync(ct);
            var row = (await ReadAllRowsAsync(rdr, ct)).First();
            await rdr.CloseAsync();
            await tx.CommitAsync(ct);

            return (
                rawToken,
                row["LoginCorporativo"]?.ToString() ?? "",
                row["NombreCompleto"]?.ToString() ?? "",
                row["Correo"]?.ToString(),
                Convert.ToDateTime(row["ExpiresUtc"])
            );
        }
        catch { await tx.RollbackAsync(ct); throw; }
    }

    public async Task<(bool Ok, string? Error, string? LoginCorporativo)> ResetPasswordWithTokenAsync(
        string rawToken, string newPassword, string ipSolicitante, CancellationToken ct = default)
    {
        if (string.IsNullOrWhiteSpace(rawToken) || rawToken.Length < 20 || rawToken.Length > 128)
            return (false, "El enlace o token de restablecimiento es inválido o ha expirado.", null);

        var (policyOk, policyErr) = SipeAgentBrain.Server.Services.PortalAuthService.ValidatePasswordPolicy(newPassword);
        if (!policyOk)
            return (false, policyErr, null);

        var tokenHash = SipeAgentBrain.Server.Services.PortalAuthService.HashToken(rawToken.Trim());
        var newHash = SipeAgentBrain.Server.Services.PortalAuthService.HashPassword(newPassword);

        await using var conn = await OpenAsync(ct);
        await using var tx = (SqlTransaction)await conn.BeginTransactionAsync(ct);
        try
        {
            await using var cmd = conn.CreateCommand();
            cmd.Transaction = tx;
            cmd.CommandText = @"
DECLARE @IdUser INT, @Login NVARCHAR(150);
SELECT TOP 1 @IdUser = t.IdUsuario, @Login = u.LoginCorporativo
FROM sec.TokenRecuperacion t WITH (UPDLOCK, ROWLOCK)
INNER JOIN sec.Usuario u ON u.IdUsuario = t.IdUsuario
WHERE t.TokenHash = @Hash
  AND t.Usado = 0
  AND t.FechaExpiracionUtc > SYSUTCDATETIME()
  AND u.Activo = 1;

IF @IdUser IS NULL
BEGIN
    SELECT CAST(0 AS BIT) AS Ok, CAST(NULL AS NVARCHAR(150)) AS LoginCorporativo;
    RETURN;
END

UPDATE sec.TokenRecuperacion
SET Usado = 1, FechaUsoUtc = SYSUTCDATETIME()
WHERE TokenHash = @Hash;

UPDATE sec.Usuario
SET PasswordHash = @NewHash, DebeCambiarClave = 0
WHERE IdUsuario = @IdUser;

-- Revocar todas las sesiones activas previas tras restablecimiento
UPDATE sec.SesionPortal SET Revocada = 1 WHERE IdUsuario = @IdUser AND Revocada = 0;

-- Cerrar solicitudes pendientes de contraseña del usuario
UPDATE sec.SolicitudRecuperacion
SET Estado = 'ATENDIDA', FechaAtencionUtc = SYSUTCDATETIME()
WHERE IdUsuario = @IdUser AND TipoSolicitud = 'PASSWORD' AND Estado = 'PENDIENTE';

INSERT INTO sec.AuditoriaEvento (IdUsuario, IdProyecto, Origen, Entidad, IdEntidad, Accion, Resumen)
VALUES (@IdUser, NULL, 'WEB', 'sec.Usuario', CAST(@IdUser AS VARCHAR(80)), 'UPDATE',
        N'Contraseña restablecida mediante token de un solo uso desde IP ' + ISNULL(@Ip, N'unknown'));

SELECT CAST(1 AS BIT) AS Ok, @Login AS LoginCorporativo;";
            cmd.Parameters.AddWithValue("@Hash", tokenHash);
            cmd.Parameters.AddWithValue("@NewHash", newHash);
            cmd.Parameters.AddWithValue("@Ip", Trunc(ipSolicitante ?? "unknown", 64));

            await using var rdr = await cmd.ExecuteReaderAsync(ct);
            var row = (await ReadAllRowsAsync(rdr, ct)).First();
            await rdr.CloseAsync();
            await tx.CommitAsync(ct);

            var ok = row["Ok"] is true;
            if (!ok)
                return (false, "El enlace o token de restablecimiento es inválido o ha expirado.", null);

            return (true, null, row["LoginCorporativo"]?.ToString());
        }
        catch { await tx.RollbackAsync(ct); throw; }
    }

    public async Task<List<Dictionary<string, object?>>> ListPendingRecoveryRequestsAsync(CancellationToken ct = default)
    {
        await using var conn = await OpenAsync(ct);
        await using var cmd = conn.CreateCommand();
        cmd.CommandText = @"
SELECT
    s.IdSolicitud,
    s.IdUsuario,
    u.LoginCorporativo,
    u.NombreCompleto,
    u.Correo,
    s.TipoSolicitud,
    s.IpSolicitante,
    s.Estado,
    s.FechaSolicitudUtc
FROM sec.SolicitudRecuperacion s
INNER JOIN sec.Usuario u ON u.IdUsuario = s.IdUsuario
WHERE s.Estado = 'PENDIENTE'
ORDER BY s.FechaSolicitudUtc DESC;";
        await using var rdr = await cmd.ExecuteReaderAsync(ct);
        return await ReadAllRowsAsync(rdr, ct);
    }

    public async Task RejectRecoveryRequestAsync(int idSolicitud, int idAdmin, string actorLogin, CancellationToken ct = default)
    {
        await using var conn = await OpenAsync(ct);
        await using var cmd = conn.CreateCommand();
        cmd.CommandText = @"
UPDATE sec.SolicitudRecuperacion
SET Estado = 'RECHAZADA', AtendidoPor = @IdAdmin, FechaAtencionUtc = SYSUTCDATETIME()
WHERE IdSolicitud = @IdSol AND Estado = 'PENDIENTE';

INSERT INTO sec.AuditoriaEvento (IdUsuario, IdProyecto, Origen, Entidad, IdEntidad, Accion, Resumen)
VALUES (@IdAdmin, NULL, 'WEB', 'sec.SolicitudRecuperacion', CAST(@IdSol AS VARCHAR(80)), 'UPDATE',
        N'Solicitud de recuperación #' + CAST(@IdSol AS NVARCHAR(20)) + N' rechazada por ' + @ActorLogin);";
        cmd.Parameters.AddWithValue("@IdSol", idSolicitud);
        cmd.Parameters.AddWithValue("@IdAdmin", idAdmin);
        cmd.Parameters.AddWithValue("@ActorLogin", actorLogin);
        await cmd.ExecuteNonQueryAsync(ct);
    }
}

public record PortalUserInfo(int IdUsuario, string LoginCorporativo, string NombreCompleto, string? Correo, string CodigoRol, bool EsAdmin, bool DebeCambiarClave);

public record RepoItemInput(string NombreRepo, string? TipoCapa, string? RamaActiva, string? UltimoCommitHash, string? UltimoCommitMensaje, int? TotalArchivos, string? RamasNoFusionadasJson);
public record QaCaseInput(string CodigoTC, string Escenario, string? NombreCaso, string? TipoCaso, string? TipoPrueba, string? Modulo, string? Criticidad, string? TipoUsuario, string? EstadoCaso, string? Pasos, string? Validaciones, string? ResultadoEsperado, string? Observaciones, bool EsNuevo = true, bool EsAutomatizable = true, string? HerramientaAuto = null, bool EsCarga = false);
public record QaChecklistInput(string FaseTemporal, string ItemControl, string? Estado, string? CriterioVerificacion);
public record EnvConfigItemInput(string Componente, string ClaveConfig, string? ValorConfig, bool EsSecreto = false, string? ReferenciaVault = null, string? Observacion = null);
public record QaExecutionCaseResultInput(string CodigoTC, string Escenario, string? Funcionalidad, string? TipoPrueba, string? Criticidad, string? Precondiciones, string? DatosRequeridos, string? EstadoResultado, int? DuracionMs, string? DetallePasosJson, string? MensajeError, string? XmlEvidencia, string? Observaciones);
public record QaExecutionInput(string? Ambiente, string? AlcancePrueba, string? VersionInforme, string? EjecutorNombre, string? EjecutorCargo, string? RevisorNombre, string? RevisorCargo, string? Navegador, string? EstadoServiciosJson, string? ResumenEntornoJson, string? ConclusionEjecutiva, string? Dictamen, string? RutaInformeWord, List<QaExecutionCaseResultInput>? Resultados);
