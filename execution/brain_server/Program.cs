using System.Collections.Concurrent;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Threading.RateLimiting;
using Microsoft.AspNetCore.RateLimiting;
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

var httpsPort = int.TryParse(config["Server:HttpsPort"], out var cfgHttpsPort) ? cfgHttpsPort : 5443;

var allowedOrigins = config.GetSection("Server:AllowedOrigins").Get<string[]>()?
    .Where(o => !string.IsNullOrWhiteSpace(o))
    .Select(o => o.Trim().TrimEnd('/'))
    .ToArray();
if (allowedOrigins is null || allowedOrigins.Length == 0)
{
    allowedOrigins = [$"https://C50QWFRESE1MEDI:{httpsPort}", $"https://localhost:{httpsPort}"];
}
var allowedOriginSet = new HashSet<string>(allowedOrigins, StringComparer.OrdinalIgnoreCase);

var allowedHosts = config.GetSection("Server:AllowedHosts").Get<string[]>()?
    .Where(h => !string.IsNullOrWhiteSpace(h))
    .Select(h => h.Trim())
    .ToArray();
if (allowedHosts is null || allowedHosts.Length == 0)
{
    allowedHosts = ["C50QWFRESE1MEDI", "localhost", "127.0.0.1"];
}
var allowedHostSet = new HashSet<string>(allowedHosts, StringComparer.OrdinalIgnoreCase);
try
{
    var hostEntry = System.Net.Dns.GetHostEntry("C50QWFRESE1MEDI");
    if (!string.IsNullOrWhiteSpace(hostEntry.HostName))
        allowedHostSet.Add(hostEntry.HostName);
}
catch { /* DNS no disponible en entorno aislado */ }
var canonicalHost = allowedHosts[0];

builder.Services.AddCors(o => o.AddDefaultPolicy(p => p
    .WithOrigins(allowedOrigins)
    .WithHeaders("Content-Type", "X-Requested-With", "X-API-Key", "Authorization")
    .WithMethods("GET", "POST", "PUT", "DELETE", "OPTIONS")
    .AllowCredentials()));

// Rate limiting por IP para endpoints de autenticación (SEC-05)
builder.Services.AddRateLimiter(options =>
{
    options.RejectionStatusCode = StatusCodes.Status429TooManyRequests;
    options.OnRejected = async (context, ct) =>
    {
        context.HttpContext.Response.ContentType = "application/json";
        await context.HttpContext.Response.WriteAsync(
            "{\"error\":\"Demasiados intentos. Espera un minuto antes de reintentar.\"}", ct);
    };
    options.AddPolicy("auth", httpContext =>
    {
        var ip = httpContext.Connection.RemoteIpAddress?.ToString() ?? "unknown";
        return RateLimitPartition.GetFixedWindowLimiter(ip, _ => new FixedWindowRateLimiterOptions
        {
            PermitLimit = 10,
            Window = TimeSpan.FromMinutes(1),
            QueueLimit = 0,
            AutoReplenishment = true
        });
    });
});

// Solo fijar Urls en ejecución standalone (fuera de IIS Hosting Module)
if (string.IsNullOrEmpty(Environment.GetEnvironmentVariable("ASPNETCORE_PORT"))
    && string.IsNullOrEmpty(Environment.GetEnvironmentVariable("ASPNETCORE_APPL_PATH")))
{
    var urls = config["Server:Urls"] ?? "http://0.0.0.0:5180";
    builder.WebHost.UseUrls(urls);
}

var app = builder.Build();

// Configuración de autenticación MCP (SEC-02)
var mcpApiKey = config["Server:McpApiKey"] ?? Environment.GetEnvironmentVariable("BRAIN_MCP_API_KEY");
var requireMcpApiKey = bool.TryParse(config["Server:RequireMcpApiKey"], out var reqKeyCfg) && reqKeyCfg;
var enforceMcpAuth = requireMcpApiKey || !string.IsNullOrWhiteSpace(mcpApiKey);
if (!enforceMcpAuth)
{
    app.Logger.LogWarning("Server:McpApiKey / BRAIN_MCP_API_KEY no está configurado y RequireMcpApiKey=false. /mcp permite acceso en modo transición sin API Key.");
}

// Inicializar contraseña del administrador base solo si se proporciona por configuración/entorno (SEC-03)
var bootstrapPwd = config["Server:InitialAdminPassword"] ?? Environment.GetEnvironmentVariable("BRAIN_INITIAL_ADMIN_PASSWORD");
if (!string.IsNullOrWhiteSpace(bootstrapPwd))
{
    try
    {
        await repo.EnsureInitialAdminPasswordAsync(defaultLogin, bootstrapPwd);
    }
    catch (Exception ex)
    {
        app.Logger.LogWarning(ex, "No se pudo inicializar contraseña base de administrador (¿migración 04 pendiente?).");
    }
}
else
{
    app.Logger.LogWarning("Server:InitialAdminPassword / BRAIN_INITIAL_ADMIN_PASSWORD no definido; se omite bootstrap de contraseña de administrador.");
}

// Lockout en memoria para intentos fallidos de login (SEC-05)
const int MaxFailedAttempts = 5;
var LockoutDuration = TimeSpan.FromMinutes(10);
var failedLogins = new ConcurrentDictionary<string, FailedLoginEntry>(StringComparer.OrdinalIgnoreCase);

// Manejador global de excepciones para no filtrar detalles internos (SEC-12)
app.Use(async (ctx, next) =>
{
    try
    {
        await next();
    }
    catch (Exception ex)
    {
        app.Logger.LogError(ex, "Error no controlado en {Method} {Path}", ctx.Request.Method, ctx.Request.Path);
        if (!ctx.Response.HasStarted)
        {
            ctx.Response.StatusCode = StatusCodes.Status500InternalServerError;
            ctx.Response.ContentType = "application/json";
            await ctx.Response.WriteAsync("{\"error\":\"Error interno del servidor.\"}");
        }
    }
});

// Encabezados de seguridad HTTP, Cache-Control, validación CSRF y redirección HTTPS (SEC-08, SEC-09, SEC-10)
app.Use(async (ctx, next) =>
{
    var path = ctx.Request.Path.Value ?? "/";

    ctx.Response.Headers["X-Content-Type-Options"] = "nosniff";
    ctx.Response.Headers["X-Frame-Options"] = "SAMEORIGIN";
    ctx.Response.Headers["Referrer-Policy"] = "strict-origin-when-cross-origin";
    ctx.Response.Headers["Content-Security-Policy"] = "default-src 'self'; script-src 'self'; style-src 'self' 'unsafe-inline'; img-src 'self' data:; font-src 'self'; connect-src 'self'; frame-ancestors 'self'; base-uri 'self'; form-action 'self'; object-src 'none'";
    ctx.Response.Headers["Permissions-Policy"] = "camera=(), microphone=(), geolocation=(), payment=()";
    ctx.Response.Headers["X-Permitted-Cross-Domain-Policies"] = "none";
    ctx.Response.Headers["Cross-Origin-Opener-Policy"] = "same-origin";

    if (path.StartsWith("/api/", StringComparison.OrdinalIgnoreCase) || path.Equals("/mcp", StringComparison.OrdinalIgnoreCase))
    {
        ctx.Response.Headers["Cache-Control"] = "no-store";
        ctx.Response.Headers["Pragma"] = "no-cache";
    }

    if (ctx.Request.IsHttps)
    {
        ctx.Response.Headers["Strict-Transport-Security"] = "max-age=31536000; includeSubDomains";
    }
    else
    {
        var accept = ctx.Request.Headers.Accept.ToString();
        var isApiOrMcp = path.StartsWith("/api/", StringComparison.OrdinalIgnoreCase)
            || path.Equals("/mcp", StringComparison.OrdinalIgnoreCase)
            || path.Equals("/health", StringComparison.OrdinalIgnoreCase)
            || path.EndsWith(".cer", StringComparison.OrdinalIgnoreCase);

        // Redirigir navegación web HTTP a HTTPS validando Host contra allowlist (SEC-10)
        if (!isApiOrMcp && (path == "/" || path.Equals("/index.html", StringComparison.OrdinalIgnoreCase) || accept.Contains("text/html", StringComparison.OrdinalIgnoreCase)))
        {
            var reqHost = ctx.Request.Host.Host;
            var safeHost = allowedHostSet.Contains(reqHost) ? reqHost : canonicalHost;
            var target = $"https://{safeHost}:{httpsPort}{ctx.Request.Path}{ctx.Request.QueryString}";
            ctx.Response.Redirect(target, permanent: false);
            return;
        }
    }

    // Protección CSRF en endpoints /api/* mutantes (SEC-08)
    if (path.StartsWith("/api/", StringComparison.OrdinalIgnoreCase)
        && !path.Equals("/api/auth/login", StringComparison.OrdinalIgnoreCase)
        && (HttpMethods.IsPost(ctx.Request.Method) || HttpMethods.IsPut(ctx.Request.Method) || HttpMethods.IsDelete(ctx.Request.Method)))
    {
        var origin = ctx.Request.Headers.Origin.FirstOrDefault();
        if (!string.IsNullOrWhiteSpace(origin))
        {
            var normalizedOrigin = origin.Trim().TrimEnd('/');
            var selfOrigin = $"{ctx.Request.Scheme}://{ctx.Request.Host.Value}".TrimEnd('/');
            if (!allowedOriginSet.Contains(normalizedOrigin) && !string.Equals(normalizedOrigin, selfOrigin, StringComparison.OrdinalIgnoreCase))
            {
                ctx.Response.StatusCode = StatusCodes.Status403Forbidden;
                ctx.Response.ContentType = "application/json";
                await ctx.Response.WriteAsync("{\"error\":\"Origen no autorizado (CSRF).\"}");
                return;
            }
        }

        var hasXrw = !string.IsNullOrWhiteSpace(ctx.Request.Headers["X-Requested-With"]);
        var isJsonCt = ctx.Request.ContentType?.StartsWith("application/json", StringComparison.OrdinalIgnoreCase) == true;
        if (!hasXrw && !isJsonCt)
        {
            ctx.Response.StatusCode = StatusCodes.Status403Forbidden;
            ctx.Response.ContentType = "application/json";
            await ctx.Response.WriteAsync("{\"error\":\"Solicitud mutante rechazada por falta de encabezado CSRF (X-Requested-With o Content-Type: application/json).\"}");
            return;
        }
    }

    await next();
});

app.UseCors();
app.UseRateLimiter();
app.UseDefaultFiles();
var contentTypes = new Microsoft.AspNetCore.StaticFiles.FileExtensionContentTypeProvider();
contentTypes.Mappings[".cer"] = "application/pkix-cert";
app.UseStaticFiles(new StaticFileOptions { ContentTypeProvider = contentTypes });

async Task<PortalUserInfo?> ResolvePortalUserAsync(HttpContext ctx, CancellationToken ct)
{
    var token = ctx.Request.Cookies[PortalAuthService.SessionCookieName];
    return await repo.GetSessionUserAsync(token, ct);
}

string? ExtractApiKey(HttpContext ctx)
{
    var xApiKey = ctx.Request.Headers["X-API-Key"].FirstOrDefault();
    if (!string.IsNullOrWhiteSpace(xApiKey)) return xApiKey.Trim();
    var auth = ctx.Request.Headers.Authorization.FirstOrDefault();
    if (!string.IsNullOrWhiteSpace(auth) && auth.StartsWith("Bearer ", StringComparison.OrdinalIgnoreCase))
        return auth["Bearer ".Length..].Trim();
    return null;
}

// ============================================================================
// ENDPOINTS DE AUTENTICACIÓN Y RBAC DEL PORTAL (ADMIN / VIEWER)
// ============================================================================
app.MapPost("/api/auth/login", async (PortalLoginRequest req, HttpContext ctx, BrainRepository r, CancellationToken ct) =>
{
    var ip = ctx.Connection.RemoteIpAddress?.ToString() ?? "unknown";
    var lockKey = $"{ip}|{(req.Login ?? "").Trim().ToLowerInvariant()}";
    if (failedLogins.TryGetValue(lockKey, out var entry) && entry.LockedUntilUtc > DateTimeOffset.UtcNow)
    {
        return Results.Json(new { error = "Cuenta temporalmente bloqueada por múltiples intentos fallidos. Intenta más tarde." }, statusCode: 429);
    }

    var (token, user, error) = await r.AuthenticatePortalUserAsync(req.Login, req.Password, ct);
    if (token is null || user is null)
    {
        var now = DateTimeOffset.UtcNow;
        failedLogins.AddOrUpdate(
            lockKey,
            _ => new FailedLoginEntry(1, null),
            (_, prev) =>
            {
                var count = (prev.LockedUntilUtc.HasValue && prev.LockedUntilUtc.Value <= now) ? 1 : prev.Count + 1;
                DateTimeOffset? lockedUntil = count >= MaxFailedAttempts ? now.Add(LockoutDuration) : null;
                return new FailedLoginEntry(count, lockedUntil);
            });
        return Results.Json(new { error = error ?? "Credenciales inválidas." }, statusCode: 401);
    }

    failedLogins.TryRemove(lockKey, out _);

    ctx.Response.Cookies.Append(PortalAuthService.SessionCookieName, token, new CookieOptions
    {
        HttpOnly = true,
        Secure = ctx.Request.IsHttps,
        SameSite = SameSiteMode.Strict,
        Expires = DateTimeOffset.UtcNow.AddHours(12),
        Path = "/"
    });
    return Results.Ok(user);
}).RequireRateLimiting("auth");

app.MapPost("/api/auth/logout", async (HttpContext ctx, BrainRepository r, CancellationToken ct) =>
{
    var token = ctx.Request.Cookies[PortalAuthService.SessionCookieName];
    await r.RevokeSessionAsync(token, ct);
    ctx.Response.Cookies.Delete(PortalAuthService.SessionCookieName, new CookieOptions
    {
        HttpOnly = true,
        Secure = ctx.Request.IsHttps,
        SameSite = SameSiteMode.Strict,
        Path = "/"
    });
    return Results.Ok(new { ok = true });
});

app.MapGet("/api/auth/me", async (HttpContext ctx, CancellationToken ct) =>
{
    var user = await ResolvePortalUserAsync(ctx, ct);
    return user is null ? Results.Unauthorized() : Results.Ok(user);
});

app.MapPost("/api/auth/change-password", async (ChangePasswordRequest req, HttpContext ctx, BrainRepository r, CancellationToken ct) =>
{
    var user = await ResolvePortalUserAsync(ctx, ct);
    if (user is null) return Results.Unauthorized();
    var (ok, err) = await r.ChangeOwnPasswordAsync(user.IdUsuario, req.CurrentPassword, req.NewPassword, ct);
    if (!ok) return Results.BadRequest(new { error = err });

    // Todas las sesiones fueron revocadas; limpiar cookie y solicitar nuevo login (SEC-11)
    ctx.Response.Cookies.Delete(PortalAuthService.SessionCookieName, new CookieOptions
    {
        HttpOnly = true,
        Secure = ctx.Request.IsHttps,
        SameSite = SameSiteMode.Strict,
        Path = "/"
    });
    return Results.Ok(new { ok = true, requireRelogin = true });
}).RequireRateLimiting("auth");

// ============================================================================
// ENDPOINTS SOLO ADMINISTRADOR (GESTIÓN DE ACCESOS Y ELIMINACIÓN DE PROYECTOS)
// ============================================================================
app.MapGet("/api/admin/users", async (HttpContext ctx, BrainRepository r, CancellationToken ct) =>
{
    var user = await ResolvePortalUserAsync(ctx, ct);
    if (user is null) return Results.Unauthorized();
    if (!user.EsAdmin) return Results.Json(new { error = "Requiere rol Administrador (ADMIN)." }, statusCode: 403);
    return Results.Ok(await r.ListPortalUsersAsync(ct));
});

app.MapPost("/api/admin/users", async (CreatePortalUserRequest req, HttpContext ctx, BrainRepository r, CancellationToken ct) =>
{
    var user = await ResolvePortalUserAsync(ctx, ct);
    if (user is null) return Results.Unauthorized();
    if (!user.EsAdmin) return Results.Json(new { error = "Requiere rol Administrador (ADMIN)." }, statusCode: 403);
    try
    {
        return Results.Ok(await r.CreatePortalUserAsync(req.LoginCorporativo, req.NombreCompleto, req.Correo, req.CodigoRol ?? "VIEWER", req.Password, user.LoginCorporativo, ct));
    }
    catch (ArgumentException ex) { return Results.BadRequest(new { error = ex.Message }); }
});

app.MapPut("/api/admin/users/{id:int}", async (int id, UpdatePortalUserRequest req, HttpContext ctx, BrainRepository r, CancellationToken ct) =>
{
    var user = await ResolvePortalUserAsync(ctx, ct);
    if (user is null) return Results.Unauthorized();
    if (!user.EsAdmin) return Results.Json(new { error = "Requiere rol Administrador (ADMIN)." }, statusCode: 403);
    try
    {
        return Results.Ok(await r.UpdatePortalUserAsync(id, req.NombreCompleto, req.Correo, req.CodigoRol, req.Activo, req.NewPassword, user.LoginCorporativo, ct));
    }
    catch (Exception ex) when (ex is ArgumentException or InvalidOperationException) { return Results.BadRequest(new { error = ex.Message }); }
});

app.MapDelete("/api/projects/{code}", async (string code, HttpContext ctx, BrainRepository r, CancellationToken ct) =>
{
    var user = await ResolvePortalUserAsync(ctx, ct);
    if (user is null) return Results.Unauthorized();
    if (!user.EsAdmin) return Results.Json(new { error = "Solo el rol Administrador puede eliminar proyectos." }, statusCode: 403);
    try
    {
        return Results.Ok(await r.DeleteProjectAsync(code, user.LoginCorporativo, ct));
    }
    catch (ArgumentException ex)
    {
        return Results.BadRequest(new { error = ex.Message });
    }
    catch (Exception ex)
    {
        app.Logger.LogError(ex, "Error eliminando proyecto {Code}", code);
        return Results.Json(new { error = "No se pudo eliminar el proyecto." }, statusCode: 400);
    }
});

// /health: mínimo sin autenticar, detallado con sesión válida (SEC-13)
app.MapGet("/health", async (HttpContext ctx, BrainRepository r, CancellationToken ct) =>
{
    var user = await ResolvePortalUserAsync(ctx, ct);
    if (user is null)
        return Results.Ok(new { status = "ok" });

    var details = await r.GetHealthAsync(ct);
    details["status"] = "ok";
    return Results.Ok(details);
});

app.MapGet("/api/prompts", async (HttpContext ctx, BrainRepository r, CancellationToken ct) =>
{
    if (await ResolvePortalUserAsync(ctx, ct) is null) return Results.Unauthorized();
    return Results.Ok(await r.ListPromptsAsync(ct));
});

// /api/audit: solo ADMIN (SEC-15)
app.MapGet("/api/audit", async (int? top, HttpContext ctx, BrainRepository r, CancellationToken ct) =>
{
    var user = await ResolvePortalUserAsync(ctx, ct);
    if (user is null) return Results.Unauthorized();
    if (!user.EsAdmin) return Results.Json(new { error = "Requiere rol Administrador (ADMIN) para consultar auditoría." }, statusCode: 403);
    return Results.Ok(await r.ListAuditEventsAsync(top ?? 30, ct));
});

app.MapGet("/api/projects/{code}/incidents", async (string code, HttpContext ctx, BrainRepository r, CancellationToken ct) =>
{
    if (await ResolvePortalUserAsync(ctx, ct) is null) return Results.Unauthorized();
    return Results.Ok(await r.ListIncidentsAsync(code, ct));
});

app.MapGet("/api/projects", async (HttpContext ctx, BrainRepository r, CancellationToken ct) =>
{
    if (await ResolvePortalUserAsync(ctx, ct) is null) return Results.Unauthorized();
    return Results.Ok(await r.ListProjectsAsync(ct));
});

app.MapGet("/api/projects/{code}/brain", async (string code, int? maxAprendizajes, HttpContext ctx, BrainRepository r, CancellationToken ct) =>
{
    if (await ResolvePortalUserAsync(ctx, ct) is null) return Results.Unauthorized();
    return Results.Ok(await r.GetProjectBrainAsync(code, maxAprendizajes ?? 25, ct));
});

app.MapGet("/api/prompts/{code}", async (string code, string? dominio, HttpContext ctx, BrainRepository r, CancellationToken ct) =>
{
    if (await ResolvePortalUserAsync(ctx, ct) is null) return Results.Unauthorized();
    return Results.Ok(await r.GetPromptAsync(code, dominio, ct));
});

app.MapGet("/api/projects/{code}/qa/summary", async (string code, HttpContext ctx, BrainRepository r, CancellationToken ct) =>
{
    if (await ResolvePortalUserAsync(ctx, ct) is null) return Results.Unauthorized();
    return Results.Ok(await r.GetQaSuiteSummaryAsync(code, ct));
});

app.MapGet("/api/projects/{code}/qa/cases", async (string code, string? texto, string? tipoPrueba, string? criticidad, int? top, HttpContext ctx, BrainRepository r, CancellationToken ct) =>
{
    if (await ResolvePortalUserAsync(ctx, ct) is null) return Results.Unauthorized();
    return Results.Ok(await r.SearchQaCasesAsync(code, texto, tipoPrueba, criticidad, top ?? 50, ct));
});

app.MapPost("/api/learnings", async (LearningRequest req, HttpContext ctx, BrainRepository r, CancellationToken ct) =>
{
    var user = await ResolvePortalUserAsync(ctx, ct);
    if (user is null) return Results.Unauthorized();
    if (!user.EsAdmin) return Results.Json(new { error = "El rol de Vista no tiene permisos para modificar registros." }, statusCode: 403);
    var res = await r.AddLearningAsync(
        req.CodigoProyecto,
        req.FechaRegistro ?? DateOnly.FromDateTime(DateTime.Now),
        req.TemaCorto,
        req.Descripcion,
        req.PorQueImporta,
        req.Categoria ?? "ARQUITECTURA",
        user.LoginCorporativo,
        "WEB",
        ct);
    return Results.Ok(res);
});

app.MapPost("/api/ops/incidents", async (IncidentRequest req, HttpContext ctx, BrainRepository r, CancellationToken ct) =>
{
    var user = await ResolvePortalUserAsync(ctx, ct);
    if (user is null) return Results.Unauthorized();
    if (!user.EsAdmin) return Results.Json(new { error = "Requiere rol Administrador (ADMIN)." }, statusCode: 403);
    var res = await r.LogRcaIncidentAsync(
        req.CodigoProyecto,
        req.NumeroTicket,
        req.ComponenteAfectado,
        req.ResumenEjecutivo,
        req.CausasRaizMarkdown,
        req.MitigacionInmediata,
        req.HotfixDefinitivo,
        user.LoginCorporativo,
        ct);
    return Results.Ok(res);
});

app.MapPost("/api/projects", async (ProjectRequest req, HttpContext ctx, BrainRepository r, CancellationToken ct) =>
{
    var user = await ResolvePortalUserAsync(ctx, ct);
    if (user is null) return Results.Unauthorized();
    if (!user.EsAdmin) return Results.Json(new { error = "Requiere rol Administrador (ADMIN)." }, statusCode: 403);
    return Results.Ok(await r.UpsertProjectAsync(req.CodigoCliente, req.NombreCliente, req.CodigoProyecto, req.NombreAplicacion, req.DominioNegocio ?? "GENERICO", req.ServidorAzureDevOps, req.RamaProductiva, user.LoginCorporativo, ct));
});

app.MapPut("/api/projects/{code}/directives/{dirCode}", async (string code, string dirCode, DirectiveRequest req, HttpContext ctx, BrainRepository r, CancellationToken ct) =>
{
    var user = await ResolvePortalUserAsync(ctx, ct);
    if (user is null) return Results.Unauthorized();
    if (!user.EsAdmin) return Results.Json(new { error = "Requiere rol Administrador (ADMIN)." }, statusCode: 403);
    return Results.Ok(await r.UpsertDirectiveAsync(code, dirCode, req.Titulo, req.TipoDirectiva ?? "ARQUITECTURA_QA", req.RamaAnalizada, req.ContenidoMarkdown, user.LoginCorporativo, ct));
});

app.MapPut("/api/projects/{code}/findings/{bugCode}", async (string code, string bugCode, FindingRequest req, HttpContext ctx, BrainRepository r, CancellationToken ct) =>
{
    var user = await ResolvePortalUserAsync(ctx, ct);
    if (user is null) return Results.Unauthorized();
    if (!user.EsAdmin) return Results.Json(new { error = "El rol de Vista no tiene permisos para modificar hallazgos." }, statusCode: 403);
    return Results.Ok(await r.UpsertFindingAsync(code, bugCode, req.ComponenteArchivoLinea, req.Severidad, req.Categoria, req.DescripcionTecnica, req.Estado ?? "ABIERTO", user.LoginCorporativo, ct));
});

app.MapPost("/api/prompts/{code}/versions", async (string code, PromptVersionRequest req, HttpContext ctx, BrainRepository r, CancellationToken ct) =>
{
    var user = await ResolvePortalUserAsync(ctx, ct);
    if (user is null) return Results.Unauthorized();
    if (!user.EsAdmin) return Results.Json(new { error = "Requiere rol Administrador (ADMIN)." }, statusCode: 403);
    return Results.Ok(await r.UpdatePromptVersionAsync(code, req.Nombre, req.Categoria ?? "QA", req.NumeroVersion, req.ContenidoMarkdown, req.NotasCambio, user.LoginCorporativo, ct));
});

app.MapGet("/api/projects/{code}/qa/export.xlsx", async (string code, HttpContext ctx, BrainRepository r, CancellationToken ct) =>
{
    if (await ResolvePortalUserAsync(ctx, ct) is null) return Results.Unauthorized();
    var data = await r.GetQaExportDataAsync(code, ct);
    if (data.Project is null || data.Suite is null) return Results.NotFound(new { error = $"No existe suite QA vigente para '{code}'" });
    var bytes = QaExcelExporter.BuildWorkbook(data.Project, data.Suite, data.Cases, data.Findings, data.Checklists);
    var fileName = $"QA_MPA_CLIENTE-{code}-{DateTime.Now:yyyyMMdd}.xlsx";
    return Results.File(bytes, "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet", fileName);
});

app.MapPost("/api/projects/{code}/qa/suite", async (string code, SaveQaSuiteRequest req, HttpContext ctx, BrainRepository r, CancellationToken ct) =>
{
    var user = await ResolvePortalUserAsync(ctx, ct);
    if (user is null) return Results.Unauthorized();
    if (!user.EsAdmin) return Results.Json(new { error = "Requiere rol Administrador (ADMIN)." }, statusCode: 403);
    return Results.Ok(await r.UpsertQaCasesAsync(code, req.NombreSuite, req.RamaCodigoBase, true, req.Casos ?? [], req.Checklists, user.LoginCorporativo, ct));
});

app.MapPost("/api/projects/{code}/qa/cases", async (string code, SaveQaSuiteRequest req, HttpContext ctx, BrainRepository r, CancellationToken ct) =>
{
    var user = await ResolvePortalUserAsync(ctx, ct);
    if (user is null) return Results.Unauthorized();
    if (!user.EsAdmin) return Results.Json(new { error = "Requiere rol Administrador (ADMIN)." }, statusCode: 403);
    return Results.Ok(await r.UpsertQaCasesAsync(code, req.NombreSuite, req.RamaCodigoBase, false, req.Casos ?? [], req.Checklists, user.LoginCorporativo, ct));
});

app.MapPost("/api/projects/{code}/repositories", async (string code, List<RepoItemInput> repos, HttpContext ctx, BrainRepository r, CancellationToken ct) =>
{
    var user = await ResolvePortalUserAsync(ctx, ct);
    if (user is null) return Results.Unauthorized();
    if (!user.EsAdmin) return Results.Json(new { error = "Requiere rol Administrador (ADMIN)." }, statusCode: 403);
    return Results.Ok(await r.SyncRepositoriesAsync(code, repos, user.LoginCorporativo, ct));
});

app.MapGet("/api/projects/{code}/environment", async (string code, string? ambiente, HttpContext ctx, BrainRepository r, CancellationToken ct) =>
{
    if (await ResolvePortalUserAsync(ctx, ct) is null) return Results.Unauthorized();
    return Results.Ok(await r.GetProjectEnvironmentAsync(code, ambiente, ct));
});

app.MapPost("/api/projects/{code}/environment", async (string code, UpsertEnvRequest req, HttpContext ctx, BrainRepository r, CancellationToken ct) =>
{
    var user = await ResolvePortalUserAsync(ctx, ct);
    if (user is null) return Results.Unauthorized();
    if (!user.EsAdmin) return Results.Json(new { error = "Requiere rol Administrador (ADMIN)." }, statusCode: 403);
    return Results.Ok(await r.UpsertProjectEnvironmentAsync(code, req.Ambiente ?? "QA", req.Configuraciones ?? [], user.LoginCorporativo, ct));
});

app.MapPost("/api/projects/{code}/qa/executions", async (string code, QaExecutionInput req, HttpContext ctx, BrainRepository r, CancellationToken ct) =>
{
    var user = await ResolvePortalUserAsync(ctx, ct);
    if (user is null) return Results.Unauthorized();
    if (!user.EsAdmin) return Results.Json(new { error = "Requiere rol Administrador (ADMIN)." }, statusCode: 403);
    return Results.Ok(await r.LogQaExecutionAsync(code, req, user.LoginCorporativo, ct));
});

app.MapGet("/api/projects/{code}/qa/executions/{id:int}/report.docx", async (string code, int id, HttpContext ctx, BrainRepository r, CancellationToken ct) =>
{
    if (await ResolvePortalUserAsync(ctx, ct) is null) return Results.Unauthorized();
    var data = await r.GetQaExecutionForReportAsync(code, id, ct);
    if (data.Project is null || data.Execution is null) return Results.NotFound(new { error = $"No existe ejecución QA #{id} para '{code}'" });
    var bytes = SipecomWordReportExporter.BuildReport(data.Project, data.Execution, data.Results, data.EnvConfigs);
    var fileName = $"QA-IPA-{code}-Exec{id}-{DateTime.Now:yyyyMMdd}.docx";
    return Results.File(bytes, "application/vnd.openxmlformats-officedocument.wordprocessingml.document", fileName);
});

app.MapGet("/api/projects/{code}/qa/executions/latest/report.docx", async (string code, HttpContext ctx, BrainRepository r, CancellationToken ct) =>
{
    if (await ResolvePortalUserAsync(ctx, ct) is null) return Results.Unauthorized();
    var data = await r.GetQaExecutionForReportAsync(code, null, ct);
    if (data.Project is null || data.Execution is null) return Results.NotFound(new { error = $"No existen ejecuciones QA registradas para '{code}'" });
    var id = data.Execution.GetValueOrDefault("IdEjecucion") ?? "latest";
    var bytes = SipecomWordReportExporter.BuildReport(data.Project, data.Execution, data.Results, data.EnvConfigs);
    var fileName = $"QA-IPA-{code}-Exec{id}-{DateTime.Now:yyyyMMdd}.docx";
    return Results.File(bytes, "application/vnd.openxmlformats-officedocument.wordprocessingml.document", fileName);
});

// Endpoint MCP Streamable HTTP (JSON-RPC 2.0) con API Key / sesión portal opcional o estricta (SEC-02, SEC-04)
app.MapPost("/mcp", async (HttpContext ctx, McpHandler handler, CancellationToken ct) =>
{
    var portalUser = await ResolvePortalUserAsync(ctx, ct);
    var apiKeyValid = !string.IsNullOrWhiteSpace(mcpApiKey)
        && PortalAuthService.FixedTimeEquals(ExtractApiKey(ctx), mcpApiKey);

    if (enforceMcpAuth && portalUser is null && !apiKeyValid)
    {
        return Results.Json(new { error = "Autenticación MCP requerida (X-API-Key, Authorization: Bearer o sesión válida del portal)." }, statusCode: 401);
    }

    var callerLogin = portalUser?.LoginCorporativo ?? defaultLogin;
    var node = await JsonSerializer.DeserializeAsync<JsonNode>(ctx.Request.Body, cancellationToken: ct);
    var resp = await handler.HandleRequestAsync(node, callerLogin, ct);
    return resp is null ? Results.Accepted() : Results.Content(resp.ToJsonString(), "application/json");
});

app.Run();

record FailedLoginEntry(int Count, DateTimeOffset? LockedUntilUtc);
record LearningRequest(string? CodigoProyecto, DateOnly? FechaRegistro, string TemaCorto, string Descripcion, string PorQueImporta, string? Categoria);
record IncidentRequest(string CodigoProyecto, string NumeroTicket, string ComponenteAfectado, string ResumenEjecutivo, string CausasRaizMarkdown, string? MitigacionInmediata, string? HotfixDefinitivo);
record ProjectRequest(string CodigoCliente, string NombreCliente, string CodigoProyecto, string NombreAplicacion, string? DominioNegocio, string? ServidorAzureDevOps, string? RamaProductiva);
record DirectiveRequest(string Titulo, string? TipoDirectiva, string? RamaAnalizada, string ContenidoMarkdown);
record FindingRequest(string ComponenteArchivoLinea, string Severidad, string Categoria, string DescripcionTecnica, string? Estado);
record PromptVersionRequest(string Nombre, string? Categoria, string NumeroVersion, string ContenidoMarkdown, string? NotasCambio);
record SaveQaSuiteRequest(string? NombreSuite, string? RamaCodigoBase, List<QaCaseInput>? Casos, List<QaChecklistInput>? Checklists);
record UpsertEnvRequest(string? Ambiente, List<EnvConfigItemInput>? Configuraciones);
record PortalLoginRequest(string Login, string Password);
record ChangePasswordRequest(string CurrentPassword, string NewPassword);
record CreatePortalUserRequest(string LoginCorporativo, string NombreCompleto, string? Correo, string? CodigoRol, string Password);
record UpdatePortalUserRequest(string? NombreCompleto, string? Correo, string? CodigoRol, bool? Activo, string? NewPassword);
