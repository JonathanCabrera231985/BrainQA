(function () {
  const WIKI_PROMPTS = [
    {
      cat: 'Onboarding',
      badge: 'b-media',
      title: '1. Cargar contexto completo de un proyecto existente',
      tools: 'list_projects · get_project_brain · get_qa_suite_summary',
      desc: 'Úsalo al iniciar cualquier tarea en un proyecto para que el agente conozca repositorios, rama productiva, directivas, hallazgos abiertos y aprendizajes.',
      prompt: `Carga el Brain del proyecto "<CODIGO_PROYECTO>" usando sipe-agent-brain (get_project_brain y get_qa_suite_summary). Resúmeme:
1. Repositorios y rama productiva confirmada.
2. Hallazgos críticos o abiertos (BUG-XX).
3. Estado actual de la matriz QA y aprendizajes clave del proyecto.`
    },
    {
      cat: 'Proyecto Nuevo',
      badge: 'b-ok',
      title: '2. Registrar y estructurar un proyecto nuevo desde cero',
      tools: 'upsert_project · sync_repositories · upsert_directive',
      desc: 'Registra cliente/proyecto en SQL Server, inventaría sus repositorios Git locales y guarda la directiva arquitectónica inicial.',
      prompt: `Vamos a registrar un proyecto nuevo en sipe-agent-brain con la metodología agéntica de 3 capas:
- Cliente: <CODIGO_CLIENTE> (<Nombre Cliente>)
- Proyecto: <CODIGO_PROYECTO> (<Nombre Aplicación>)
- Dominio: <FACTURACION_ELECTRONICA | MFT_BANCARIO | B2B_MULTIPAIS | MANUFACTURA_SAP | GENERICO>
- Rama productiva: main
- Carpeta local: C:\\Proyectos\\<CODIGO_PROYECTO>

Por favor:
1. Carga get_prompt("AGENTICO_3CAPAS") y crea la estructura local (directives/, execution/, .tmp/, Informes/, .gitignore).
2. Registra el proyecto con upsert_project.
3. Escanea los repositorios Git locales y sincronízalos con sync_repositories.
4. Genera y guarda la directiva inicial de arquitectura con upsert_directive.`
    },
    {
      cat: 'Diseño QA',
      badge: 'b-media',
      title: '3. Auditar código y generar / actualizar Matriz QA + Excel',
      tools: 'get_prompt(QA_SENIOR_TEST_GEN) · save_qa_suite · export_qa_excel',
      desc: 'Usa el prompt maestro unificado de QA Senior para diseñar casos positivos/negativos/carga, calcular horas y obtener el Excel corporativo.',
      prompt: `Usa get_prompt("QA_SENIOR_TEST_GEN", "<DOMINIO_NEGOCIO>") y get_project_brain("<CODIGO_PROYECTO>") desde sipe-agent-brain.
Audita el código fuente actual en la rama main del proyecto y:
1. Registra cualquier defecto técnico detectado con upsert_finding.
2. Crea o actualiza la matriz completa de casos de prueba y checklists con save_qa_suite (o upsert_qa_cases si es actualización incremental).
3. Genera el enlace de descarga del Excel consolidado con export_qa_excel.
4. Evalúa al final si QA_SENIOR_TEST_GEN requiere mejora global (Sí/No y justificación).`
    },
    {
      cat: 'Ejecución QA',
      badge: 'b-ok',
      title: '4. Ejecutar casos QA paso a paso con capturas detalladas e Informe Word',
      tools: 'sipe-qa-executor · get_prompt(QA_TEST_EXECUTOR) · upsert_qa_cases · log_qa_execution',
      desc: 'Ejecuta las pruebas en modo serial capturando evidencia PNG en cada sub-paso hasta el resultado final, actualiza casos si el flujo cambió y emite el Word SIPECOM (.docx).',
      prompt: `Activa el agente sipe-qa-executor y carga get_prompt("QA_TEST_EXECUTOR") junto con el brain y entorno de "<CODIGO_PROYECTO>".
1. Verifica el archivo local qa-env.<CODIGO_PROYECTO>.env y corre el pre-chequeo de portales, BD y servicios Windows.
2. Ejecuta los casos de prueba solicitados tomando capturas de pantalla detalladas en CADA sub-paso (pantalla inicial, datos ingresados, interacciones intermedias y resultado final).
3. Si algún caso está desactualizado respecto al flujo legítimo actual, actualízalo en SIPE_AGENT_BRAIN con upsert_qa_cases (sin ocultar bugs reales).
4. Registra la corrida con log_qa_execution y genera el Informe Word paso a paso en formato SIPECOM (.docx) con -SplitByStatus.`
    },
    {
      cat: 'Actualización Main',
      badge: 'b-alta',
      title: '5. Sincronizar cambios tras actualizar la rama main',
      tools: 'sync_repositories · upsert_directive · upsert_finding · upsert_qa_cases',
      desc: 'Mantiene sincronizado el Brain cuando desarrollo sube nuevos commits a main.',
      prompt: `Actualicé la rama main del proyecto "<CODIGO_PROYECTO>". Por favor:
1. Revisa los commits nuevos respecto a lo registrado en get_project_brain("<CODIGO_PROYECTO>").
2. Actualiza el inventario Git con sync_repositories.
3. Actualiza la directiva con upsert_directive, cierra o agrega defectos con upsert_finding y ajusta los casos QA impactados con upsert_qa_cases.
4. Entrega el enlace actualizado con export_qa_excel.`
    },
    {
      cat: 'Soporte / RCA',
      badge: 'b-crit',
      title: '6. Diagnosticar y documentar un Ticket de Mesa de Ayuda (RCA)',
      tools: 'get_project_brain · log_rca_incident · add_learning',
      desc: 'Analiza causa raíz con historial previo del proyecto y persiste el RCA y el aprendizaje para todo el equipo.',
      prompt: `Tenemos el Ticket #<NUMERO_TICKET> del proyecto "<CODIGO_PROYECTO>": "<DESCRIPCION_DEL_INCIDENTE>".
1. Carga get_project_brain("<CODIGO_PROYECTO>") para verificar hallazgos y aprendizajes previos relacionados.
2. Analiza logs / código afectado e identifica la causa raíz, mitigación inmediata y hotfix definitivo.
3. Registra el diagnóstico en SIPE_AGENT_BRAIN con log_rca_incident y guarda cualquier patrón reutilizable con add_learning.`
    },
    {
      cat: 'Conocimiento',
      badge: 'b-media',
      title: '7. Registrar un Aprendizaje reutilizable para el equipo',
      tools: 'add_learning',
      desc: 'Persiste soluciones a errores complejos, restricciones de infraestructura o buenas prácticas para que ningún miembro repita el mismo tropiezo.',
      prompt: `Registra este aprendizaje en sipe-agent-brain usando add_learning para "<CODIGO_PROYECTO>" (o global si aplica a todos los proyectos):
- Tema: <Título corto del aprendizaje>
- Categoría: <ARQUITECTURA | QA | RCA | SEGURIDAD | DEVOPS | ENTORNO>
- Descripción: <Qué ocurrió y cómo se resolvió>
- Por qué importa: <Impacto y cómo evita futuros incidentes>`
    },
    {
      cat: 'Consultas QA',
      badge: 'b-media',
      title: '8. Buscar casos de prueba específicos por módulo, tipo o criticidad',
      tools: 'search_qa_cases · get_project_environment',
      desc: 'Filtra rápidamente los casos críticos, negativos o de un módulo concreto antes de una ventana de pruebas.',
      prompt: `Usa search_qa_cases en "<CODIGO_PROYECTO>" para listar los casos de prueba de criticidad "Alta" o "Crítica" relacionados con "<MODULO_O_TEXTO>".
Adicionalmente, consulta get_project_environment("<CODIGO_PROYECTO>") para mostrarme los portales, catálogos BD y servicios Windows que deben estar activos.`
    }
  ];

  const MCP_TOOLS = [
    ['list_projects', 'GET /api/projects', 'Lista todos los proyectos activos en SIPE_AGENT_BRAIN.'],
    ['get_project_brain', 'GET /api/projects/{code}/brain', 'Carga ficha, repositorios, directivas, hallazgos abiertos y aprendizajes (proyecto + globales).'],
    ['get_prompt', 'GET /api/prompts/{code}', 'Obtiene la versión vigente de un prompt maestro (AGENTICO_3CAPAS, QA_SENIOR_TEST_GEN, QA_TEST_EXECUTOR).'],
    ['add_learning', 'POST /api/learnings', 'Registra un aprendizaje de proyecto o global con deduplicación SHA-256.'],
    ['get_qa_suite_summary', 'GET /api/projects/{code}/qa/summary', 'Devuelve resumen, horas estimadas y checklists de la suite QA vigente.'],
    ['search_qa_cases', 'GET /api/projects/{code}/qa/cases', 'Busca y filtra casos de prueba por texto, tipo o criticidad.'],
    ['log_rca_incident', 'POST /api/ops/incidents', 'Registra diagnósticos RCA de tickets de Mesa de Ayuda.'],
    ['upsert_project', 'POST /api/projects', 'Crea o actualiza un cliente y proyecto en core.Cliente / core.Proyecto.'],
    ['upsert_directive', 'PUT /api/projects/{code}/directives/{dirCode}', 'Crea o versiona directivas técnicas y SOPs del proyecto.'],
    ['upsert_finding', 'PUT /api/projects/{code}/findings/{bugCode}', 'Registra o actualiza hallazgos/defectos técnicos (BUG-XX).'],
    ['update_prompt_version', 'POST /api/prompts/{code}/versions', 'Publica una nueva versión SemVer de un prompt maestro (con historial).'],
    ['export_qa_excel', 'GET /api/projects/{code}/qa/export.xlsx', 'Devuelve la URL HTTPS de descarga del Excel consolidado de 2 hojas.'],
    ['save_qa_suite', 'POST /api/projects/{code}/qa/suite', 'Crea una nueva versión vigente completa de suite QA y recalcula esfuerzo.'],
    ['upsert_qa_cases', 'POST /api/projects/{code}/qa/cases', 'Alta o actualización incremental de casos QA (por CodigoTC) y checklists.'],
    ['sync_repositories', 'POST /api/projects/{code}/repositories', 'Sincroniza inventario Git (rama, commit HEAD, ramas sin fusionar).'],
    ['get_project_environment', 'GET /api/projects/{code}/environment', 'Consulta rutas de portales, BD (sin contraseñas), servicios Windows y punteros .env.'],
    ['upsert_project_environment', 'POST /api/projects/{code}/environment', 'Actualiza metadatos de ambiente bloqueando contraseñas en texto plano.'],
    ['log_qa_execution', 'POST /api/projects/{code}/qa/executions', 'Persiste resultados paso a paso de una corrida QA y entrega URL del Word SIPECOM (.docx).']
  ];

  function escHtml(s) {
    return String(s ?? '').replace(/[&<>"']/g, m => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[m]));
  }

  let copySeq = 0;
  const copyStore = new Map();

  function codeBlock(code, langLabel = 'PowerShell') {
    const id = `wk-copy-${++copySeq}`;
    copyStore.set(id, code);
    return `
      <div class="wiki-code-wrap">
        <div class="wiki-code-head">
          <span>${escHtml(langLabel)}</span>
          <button class="wiki-copy-btn" data-copy-id="${id}">📋 Copiar</button>
        </div>
        <pre class="wiki-pre"><code>${escHtml(code)}</code></pre>
      </div>`;
  }

  let initialized = false;

  window.renderWiki = function (container, showToast) {
    if (initialized) return;
    initialized = true;
    copySeq = 0;
    copyStore.clear();

    const originHttps = 'https://C50QWFRESE1MEDI:5443';

    container.innerHTML = `
      <div class="wiki-hero">
        <div>
          <span class="pill">Documentación Oficial SIPECOM · Plataforma Agéntica</span>
          <h2>📚 Wiki Corporativa — SIPE Agent Brain &amp; MCP</h2>
          <p class="subtitle" style="font-size:14px;margin-top:6px;max-width:840px">
            Guía práctica paso a paso para conectarte al servidor MCP desde cero, crear y estructurar proyectos nuevos bajo arquitectura de 3 capas, ejecutar pruebas QA con evidencia detallada y aprovechar los prompts listos para copiar.
          </p>
        </div>
        <div class="wiki-hero-actions">
          <a class="btn btn-success" href="/sipecom-brain-root-ca.cer" download="sipecom-brain-root-ca.cer">🔒 Descargar Certificado Raíz CA</a>
          <button class="btn btn-secondary" id="wikiCopyMcpUrl">📋 Copiar URL MCP</button>
        </div>
      </div>

      <div class="wiki-layout">
        <!-- Índice lateral -->
        <aside class="panel wiki-toc">
          <div class="panel-header">
            <h2>Contenido de la Wiki</h2>
          </div>
          <input id="wikiSearchInput" class="search-input" type="search" placeholder="Buscar en la Wiki (ej. MCP, env, Word)..." />
          <nav class="wiki-nav" id="wikiNav">
            <a href="#wiki-mcp" class="wiki-nav-item active" data-target="wiki-mcp">1. Conectarse al MCP desde Cero</a>
            <a href="#wiki-proyecto" class="wiki-nav-item" data-target="wiki-proyecto">2. Crear un Proyecto Nuevo</a>
            <a href="#wiki-estructura" class="wiki-nav-item" data-target="wiki-estructura">3. Estructurar un Proyecto (3 Capas)</a>
            <a href="#wiki-prompts" class="wiki-nav-item" data-target="wiki-prompts">4. Prompts Listos para el MCP</a>
            <a href="#wiki-qa" class="wiki-nav-item" data-target="wiki-qa">5. Ejecución QA Paso a Paso &amp; Word</a>
            <a href="#wiki-tools" class="wiki-nav-item" data-target="wiki-tools">6. Catálogo de 18 Tools MCP y API</a>
          </nav>
          <div class="wiki-quick-box">
            <strong>Accesos Rápidos</strong>
            <div class="wiki-kv"><span>Portal HTTPS:</span><code>${originHttps}/</code></div>
            <div class="wiki-kv"><span>Endpoint MCP:</span><code>${originHttps}/mcp</code></div>
            <div class="wiki-kv"><span>Health Check:</span><code>${originHttps}/health</code></div>
            <div class="wiki-kv"><span>Onboarding SMB:</span><code>\\\\C50QWFRESE1MEDI\\c$\\inetpub\\SipeAgentBrain\\onboarding</code></div>
          </div>
        </aside>

        <!-- Contenido principal -->
        <div class="wiki-content" id="wikiContent">

          <!-- SECCIÓN 1: CONECTARSE AL MCP DESDE CERO -->
          <article id="wiki-mcp" class="panel wiki-section">
            <div class="wiki-section-head">
              <span class="wiki-step-badge">01</span>
              <div>
                <h3>Conectarse al Servidor MCP desde Cero</h3>
                <p class="subtitle">Conecta Antigravity (o cualquier IDE compatible con MCP Streamable HTTP) en menos de 1 minuto sin instalar SQL Server local.</p>
              </div>
            </div>

            <div class="wiki-callout tip">
              <strong>Prerrequisitos:</strong> Estar conectado a la red corporativa o VPN de SIPECOM con acceso al servidor <code>C50QWFRESE1MEDI</code> (puerto HTTPS <code>5443</code>).
            </div>

            <h4 class="wiki-h4">Opción A — Instalación Automática en 1 Clic (Recomendada)</h4>
            <p class="wiki-p">Abre <strong>PowerShell</strong> en tu equipo y ejecuta el instalador oficial compartido. No borra tus otros servidores MCP configurados:</p>
            ${codeBlock(`powershell -ExecutionPolicy Bypass -File "\\\\C50QWFRESE1MEDI\\c$\\inetpub\\SipeAgentBrain\\onboarding\\configurar_mcp_equipo.ps1"`, 'PowerShell — Instalador 1 clic')}

            <div class="wiki-checklist">
              <div class="wiki-check-item"><span>✅</span><div><strong>Paso 1 (Certificado HTTPS):</strong> Instala automáticamente <code>sipecom-brain-root-ca.cer</code> en tu almacén de confianza local (<code>Cert:\\CurrentUser\\Root</code>) para eliminar cualquier aviso de "No es seguro" en el navegador y en el cliente MCP.</div></div>
              <div class="wiki-check-item"><span>✅</span><div><strong>Paso 2 (Conectividad):</strong> Verifica en vivo el estado de <code>https://C50QWFRESE1MEDI:5443/health</code>.</div></div>
              <div class="wiki-check-item"><span>✅</span><div><strong>Paso 3 (Registro MCP):</strong> Agrega <code>"sipe-agent-brain"</code> en <code>%USERPROFILE%\\.gemini\\config\\mcp_config.json</code>.</div></div>
              <div class="wiki-check-item"><span>✅</span><div><strong>Paso 4 (Reglas y Skills):</strong> Instala la regla global <code>sipe-brain-rules.md</code> y los skills <code>sipe-qa-executor</code> y <code>sipe-repo-orchestrator</code>.</div></div>
            </div>

            <h4 class="wiki-h4">Opción B — Configuración Manual Paso a Paso</h4>
            <ol class="wiki-steps-list">
              <li>
                <strong>Instalar el certificado raíz SIPECOM (para HTTPS seguro):</strong>
                Descarga <a href="/sipecom-brain-root-ca.cer" download class="wiki-link">sipecom-brain-root-ca.cer</a> y ejecuta en PowerShell:
                ${codeBlock(`Import-Certificate -FilePath "$env:USERPROFILE\\Downloads\\sipecom-brain-root-ca.cer" -CertStoreLocation "Cert:\\CurrentUser\\Root"`, 'PowerShell — Confiar en CA interna')}
              </li>
              <li>
                <strong>Registrar el servidor MCP en <code>%USERPROFILE%\\.gemini\\config\\mcp_config.json</code>:</strong>
                ${codeBlock(`{
  "mcpServers": {
    "sipe-agent-brain": {
      "url": "https://C50QWFRESE1MEDI:5443/mcp"
    }
  }
}`, 'JSON — mcp_config.json')}
              </li>
              <li>
                <strong>Validar la conexión en Antigravity:</strong>
                Abre Antigravity → menú <code>Additional Options (...)</code> → <code>MCP Servers</code> → verifica que <strong><code>sipe-agent-brain</code></strong> aparezca en estado activo con <strong>18 tools</strong> disponibles. Si acabas de instalar el certificado raíz, reinicia el navegador para ver el candado HTTPS seguro.
              </li>
            </ol>

            <div class="wiki-callout warn">
              <strong>¿Falla la conexión?</strong> Ejecuta <code>Invoke-RestMethod https://C50QWFRESE1MEDI:5443/health</code> en PowerShell. Si da error de red, revisa tu VPN; si da error de certificado, vuelve a correr el paso 1 de instalación del archivo <code>sipecom-brain-root-ca.cer</code>.
            </div>
          </article>

          <!-- SECCIÓN 2: CREAR UN PROYECTO NUEVO -->
          <article id="wiki-proyecto" class="panel wiki-section">
            <div class="wiki-section-head">
              <span class="wiki-step-badge">02</span>
              <div>
                <h3>Crear un Proyecto Nuevo (Paso a Paso)</h3>
                <p class="subtitle">Cómo dar de alta un nuevo cliente o aplicación en <code>SIPE_AGENT_BRAIN</code> y dejarlo listo para ingeniería y QA.</p>
              </div>
            </div>

            <div class="wiki-step-cards">
              <div class="wiki-step-card">
                <div class="wiki-step-num">Paso 1</div>
                <h4>Definir la identidad del proyecto</h4>
                <p>Acuerda los identificadores estándar en mayúsculas sin espacios:</p>
                <ul>
                  <li><code>CodigoCliente</code>: siglas del cliente (ej. <code>BAMA</code>, <code>DURAGAS</code>, <code>PROPAC</code>).</li>
                  <li><code>CodigoProyecto</code>: código único del proyecto (ej. <code>DURAGAS-FE</code>, <code>PROPAC-FE</code>, <code>UNACEM</code>).</li>
                  <li><code>DominioNegocio</code>: elige uno de los dominios estándar: <code>FACTURACION_ELECTRONICA</code>, <code>MFT_BANCARIO</code>, <code>B2B_MULTIPAIS</code>, <code>MANUFACTURA_SAP</code> o <code>GENERICO</code>.</li>
                  <li><code>RamaProductiva</code>: rama real desplegada en producción (ej. <code>main</code> o <code>master</code>).</li>
                </ul>
              </div>

              <div class="wiki-step-card">
                <div class="wiki-step-num">Paso 2</div>
                <h4>Preparar la carpeta local y clonar repositorios</h4>
                <p>Usa el skill reutilizable <code>sipe-repo-orchestrator</code> (reemplaza el antiguo <code>ExtraccionDeRepositorio.ps1</code> por proyecto; sin PATs hardcodeados ni persistencia de <code>http.extraHeader</code> en <code>.git/config</code>, y genera JSON listo para MCP <code>sync_repositories</code>):</p>
                ${codeBlock(`& "$env:USERPROFILE\\.gemini\\config\\skills\\sipe-repo-orchestrator\\scripts\\sincronizar_repos_sipecom.ps1" \`
  -CodigoProyecto "MI-PROYECTO" \`
  -ServidorAzureDevOps "https://azdevops1.sipecom.com/SIPEProyectos" \`
  -ProyectoAzureDevOps "MI-PROYECTO" \`
  -CarpetaDestino ".\\Repositorios" -RamaObjetivo "main" -InitStructure`, 'PowerShell — Sincronizar repos con sipe-repo-orchestrator')}
              </div>

              <div class="wiki-step-card">
                <div class="wiki-step-num">Paso 3</div>
                <h4>Registrar el proyecto en SIPE_AGENT_BRAIN</h4>
                <p>Tienes <strong>3 formas equivalentes</strong> de registrar el proyecto:</p>
                <ul>
                  <li><strong>Vía Agente IA (más rápido):</strong> usa el <em>Prompt #2</em> de la sección 4 para que el agente llame a <code>upsert_project</code>, <code>sync_repositories</code> y <code>upsert_directive</code> automáticamente.</li>
                  <li><strong>Vía API REST:</strong> envía un <code>POST</code> directo a <code>${originHttps}/api/projects</code>.</li>
                  <li><strong>Migración de proyecto histórico ya existente:</strong> ejecuta el script migrador desde <code>BrainSipecom</code>:</li>
                </ul>
                ${codeBlock(`& "C:\\Users\\jcabrera\\BrainSipecom\\execution\\brain_db\\migrar_proyecto_md_a_sql.ps1" \`
  -ProjectPath "C:\\Proyectos\\MI-PROYECTO" \`
  -CodigoCliente "CLI" -NombreCliente "Nombre Cliente" \`
  -CodigoProyecto "CLI-APP" -NombreAplicacion "Portal Facturación" \`
  -DominioNegocio "FACTURACION_ELECTRONICA" \`
  -OutputSqlPath "C:\\Users\\jcabrera\\BrainSipecom\\.tmp\\migracion_CLI-APP.sql"`, 'PowerShell — Migración automática desde carpeta existente')}
              </div>

              <div class="wiki-step-card">
                <div class="wiki-step-num">Paso 4</div>
                <h4>Configurar entorno QA local (sin exponer contraseñas)</h4>
                <p>Inicializa el archivo local <code>qa-env.&lt;CODIGO&gt;.env</code> (ignorado por Git) para almacenar portales, BD, servicios Windows y credenciales de prueba:</p>
                ${codeBlock(`& "$env:USERPROFILE\\.gemini\\config\\skills\\sipe-qa-executor\\scripts\\verificar_entorno_proyecto.ps1" \`
  -InitFromBrain -CodigoProyecto "CLI-APP"`, 'PowerShell — Inicializar qa-env del proyecto')}
                <p class="subtitle" style="margin-top:6px">Completa únicamente las contraseñas en ese archivo local. Las rutas no sensibles (URLs, servidores, catálogos, servicios) se sincronizan en SQL Server con <code>upsert_project_environment</code>.</p>
              </div>

              <div class="wiki-step-card">
                <div class="wiki-step-num">Paso 5</div>
                <h4>Generar la Directiva inicial y la Matriz QA</h4>
                <p>Pídele al agente (con el <em>Prompt #3</em>) que audite el código fuente en <code>main</code>, publique la directiva de arquitectura (<code>upsert_directive</code>), cree la suite QA inicial (<code>save_qa_suite</code>) y exporte el Excel consolidado (<code>export_qa_excel</code>).</p>
              </div>
            </div>
          </article>

          <!-- SECCIÓN 3: ESTRUCTURAR UN PROYECTO (ARQUITECTURA 3 CAPAS) -->
          <article id="wiki-estructura" class="panel wiki-section">
            <div class="wiki-section-head">
              <span class="wiki-step-badge">03</span>
              <div>
                <h3>Cómo Estructurar un Proyecto (Arquitectura 3 Capas)</h3>
                <p class="subtitle">Estándar corporativo SIPECOM para separar directivas, orquestación IA y ejecución determinista.</p>
              </div>
            </div>

            <p class="wiki-p">Todo proyecto cliente debe mantener una estructura limpia y predecible para que cualquier agente o ingeniero pueda continuar el trabajo sin fricción:</p>

            ${codeBlock(`C:\\Proyectos\\<CODIGO_PROYECTO>\\
├── .gitignore                          # OBLIGATORIO: excluye *.env, .tmp/, session-state.json
├── qa-env.<CODIGO_PROYECTO>.env        # Credenciales y rutas locales (NUNCA subir a Git ni SQL)
├── directives\\                         # CAPA 1: SOPs, arquitectura, reglas de negocio y checklist QA
│   └── arquitectura_qa_<proyecto>.md   # Sincronizado con SIPE_AGENT_BRAIN (upsert_directive)
├── execution\\                          # CAPA 3: Scripts deterministas (Playwright, SQL, APIs, PS1)
│   ├── playwright\\                     # Suite automatizada con SipecomWordReporter.ts + envConfig.ts
│   └── scripts\\                        # Utilidades repetibles y validadores
├── Informes\\                           # Entregables oficiales Word SIPECOM (QA-IPA-*.docx)
├── .tmp\\                               # Artefactos intermedios (regenerables, ignorados por Git)
│   ├── entorno_<CODIGO>.json           # Resultado del pre-chequeo de portales/BD/servicios
│   ├── resultados_ejecucion_<COD>.json # JSON estructurado paso a paso de la corrida QA
│   └── evidencias_qa\\                  # Capturas PNG numeradas por caso y sub-paso
│       └── TC-001\\
│           ├── paso_01_login.png
│           ├── paso_02_datos_ingresados.png
│           ├── paso_03_confirmacion.png
│           └── paso_04_resultado_final.png
└── <Repositorios_Git_Clonados>\\        # Código fuente del proyecto en rama productiva confirmada`, 'Estructura estándar de carpetas')}

            <h4 class="wiki-h4">Responsabilidades de las 3 Capas</h4>
            <table>
              <thead>
                <tr><th>Capa</th><th>Ubicación</th><th>Responsabilidad Principal</th></tr>
              </thead>
              <tbody>
                <tr>
                  <td><strong>Capa 1: Directiva</strong></td>
                  <td><code>SIPE_AGENT_BRAIN</code> + <code>directives/</code></td>
                  <td>Define el <em>qué</em>: reglas de negocio, flujos críticos, precondiciones, hallazgos conocidos y criterios de aceptación.</td>
                </tr>
                <tr>
                  <td><strong>Capa 2: Orquestación</strong></td>
                  <td>Agente IA + MCP <code>sipe-agent-brain</code></td>
                  <td>Define el <em>cómo coordinar</em>: lee contexto del Brain, decide herramientas, maneja errores, actualiza casos QA y registra resultados/aprendizajes.</td>
                </tr>
                <tr>
                  <td><strong>Capa 3: Ejecución</strong></td>
                  <td><code>execution/</code> + Scripts del skill QA</td>
                  <td>Ejecuta código determinista y confiable: pruebas Playwright, consultas SQL <code>WITH (NOLOCK)</code>, chequeos IIS/Servicios y generación OpenXML <code>.docx</code>/<code>.xlsx</code>.</td>
                </tr>
              </tbody>
            </table>

            <h4 class="wiki-h4">Archivo <code>.gitignore</code> obligatorio</h4>
            ${codeBlock(`# Secretos y credenciales locales (NUNCA versionar)
*.env
qa-env.*.env
session-state.json

# Evidencias temporales y compilaciones
.tmp/
bin/
obj/
node_modules/
playwright-report/
test-results/`, '.gitignore recomendado')}

            <div class="wiki-callout danger">
              <strong>Regla de Seguridad Crítica:</strong> Nunca guardes contraseñas, tokens, PATs ni cadenas de conexión con clave en <code>SIPE_AGENT_BRAIN</code>, archivos Markdown, Git ni en los Informes Word. Usa siempre el archivo local <code>qa-env.&lt;CODIGO&gt;.env</code>.
            </div>
          </article>

          <!-- SECCIÓN 4: EJEMPLOS DE PROMPTS PARA USAR CON EL MCP -->
          <article id="wiki-prompts" class="panel wiki-section">
            <div class="wiki-section-head">
              <span class="wiki-step-badge">04</span>
              <div>
                <h3>Ejemplos de Consumos y Prompts Listos para el MCP</h3>
                <p class="subtitle">Copia cualquiera de estos prompts en tu chat de Antigravity, reemplaza los valores entre <code>&lt;...&gt;</code> y el agente consumirá los tools MCP automáticamente.</p>
              </div>
            </div>

            <div class="wiki-prompt-grid">
              ${WIKI_PROMPTS.map(p => {
                const id = `wk-copy-${++copySeq}`;
                copyStore.set(id, p.prompt);
                return `
                  <div class="wiki-prompt-card" data-search="${escHtml((p.cat + ' ' + p.title + ' ' + p.tools + ' ' + p.desc + ' ' + p.prompt).toLowerCase())}">
                    <div class="wiki-prompt-top">
                      <span class="badge ${p.badge}">${escHtml(p.cat)}</span>
                      <button class="wiki-copy-btn" data-copy-id="${id}">📋 Copiar Prompt</button>
                    </div>
                    <h4>${escHtml(p.title)}</h4>
                    <p class="subtitle" style="margin:4px 0 8px">${escHtml(p.desc)}</p>
                    <div class="wiki-tools-line">Tools MCP: <code>${escHtml(p.tools)}</code></div>
                    <pre class="wiki-pre wiki-prompt-pre"><code>${escHtml(p.prompt)}</code></pre>
                  </div>`;
              }).join('')}
            </div>
          </article>

          <!-- SECCIÓN 5: EJECUCIÓN QA PASO A PASO & WORD SIPECOM -->
          <article id="wiki-qa" class="panel wiki-section">
            <div class="wiki-section-head">
              <span class="wiki-step-badge">05</span>
              <div>
                <h3>Ejecución QA Paso a Paso e Informe Word SIPECOM (v1.1.0)</h3>
                <p class="subtitle">Cómo opera el agente <code>sipe-qa-executor</code> para documentar cada paso con capturas detalladas y mantener viva la matriz QA.</p>
              </div>
            </div>

            <h4 class="wiki-h4">Estándar Obligatorio de Capturas de Pantalla Paso a Paso</h4>
            <p class="wiki-p">Cuando solicites ejecutar casos de prueba, el agente seguirá estrictamente esta secuencia visual por cada caso hasta llegar al resultado final:</p>
            <div class="wiki-flow-row">
              <div class="wiki-flow-box"><strong>1. Pantalla Inicial</strong><span>Navegación al módulo con URL y título visibles.</span></div>
              <div class="wiki-flow-arrow">→</div>
              <div class="wiki-flow-box"><strong>2. Datos Ingresados</strong><span>Formulario/filtros completos <em>antes</em> de enviar (sin claves visibles).</span></div>
              <div class="wiki-flow-arrow">→</div>
              <div class="wiki-flow-box"><strong>3. Interacciones</strong><span>Modales, combos, validaciones y cambios de estado.</span></div>
              <div class="wiki-flow-arrow">→</div>
              <div class="wiki-flow-box"><strong>4. Resultado Final</strong><span>Mensaje toast, grilla actualizada, XML/PDF o error exacto + BD.</span></div>
            </div>

            <h4 class="wiki-h4">¿Cuándo actualiza el agente los Casos de Prueba?</h4>
            <div class="wiki-two-col">
              <div class="wiki-callout tip">
                <strong>✅ Sí actualizar con <code>upsert_qa_cases</code>:</strong>
                Cuando el sistema evolucionó legítimamente (nuevos campos obligatorios, cambio de menú/ruta, pasos incompletos o datos obsoletos). El agente actualiza el caso conservando su <code>CodigoTC</code> y lo lista en la sección <em>4. Casos de Prueba Actualizados</em> del Word.
              </div>
              <div class="wiki-callout danger">
                <strong>❌ No alterar el resultado esperado:</strong>
                Cuando la diferencia es un <strong>defecto funcional real</strong>. El caso se marca como <code>FALLIDO</code> con su captura del error y se registra el defecto en <code>SIPE_AGENT_BRAIN</code> con <code>upsert_finding</code>.
              </div>
            </div>

            <h4 class="wiki-h4">Plantilla de Archivo <code>qa-env.&lt;CODIGO&gt;.env</code></h4>
            ${codeBlock(`# Portales Web
PORTAL_BASE_URL=https://qa-portal.cliente.com
PORTAL_LOGIN_URL=https://qa-portal.cliente.com/login
PORTAL_AUTH_MODE=FORM
PORTAL_USER=usuario.qa
PORTAL_PASS=<COMPLETAR_SOLO_EN_LOCAL>

# Base de Datos SQL Server (solo consultas de lectura WITH NOLOCK)
DB_AUTH_MODE=SQL
DB_SERVER=SERVIDOR_SQL_QA
DB_CATALOG=BD_PROYECTO_QA
DB_USER=qa_readonly
DB_PASS=<COMPLETAR_SOLO_EN_LOCAL>

# Servicios Windows críticos (NombreServicio|Rol)
SERVICES_HOST=SERVIDOR_APP_QA
WINDOWS_SERVICES=MiServicioEmision|Emisión documentos,MiServicioSync|Sincronización

# Web Services / APIs
SOAP_WSDL_URL=https://qa-ws.cliente.com/Service.asmx?wsdl
REST_API_BASE_URL=https://qa-api.cliente.com/api`, 'ENV — Plantilla qa-env.<CODIGO>.env')}

            <h4 class="wiki-h4">Comandos Deterministas del Kit QA</h4>
            ${codeBlock(`# 1. Pre-chequeo de portales, BD y servicios Windows
& "$env:USERPROFILE\\.gemini\\config\\skills\\sipe-qa-executor\\scripts\\verificar_entorno_proyecto.ps1" \`
  -EnvFile "qa-env.<CODIGO>.env" -OutputJsonPath ".tmp/entorno_<CODIGO>.json"

# 2. Generar Informe Word SIPECOM paso a paso (+ informes separados Exitosa / No Exitosa)
& "$env:USERPROFILE\\.gemini\\config\\skills\\sipe-qa-executor\\scripts\\generar_informe_word_sipecom.ps1" \`
  -InputJsonPath ".tmp/resultados_ejecucion_<CODIGO>.json" \`
  -OutputDocxPath "Informes/QA-IPA-<CODIGO>-20261224.docx" -SplitByStatus`, 'PowerShell — Ejecución y Generación Word SIPECOM')}
          </article>

          <!-- SECCIÓN 6: CATÁLOGO DE 18 TOOLS MCP Y API -->
          <article id="wiki-tools" class="panel wiki-section">
            <div class="wiki-section-head">
              <span class="wiki-step-badge">06</span>
              <div>
                <h3>Catálogo Completo de los 18 Tools MCP y Endpoints REST</h3>
                <p class="subtitle">Todos los tools operan sobre <code>${originHttps}/mcp</code> (JSON-RPC 2.0) y registran auditoría automática en SQL Server.</p>
              </div>
            </div>
            <input id="wikiToolFilter" class="search-input" type="search" placeholder="Filtrar tool MCP o endpoint (ej. qa, finding, prompt)..." />
            <div id="wikiToolsTable"></div>
          </article>

        </div>
      </div>
    `;

    // Render tabla de tools con filtro
    const drawTools = () => {
      const q = (document.getElementById('wikiToolFilter')?.value || '').toLowerCase();
      const rows = MCP_TOOLS.filter(([name, ep, desc]) => (name + ' ' + ep + ' ' + desc).toLowerCase().includes(q));
      document.getElementById('wikiToolsTable').innerHTML = `
        <table>
          <thead><tr><th>#</th><th>Tool MCP</th><th>Endpoint REST Equivalente</th><th>Propósito</th></tr></thead>
          <tbody>
            ${rows.map((t, i) => `<tr><td>${i + 1}</td><td><code>${escHtml(t[0])}</code></td><td><code>${escHtml(t[1])}</code></td><td>${escHtml(t[2])}</td></tr>`).join('')}
          </tbody>
        </table>`;
    };
    drawTools();
    document.getElementById('wikiToolFilter')?.addEventListener('input', drawTools);

    // Copiar bloques de código y prompts
    container.querySelectorAll('.wiki-copy-btn').forEach(btn => {
      btn.addEventListener('click', async () => {
        const text = copyStore.get(btn.dataset.copyId) || '';
        try {
          await navigator.clipboard.writeText(text);
          const orig = btn.textContent;
          btn.textContent = '✅ Copiado';
          setTimeout(() => { btn.textContent = orig; }, 1600);
          if (showToast) showToast('Copiado al portapapeles');
        } catch {
          if (showToast) showToast('No se pudo copiar automáticamente', true);
        }
      });
    });

    // Copiar URL MCP
    document.getElementById('wikiCopyMcpUrl')?.addEventListener('click', async () => {
      await navigator.clipboard.writeText(`${originHttps}/mcp`);
      if (showToast) showToast('URL MCP HTTPS copiada al portapapeles');
    });

    // Navegación suave del índice lateral
    const navLinks = container.querySelectorAll('.wiki-nav-item');
    navLinks.forEach(link => {
      link.addEventListener('click', (ev) => {
        ev.preventDefault();
        navLinks.forEach(a => a.classList.remove('active'));
        link.classList.add('active');
        const targetId = link.dataset.target;
        const el = document.getElementById(targetId);
        if (el) {
          history.replaceState(null, '', `#${targetId}`);
          el.scrollIntoView({ behavior: 'smooth', block: 'start' });
        }
      });
    });

    // Buscador global en secciones Wiki
    const searchInput = document.getElementById('wikiSearchInput');
    searchInput?.addEventListener('input', () => {
      const q = (searchInput.value || '').trim().toLowerCase();
      container.querySelectorAll('.wiki-section').forEach(sec => {
        if (!q) {
          sec.classList.remove('hidden');
        } else {
          const match = sec.textContent.toLowerCase().includes(q);
          sec.classList.toggle('hidden', !match);
        }
      });
    });
  };
})();
