# SipeAgentBrain.Server — Servidor MCP + API REST + Portal Web (.NET 8.0)

Servidor unificado conectado a **`C50QWFRESE1MEDI / SIPE_AGENT_BRAIN`** (autenticación Windows `Integrated Security=True`) que expone el Brain corporativo multi-proyecto en dos modos:
1. **Modo MCP `stdio` (`--mcp`):** para conectar directamente agentes locales (Antigravity, Claude Desktop, Cursor, Windsurf).
2. **Modo API REST + MCP HTTP (`http://localhost:5180`):** para despliegue centralizado en servidor IIS/Windows Service compartido por todo el equipo.

---

## 1. Compilación (offline-safe con caché NuGet local)
```powershell
dotnet publish "C:\Users\jcabrera\BrainSipecom\execution\brain_server\SipeAgentBrain.Server.csproj" -c Release -o "C:\Users\jcabrera\BrainSipecom\execution\brain_server\publish" `
  --source "C:\Users\jcabrera\.nuget\packages" `
  --source "C:\Program Files (x86)\Microsoft SDKs\NuGetPackages"
```

---

## 2. Configuración MCP para Todo el Equipo (Servidor Centralizado `C50QWFRESE1MEDI`)

Cualquier técnico del equipo (QA, Dev, Mesa de Ayuda) solo debe pegar este bloque en su `~/.gemini/config/mcp_config.json` (Antigravity / Cursor / IDEs compatibles con Streamable HTTP), **sin instalar ningún binario local**:

```json
{
  "mcpServers": {
    "sipe-agent-brain": {
      "url": "http://C50QWFRESE1MEDI:5180/mcp"
    }
  }
}
```

### Alternativa local (`stdio`) si se requiere sin red hacia IIS
```json
{
  "mcpServers": {
    "sipe-agent-brain": {
      "command": "C:\\Users\\jcabrera\\BrainSipecom\\execution\\brain_server\\bin\\Release\\net8.0\\SipeAgentBrain.Server.exe",
      "args": ["--mcp"],
      "env": {
        "BRAIN_ConnectionStrings__BrainDb": "Server=C50QWFRESE1MEDI;Database=SIPE_AGENT_BRAIN;Integrated Security=True;Encrypt=True;TrustServerCertificate=True;"
      }
    }
  }
}
```

### Tools MCP disponibles (18 — ver catálogo completo en `HISTORIAL_CREACION_Y_DESPLIEGUES.md`)
| Tool | Descripción |
| :--- | :--- |
| `list_projects` | Lista los 13+ proyectos en `SIPE_AGENT_BRAIN` con totales de repos, directivas y casos QA. |
| `get_project_brain` | Carga ficha, repositorios, directivas vigentes, aprendizajes (proyecto + globales) y hallazgos abiertos. |
| `get_prompt` | Obtiene el prompt maestro vigente (`AGENTICO_3CAPAS`, `QA_SENIOR_TEST_GEN`) + bloques de dominio. |
| `add_learning` | Registra/actualiza un aprendizaje (deduplicación SHA-256 + auditoría automática en `sec.AuditoriaEvento`). |
| `get_qa_suite_summary` | Devuelve estimación de esfuerzo, totales y checklists Pre/Durante/Post de la suite QA vigente. |
| `search_qa_cases` | Busca casos QA por texto, `tipoPrueba` (`Positivo(+)`/`Negativo(-)`) o `criticidad`. |
| `log_rca_incident` | Registra o actualiza un diagnóstico RCA de Mesa de Ayuda en `ops.IncidenteRCA`. |

---

## 3. Ejecución como API REST + MCP HTTP
```powershell
& "C:\Users\jcabrera\BrainSipecom\execution\brain_server\bin\Release\net8.0\SipeAgentBrain.Server.exe"
```

| Método y Ruta | Descripción |
| :--- | :--- |
| `GET /health` | Verifica conectividad SQL y conteos globales de `SIPE_AGENT_BRAIN`. |
| `GET /api/projects` | Catálogo de proyectos migrados. |
| `GET /api/projects/{code}/brain` | Contexto completo del proyecto (`BAMA`, `PROPAC-FE`, `FRESENIUS`, etc.). |
| `GET /api/prompts/{code}?dominio=...` | Prompt maestro unificado vigente. |
| `GET /api/projects/{code}/qa/summary` | Resumen de estimación y checklists QA. |
| `GET /api/projects/{code}/qa/cases?texto=...&tipoPrueba=...` | Búsqueda de casos de prueba. |
| `POST /api/learnings` | Registra un aprendizaje (acepta cabecera `X-User-Login`). |
| `POST /api/ops/incidents` | Registra un RCA de Mesa de Ayuda. |
| `POST /mcp` | Endpoint JSON-RPC 2.0 MCP sobre HTTP. |
