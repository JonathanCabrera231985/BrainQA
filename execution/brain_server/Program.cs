using System.Text.Json;
using System.Text.Json.Nodes;
using SipeAgentBrain.Server.Data;
using SipeAgentBrain.Server.Mcp;
using SipeAgentBrain.Server.Services;

var isMcpStdio = args.Contains("--mcp", StringComparer.OrdinalIgnoreCase);

var config = new ConfigurationBuilder()
    .SetBasePath(AppContext.BaseDirectory)
    .AddJsonFile("appsettings.json", optional: true)
    .AddJsonFile(Path.Combine(Directory.GetCurrentDirectory(), "appsettings.json"), optional: true)
    .AddEnvironmentVariables("BRAIN_")
    .Build();

var connStr = config.GetConnectionString("BrainDb")
    ?? Environment.GetEnvironmentVariable("BRAIN_CONNECTION_STRING")
    ?? "Server=C50QWFRESE1MEDI;Database=SIPE_AGENT_BRAIN;Integrated Security=True;Encrypt=True;TrustServerCertificate=True;";

var defaultLogin = config["Server:DefaultLogin"]
    ?? (OperatingSystem.IsWindows() ? System.Security.Principal.WindowsIdentity.GetCurrent().Name : "SYSTEM\\MCP");

var repo = new BrainRepository(connStr);
var mcp = new McpHandler(repo, defaultLogin);

// ============================================================================
// MODO 1: SERVIDOR MCP NATIVO SOBRE STDIO (para Antigravity / Claude / Cursor)
// ============================================================================
if (isMcpStdio)
{
    using var stdin = Console.OpenStandardInput();
    using var reader = new StreamReader(stdin);
    using var stdout = Console.OpenStandardOutput();
    using var writer = new StreamWriter(stdout) { AutoFlush = true };

    while (await reader.ReadLineAsync() is { } line)
    {
        if (string.IsNullOrWhiteSpace(line)) continue;
        JsonNode? parsed = null;
        try { parsed = JsonNode.Parse(line); } catch { }
        var resp = await mcp.HandleRequestAsync(parsed, defaultLogin, CancellationToken.None);
        if (resp is not null)
        {
            await writer.WriteLineAsync(resp.ToJsonString());
        }
    }
    return;
}

// ============================================================================
// MODO 2: API REST + MCP SOBRE HTTP (para equipo técnico y agentes remotos)
// ============================================================================
var builder = WebApplication.CreateBuilder(args);
builder.Services.AddSingleton(repo);
builder.Services.AddSingleton(mcp);
builder.Services.AddCors(o => o.AddDefaultPolicy(p => p.AllowAnyOrigin().AllowAnyHeader().AllowAnyMethod()));

// Solo fijar Urls en ejecución standalone (fuera de IIS Hosting Module)
if (string.IsNullOrEmpty(Environment.GetEnvironmentVariable("ASPNETCORE_PORT"))
    && string.IsNullOrEmpty(Environment.GetEnvironmentVariable("ASPNETCORE_APPL_PATH")))
{
    var urls = config["Server:Urls"] ?? "http://0.0.0.0:5180";
    builder.WebHost.UseUrls(urls);
}

var app = builder.Build();

var httpsPort = int.TryParse(config["Server:HttpsPort"], out var cfgHttpsPort) ? cfgHttpsPort : 5443;

// Encabezados de seguridad HTTP y redirección automática del portal web a HTTPS
app.Use(async (ctx, next) =>
{
    ctx.Response.Headers["X-Content-Type-Options"] = "nosniff";
    ctx.Response.Headers["X-Frame-Options"] = "SAMEORIGIN";
    ctx.Response.Headers["Referrer-Policy"] = "strict-origin-when-cross-origin";

    if (ctx.Request.IsHttps)
    {
        ctx.Response.Headers["Strict-Transport-Security"] = "max-age=31536000; includeSubDomains";
    }
    else
    {
        var path = ctx.Request.Path.Value ?? "/";
        var accept = ctx.Request.Headers.Accept.ToString();
        var isApiOrMcp = path.StartsWith("/api/", StringComparison.OrdinalIgnoreCase)
            || path.Equals("/mcp", StringComparison.OrdinalIgnoreCase)
            || path.Equals("/health", StringComparison.OrdinalIgnoreCase)
            || path.EndsWith(".cer", StringComparison.OrdinalIgnoreCase);

        // Redirigir navegación de navegadores web (portal) de HTTP a HTTPS manteniendo compatibilidad MCP/API HTTP
        if (!isApiOrMcp && (path == "/" || path.Equals("/index.html", StringComparison.OrdinalIgnoreCase) || accept.Contains("text/html", StringComparison.OrdinalIgnoreCase)))
        {
            var host = ctx.Request.Host.Host;
            var target = $"https://{host}:{httpsPort}{ctx.Request.Path}{ctx.Request.QueryString}";
            ctx.Response.Redirect(target, permanent: false);
            return;
        }
    }

    await next();
});

app.UseCors();
app.UseDefaultFiles();
var contentTypes = new Microsoft.AspNetCore.StaticFiles.FileExtensionContentTypeProvider();
contentTypes.Mappings[".cer"] = "application/pkix-cert";
app.UseStaticFiles(new StaticFileOptions { ContentTypeProvider = contentTypes });

string ResolveLogin(HttpContext ctx) =>
    ctx.User?.Identity?.IsAuthenticated == true && !string.IsNullOrWhiteSpace(ctx.User.Identity.Name)
        ? ctx.User.Identity.Name!
        : (ctx.Request.Headers["X-User-Login"].FirstOrDefault() ?? defaultLogin);

app.MapGet("/health", async (BrainRepository r, CancellationToken ct) =>
    Results.Ok(await r.GetHealthAsync(ct)));

app.MapGet("/api/prompts", async (BrainRepository r, CancellationToken ct) =>
    Results.Ok(await r.ListPromptsAsync(ct)));

app.MapGet("/api/audit", async (int? top, BrainRepository r, CancellationToken ct) =>
    Results.Ok(await r.ListAuditEventsAsync(top ?? 30, ct)));

app.MapGet("/api/projects/{code}/incidents", async (string code, BrainRepository r, CancellationToken ct) =>
    Results.Ok(await r.ListIncidentsAsync(code, ct)));

app.MapGet("/api/projects", async (BrainRepository r, CancellationToken ct) =>
    Results.Ok(await r.ListProjectsAsync(ct)));

app.MapGet("/api/projects/{code}/brain", async (string code, int? maxAprendizajes, BrainRepository r, CancellationToken ct) =>
    Results.Ok(await r.GetProjectBrainAsync(code, maxAprendizajes ?? 25, ct)));

app.MapGet("/api/prompts/{code}", async (string code, string? dominio, BrainRepository r, CancellationToken ct) =>
    Results.Ok(await r.GetPromptAsync(code, dominio, ct)));

app.MapGet("/api/projects/{code}/qa/summary", async (string code, BrainRepository r, CancellationToken ct) =>
    Results.Ok(await r.GetQaSuiteSummaryAsync(code, ct)));

app.MapGet("/api/projects/{code}/qa/cases", async (string code, string? texto, string? tipoPrueba, string? criticidad, int? top, BrainRepository r, CancellationToken ct) =>
    Results.Ok(await r.SearchQaCasesAsync(code, texto, tipoPrueba, criticidad, top ?? 50, ct)));

app.MapPost("/api/learnings", async (LearningRequest req, HttpContext ctx, BrainRepository r, CancellationToken ct) =>
{
    var login = ResolveLogin(ctx);
    var res = await r.AddLearningAsync(
        req.CodigoProyecto,
        req.FechaRegistro ?? DateOnly.FromDateTime(DateTime.Now),
        req.TemaCorto,
        req.Descripcion,
        req.PorQueImporta,
        req.Categoria ?? "ARQUITECTURA",
        login,
        "API",
        ct);
    return Results.Ok(res);
});

app.MapPost("/api/ops/incidents", async (IncidentRequest req, HttpContext ctx, BrainRepository r, CancellationToken ct) =>
{
    var login = ResolveLogin(ctx);
    var res = await r.LogRcaIncidentAsync(
        req.CodigoProyecto,
        req.NumeroTicket,
        req.ComponenteAfectado,
        req.ResumenEjecutivo,
        req.CausasRaizMarkdown,
        req.MitigacionInmediata,
        req.HotfixDefinitivo,
        login,
        ct);
    return Results.Ok(res);
});

app.MapPost("/api/projects", async (ProjectRequest req, HttpContext ctx, BrainRepository r, CancellationToken ct) =>
{
    var login = ResolveLogin(ctx);
    return Results.Ok(await r.UpsertProjectAsync(req.CodigoCliente, req.NombreCliente, req.CodigoProyecto, req.NombreAplicacion, req.DominioNegocio ?? "GENERICO", req.ServidorAzureDevOps, req.RamaProductiva, login, ct));
});

app.MapPut("/api/projects/{code}/directives/{dirCode}", async (string code, string dirCode, DirectiveRequest req, HttpContext ctx, BrainRepository r, CancellationToken ct) =>
{
    var login = ResolveLogin(ctx);
    return Results.Ok(await r.UpsertDirectiveAsync(code, dirCode, req.Titulo, req.TipoDirectiva ?? "ARQUITECTURA_QA", req.RamaAnalizada, req.ContenidoMarkdown, login, ct));
});

app.MapPut("/api/projects/{code}/findings/{bugCode}", async (string code, string bugCode, FindingRequest req, HttpContext ctx, BrainRepository r, CancellationToken ct) =>
{
    var login = ResolveLogin(ctx);
    return Results.Ok(await r.UpsertFindingAsync(code, bugCode, req.ComponenteArchivoLinea, req.Severidad, req.Categoria, req.DescripcionTecnica, req.Estado ?? "ABIERTO", login, ct));
});

app.MapPost("/api/prompts/{code}/versions", async (string code, PromptVersionRequest req, HttpContext ctx, BrainRepository r, CancellationToken ct) =>
{
    var login = ResolveLogin(ctx);
    return Results.Ok(await r.UpdatePromptVersionAsync(code, req.Nombre, req.Categoria ?? "QA", req.NumeroVersion, req.ContenidoMarkdown, req.NotasCambio, login, ct));
});

app.MapGet("/api/projects/{code}/qa/export.xlsx", async (string code, BrainRepository r, CancellationToken ct) =>
{
    var data = await r.GetQaExportDataAsync(code, ct);
    if (data.Project is null || data.Suite is null) return Results.NotFound(new { error = $"No existe suite QA vigente para '{code}'" });
    var bytes = QaExcelExporter.BuildWorkbook(data.Project, data.Suite, data.Cases, data.Findings, data.Checklists);
    var fileName = $"QA_MPA_CLIENTE-{code}-{DateTime.Now:yyyyMMdd}.xlsx";
    return Results.File(bytes, "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet", fileName);
});

app.MapPost("/api/projects/{code}/qa/suite", async (string code, SaveQaSuiteRequest req, HttpContext ctx, BrainRepository r, CancellationToken ct) =>
    Results.Ok(await r.UpsertQaCasesAsync(code, req.NombreSuite, req.RamaCodigoBase, true, req.Casos ?? [], req.Checklists, ResolveLogin(ctx), ct)));

app.MapPost("/api/projects/{code}/qa/cases", async (string code, SaveQaSuiteRequest req, HttpContext ctx, BrainRepository r, CancellationToken ct) =>
    Results.Ok(await r.UpsertQaCasesAsync(code, req.NombreSuite, req.RamaCodigoBase, false, req.Casos ?? [], req.Checklists, ResolveLogin(ctx), ct)));

app.MapPost("/api/projects/{code}/repositories", async (string code, List<RepoItemInput> repos, HttpContext ctx, BrainRepository r, CancellationToken ct) =>
    Results.Ok(await r.SyncRepositoriesAsync(code, repos, ResolveLogin(ctx), ct)));

app.MapGet("/api/projects/{code}/environment", async (string code, string? ambiente, BrainRepository r, CancellationToken ct) =>
    Results.Ok(await r.GetProjectEnvironmentAsync(code, ambiente, ct)));

app.MapPost("/api/projects/{code}/environment", async (string code, UpsertEnvRequest req, HttpContext ctx, BrainRepository r, CancellationToken ct) =>
    Results.Ok(await r.UpsertProjectEnvironmentAsync(code, req.Ambiente ?? "QA", req.Configuraciones ?? [], ResolveLogin(ctx), ct)));

app.MapPost("/api/projects/{code}/qa/executions", async (string code, QaExecutionInput req, HttpContext ctx, BrainRepository r, CancellationToken ct) =>
    Results.Ok(await r.LogQaExecutionAsync(code, req, ResolveLogin(ctx), ct)));

app.MapGet("/api/projects/{code}/qa/executions/{id:int}/report.docx", async (string code, int id, BrainRepository r, CancellationToken ct) =>
{
    var data = await r.GetQaExecutionForReportAsync(code, id, ct);
    if (data.Project is null || data.Execution is null) return Results.NotFound(new { error = $"No existe ejecución QA #{id} para '{code}'" });
    var bytes = SipecomWordReportExporter.BuildReport(data.Project, data.Execution, data.Results, data.EnvConfigs);
    var fileName = $"QA-IPA-{code}-Exec{id}-{DateTime.Now:yyyyMMdd}.docx";
    return Results.File(bytes, "application/vnd.openxmlformats-officedocument.wordprocessingml.document", fileName);
});

app.MapGet("/api/projects/{code}/qa/executions/latest/report.docx", async (string code, BrainRepository r, CancellationToken ct) =>
{
    var data = await r.GetQaExecutionForReportAsync(code, null, ct);
    if (data.Project is null || data.Execution is null) return Results.NotFound(new { error = $"No existen ejecuciones QA registradas para '{code}'" });
    var id = data.Execution.GetValueOrDefault("IdEjecucion") ?? "latest";
    var bytes = SipecomWordReportExporter.BuildReport(data.Project, data.Execution, data.Results, data.EnvConfigs);
    var fileName = $"QA-IPA-{code}-Exec{id}-{DateTime.Now:yyyyMMdd}.docx";
    return Results.File(bytes, "application/vnd.openxmlformats-officedocument.wordprocessingml.document", fileName);
});

// Endpoint MCP Streamable HTTP (JSON-RPC 2.0)
app.MapPost("/mcp", async (HttpContext ctx, McpHandler handler, CancellationToken ct) =>
{
    var login = ResolveLogin(ctx);
    var node = await JsonSerializer.DeserializeAsync<JsonNode>(ctx.Request.Body, cancellationToken: ct);
    var resp = await handler.HandleRequestAsync(node, login, ct);
    return resp is null ? Results.Accepted() : Results.Content(resp.ToJsonString(), "application/json");
});

app.Run();

record LearningRequest(string? CodigoProyecto, DateOnly? FechaRegistro, string TemaCorto, string Descripcion, string PorQueImporta, string? Categoria);
record IncidentRequest(string CodigoProyecto, string NumeroTicket, string ComponenteAfectado, string ResumenEjecutivo, string CausasRaizMarkdown, string? MitigacionInmediata, string? HotfixDefinitivo);
record ProjectRequest(string CodigoCliente, string NombreCliente, string CodigoProyecto, string NombreAplicacion, string? DominioNegocio, string? ServidorAzureDevOps, string? RamaProductiva);
record DirectiveRequest(string Titulo, string? TipoDirectiva, string? RamaAnalizada, string ContenidoMarkdown);
record FindingRequest(string ComponenteArchivoLinea, string Severidad, string Categoria, string DescripcionTecnica, string? Estado);
record PromptVersionRequest(string Nombre, string? Categoria, string NumeroVersion, string ContenidoMarkdown, string? NotasCambio);
record SaveQaSuiteRequest(string? NombreSuite, string? RamaCodigoBase, List<QaCaseInput>? Casos, List<QaChecklistInput>? Checklists);
record UpsertEnvRequest(string? Ambiente, List<EnvConfigItemInput>? Configuraciones);
