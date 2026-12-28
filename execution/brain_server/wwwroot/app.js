const state = {
  user: null,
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

function isAdmin() {
  return Boolean(state.user && state.user.esAdmin);
}

function showToast(msg, isErr = false) {
  const t = $('toast');
  t.textContent = msg;
  t.style.background = isErr ? '#ef4444' : '#10b981';
  t.style.color = isErr ? '#fff' : '#042f2e';
  t.classList.remove('hidden');
  setTimeout(() => t.classList.add('hidden'), 3400);
}

async function api(path, opts = {}) {
  const headers = { 'X-Requested-With': 'fetch', ...(opts.headers || {}) };
  if (opts.body && !headers['Content-Type']) headers['Content-Type'] = 'application/json';
  const res = await fetch(path, { credentials: 'same-origin', ...opts, headers });
  if (res.status === 401 && !path.startsWith('/api/auth/')) {
    showLoginScreen();
    throw new Error('Sesión expirada. Inicia sesión nuevamente.');
  }
  if (!res.ok) {
    let msg = `HTTP ${res.status}`;
    try {
      const data = await res.json();
      if (data && data.error) msg = data.error;
    } catch {
      const txt = await res.text();
      if (txt) msg = txt;
    }
    throw new Error(msg);
  }
  return res.json();
}

function showLoginScreen(errMsg = '') {
  state.user = null;
  $('loginOverlay').classList.remove('hidden');
  $('userSessionBox').classList.add('hidden');
  $('btnManageUsers').classList.add('hidden');
  $('btnAudit').classList.add('hidden');
  $('btnNewLearning').classList.add('hidden');
  $('btnChangePass').classList.add('hidden');
  $('btnLogout').classList.add('hidden');
  $('changePassBanner').classList.add('hidden');
  const errBox = $('loginError');
  if (errMsg) {
    errBox.textContent = errMsg;
    errBox.classList.remove('hidden');
  } else {
    errBox.classList.add('hidden');
  }
  setTimeout(() => $('loginUser')?.focus(), 50);
}

function applyUserSessionUI(user) {
  state.user = user;
  $('loginOverlay').classList.add('hidden');
  $('userSessionBox').classList.remove('hidden');
  $('userDisplayName').textContent = `${user.nombreCompleto} (${user.loginCorporativo})`;
  const badge = $('userRoleBadge');
  badge.textContent = user.esAdmin ? '🛡️ ADMIN' : '👁️ VISTA';
  badge.className = `badge ${user.esAdmin ? 'b-admin' : 'b-viewer'}`;

  $('btnManageUsers').classList.toggle('hidden', !user.esAdmin);
  $('btnAudit').classList.toggle('hidden', !user.esAdmin);
  $('btnNewLearning').classList.toggle('hidden', !user.esAdmin);
  $('btnChangePass').classList.remove('hidden');
  $('btnLogout').classList.remove('hidden');
  $('changePassBanner').classList.toggle('hidden', !user.debeCambiarClave);
}

async function loadPortfolioData() {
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
  if (state.projects.length > 0) {
    const stillExists = state.projects.some(p => p.CodigoProyecto === state.selectedCode);
    await selectProject(stillExists ? state.selectedCode : state.projects[0].CodigoProyecto);
  } else {
    state.selectedCode = null;
    $('projTitle').textContent = 'Sin proyectos registrados';
    $('projMeta').textContent = 'Registra un proyecto desde el MCP o API.';
    $('btnExportExcel').classList.add('hidden');
    $('btnNewFinding').classList.add('hidden');
    $('btnDeleteProject').classList.add('hidden');
    $('tabContent').innerHTML = '<div class="empty-state">No hay proyectos disponibles.</div>';
  }
}

async function init() {
  try {
    const me = await api('/api/auth/me');
    applyUserSessionUI(me);
    await loadPortfolioData();
  } catch {
    showLoginScreen();
  }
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

  $('btnNewFinding').classList.toggle('hidden', !isAdmin());
  $('btnDeleteProject').classList.toggle('hidden', !isAdmin());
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
        <div><span class="pill">v${esc(p.NumeroVersion)}</span> <button class="btn btn-secondary" data-copy-prompt="${esc(p.CodigoPrompt)}">📋 Copiar</button></div>
      </div>
      <div class="subtitle">Categoría: ${esc(p.Categoria)} · ${p.LongitudChars} caracteres · SHA-256: <code>${String(p.Sha256Hash).slice(0,16)}</code></div>
    </div>`).join(''));
});

$('modalBody').addEventListener('click', async (ev) => {
  const copyBtn = ev.target.closest('[data-copy-prompt]');
  if (copyBtn) {
    const code = copyBtn.dataset.copyPrompt;
    try {
      const data = await api(`/api/prompts/${encodeURIComponent(code)}`);
      await navigator.clipboard.writeText(data.prompt.ContenidoMarkdown);
      showToast(`Prompt ${code} copiado al portapapeles`);
    } catch (err) {
      showToast(err.message, true);
    }
    return;
  }

  const closeBtn = ev.target.closest('[data-action="close-modal"]');
  if (closeBtn) {
    $('modalBackdrop').classList.add('hidden');
    return;
  }

  const roleBtn = ev.target.closest('[data-action="toggle-role"]');
  if (roleBtn) {
    const id = Number(roleBtn.dataset.userId);
    const newRole = roleBtn.dataset.nextRole;
    try {
      await api(`/api/admin/users/${id}`, { method: 'PUT', body: JSON.stringify({ codigoRol: newRole }) });
      showToast(`Rol actualizado a ${newRole}`);
      await openManageUsersModal();
    } catch (err) { showToast(err.message, true); }
    return;
  }

  const activeBtn = ev.target.closest('[data-action="toggle-active"]');
  if (activeBtn) {
    const id = Number(activeBtn.dataset.userId);
    const activo = activeBtn.dataset.nextActive === 'true';
    try {
      await api(`/api/admin/users/${id}`, { method: 'PUT', body: JSON.stringify({ activo }) });
      showToast(activo ? 'Usuario activado' : 'Usuario desactivado y sesiones revocadas');
      await openManageUsersModal();
    } catch (err) { showToast(err.message, true); }
    return;
  }

  const resetBtn = ev.target.closest('[data-action="reset-pwd"]');
  if (resetBtn) {
    openAdminResetPasswordModal(Number(resetBtn.dataset.userId), resetBtn.dataset.userLogin || '');
    return;
  }

  const linkBtn = ev.target.closest('[data-action="issue-reset-link"]');
  if (linkBtn) {
    const id = Number(linkBtn.dataset.userId);
    const solId = linkBtn.dataset.solicitudId ? Number(linkBtn.dataset.solicitudId) : null;
    try {
      const res = await api(`/api/admin/users/${id}/reset-link`, {
        method: 'POST',
        body: JSON.stringify({ idSolicitud: solId })
      });
      openModal(`🔗 Enlace Seguro de Restablecimiento — ${res.loginCorporativo}`, `
        <div class="wiki-callout tip" style="margin-top:0">
          <strong>Enlace de un solo uso generado (válido por ${res.expiresInMinutes} minutos):</strong><br/>
          Comparte este enlace directamente con <strong>${esc(res.nombreCompleto)}</strong> (${esc(res.loginCorporativo)}) por un canal verificado. Al usarlo, el colaborador definirá su propia contraseña y sus sesiones previas serán revocadas.
        </div>
        <div class="form-grid" style="margin-top:12px">
          <label>Enlace seguro HTTPS
            <input id="generatedResetUrlInput" type="text" readonly value="${esc(res.resetUrl)}" />
          </label>
          <div style="display:flex;gap:10px;justify-content:flex-end">
            <button type="button" class="btn btn-secondary" data-action="back-to-users">← Volver a Usuarios</button>
            <button type="button" class="btn btn-primary" data-action="copy-reset-url">📋 Copiar Enlace</button>
          </div>
        </div>`);
    } catch (err) { showToast(err.message, true); }
    return;
  }

  const copyResetBtn = ev.target.closest('[data-action="copy-reset-url"]');
  if (copyResetBtn) {
    const val = $('generatedResetUrlInput')?.value || '';
    if (val) {
      await navigator.clipboard.writeText(val);
      showToast('Enlace seguro copiado al portapapeles');
    }
    return;
  }

  const backUsersBtn = ev.target.closest('[data-action="back-to-users"]');
  if (backUsersBtn) {
    await openManageUsersModal();
    return;
  }

  const rejectBtn = ev.target.closest('[data-action="reject-recovery"]');
  if (rejectBtn) {
    const solId = Number(rejectBtn.dataset.solicitudId);
    try {
      await api(`/api/admin/recovery-requests/${solId}/reject`, { method: 'POST', body: JSON.stringify({}) });
      showToast(`Solicitud #${solId} rechazada`);
      await openManageUsersModal();
    } catch (err) { showToast(err.message, true); }
  }
});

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

$('frmLogin').addEventListener('submit', async (ev) => {
  ev.preventDefault();
  const btn = $('btnLoginSubmit');
  const errBox = $('loginError');
  errBox.classList.add('hidden');
  btn.disabled = true;
  btn.textContent = 'Validando...';
  try {
    const user = await api('/api/auth/login', {
      method: 'POST',
      body: JSON.stringify({ login: $('loginUser').value.trim(), password: $('loginPass').value })
    });
    $('loginPass').value = '';
    applyUserSessionUI(user);
    await loadPortfolioData();
    showToast(`Bienvenido, ${user.nombreCompleto} (${user.esAdmin ? 'Administrador' : 'Rol de Vista'})`);
  } catch (err) {
    errBox.textContent = err.message || 'Credenciales incorrectas.';
    errBox.classList.remove('hidden');
  } finally {
    btn.disabled = false;
    btn.textContent = '🔐 Ingresar al Portal';
  }
});

$('btnLogout').addEventListener('click', async () => {
  try { await api('/api/auth/logout', { method: 'POST' }); } catch {}
  showLoginScreen();
  showToast('Sesión cerrada correctamente');
});

function openChangePasswordModal() {
  openModal('Cambiar mi contraseña', `
    <form id="frmChangePass" class="form-grid">
      <label>Contraseña actual<input name="currentPassword" type="password" required /></label>
      <label>Nueva contraseña (10-128 caracteres, mín. 3 tipos: mayús/minús/núm/símbolo)<input name="newPassword" type="password" minlength="10" maxlength="128" required /></label>
      <label>Confirmar nueva contraseña<input name="confirmPassword" type="password" minlength="10" maxlength="128" required /></label>
      <button type="submit" class="btn btn-primary">Actualizar contraseña</button>
    </form>`);
  $('frmChangePass').addEventListener('submit', async (ev) => {
    ev.preventDefault();
    const fd = Object.fromEntries(new FormData(ev.target).entries());
    if (fd.newPassword !== fd.confirmPassword) {
      showToast('Las contraseñas nuevas no coinciden', true);
      return;
    }
    try {
      const res = await api('/api/auth/change-password', {
        method: 'POST',
        body: JSON.stringify({ currentPassword: fd.currentPassword, newPassword: fd.newPassword })
      });
      $('modalBackdrop').classList.add('hidden');
      if (res && res.requireRelogin) {
        showLoginScreen('Contraseña actualizada. Por seguridad, inicia sesión nuevamente.');
        showToast('Contraseña actualizada con éxito');
      } else {
        if (state.user) state.user.debeCambiarClave = false;
        $('changePassBanner').classList.add('hidden');
        showToast('Contraseña actualizada con éxito');
      }
    } catch (err) {
      showToast(err.message, true);
    }
  });
}
$('btnChangePass').addEventListener('click', openChangePasswordModal);
$('btnBannerChangePass').addEventListener('click', openChangePasswordModal);

// ============================================================================
// RECUPERACIÓN SEGURA DE USUARIO / CONTRASEÑA (LOGIN)
// ============================================================================
function setAuthPanel(panel, prefillToken = '') {
  $('frmLogin').classList.toggle('hidden', panel !== 'login');
  $('frmForgot').classList.toggle('hidden', panel !== 'forgot');
  $('frmReset').classList.toggle('hidden', panel !== 'reset');
  $('loginError').classList.add('hidden');
  $('forgotFeedback').classList.add('hidden');
  $('resetFeedback').classList.add('hidden');
  if (panel === 'reset' && prefillToken) {
    $('resetToken').value = prefillToken;
  }
}

$('btnShowForgot').addEventListener('click', () => {
  setAuthPanel('forgot');
  setTimeout(() => $('forgotIdentifier')?.focus(), 40);
});
$('btnShowReset').addEventListener('click', () => {
  setAuthPanel('reset');
  setTimeout(() => $('resetToken')?.focus(), 40);
});
$('btnBackToLogin1').addEventListener('click', () => setAuthPanel('login'));
$('btnBackToLogin2').addEventListener('click', () => setAuthPanel('login'));

$('frmForgot').addEventListener('submit', async (ev) => {
  ev.preventDefault();
  const btn = $('btnForgotSubmit');
  const fb = $('forgotFeedback');
  fb.classList.add('hidden');
  btn.disabled = true;
  btn.textContent = 'Enviando solicitud...';
  try {
    const res = await api('/api/auth/forgot-account', {
      method: 'POST',
      body: JSON.stringify({
        identifier: $('forgotIdentifier').value.trim(),
        tipo: $('forgotType').value
      })
    });
    fb.className = 'login-success';
    fb.textContent = res.message || 'Solicitud registrada.';
    $('forgotIdentifier').value = '';
  } catch (err) {
    fb.className = 'login-error';
    fb.textContent = err.message || 'No se pudo procesar la solicitud.';
  } finally {
    btn.disabled = false;
    btn.textContent = '📩 Solicitar Recuperación';
  }
});

$('frmReset').addEventListener('submit', async (ev) => {
  ev.preventDefault();
  const btn = $('btnResetSubmit');
  const fb = $('resetFeedback');
  fb.classList.add('hidden');

  const token = $('resetToken').value.trim();
  const newPassword = $('resetNewPass').value;
  const confirmPassword = $('resetConfirmPass').value;
  if (newPassword !== confirmPassword) {
    fb.className = 'login-error';
    fb.textContent = 'Las contraseñas nuevas no coinciden.';
    return;
  }

  btn.disabled = true;
  btn.textContent = 'Restableciendo...';
  try {
    const res = await api('/api/auth/reset-password', {
      method: 'POST',
      body: JSON.stringify({ token, newPassword })
    });
    $('resetToken').value = '';
    $('resetNewPass').value = '';
    $('resetConfirmPass').value = '';
    fb.className = 'login-success';
    fb.textContent = res.message || 'Contraseña restablecida correctamente.';
    showToast('Contraseña restablecida. Inicia sesión con tu nueva clave.');
    setTimeout(() => setAuthPanel('login'), 1800);
  } catch (err) {
    fb.className = 'login-error';
    fb.textContent = err.message || 'No se pudo restablecer la contraseña.';
  } finally {
    btn.disabled = false;
    btn.textContent = '🔐 Restablecer Contraseña';
  }
});

// ============================================================================
// ADMINISTRACIÓN DE USUARIOS Y ACCESOS (SOLO ADMIN)
// ============================================================================
async function openManageUsersModal() {
  if (!isAdmin()) return;
  const [users, pendingReqs] = await Promise.all([
    api('/api/admin/users'),
    api('/api/admin/recovery-requests').catch(() => [])
  ]);
  openModal('👥 Administración de Usuarios y Accesos al Portal', `
    ${pendingReqs.length > 0 ? `
    <div class="card-box" style="border-color:rgba(245,158,11,0.5)">
      <strong>📩 Solicitudes de Recuperación Pendientes (${pendingReqs.length})</strong>
      <table>
        <thead><tr><th>Fecha UTC</th><th>Usuario</th><th>Tipo</th><th>IP</th><th>Acciones</th></tr></thead>
        <tbody>
          ${pendingReqs.map(r => `<tr>
            <td><code>${String(r.FechaSolicitudUtc).replace('T',' ').slice(0,19)}</code></td>
            <td><code>${esc(r.LoginCorporativo)}</code><br/><span class="subtitle">${esc(r.NombreCompleto)}</span></td>
            <td><span class="badge b-alta">${esc(r.TipoSolicitud)}</span></td>
            <td><code>${esc(r.IpSolicitante || '-')}</code></td>
            <td style="display:flex;gap:5px;flex-wrap:wrap">
              <button class="btn btn-primary btn-sm" data-action="issue-reset-link" data-user-id="${r.IdUsuario}" data-solicitud-id="${r.IdSolicitud}">🔗 Enlace 15 min</button>
              <button class="btn btn-danger btn-sm" data-action="reject-recovery" data-solicitud-id="${r.IdSolicitud}">✖ Rechazar</button>
            </td>
          </tr>`).join('')}
        </tbody>
      </table>
    </div>` : ''}
    <div class="card-box">
      <strong>Otorgar Acceso a Colaborador</strong>
      <form id="frmCreateUser" class="form-grid" style="margin-top:10px;grid-template-columns:1fr 1fr">
        <label>Login Corporativo (ej. DOMSIPECOM\\mgarcia)<input name="loginCorporativo" required /></label>
        <label>Nombre Completo<input name="nombreCompleto" required /></label>
        <label>Correo (opcional)<input name="correo" type="email" placeholder="colaborador@sipecom.com" /></label>
        <label>Rol en el Portal
          <select name="codigoRol">
            <option value="VIEWER" selected>VIEWER — Rol de Vista (Solo lectura, no elimina proyectos)</option>
            <option value="ADMIN">ADMIN — Administrador (Gestión total y eliminar proyectos)</option>
          </select>
        </label>
        <label style="grid-column:1 / -1">Contraseña inicial (10-128 caracteres, mín. 3 tipos: mayús/minús/núm/símbolo)<input name="password" type="password" minlength="10" maxlength="128" required /></label>
        <button type="submit" class="btn btn-primary" style="grid-column:1 / -1;justify-content:center">➕ Dar Acceso al Portal</button>
      </form>
    </div>
    <div class="card-box">
      <strong>Usuarios Registrados (${users.length})</strong>
      <table>
        <thead><tr><th>Usuario</th><th>Nombre</th><th>Rol</th><th>Estado</th><th>Acciones</th></tr></thead>
        <tbody>
          ${users.map(u => {
            const isAdm = (u.CodigoRol || '').toUpperCase() === 'ADMIN';
            const nextRol = isAdm ? 'VIEWER' : 'ADMIN';
            return `<tr>
              <td><code>${esc(u.LoginCorporativo)}</code><br/><span class="subtitle">${esc(u.Correo || '')}</span></td>
              <td>${esc(u.NombreCompleto)}</td>
              <td><span class="badge ${isAdm ? 'b-admin' : 'b-viewer'}">${isAdm ? '🛡️ ADMIN' : '👁️ VISTA'}</span></td>
              <td><span class="badge ${u.Activo ? 'b-ok' : 'b-crit'}">${u.Activo ? 'ACTIVO' : 'INACTIVO'}</span></td>
              <td style="display:flex;gap:5px;flex-wrap:wrap">
                <button class="btn btn-secondary btn-sm" data-action="toggle-role" data-user-id="${u.IdUsuario}" data-next-role="${nextRol}">${isAdm ? 'Pasar a Vista' : 'Hacer Admin'}</button>
                <button class="btn btn-secondary btn-sm" data-action="toggle-active" data-user-id="${u.IdUsuario}" data-next-active="${u.Activo ? 'false' : 'true'}">${u.Activo ? 'Desactivar' : 'Activar'}</button>
                <button class="btn btn-secondary btn-sm" data-action="issue-reset-link" data-user-id="${u.IdUsuario}" title="Generar enlace temporal de 15 min">🔗 Enlace</button>
                <button class="btn btn-secondary btn-sm" data-action="reset-pwd" data-user-id="${u.IdUsuario}" data-user-login="${esc(u.LoginCorporativo)}">🔑 Clave</button>
              </td>
            </tr>`;
          }).join('')}
        </tbody>
      </table>
    </div>`);

  $('frmCreateUser').addEventListener('submit', async (ev) => {
    ev.preventDefault();
    const fd = Object.fromEntries(new FormData(ev.target).entries());
    try {
      await api('/api/admin/users', { method: 'POST', body: JSON.stringify(fd) });
      showToast(`Acceso otorgado a ${fd.loginCorporativo} (${fd.codigoRol})`);
      await openManageUsersModal();
    } catch (err) {
      showToast(err.message, true);
    }
  });
}

function openAdminResetPasswordModal(id, login) {
  openModal(`Restablecer contraseña — ${login}`, `
    <form id="frmAdminResetPwd" class="form-grid">
      <label>Nueva contraseña temporal (10-128 caracteres, mín. 3 tipos: mayús/minús/núm/símbolo)
        <input name="newPassword" type="password" minlength="10" maxlength="128" autocomplete="new-password" required />
      </label>
      <label>Confirmar nueva contraseña
        <input name="confirmPassword" type="password" minlength="10" maxlength="128" autocomplete="new-password" required />
      </label>
      <div style="display:flex;gap:10px;justify-content:flex-end;margin-top:6px">
        <button type="button" class="btn btn-secondary" data-action="close-modal">Cancelar</button>
        <button type="submit" class="btn btn-primary">🔑 Restablecer Clave</button>
      </div>
    </form>`);
  $('frmAdminResetPwd').addEventListener('submit', async (ev) => {
    ev.preventDefault();
    const fd = Object.fromEntries(new FormData(ev.target).entries());
    if (fd.newPassword !== fd.confirmPassword) {
      showToast('Las contraseñas no coinciden', true);
      return;
    }
    try {
      await api(`/api/admin/users/${id}`, { method: 'PUT', body: JSON.stringify({ newPassword: fd.newPassword }) });
      showToast(`Contraseña restablecida para ${login}`);
      await openManageUsersModal();
    } catch (err) {
      showToast(err.message, true);
    }
  });
}

$('btnManageUsers').addEventListener('click', () => openManageUsersModal().catch(err => showToast(err.message, true)));

// ============================================================================
// ELIMINACIÓN SEGURA DE PROYECTO (SOLO ADMIN)
// ============================================================================
$('btnDeleteProject').addEventListener('click', () => {
  if (!isAdmin() || !state.selectedCode) return;
  const code = state.selectedCode;
  openModal(`🗑️ Eliminar Proyecto — ${code}`, `
    <div class="wiki-callout danger" style="margin-top:0">
      <strong>Acción irreversible:</strong> Se eliminará permanentemente el proyecto <code>${esc(code)}</code> junto con sus repositorios, directivas, matriz QA, ejecuciones, hallazgos, aprendizajes y RCAs asociados. El registro de auditoría de eliminación se conservará en <code>sec.AuditoriaEvento</code>.
    </div>
    <form id="frmDeleteProject" class="form-grid" style="margin-top:12px">
      <label>Escribe exactamente <strong>${esc(code)}</strong> para confirmar:
        <input id="confirmDeleteCode" type="text" placeholder="${esc(code)}" autocomplete="off" required />
      </label>
      <div style="display:flex;gap:10px;justify-content:flex-end;margin-top:6px">
        <button type="button" class="btn btn-secondary" data-action="close-modal">Cancelar</button>
        <button type="submit" id="btnConfirmDelete" class="btn btn-danger" disabled>🗑️ Eliminar Permanentemente</button>
      </div>
    </form>`);

  const inp = $('confirmDeleteCode');
  const submitBtn = $('btnConfirmDelete');
  inp.addEventListener('input', () => {
    submitBtn.disabled = inp.value.trim() !== code;
  });

  $('frmDeleteProject').addEventListener('submit', async (ev) => {
    ev.preventDefault();
    if (inp.value.trim() !== code) return;
    submitBtn.disabled = true;
    submitBtn.textContent = 'Eliminando...';
    try {
      await api(`/api/projects/${encodeURIComponent(code)}`, { method: 'DELETE' });
      $('modalBackdrop').classList.add('hidden');
      showToast(`Proyecto ${code} eliminado correctamente`);
      state.selectedCode = null;
      await loadPortfolioData();
    } catch (err) {
      showToast(err.message, true);
      submitBtn.disabled = false;
      submitBtn.textContent = '🗑️ Eliminar Permanentemente';
    }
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

if (location.hash && location.hash.startsWith('#reset')) {
  const qIdx = location.hash.indexOf('token=');
  const urlToken = qIdx >= 0 ? decodeURIComponent(location.hash.slice(qIdx + 6).split('&')[0]) : '';
  // Limpiar el token de la barra del navegador para evitar fuga en historial/Referer
  history.replaceState(null, '', '#reset');
  showLoginScreen();
  setAuthPanel('reset', urlToken);
} else if (location.hash && location.hash.startsWith('#wiki')) {
  const anchor = location.hash.length > 5 ? location.hash.slice(1) : null;
  setView('wiki', anchor);
  init().catch(err => showToast(err.message, true));
} else {
  init().catch(err => showToast(err.message, true));
}
