const state = {
  projects: [],
  selectedCode: null,
  brain: null,
  qaSummary: null,
  qaCases: [],
  incidents: [],
  activeTab: 'overview'
};

const $ = (id) => document.getElementById(id);
const esc = (s) => String(s ?? '').replace(/[&<>"']/g, m => ({ '&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;' }[m]));

function getLogin() {
  return $('userLoginInput').value.trim() || 'DOMSIPECOM\\jcabrera';
}

function showToast(msg, isErr = false) {
  const t = $('toast');
  t.textContent = msg;
  t.style.background = isErr ? '#ef4444' : '#10b981';
  t.style.color = isErr ? '#fff' : '#042f2e';
  t.classList.remove('hidden');
  setTimeout(() => t.classList.add('hidden'), 3200);
}

async function api(path, opts = {}) {
  const headers = { 'X-User-Login': getLogin(), ...(opts.headers || {}) };
  if (opts.body && !headers['Content-Type']) headers['Content-Type'] = 'application/json';
  const res = await fetch(path, { ...opts, headers });
  if (!res.ok) throw new Error(`HTTP ${res.status}: ${await res.text()}`);
  return res.json();
}

async function init() {
  $('userLoginInput').value = localStorage.getItem('sipe_login') || 'DOMSIPECOM\\jcabrera';
  $('userLoginInput').addEventListener('change', () => localStorage.setItem('sipe_login', $('userLoginInput').value.trim()));

  const health = await api('/health');
  $('serverStatus').textContent = `Conectado en vivo · ${health.Servidor} / ${health.BaseDatos}`;
  $('kpiProyectos').textContent = health.Proyectos;
  $('kpiRepos').textContent = health.Repositorios;
  $('kpiPrompts').textContent = health.PromptsVigentes;
  $('kpiDirectivas').textContent = health.Directivas;
  $('kpiAprendizajes').textContent = health.Aprendizajes;
  $('kpiCasos').textContent = health.CasosQA;

  state.projects = await api('/api/projects');
  $('projCount').textContent = state.projects.length;
  renderProjectList();
  if (state.projects.length > 0) selectProject(state.projects[0].CodigoProyecto);
}

function renderProjectList() {
  const q = $('projectSearch').value.toLowerCase();
  const filtered = state.projects.filter(p =>
    p.CodigoProyecto.toLowerCase().includes(q) ||
    p.NombreCliente.toLowerCase().includes(q) ||
    p.NombreAplicacion.toLowerCase().includes(q)
  );
  $('projectList').innerHTML = filtered.map(p => `
    <div class="proj-item ${p.CodigoProyecto === state.selectedCode ? 'active' : ''}" data-code="${esc(p.CodigoProyecto)}">
      <div class="proj-item-top">
        <span class="proj-code">${esc(p.CodigoProyecto)}</span>
        <span class="pill">${p.TotalCasosQA} QA</span>
      </div>
      <div class="proj-meta">${esc(p.NombreCliente)} · ${esc(p.DominioNegocio)}</div>
      <div class="proj-meta">Repos: ${p.TotalRepos} · Directivas: ${p.TotalDirectivas}</div>
    </div>
  `).join('');

  document.querySelectorAll('.proj-item').forEach(el =>
    el.addEventListener('click', () => selectProject(el.dataset.code))
  );
}

async function selectProject(code) {
  state.selectedCode = code;
  renderProjectList();
  $('tabContent').innerHTML = '<div class="empty-state">Cargando Brain de ' + esc(code) + '...</div>';

  const [brain, qaSummary, qaCases, incidents] = await Promise.all([
    api(`/api/projects/${encodeURIComponent(code)}/brain`),
    api(`/api/projects/${encodeURIComponent(code)}/qa/summary`),
    api(`/api/projects/${encodeURIComponent(code)}/qa/cases?top=100`),
    api(`/api/projects/${encodeURIComponent(code)}/incidents`)
  ]);
  state.brain = brain;
  state.qaSummary = qaSummary;
  state.qaCases = qaCases;
  state.incidents = incidents;

  const p = brain.proyecto;
  $('projTitle').textContent = `${p.CodigoProyecto} — ${p.NombreAplicacion}`;
  $('projMeta').textContent = `${p.NombreCliente} · Dominio: ${p.DominioNegocio} · Rama confirmada: ${p.RamaProductivaConfirmada || 'main'}`;
  $('tabFindingsCount').textContent = brain.hallazgos.length;

  $('btnNewFinding').classList.remove('hidden');
  if (qaSummary.suite) {
    $('btnExportExcel').href = `/api/projects/${encodeURIComponent(code)}/qa/export.xlsx`;
    $('btnExportExcel').classList.remove('hidden');
  } else {
    $('btnExportExcel').classList.add('hidden');
  }
  renderTab();
}

function sevBadge(s) {
  const u = (s || '').toUpperCase();
  if (u === 'CRITICA') return `<span class="badge b-crit">${esc(u)}</span>`;
  if (u === 'ALTA') return `<span class="badge b-alta">${esc(u)}</span>`;
  return `<span class="badge b-media">${esc(u)}</span>`;
}

function renderTab() {
  if (!state.brain) return;
  const c = $('tabContent');
  if (state.activeTab === 'overview') {
    const repos = state.brain.repositorios || [];
    c.innerHTML = `
      <div class="card-box">
        <strong>Repositorios Git (${repos.length})</strong>
        ${repos.length === 0 ? '<p class="subtitle" style="margin-top:8px">Sin repositorios registrados para este proyecto.</p>' : `
        <table><thead><tr><th>Repositorio</th><th>Capa</th><th>Rama</th><th>Commit HEAD</th><th>Ramas no fusionadas</th></tr></thead>
        <tbody>${repos.map(r => {
          let extra = '0';
          try { const arr = JSON.parse(r.RamasNoFusionadasJson || '[]'); extra = Array.isArray(arr) ? arr.length : 0; } catch {}
          return `<tr><td><strong>${esc(r.NombreRepo)}</strong></td><td>${esc(r.TipoCapa)}</td><td><code>${esc(r.RamaActiva)}</code></td><td><code>${esc(r.UltimoCommitHash || '-')}</code></td><td>${extra}</td></tr>`;
        }).join('')}</tbody></table>`}
      </div>`;
  } else if (state.activeTab === 'qa') {
    const s = state.qaSummary?.suite;
    const chks = state.qaSummary?.checklists || [];
    if (!s) { c.innerHTML = '<div class="empty-state">Este proyecto aún no tiene una Suite QA cargada.</div>'; return; }
    c.innerHTML = `
      <div class="kpi-grid" style="margin-bottom:14px">
        <div class="kpi-card"><span class="kpi-label">Total Casos</span><strong class="kpi-val">${s.TotalCasos}</strong></div>
        <div class="kpi-card"><span class="kpi-label">Automatizables</span><strong class="kpi-val">${s.CasosAutomatizables}</strong></div>
        <div class="kpi-card"><span class="kpi-label">Carga</span><strong class="kpi-val">${s.EscenariosCarga}</strong></div>
        <div class="kpi-card accent"><span class="kpi-label">Esfuerzo Total</span><strong class="kpi-val">${s.HorasTotalCombinado} h</strong></div>
      </div>
      <input id="qaFilterInput" class="search-input" type="search" placeholder="Filtrar casos por código, escenario, módulo o tipo..." />
      <div id="qaCasesTable"></div>
      <div class="card-box" style="margin-top:16px">
        <strong>Checklists Operativos (${chks.length})</strong>
        <table><thead><tr><th>Fase</th><th>Control</th><th>Estado</th><th>Criterio</th></tr></thead>
        <tbody>${chks.map(k => `<tr><td>${esc(k.FaseTemporal)}</td><td>${esc(k.ItemControl)}</td><td>${esc(k.Estado)}</td><td>${esc(k.CriterioVerificacion)}</td></tr>`).join('')}</tbody></table>
      </div>`;
    const drawCases = () => {
      const q = ($('qaFilterInput').value || '').toLowerCase();
      const list = state.qaCases.filter(x =>
        (x.CodigoTC + ' ' + x.Escenario + ' ' + x.NombreCaso + ' ' + x.Modulo + ' ' + x.TipoPrueba).toLowerCase().includes(q)
      );
      $('qaCasesTable').innerHTML = `<table><thead><tr><th>ID</th><th>Escenario</th><th>Tipo</th><th>Módulo</th><th>Crit.</th></tr></thead>
        <tbody>${list.map(x => `<tr><td><code>${esc(x.CodigoTC)}</code></td><td>${esc(x.Escenario)}</td><td><span class="badge ${x.TipoPrueba.includes('Negativo') ? 'b-neg' : 'b-ok'}">${esc(x.TipoPrueba)}</span></td><td>${esc(x.Modulo)}</td><td>${esc(x.Criticidad)}</td></tr>`).join('')}</tbody></table>`;
    };
    $('qaFilterInput').addEventListener('input', drawCases);
    drawCases();
  } else if (state.activeTab === 'findings') {
    const f = state.brain.hallazgos || [];
    c.innerHTML = f.length === 0
      ? '<div class="empty-state">No hay hallazgos abiertos para este proyecto.</div>'
      : `<table><thead><tr><th>Código</th><th>Severidad</th><th>Estado</th><th>Componente</th><th>Descripción</th></tr></thead>
         <tbody>${f.map(h => `<tr><td><strong>${esc(h.CodigoHallazgo)}</strong></td><td>${sevBadge(h.Severidad)}</td><td>${esc(h.Estado)}</td><td><code>${esc(h.ComponenteArchivoLinea)}</code></td><td>${esc(h.DescripcionTecnica)}</td></tr>`).join('')}</tbody></table>`;
  } else if (state.activeTab === 'directive') {
    const dirs = state.brain.directivas || [];
    c.innerHTML = dirs.length === 0
      ? '<div class="empty-state">Este proyecto no tiene directivas registradas.</div>'
      : dirs.map(d => `<div class="card-box"><div class="panel-header"><strong>${esc(d.Titulo)}</strong><span class="pill">v${d.Version} · ${esc(d.RamaAnalizada || 'main')}</span></div><div class="md-view">${esc(d.ContenidoMarkdown)}</div></div>`).join('');
  } else if (state.activeTab === 'learnings') {
    const aprs = state.brain.aprendizajes || [];
    const incs = state.incidents || [];
    c.innerHTML = `
      ${incs.length > 0 ? `<div class="card-box"><strong>Incidentes Mesa de Ayuda (RCA) (${incs.length})</strong>
        ${incs.map(i => `<div style="margin-top:10px;padding-top:10px;border-top:1px solid var(--border)">
          <span class="badge b-crit">Ticket #${esc(i.NumeroTicket)}</span> <strong>${esc(i.ComponenteAfectado)}</strong>
          <p style="margin:6px 0">${esc(i.ResumenEjecutivo)}</p>
          <p class="subtitle"><strong>Mitigación:</strong> ${esc(i.MitigacionInmediata || '-')}</p>
        </div>`).join('')}</div>` : ''}
      <div class="card-box">
        <strong>Aprendizajes Activos (Proyecto + Globales: ${aprs.length})</strong>
        <table><thead><tr><th>Fecha</th><th>Alcance</th><th>Tema</th><th>Detalle y Por qué importa</th></tr></thead>
        <tbody>${aprs.map(a => `<tr><td><code>${String(a.FechaRegistro).slice(0,10)}</code></td><td><span class="pill">${esc(a.Alcance)}</span></td><td><strong>${esc(a.TemaCorto)}</strong></td><td>${esc(a.Descripcion)}<br/><span class="subtitle"><strong>Por qué importa:</strong> ${esc(a.PorQueImporta)}</span></td></tr>`).join('')}</tbody></table>
      </div>`;
  }
}

function openModal(title, html) {
  $('modalTitle').textContent = title;
  $('modalBody').innerHTML = html;
  $('modalBackdrop').classList.remove('hidden');
}
$('modalClose').addEventListener('click', () => $('modalBackdrop').classList.add('hidden'));

$('projectSearch').addEventListener('input', renderProjectList);
document.querySelectorAll('.tab').forEach(btn => btn.addEventListener('click', () => {
  document.querySelectorAll('.tab').forEach(b => b.classList.remove('active'));
  btn.classList.add('active');
  state.activeTab = btn.dataset.tab;
  renderTab();
}));

$('btnPromptsGlobal').addEventListener('click', async () => {
  const list = await api('/api/prompts');
  openModal('Prompts Maestros Unificados (SIPE_AGENT_BRAIN)', list.map(p => `
    <div class="card-box">
      <div class="panel-header">
        <div><strong>${esc(p.CodigoPrompt)}</strong> — ${esc(p.Nombre)}</div>
        <div><span class="pill">v${esc(p.NumeroVersion)}</span> <button class="btn btn-secondary" onclick="copyPrompt('${esc(p.CodigoPrompt)}')">📋 Copiar</button></div>
      </div>
      <div class="subtitle">Categoría: ${esc(p.Categoria)} · ${p.LongitudChars} caracteres · SHA-256: <code>${String(p.Sha256Hash).slice(0,16)}</code></div>
    </div>`).join(''));
});

window.copyPrompt = async (code) => {
  const data = await api(`/api/prompts/${encodeURIComponent(code)}`);
  await navigator.clipboard.writeText(data.prompt.ContenidoMarkdown);
  showToast(`Prompt ${code} copiado al portapapeles`);
};

$('btnAudit').addEventListener('click', async () => {
  const evs = await api('/api/audit?top=40');
  openModal('Auditoría Reciente (sec.AuditoriaEvento)', `
    <table><thead><tr><th>Fecha UTC</th><th>Usuario</th><th>Proyecto</th><th>Origen</th><th>Entidad</th><th>Resumen</th></tr></thead>
    <tbody>${evs.map(e => `<tr><td><code>${String(e.FechaUtc).replace('T',' ').slice(0,19)}</code></td><td>${esc(e.Usuario)}</td><td>${esc(e.Proyecto)}</td><td><span class="pill">${esc(e.Origen)}</span></td><td>${esc(e.Entidad)}</td><td>${esc(e.Resumen)}</td></tr>`).join('')}</tbody></table>`);
});

$('btnNewLearning').addEventListener('click', () => {
  openModal('Registrar Aprendizaje en SIPE_AGENT_BRAIN', `
    <form id="frmLearning" class="form-grid">
      <label>Proyecto (vacío = Global)<input name="codigoProyecto" value="${esc(state.selectedCode || '')}" /></label>
      <label>Categoría<select name="categoria"><option>ARQUITECTURA</option><option>QA</option><option>RCA</option><option>SEGURIDAD</option><option>DEVOPS</option><option>ENTORNO</option></select></label>
      <label>Tema corto<input name="temaCorto" required /></label>
      <label>Descripción<textarea name="descripcion" rows="3" required></textarea></label>
      <label>Por qué importa<textarea name="porQueImporta" rows="2" required></textarea></label>
      <button type="submit" class="btn btn-primary">Guardar en SQL Server</button>
    </form>`);
  $('frmLearning').addEventListener('submit', async (ev) => {
    ev.preventDefault();
    const fd = Object.fromEntries(new FormData(ev.target).entries());
    if (!fd.codigoProyecto) fd.codigoProyecto = null;
    await api('/api/learnings', { method: 'POST', body: JSON.stringify(fd) });
    $('modalBackdrop').classList.add('hidden');
    showToast('Aprendizaje guardado y auditado en SIPE_AGENT_BRAIN');
    if (state.selectedCode) selectProject(state.selectedCode);
  });
});

$('btnNewFinding').addEventListener('click', () => {
  openModal(`Registrar / Actualizar Hallazgo — ${state.selectedCode}`, `
    <form id="frmFinding" class="form-grid">
      <label>Código (ej. BUG-14)<input name="codigoHallazgo" required /></label>
      <label>Archivo y línea<input name="componenteArchivoLinea" required /></label>
      <label>Severidad<select name="severidad"><option>CRITICA</option><option>ALTA</option><option>MEDIA</option><option>BAJA</option></select></label>
      <label>Categoría<select name="categoria"><option>SEGURIDAD</option><option>CONCURRENCIA</option><option>BD_ROLLBACK</option><option>ARQUITECTURA</option><option>FUNCIONAL</option><option>DEVOPS</option></select></label>
      <label>Estado<select name="estado"><option>ABIERTO</option><option>MITIGADO</option><option>RESUELTO</option><option>ACEPTADO</option></select></label>
      <label>Descripción técnica<textarea name="descripcionTecnica" rows="3" required></textarea></label>
      <button type="submit" class="btn btn-primary">Guardar Hallazgo</button>
    </form>`);
  $('frmFinding').addEventListener('submit', async (ev) => {
    ev.preventDefault();
    const fd = Object.fromEntries(new FormData(ev.target).entries());
    await api(`/api/projects/${encodeURIComponent(state.selectedCode)}/findings/${encodeURIComponent(fd.codigoHallazgo)}`, {
      method: 'PUT', body: JSON.stringify(fd)
    });
    $('modalBackdrop').classList.add('hidden');
    showToast(`Hallazgo ${fd.codigoHallazgo} actualizado`);
    selectProject(state.selectedCode);
  });
});

let currentView = 'portfolio';

function setView(view, wikiAnchor) {
  currentView = view;
  const isWiki = view === 'wiki';
  $('portfolioView').classList.toggle('hidden', isWiki);
  $('wikiView').classList.toggle('hidden', !isWiki);
  const btn = $('btnWiki');
  if (btn) {
    btn.classList.toggle('btn-primary', isWiki);
    btn.classList.toggle('btn-secondary', !isWiki);
    btn.textContent = isWiki ? '🗂️ Volver al Portafolio' : '📚 Wiki & Guías';
  }
  if (isWiki) {
    if (window.renderWiki) window.renderWiki($('wikiView'), showToast);
    if (wikiAnchor) {
      const target = document.getElementById(wikiAnchor);
      if (target) target.scrollIntoView({ behavior: 'smooth', block: 'start' });
    } else {
      window.scrollTo({ top: 0, behavior: 'smooth' });
    }
  }
}

$('btnWiki').addEventListener('click', () => {
  if (currentView === 'wiki') {
    history.replaceState(null, '', '#');
    setView('portfolio');
  } else {
    history.replaceState(null, '', '#wiki');
    setView('wiki');
  }
});

if (location.hash && location.hash.startsWith('#wiki')) {
  const anchor = location.hash.length > 5 ? location.hash.slice(1) : null;
  setView('wiki', anchor);
}

init().catch(err => showToast(err.message, true));
