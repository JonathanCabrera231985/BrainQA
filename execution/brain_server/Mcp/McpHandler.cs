using System.Text.Json;
using System.Text.Json.Nodes;
using SipeAgentBrain.Server.Data;

namespace SipeAgentBrain.Server.Mcp;

public sealed class McpHandler
{
    private readonly BrainRepository _repo;
    private readonly string _defaultLogin;
    private static readonly JsonSerializerOptions JsonOpts = new() { WriteIndented = false };

    public McpHandler(BrainRepository repo, string defaultLogin)
    {
        _repo = repo;
        _defaultLogin = defaultLogin;
    }

    public async Task<JsonObject?> HandleRequestAsync(JsonNode? node, string? callerLogin, CancellationToken ct)
    {
        if (node is not JsonObject req) return MakeError(null, -32600, "Invalid JSON-RPC request");

        var id = req["id"]?.DeepClone();
        var method = req["method"]?.GetValue<string>() ?? "";
        var @params = req["params"] as JsonObject;

        // Notifications (no id) do not require a response
        if (id is null && method.StartsWith("notifications/", StringComparison.OrdinalIgnoreCase))
            return null;

        try
        {
            return method switch
            {
                "initialize" => MakeResult(id, new JsonObject
                {
                    ["protocolVersion"] = "2024-11-05",
                    ["capabilities"] = new JsonObject { ["tools"] = new JsonObject() },
                    ["serverInfo"] = new JsonObject
                    {
                        ["name"] = "sipe-agent-brain",
                        ["version"] = "1.0.0"
                    }
                }),
                "ping" => MakeResult(id, new JsonObject()),
                "tools/list" => MakeResult(id, new JsonObject { ["tools"] = BuildToolDefinitions() }),
                "tools/call" => await HandleToolCallAsync(id, @params, callerLogin ?? _defaultLogin, ct),
                _ => MakeError(id, -32601, $"Method not found: {method}")
            };
        }
        catch (ArgumentException ex)
        {
            return MakeError(id, -32602, ex.Message);
        }
        catch (InvalidOperationException ex)
        {
            Console.Error.WriteLine($"[MCP] InvalidOperationException on '{method}': {ex}");
            return MakeError(id, -32000, ex.Message.StartsWith("Unknown tool:", StringComparison.OrdinalIgnoreCase)
                || ex.Message.StartsWith("No existe", StringComparison.OrdinalIgnoreCase)
                || ex.Message.StartsWith("Proyecto '", StringComparison.OrdinalIgnoreCase)
                ? ex.Message
                : "La operación MCP no pudo completarse.");
        }
        catch (Exception ex)
        {
            Console.Error.WriteLine($"[MCP] Unexpected error on '{method}': {ex}");
            return MakeError(id, -32000, "Error interno procesando la solicitud MCP.");
        }
    }

    private async Task<JsonObject> HandleToolCallAsync(JsonNode? id, JsonObject? @params, string login, CancellationToken ct)
    {
        var toolName = @params?["name"]?.GetValue<string>() ?? "";
        var args = @params?["arguments"] as JsonObject ?? new JsonObject();

        object result = toolName switch
        {
            "list_projects" => await _repo.ListProjectsAsync(ct),
            "get_project_brain" => await _repo.GetProjectBrainAsync(
                RequireString(args, "codigoProyecto"),
                args["maxAprendizajes"]?.GetValue<int>() ?? 25,
                ct),
            "get_prompt" => await _repo.GetPromptAsync(
                RequireString(args, "codigoPrompt"),
                args["dominioNegocio"]?.GetValue<string>(),
                ct),
            "add_learning" => await _repo.AddLearningAsync(
                args["codigoProyecto"]?.GetValue<string>(),
                DateOnly.TryParse(args["fechaRegistro"]?.GetValue<string>(), out var dt) ? dt : DateOnly.FromDateTime(DateTime.Now),
                RequireString(args, "temaCorto"),
                RequireString(args, "descripcion"),
                RequireString(args, "porQueImporta"),
                args["categoria"]?.GetValue<string>() ?? "ARQUITECTURA",
                login,
                "MCP",
                ct),
            "get_qa_suite_summary" => await _repo.GetQaSuiteSummaryAsync(
                RequireString(args, "codigoProyecto"),
                ct),
            "search_qa_cases" => await _repo.SearchQaCasesAsync(
                RequireString(args, "codigoProyecto"),
                args["texto"]?.GetValue<string>(),
                args["tipoPrueba"]?.GetValue<string>(),
                args["criticidad"]?.GetValue<string>(),
                args["top"]?.GetValue<int>() ?? 50,
                ct),
            "log_rca_incident" => await _repo.LogRcaIncidentAsync(
                RequireString(args, "codigoProyecto"),
                RequireString(args, "numeroTicket"),
                RequireString(args, "componenteAfectado"),
                RequireString(args, "resumenEjecutivo"),
                RequireString(args, "causasRaizMarkdown"),
                args["mitigacionInmediata"]?.GetValue<string>(),
                args["hotfixDefinitivo"]?.GetValue<string>(),
                login,
                ct),
            "upsert_project" => await _repo.UpsertProjectAsync(
                RequireString(args, "codigoCliente"),
                RequireString(args, "nombreCliente"),
                RequireString(args, "codigoProyecto"),
                RequireString(args, "nombreAplicacion"),
                args["dominioNegocio"]?.GetValue<string>() ?? "GENERICO",
                args["servidorAzureDevOps"]?.GetValue<string>(),
                args["ramaProductiva"]?.GetValue<string>(),
                login,
                ct),
            "upsert_directive" => await _repo.UpsertDirectiveAsync(
                RequireString(args, "codigoProyecto"),
                RequireString(args, "codigoDirectiva"),
                RequireString(args, "titulo"),
                args["tipoDirectiva"]?.GetValue<string>() ?? "ARQUITECTURA_QA",
                args["ramaAnalizada"]?.GetValue<string>(),
                RequireString(args, "contenidoMarkdown"),
                login,
                ct),
            "upsert_finding" => await _repo.UpsertFindingAsync(
                RequireString(args, "codigoProyecto"),
                RequireString(args, "codigoHallazgo"),
                RequireString(args, "componenteArchivoLinea"),
                RequireString(args, "severidad"),
                RequireString(args, "categoria"),
                RequireString(args, "descripcionTecnica"),
                args["estado"]?.GetValue<string>() ?? "ABIERTO",
                login,
                ct),
            "update_prompt_version" => await _repo.UpdatePromptVersionAsync(
                RequireString(args, "codigoPrompt"),
                RequireString(args, "nombre"),
                args["categoria"]?.GetValue<string>() ?? "QA",
                RequireString(args, "numeroVersion"),
                RequireString(args, "contenidoMarkdown"),
                args["notasCambio"]?.GetValue<string>(),
                login,
                ct),
            "export_qa_excel" => await HandleExportQaExcelToolAsync(RequireString(args, "codigoProyecto"), ct),
            "save_qa_suite" => await HandleUpsertQaCasesToolAsync(args, true, login, ct),
            "upsert_qa_cases" => await HandleUpsertQaCasesToolAsync(args, false, login, ct),
            "sync_repositories" => await HandleSyncReposToolAsync(args, login, ct),
            "get_project_environment" => await _repo.GetProjectEnvironmentAsync(
                RequireString(args, "codigoProyecto"),
                args["ambiente"]?.GetValue<string>(),
                ct),
            "upsert_project_environment" => await HandleUpsertProjectEnvToolAsync(args, login, ct),
            "log_qa_execution" => await HandleLogQaExecutionToolAsync(args, login, ct),
            _ => throw new InvalidOperationException($"Unknown tool: {toolName}")
        };

        var payloadText = JsonSerializer.Serialize(result, JsonOpts);
        return MakeResult(id, new JsonObject
        {
            ["content"] = new JsonArray
            {
                new JsonObject
                {
                    ["type"] = "text",
                    ["text"] = payloadText
                }
            }
        });
    }

    private static string RequireString(JsonObject args, string key)
    {
        var v = args[key]?.GetValue<string>();
        if (string.IsNullOrWhiteSpace(v)) throw new ArgumentException($"Missing required argument: {key}");
        return v;
    }

    private static JsonArray BuildToolDefinitions() => new()
    {
        Tool("list_projects", "Lista todos los proyectos registrados en SIPE_AGENT_BRAIN con conteos de repos, directivas y casos QA.", new JsonObject()),
        Tool("get_project_brain", "Obtiene el Brain completo de un proyecto: ficha, repositorios, directivas vigentes, aprendizajes (proyecto + globales) y hallazgos abiertos.", new JsonObject
        {
            ["codigoProyecto"] = Prop("string", "Código del proyecto (ej. BAMA, PROPAC-FE, FRESENIUS, UNACEM)"),
            ["maxAprendizajes"] = Prop("integer", "Máximo de aprendizajes a devolver (default 25)")
        }, "codigoProyecto"),
        Tool("get_prompt", "Obtiene la versión vigente de un prompt maestro unificado (ej. AGENTICO_3CAPAS, QA_SENIOR_TEST_GEN) y sus bloques de dominio.", new JsonObject
        {
            ["codigoPrompt"] = Prop("string", "Código del prompt maestro"),
            ["dominioNegocio"] = Prop("string", "Dominio opcional: MFT_BANCARIO, FACTURACION_ELECTRONICA, B2B_MULTIPAIS, MANUFACTURA_SAP")
        }, "codigoPrompt"),
        Tool("add_learning", "Registra o actualiza un aprendizaje en memoria persistente (deduplicado por SHA-256 y auditado).", new JsonObject
        {
            ["codigoProyecto"] = Prop("string", "Código del proyecto u omitir para aprendizaje global"),
            ["fechaRegistro"] = Prop("string", "Fecha YYYY-MM-DD (default hoy)"),
            ["temaCorto"] = Prop("string", "Título corto del aprendizaje"),
            ["descripcion"] = Prop("string", "Descripción técnica en 1-3 líneas"),
            ["porQueImporta"] = Prop("string", "Impacto práctico o cómo aplicarlo"),
            ["categoria"] = Prop("string", "ARQUITECTURA, QA, RCA, DEVOPS, SEGURIDAD, ENTORNO o PROCESO")
        }, "temaCorto", "descripcion", "porQueImporta"),
        Tool("get_qa_suite_summary", "Obtiene la estimación de esfuerzo, métricas y checklists operativos de la suite QA vigente de un proyecto.", new JsonObject
        {
            ["codigoProyecto"] = Prop("string", "Código del proyecto (ej. BAMA, FRESENIUS, UNACEM)")
        }, "codigoProyecto"),
        Tool("search_qa_cases", "Busca casos de prueba QA de la suite vigente de un proyecto.", new JsonObject
        {
            ["codigoProyecto"] = Prop("string", "Código del proyecto"),
            ["texto"] = Prop("string", "Texto a buscar en escenario, nombre, módulo u observaciones"),
            ["tipoPrueba"] = Prop("string", "Positivo(+) o Negativo(-)"),
            ["criticidad"] = Prop("string", "Alta, Media o Baja"),
            ["top"] = Prop("integer", "Máximo de resultados (default 50)")
        }, "codigoProyecto"),
        Tool("log_rca_incident", "Registra o actualiza un diagnóstico RCA de Mesa de Ayuda en ops.IncidenteRCA.", new JsonObject
        {
            ["codigoProyecto"] = Prop("string", "Código del proyecto"),
            ["numeroTicket"] = Prop("string", "Número de ticket (ej. 33111)"),
            ["componenteAfectado"] = Prop("string", "Servicio o componente afectado"),
            ["resumenEjecutivo"] = Prop("string", "Resumen ejecutivo del incidente"),
            ["causasRaizMarkdown"] = Prop("string", "Detalle técnico de causas raíz en Markdown"),
            ["mitigacionInmediata"] = Prop("string", "Acciones sin redespliegue"),
            ["hotfixDefinitivo"] = Prop("string", "Cambios definitivos en código")
        }, "codigoProyecto", "numeroTicket", "componenteAfectado", "resumenEjecutivo", "causasRaizMarkdown"),
        Tool("upsert_project", "Crea o actualiza un cliente y proyecto en SIPE_AGENT_BRAIN.", new JsonObject
        {
            ["codigoCliente"] = Prop("string", "Código corto del cliente"),
            ["nombreCliente"] = Prop("string", "Nombre del cliente"),
            ["codigoProyecto"] = Prop("string", "Código único del proyecto"),
            ["nombreAplicacion"] = Prop("string", "Nombre de la aplicación"),
            ["dominioNegocio"] = Prop("string", "MFT_BANCARIO, FACTURACION_ELECTRONICA, B2B_MULTIPAIS, MANUFACTURA_SAP o GENERICO"),
            ["servidorAzureDevOps"] = Prop("string", "URL del servidor Azure DevOps"),
            ["ramaProductiva"] = Prop("string", "Rama productiva confirmada (ej. main)")
        }, "codigoCliente", "nombreCliente", "codigoProyecto", "nombreAplicacion"),
        Tool("upsert_directive", "Crea o publica una nueva versión de una directiva técnica en brain.Directiva.", new JsonObject
        {
            ["codigoProyecto"] = Prop("string", "Código del proyecto"),
            ["codigoDirectiva"] = Prop("string", "Código único de la directiva (ej. ARQ_QA_MTRA)"),
            ["titulo"] = Prop("string", "Título de la directiva"),
            ["tipoDirectiva"] = Prop("string", "ARQUITECTURA_QA, DESPLIEGUE, EXTRACCION, OPERACION u OTRA"),
            ["ramaAnalizada"] = Prop("string", "Rama Git analizada"),
            ["contenidoMarkdown"] = Prop("string", "Contenido completo en Markdown")
        }, "codigoProyecto", "codigoDirectiva", "titulo", "contenidoMarkdown"),
        Tool("upsert_finding", "Registra o actualiza un hallazgo técnico (BUG-XX) en brain.HallazgoTecnico.", new JsonObject
        {
            ["codigoProyecto"] = Prop("string", "Código del proyecto"),
            ["codigoHallazgo"] = Prop("string", "Código del hallazgo (ej. BUG-01)"),
            ["componenteArchivoLinea"] = Prop("string", "Archivo y líneas afectadas"),
            ["severidad"] = Prop("string", "CRITICA, ALTA, MEDIA o BAJA"),
            ["categoria"] = Prop("string", "SEGURIDAD, CONCURRENCIA, BD_ROLLBACK, ARQUITECTURA, FUNCIONAL, DEVOPS o GOBIERNO_QA"),
            ["descripcionTecnica"] = Prop("string", "Descripción detallada del defecto"),
            ["estado"] = Prop("string", "ABIERTO, MITIGADO, RESUELTO o ACEPTADO")
        }, "codigoProyecto", "codigoHallazgo", "componenteArchivoLinea", "severidad", "categoria", "descripcionTecnica"),
        Tool("update_prompt_version", "Publica una nueva versión semántica vigente de un prompt maestro unificado.", new JsonObject
        {
            ["codigoPrompt"] = Prop("string", "Código del prompt (ej. QA_SENIOR_TEST_GEN)"),
            ["nombre"] = Prop("string", "Nombre del prompt"),
            ["categoria"] = Prop("string", "ORQUESTACION, QA, ARQUITECTURA, RCA, SEGURIDAD o DEVOPS"),
            ["numeroVersion"] = Prop("string", "Versión SemVer (ej. 1.1.0)"),
            ["contenidoMarkdown"] = Prop("string", "Contenido completo del prompt"),
            ["notasCambio"] = Prop("string", "Resumen de mejoras de esta versión")
        }, "codigoPrompt", "nombre", "numeroVersion", "contenidoMarkdown"),
        Tool("export_qa_excel", "Valida y devuelve la URL directa de descarga del archivo .xlsx corporativo generado en vivo desde SQL Server.", new JsonObject
        {
            ["codigoProyecto"] = Prop("string", "Código del proyecto (ej. BAMA, FRESENIUS, UNACEM)")
        }, "codigoProyecto"),
        Tool("save_qa_suite", "Crea una nueva versión vigente de Suite QA en qa.SuitePrueba con sus casos y checklists, recalculando automáticamente las horas de esfuerzo.", new JsonObject
        {
            ["codigoProyecto"] = Prop("string", "Código del proyecto (ej. DURAGAS-FE, BAMA)"),
            ["nombreSuite"] = Prop("string", "Nombre de la suite QA"),
            ["ramaCodigoBase"] = Prop("string", "Rama Git base (default main)"),
            ["casos"] = Prop("array", "Lista de objetos caso de prueba: {codigoTC, escenario, nombreCaso, tipoCaso, tipoPrueba, modulo, criticidad, tipoUsuario, pasos, validaciones, resultadoEsperado, observaciones, esNuevo, esAutomatizable, herramientaAuto, esCarga}"),
            ["checklists"] = Prop("array", "Lista opcional de checklists: {faseTemporal: PRE_EJECUCION|DURANTE_EJECUCION|POST_EJECUCION, itemControl, estado, criterioVerificacion}")
        }, "codigoProyecto", "casos"),
        Tool("upsert_qa_cases", "Inserta o actualiza casos de prueba QA individuales (MERGE por CodigoTC) en la suite vigente del proyecto (creándola si era null) y recalcula el esfuerzo.", new JsonObject
        {
            ["codigoProyecto"] = Prop("string", "Código del proyecto (ej. DURAGAS-FE, BAMA)"),
            ["nombreSuite"] = Prop("string", "Nombre de suite si se crea nueva"),
            ["ramaCodigoBase"] = Prop("string", "Rama Git base (default main)"),
            ["casos"] = Prop("array", "Lista de casos a insertar/actualizar"),
            ["checklists"] = Prop("array", "Lista opcional de checklists para reemplazar en la suite")
        }, "codigoProyecto", "casos"),
        Tool("sync_repositories", "Sincroniza repositorios Git (rama, commit HEAD, mensaje, ramas no fusionadas) en core.Repositorio.", new JsonObject
        {
            ["codigoProyecto"] = Prop("string", "Código del proyecto"),
            ["repositorios"] = Prop("array", "Lista de repos: {nombreRepo, tipoCapa, ramaActiva, ultimoCommitHash, ultimoCommitMensaje, totalArchivos, ramasNoFusionadasJson}")
        }, "codigoProyecto", "repositorios"),
        Tool("get_project_environment", "Obtiene la configuración de ambiente QA/Staging del proyecto (rutas de portales, BD sin contraseñas, servicios Windows, endpoints SOAP/REST y punteros .env de secretos).", new JsonObject
        {
            ["codigoProyecto"] = Prop("string", "Código del proyecto (ej. BAMA, DURAGAS-FE)"),
            ["ambiente"] = Prop("string", "Opcional: DEV, QA, STAGING, PROD")
        }, "codigoProyecto"),
        Tool("upsert_project_environment", "Registra o actualiza rutas de portales, BD (sin contraseñas), servicios Windows y endpoints del proyecto en core.ConfiguracionAmbiente. Bloquea automáticamente secretos en texto plano.", new JsonObject
        {
            ["codigoProyecto"] = Prop("string", "Código del proyecto"),
            ["ambiente"] = Prop("string", "DEV, QA, STAGING o PROD (default QA)"),
            ["configuraciones"] = Prop("array", "Lista de parámetros: {componente, claveConfig, valorConfig, esSecreto, referenciaVault, observacion}")
        }, "codigoProyecto", "configuraciones"),
        Tool("log_qa_execution", "Registra una ejecución completa de pruebas QA y resultados por caso en SIPE_AGENT_BRAIN, actualiza qa.CasoPrueba.EstadoCaso y devuelve la URL directa para descargar el Informe Word en formato oficial SIPECOM (.docx).", new JsonObject
        {
            ["codigoProyecto"] = Prop("string", "Código del proyecto"),
            ["ambiente"] = Prop("string", "QA, STAGING, DEV o PROD"),
            ["alcancePrueba"] = Prop("string", "Título/alcance del informe QA - IPA"),
            ["versionInforme"] = Prop("string", "Versión del informe (default 1.0)"),
            ["ejecutorNombre"] = Prop("string", "Nombre del Analista QA o Agente"),
            ["revisorNombre"] = Prop("string", "Nombre del Revisor / Líder QA"),
            ["estadoServiciosJson"] = Prop("string", "JSON array con estado de servicios Windows verificados"),
            ["conclusionEjecutiva"] = Prop("string", "Resumen ejecutivo y observaciones finales"),
            ["dictamen"] = Prop("string", "APROBADO, APROBADO_CON_OBS, RECHAZADO o EN_PROGRESO"),
            ["resultados"] = Prop("array", "Lista de resultados por caso: {codigoTC, escenario, funcionalidad, tipoPrueba, criticidad, precondiciones, datosRequeridos, estadoResultado: EXITOSO|FALLIDO|BLOQUEADO|OMITIDO|PENDIENTE, detallePasosJson, mensajeError, xmlEvidencia, observaciones}")
        }, "codigoProyecto", "resultados")
    };

    private async Task<object> HandleUpsertProjectEnvToolAsync(JsonObject args, string login, CancellationToken ct)
    {
        var opts = new JsonSerializerOptions { PropertyNameCaseInsensitive = true };
        var codProj = RequireString(args, "codigoProyecto");
        var amb = args["ambiente"]?.GetValue<string>() ?? "QA";
        var items = args["configuraciones"] is JsonArray arr ? arr.Deserialize<List<EnvConfigItemInput>>(opts) ?? [] : [];
        return await _repo.UpsertProjectEnvironmentAsync(codProj, amb, items, login, ct);
    }

    private async Task<object> HandleLogQaExecutionToolAsync(JsonObject args, string login, CancellationToken ct)
    {
        var opts = new JsonSerializerOptions { PropertyNameCaseInsensitive = true };
        var codProj = RequireString(args, "codigoProyecto");
        var input = args.Deserialize<QaExecutionInput>(opts) ?? new QaExecutionInput("QA", null, "1.0", null, null, null, null, "chromium", null, null, null, null, null, []);
        return await _repo.LogQaExecutionAsync(codProj, input, login, ct);
    }

    private async Task<object> HandleUpsertQaCasesToolAsync(JsonObject args, bool createNewSuite, string login, CancellationToken ct)
    {
        var opts = new JsonSerializerOptions { PropertyNameCaseInsensitive = true };
        var codProj = RequireString(args, "codigoProyecto");
        var casos = args["casos"] is JsonArray ca ? ca.Deserialize<List<QaCaseInput>>(opts) ?? [] : [];
        var chks = args["checklists"] is JsonArray ka ? ka.Deserialize<List<QaChecklistInput>>(opts) : null;
        return await _repo.UpsertQaCasesAsync(
            codProj,
            args["nombreSuite"]?.GetValue<string>(),
            args["ramaCodigoBase"]?.GetValue<string>(),
            createNewSuite,
            casos,
            chks,
            login,
            ct);
    }

    private async Task<object> HandleSyncReposToolAsync(JsonObject args, string login, CancellationToken ct)
    {
        var opts = new JsonSerializerOptions { PropertyNameCaseInsensitive = true };
        var codProj = RequireString(args, "codigoProyecto");
        var repos = args["repositorios"] is JsonArray ra ? ra.Deserialize<List<RepoItemInput>>(opts) ?? [] : [];
        return await _repo.SyncRepositoriesAsync(codProj, repos, login, ct);
    }

    private async Task<object> HandleExportQaExcelToolAsync(string codigoProyecto, CancellationToken ct)
    {
        var data = await _repo.GetQaExportDataAsync(codigoProyecto, ct);
        if (data.Project is null || data.Suite is null)
            throw new InvalidOperationException($"No existe suite QA vigente para el proyecto '{codigoProyecto}'.");
        return new
        {
            codigoProyecto,
            downloadUrl = $"https://C50QWFRESE1MEDI:5443/api/projects/{Uri.EscapeDataString(codigoProyecto)}/qa/export.xlsx",
            totalCasos = data.Cases.Count,
            hallazgos = data.Findings.Count,
            checklists = data.Checklists.Count
        };
    }

    private static JsonObject Tool(string name, string description, JsonObject props, params string[] required)
    {
        var reqArr = new JsonArray();
        foreach (var r in required) reqArr.Add(r);
        return new JsonObject
        {
            ["name"] = name,
            ["description"] = description,
            ["inputSchema"] = new JsonObject
            {
                ["type"] = "object",
                ["properties"] = props,
                ["required"] = reqArr
            }
        };
    }

    private static JsonObject Prop(string type, string desc) => new()
    {
        ["type"] = type,
        ["description"] = desc
    };

    private static JsonObject MakeResult(JsonNode? id, JsonNode result) => new()
    {
        ["jsonrpc"] = "2.0",
        ["id"] = id,
        ["result"] = result
    };

    private static JsonObject MakeError(JsonNode? id, int code, string message) => new()
    {
        ["jsonrpc"] = "2.0",
        ["id"] = id,
        ["error"] = new JsonObject
        {
            ["code"] = code,
            ["message"] = message
        }
    };
}
