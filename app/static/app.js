/* CampusCred — Client Controller (CSP-safe: zero inline handlers, zero emojis) */

const state = {
  atividades: [],
  participantes: [],
  inscricoes: [],
  certificados: [],
  auditorias: [],
  logs: [],
  selectedAtividadeChamada: 1,
  demoMode: false,
};

const MESES = ["JAN", "FEV", "MAR", "ABR", "MAI", "JUN", "JUL", "AGO", "SET", "OUT", "NOV", "DEZ"];

const TIPO_LABEL = {
  PALESTRA: "Palestra",
  MINICURSO: "Minicurso",
  WORKSHOP: "Workshop",
  MESA_REDONDA: "Mesa-Redonda",
};

const ICON_USER = `<svg viewBox="0 0 24 24" width="13" height="13" fill="none" stroke="currentColor" stroke-width="1.8" aria-hidden="true"><path d="M19 21v-2a4 4 0 0 0-4-4H9a4 4 0 0 0-4 4v2"/><circle cx="12" cy="7" r="4"/></svg>`;
const ICON_PIN = `<svg viewBox="0 0 24 24" width="13" height="13" fill="none" stroke="currentColor" stroke-width="1.8" aria-hidden="true"><path d="M20 10c0 6-8 12-8 12s-8-6-8-12a8 8 0 0 1 16 0Z"/><circle cx="12" cy="10" r="3"/></svg>`;
const ICON_CLOCK = `<svg viewBox="0 0 24 24" width="13" height="13" fill="none" stroke="currentColor" stroke-width="1.8" aria-hidden="true"><circle cx="12" cy="12" r="10"/><polyline points="12 6 12 12 16 14"/></svg>`;
const ICON_SEAL = `<svg viewBox="0 0 24 24" width="16" height="16" fill="none" stroke="currentColor" stroke-width="2" aria-hidden="true"><path d="M22 11.08V12a10 10 0 1 1-5.93-9.14"/><polyline points="22 4 12 14.01 9 11.01"/></svg>`;

// Utilitários
async function apiFetch(url, options = {}) {
  const res = await fetch(url, {
    headers: { "Content-Type": "application/json", ...(options.headers || {}) },
    ...options,
  });
  const data = await res.json().catch(() => ({ ok: false, message: "Resposta inválida do servidor." }));
  return { status: res.status, ok: res.ok, data };
}

function escapeHtml(str) {
  if (str === null || str === undefined) return "";
  return String(str)
    .replaceAll("&", "&amp;")
    .replaceAll("<", "&lt;")
    .replaceAll(">", "&gt;")
    .replaceAll('"', "&quot;")
    .replaceAll("'", "&#39;");
}

function formatDateTime(iso) {
  if (!iso) return "—";
  const [datePart, timePart] = String(iso).split(" ");
  const [y, m, d] = datePart.split("-");
  return `${d}/${m}/${y} ${(timePart || "").slice(0, 5)}`;
}

function parseScheduleParts(isoStart, isoEnd) {
  const [dPart, tStart] = String(isoStart || "").split(" ");
  const [, tEnd] = String(isoEnd || "").split(" ");
  const [, m, d] = (dPart || "2026-11-09").split("-");
  const mes = MESES[Math.max(0, Number(m) - 1)] || "NOV";
  return {
    dayLabel: `${d} ${mes}`,
    start: (tStart || "").slice(0, 5),
    end: (tEnd || "").slice(0, 5),
  };
}

function pad2(n) {
  return String(Number(n || 0)).padStart(2, "0");
}

function showBanner({ type, badge, title, message, oracleRaw = null }) {
  const banner = document.getElementById("feedback-banner");
  const badgeEl = document.getElementById("feedback-badge");
  const titleEl = document.getElementById("feedback-title");
  const msgEl = document.getElementById("feedback-message");
  const rawEl = document.getElementById("feedback-oracle-raw");
  const goLogsBtn = document.getElementById("btn-go-logs");

  banner.className = `dispatch type-${type}`;
  badgeEl.className = `tag ${
    type === "success" ? "tag-success" : type === "warning" ? "tag-warning" : "tag-danger"
  }`;
  badgeEl.textContent = badge;
  titleEl.textContent = title;
  msgEl.textContent = message;

  if (oracleRaw) {
    rawEl.textContent = oracleRaw;
    rawEl.classList.remove("hidden");
    goLogsBtn.classList.remove("hidden");
  } else {
    rawEl.classList.add("hidden");
    goLogsBtn.classList.add("hidden");
  }
}

function hideBanner() {
  document.getElementById("feedback-banner").classList.add("hidden");
}

function switchTab(tabName) {
  document.querySelectorAll(".chapter-btn").forEach((btn) => {
    btn.classList.toggle("active", btn.dataset.tab === tabName);
  });
  document.querySelectorAll(".view-panel").forEach((panel) => {
    panel.classList.toggle("active", panel.id === `tab-${tabName}`);
  });
}

// Carga & Sincronização com Oracle
async function refreshAll() {
  await Promise.all([
    loadHealth(),
    loadParticipantes(),
    loadAtividades(),
    loadInscricoes(),
    loadCertificados(),
    loadAuditoriaELogs(),
  ]);
  await loadChamada(state.selectedAtividadeChamada);
}

async function loadHealth() {
  const pill = document.getElementById("db-status-pill");
  const txt = document.getElementById("db-status-text");
  try {
    const { ok, data } = await apiFetch("/api/health");
    if (!ok) throw new Error("Falha no healthcheck");

    pill.className = "db-pill is-ok";
    txt.textContent = `${data.db_user}@${data.pdb_name}`;

    document.getElementById("kpi-atividades").textContent = pad2(data.total_atividades);
    document.getElementById("kpi-inscricoes").textContent = `${pad2(data.total_confirmadas)} / ${pad2(data.total_fila)}`;
    document.getElementById("kpi-certificados").textContent = pad2(data.total_certificados);
    document.getElementById("kpi-observabilidade").textContent = `${pad2(data.total_auditorias)} / ${pad2(data.total_logs_erro)}`;
  } catch (_err) {
    pill.className = "db-pill is-err";
    txt.textContent = "Oracle offline";
  }
}

async function loadParticipantes() {
  const { ok, data } = await apiFetch("/api/participantes");
  if (!ok) return;
  state.participantes = data.participantes;

  const sel = document.getElementById("select-participante");
  const current = sel.value;
  sel.innerHTML = state.participantes
    .map((p) => {
      const inactive = p.ativo === "N" ? " [INATIVO]" : "";
      return `<option value="${Number(p.id_participante)}">#${Number(p.id_participante)} · ${escapeHtml(p.nome)}${inactive}</option>`;
    })
    .join("");
  if (current) sel.value = current;
  renderSelectedActorMeta();
}

function renderSelectedActorMeta() {
  const sel = document.getElementById("select-participante");
  const p = state.participantes.find((item) => Number(item.id_participante) === Number(sel.value));
  const tag = document.getElementById("actor-status-tag");
  const meta = document.getElementById("actor-meta");
  if (!p) return;

  if (p.ativo === "S") {
    tag.className = "tag tag-success";
    tag.textContent = "Ativo";
  } else {
    tag.className = "tag tag-danger";
    tag.textContent = "Inativo";
  }

  meta.innerHTML = `
    <span>${escapeHtml(p.tipo_vinculo)} · ${escapeHtml(p.prontuario_cpf)}</span>
    <span>${escapeHtml(p.curso_ou_origem || "IFSP Campus Araraquara")}</span>
  `;
}

async function loadAtividades() {
  const { ok, data } = await apiFetch("/api/atividades");
  if (!ok) return;
  state.atividades = data.atividades;

  renderAtividades();
  populateAtividadeSelects();
}

function populateAtividadeSelects() {
  const filtro = document.getElementById("filtro-atividade-insc");
  const prevFiltro = filtro.value;
  filtro.innerHTML =
    `<option value="">Todas as atividades</option>` +
    state.atividades
      .map((a) => `<option value="${Number(a.id_atividade)}">#${Number(a.id_atividade)} · ${escapeHtml(a.titulo_atividade)}</option>`)
      .join("");
  if (prevFiltro) filtro.value = prevFiltro;

  const selChamada = document.getElementById("select-atividade-chamada");
  selChamada.innerHTML = state.atividades
    .map(
      (a) =>
        `<option value="${Number(a.id_atividade)}">#${Number(a.id_atividade)} · ${escapeHtml(a.titulo_atividade)} (${Number(a.qtd_sessoes)} sess.)</option>`
    )
    .join("");
  selChamada.value = String(state.selectedAtividadeChamada);
}

function buildSeatDots(totais, confirmados, fila) {
  const cap = Math.min(20, Number(totais || 0));
  const conf = Math.min(cap, Number(confirmados || 0));
  const wait = Math.min(8, Number(fila || 0));
  let html = "";
  for (let i = 0; i < conf; i += 1) {
    html += `<i class="seat-dot is-taken" title="Vaga confirmada"></i>`;
  }
  for (let i = conf; i < cap; i += 1) {
    html += `<i class="seat-dot is-open" title="Vaga livre"></i>`;
  }
  for (let i = 0; i < wait; i += 1) {
    html += `<i class="seat-dot is-wait" title="Lista de espera"></i>`;
  }
  return html;
}

function renderAtividades() {
  const grid = document.getElementById("atividades-grid");
  grid.innerHTML = state.atividades
    .map((a) => {
      const idAtiv = Number(a.id_atividade);
      const lotada = a.vagas_disponiveis <= 0;
      const { dayLabel, start, end } = parseScheduleParts(a.data_hora_inicio, a.data_hora_fim);
      const tipoTxt = TIPO_LABEL[a.tipo_atividade] || a.tipo_atividade;

      const statusTag =
        a.status_atividade === "ABERTA"
          ? lotada
            ? `<span class="tag tag-warning">Lotada · ${Number(a.qtd_lista_espera)} na fila</span>`
            : `<span class="tag tag-success">${Number(a.vagas_disponiveis)} vaga(s) livre(s)</span>`
          : `<span class="tag tag-danger">${escapeHtml(a.status_atividade)}</span>`;

      let actionBtn;
      if (a.status_atividade !== "ABERTA") {
        actionBtn = state.demoMode
          ? `<button class="btn-danger-outline" type="button" data-action="inscrever" data-id="${idAtiv}">Forçar ORA-20005</button>`
          : `<button class="btn-outline" type="button" disabled>Encerrada</button>`;
      } else if (lotada) {
        actionBtn = `<button class="btn-outline" type="button" data-action="inscrever" data-id="${idAtiv}">Entrar na Fila</button>`;
      } else {
        actionBtn = `<button class="btn-terracotta" type="button" data-action="inscrever" data-id="${idAtiv}">Inscrever Participante</button>`;
      }

      return `
        <article class="ticket-row kind-${escapeHtml(a.tipo_atividade)}">
          <div class="ticket-time">
            <span class="time-day">${escapeHtml(dayLabel)}</span>
            <span class="time-hours">${escapeHtml(start)}</span>
            <span class="time-end">até ${escapeHtml(end)}</span>
          </div>

          <div class="ticket-main">
            <div class="ticket-tags">
              <span class="tag tag-neutral">#${pad2(idAtiv)} · ${escapeHtml(tipoTxt)}</span>
              ${statusTag}
            </div>
            <h3 class="ticket-title">${escapeHtml(a.titulo_atividade)}</h3>
            <div class="ticket-meta">
              <span class="meta-item">${ICON_USER} <strong>${escapeHtml(a.nome_palestrante)}</strong></span>
              <span class="meta-item">${ICON_PIN} ${escapeHtml(a.local_sala)}</span>
              <span class="meta-item">${ICON_CLOCK} ${Number(a.carga_horaria)}h</span>
            </div>
          </div>

          <div class="ticket-action">
            <div class="seat-block">
              <div class="seat-header">
                <span>${Number(a.qtd_confirmados)}/${Number(a.vagas_totais)} vagas</span>
                <span>${Number(a.taxa_ocupacao_pct || 0).toFixed(0)}%</span>
              </div>
              <div class="seat-dots">${buildSeatDots(a.vagas_totais, a.qtd_confirmados, a.qtd_lista_espera)}</div>
            </div>
            ${actionBtn}
          </div>
        </article>
      `;
    })
    .join("");
}

async function inscreverNaAtividade(idAtividade, triggerBtn = null) {
  if (triggerBtn) triggerBtn.disabled = true;
  try {
    const idParticipante = Number(document.getElementById("select-participante").value);
    const { ok, data } = await apiFetch("/api/inscricoes", {
      method: "POST",
      body: JSON.stringify({ id_atividade: idAtividade, id_participante: idParticipante }),
    });

    if (ok) {
      const isWaitlist = data.status === "LISTA_ESPERA";
      showBanner({
        type: isWaitlist ? "warning" : "success",
        badge: isWaitlist ? `COMMIT · FILA #${data.posicao_fila}` : "COMMIT · CONFIRMADA",
        title: isWaitlist ? "Inscrição alocada na lista de espera" : "Vaga confirmada no Oracle",
        message: data.message,
      });
    } else {
      showBanner({
        type: "error",
        badge: data.oracle_code ? `ROLLBACK · ORA-${data.oracle_code}` : "EXCEÇÃO ORACLE",
        title: "Operação recusada por PKG_CAMPUSCRED (registrada em LOG_ERRO)",
        message: data.message || "Erro ao inscrever participante.",
        oracleRaw: data.oracle_error || null,
      });
    }

    await refreshAll();
  } finally {
    if (triggerBtn) triggerBtn.disabled = false;
  }
}

// Módulo 02: Inscrições & Fila
async function loadInscricoes() {
  const idAtiv = document.getElementById("filtro-atividade-insc").value;
  const url = idAtiv ? `/api/inscricoes?id_atividade=${encodeURIComponent(idAtiv)}` : "/api/inscricoes";
  const { ok, data } = await apiFetch(url);
  if (!ok) return;
  state.inscricoes = data.inscricoes;
  renderInscricoes();
}

function renderInscricoes() {
  const tbody = document.getElementById("tbody-inscricoes");
  tbody.innerHTML = state.inscricoes
    .map((i) => {
      const idInsc = Number(i.id_inscricao);
      const tagClass =
        i.status === "CONFIRMADA"
          ? "tag-success"
          : i.status === "LISTA_ESPERA"
          ? "tag-warning"
          : "tag-neutral";

      let actionBtn;
      if (i.status !== "CANCELADA") {
        actionBtn = `<button class="btn-danger-outline btn-sm" type="button" data-action="cancelar" data-id="${idInsc}">Cancelar</button>`;
      } else if (state.demoMode) {
        actionBtn = `<button class="btn-outline btn-sm" type="button" data-action="cancelar" data-id="${idInsc}">Forçar ORA-20006</button>`;
      } else {
        actionBtn = `<span class="sub-cell">Cancelada</span>`;
      }

      return `
        <tr>
          <td><code>#${pad2(idInsc)}</code></td>
          <td><strong>#${pad2(i.id_atividade)}</strong> · ${escapeHtml(i.titulo_atividade)}</td>
          <td>
            <strong>${escapeHtml(i.nome_participante)}</strong>
            <span class="sub-cell">${escapeHtml(i.tipo_vinculo)} · ${escapeHtml(i.prontuario_cpf)}</span>
          </td>
          <td><span class="tag ${tagClass}">${escapeHtml(i.status)}</span></td>
          <td>${i.posicao_fila ? `<strong>#${Number(i.posicao_fila)}</strong>` : "—"}</td>
          <td><code>${Number(i.percentual_presenca || 0).toFixed(0)}%</code></td>
          <td class="col-right">${actionBtn}</td>
        </tr>
      `;
    })
    .join("");
}

async function cancelarInscricao(idInscricao, triggerBtn = null) {
  if (triggerBtn) triggerBtn.disabled = true;
  try {
    const { ok, data } = await apiFetch(`/api/inscricoes/${idInscricao}/cancelar`, {
      method: "POST",
    });

    if (ok) {
      const promoted = data.id_inscricao_promovida !== null;
      showBanner({
        type: promoted ? "success" : "warning",
        badge: promoted ? "COMMIT · PROMOÇÃO FIFO" : "COMMIT · CANCELADA",
        title: promoted
          ? `Vaga transferida automaticamente para ${data.nome_promovido || `inscrição #${data.id_inscricao_promovida}`}`
          : `Inscrição #${idInscricao} cancelada`,
        message: data.message,
      });
    } else {
      showBanner({
        type: "error",
        badge: data.oracle_code ? `ROLLBACK · ORA-${data.oracle_code}` : "EXCEÇÃO ORACLE",
        title: "Cancelamento recusado por PKG_CAMPUSCRED (registrado em LOG_ERRO)",
        message: data.message,
        oracleRaw: data.oracle_error || null,
      });
    }

    await refreshAll();
  } finally {
    if (triggerBtn) triggerBtn.disabled = false;
  }
}

// Módulo 03: Diário de Chamada & Certificação
async function loadChamada(idAtividade) {
  if (!idAtividade) return;
  state.selectedAtividadeChamada = Number(idAtividade);
  const { ok, data } = await apiFetch(`/api/atividades/${idAtividade}/chamada`);
  if (!ok) return;

  const { atividade, sessoes, confirmados, presencas } = data;
  document.getElementById("chamada-titulo").textContent =
    `#${pad2(atividade.id_atividade)} · ${atividade.titulo}`;
  document.getElementById("chamada-subtitulo").textContent =
    `Mínimo exigido: ${Number(atividade.percentual_min_cert)}% · Carga horária: ${Number(atividade.carga_horaria)}h · ${sessoes.length} sessão(ões) de chamada`;

  const wrap = document.getElementById("chamada-tabela-wrap");

  if (sessoes.length === 0) {
    wrap.innerHTML = `<p class="muted-text">Esta atividade não possui sessões de chamada cadastradas. Acionar a emissão em lote dispara a regra <code>ORA-20007</code> no Oracle.</p>`;
    return;
  }

  if (confirmados.length === 0) {
    wrap.innerHTML = `<p class="muted-text">Nenhum participante com inscrição confirmada nesta atividade.</p>`;
    return;
  }

  const headerSessoes = sessoes
    .map((s) => `<th title="${escapeHtml(s.titulo_sessao)}">S${Number(s.numero_sessao)}</th>`)
    .join("");

  const rows = confirmados
    .map((c) => {
      const idInsc = Number(c.id_inscricao);
      const colsSessoes = sessoes
        .map((s) => {
          const idSess = Number(s.id_sessao);
          const val = presencas[`${idSess}:${idInsc}`] || "";
          const next = val === "S" ? "N" : "S";
          const cls = val === "S" ? "is-s" : val === "N" ? "is-n" : "is-empty";
          const label = val === "S" ? "P" : val === "N" ? "F" : "·";
          return `
            <td>
              <button class="presenca-btn ${cls}" type="button"
                title="${escapeHtml(s.titulo_sessao)} — clique para alternar"
                data-action="presenca"
                data-sessao="${idSess}"
                data-inscricao="${idInsc}"
                data-next="${next}">
                ${label}
              </button>
            </td>
          `;
        })
        .join("");

      const perc = Math.min(100, Math.max(0, Number(c.percentual_presenca || 0)));
      const elegivel = perc >= Number(atividade.percentual_min_cert);
      const certCell = c.codigo_certificado
        ? `<button class="code-btn" type="button" data-action="validar-cert" data-codigo="${escapeHtml(c.codigo_certificado)}">${escapeHtml(c.codigo_certificado)}</button>`
        : elegivel
        ? `<span class="tag tag-info">Apto p/ emissão</span>`
        : `<span class="tag tag-danger">Abaixo de ${Number(atividade.percentual_min_cert)}%</span>`;

      return `
        <tr>
          <td>
            <strong>${escapeHtml(c.nome_participante)}</strong>
            <span class="sub-cell">${escapeHtml(c.prontuario_cpf)}</span>
          </td>
          ${colsSessoes}
          <td>
            <div class="freq-meter">
              <div class="freq-track" title="Linha preta marca o mínimo de 75%">
                <div class="freq-fill ${elegivel ? "" : "is-low"}" style="width: ${perc}%"></div>
                <span class="freq-threshold"></span>
              </div>
              <span>${perc.toFixed(0)}%</span>
            </div>
          </td>
          <td class="col-right">${certCell}</td>
        </tr>
      `;
    })
    .join("");

  wrap.innerHTML = `
    <table class="ledger-table">
      <thead>
        <tr>
          <th>Participante Confirmado</th>
          ${headerSessoes}
          <th>Frequência</th>
          <th class="col-right">Credencial</th>
        </tr>
      </thead>
      <tbody>${rows}</tbody>
    </table>
  `;
}

async function togglePresenca(idSessao, idInscricao, presente, triggerBtn = null) {
  if (triggerBtn) triggerBtn.disabled = true;
  try {
    const { ok, data } = await apiFetch("/api/presencas", {
      method: "POST",
      body: JSON.stringify({ id_sessao: idSessao, id_inscricao: idInscricao, presente }),
    });

    if (!ok) {
      showBanner({
        type: "error",
        badge: "ERRO",
        title: "Falha ao registrar presença",
        message: data.message || "Erro inesperado.",
        oracleRaw: data.oracle_error || null,
      });
      return;
    }

    await Promise.all([loadChamada(state.selectedAtividadeChamada), loadInscricoes()]);
  } finally {
    if (triggerBtn) triggerBtn.disabled = false;
  }
}

async function emitirCertificadosAtividade(triggerBtn = null) {
  if (triggerBtn) triggerBtn.disabled = true;
  try {
    const idAtividade = Number(document.getElementById("select-atividade-chamada").value);
    const { ok, data } = await apiFetch(`/api/atividades/${idAtividade}/certificados`, {
      method: "POST",
    });

    if (ok) {
      showBanner({
        type: data.qtd_emitidos > 0 ? "success" : "warning",
        badge: `COMMIT · ${data.qtd_emitidos} EMITIDO(S)`,
        title: `Emissão em lote — Atividade #${pad2(idAtividade)}`,
        message: data.message,
      });
    } else {
      showBanner({
        type: "error",
        badge: data.oracle_code ? `ROLLBACK · ORA-${data.oracle_code}` : "EXCEÇÃO ORACLE",
        title: "Emissão bloqueada por PKG_CAMPUSCRED (registrada em LOG_ERRO)",
        message: data.message,
        oracleRaw: data.oracle_error || null,
      });
    }

    await refreshAll();
  } finally {
    if (triggerBtn) triggerBtn.disabled = false;
  }
}

async function loadCertificados() {
  const { ok, data } = await apiFetch("/api/certificados");
  if (!ok) return;
  state.certificados = data.certificados;

  const tbody = document.getElementById("tbody-certificados");
  if (state.certificados.length === 0) {
    tbody.innerHTML = `<tr><td colspan="4" class="muted-text">Nenhum certificado emitido até o momento.</td></tr>`;
    return;
  }

  tbody.innerHTML = state.certificados
    .map(
      (c) => `
      <tr>
        <td><button class="code-btn" type="button" data-action="validar-cert" data-codigo="${escapeHtml(c.codigo_validacao)}">${escapeHtml(c.codigo_validacao)}</button></td>
        <td>${escapeHtml(c.nome_participante)}</td>
        <td>${escapeHtml(c.titulo_atividade)}</td>
        <td class="col-right"><code>${Number(c.percentual_presenca).toFixed(0)}% · ${Number(c.carga_horaria)}h</code></td>
      </tr>
    `
    )
    .join("");
}

function preencherEValidar(codigo) {
  switchTab("chamada");
  document.getElementById("input-codigo-cert").value = codigo;
  validarCertificado(codigo);
}

async function validarCertificado(codigo) {
  const limpo = String(codigo || "").trim();
  const box = document.getElementById("resultado-validacao");
  box.classList.remove("hidden");

  if (!/^[A-Za-z0-9\-]{4,40}$/.test(limpo)) {
    box.innerHTML = `<div class="credential-invalid"><strong>Formato inválido.</strong> Informe um código alfanumérico (ex.: CCR-2026-005-00013-SEED01).</div>`;
    return;
  }

  const { ok, data } = await apiFetch(`/api/certificados/validar/${encodeURIComponent(limpo)}`);

  if (ok && data.valido) {
    const c = data.certificado;
    box.innerHTML = `
      <div class="credential-card">
        <div class="credential-head">
          <span class="credential-seal">${ICON_SEAL} Credencial Autêntica</span>
          <code>${escapeHtml(c.codigo_validacao)}</code>
        </div>
        <div class="credential-name">${escapeHtml(c.nome_participante)}</div>
        <div class="credential-detail">
          Documento: <code>${escapeHtml(c.prontuario_cpf)}</code> · ${escapeHtml(c.nome_evento)}<br/>
          <strong>${escapeHtml(c.titulo_atividade)}</strong> (${escapeHtml(c.nome_palestrante)})
        </div>
        <div class="credential-foot">
          <span>Frequência: <strong>${Number(c.percentual_presenca).toFixed(0)}%</strong> · Carga: <strong>${Number(c.carga_horaria)}h</strong></span>
          <span>Emitido em ${formatDateTime(c.emitido_em)}</span>
        </div>
      </div>
    `;
  } else {
    box.innerHTML = `<div class="credential-invalid"><strong>Código não encontrado.</strong> ${escapeHtml(data.message || "Nenhum certificado corresponde ao código informado.")}</div>`;
  }
}

// Módulo 04: Timeline de Auditoria & Console de Erros
async function loadAuditoriaELogs() {
  const [resAudit, resLogs] = await Promise.all([
    apiFetch("/api/auditoria"),
    apiFetch("/api/logs-erro"),
  ]);

  if (resAudit.ok) {
    state.auditorias = resAudit.data.auditorias;
    document.getElementById("badge-count-audit").textContent = state.auditorias.length;
    const container = document.getElementById("timeline-auditoria");
    container.innerHTML =
      state.auditorias.length === 0
        ? `<p class="muted-text">Nenhum evento de auditoria registrado após o último reset. Execute uma inscrição ou cancelamento para observar o disparo da trigger.</p>`
        : state.auditorias
            .map((a) => {
              const opCls = a.operacao === "UPDATE" ? "op-update" : "op-insert";
              const tagCls = a.operacao === "UPDATE" ? "tag-warning" : "tag-info";
              const trans = a.status_anterior
                ? `${escapeHtml(a.status_anterior)} → ${escapeHtml(a.status_novo)}`
                : `NOVO → ${escapeHtml(a.status_novo)}`;
              return `
                <article class="audit-item ${opCls}">
                  <div class="audit-top">
                    <span class="tag ${tagCls}">#${pad2(a.id_auditoria)} · ${escapeHtml(a.operacao)}</span>
                    <span class="audit-transition">${trans}</span>
                  </div>
                  <div class="audit-who">#${pad2(a.id_inscricao)} · ${escapeHtml(a.nome_participante)} — ${escapeHtml(a.titulo_atividade)}</div>
                  <div class="audit-obs">${escapeHtml(a.observacao)}</div>
                  <div class="audit-time">${formatDateTime(a.registrado_em)} · ${escapeHtml(a.usuario_bd)}</div>
                </article>
              `;
            })
            .join("");
  }

  if (resLogs.ok) {
    state.logs = resLogs.data.logs;
    document.getElementById("badge-count-logs").textContent = state.logs.length;
    const stream = document.getElementById("console-logs");
    stream.innerHTML =
      state.logs.length === 0
        ? `<p class="console-empty">&gt; LOG_ERRO vazio. Tente forçar ORA-20004 (conflito de horário) ou ORA-20007 (sem sessões) para observar a persistência autônoma pós-ROLLBACK.</p>`
        : state.logs
            .map(
              (l) => `
              <article class="log-entry">
                <div class="log-head">
                  <span class="log-code">LOG #${pad2(l.id_log)} · SQLCODE ${escapeHtml(l.codigo_erro)}</span>
                  <span class="log-ctx">${formatDateTime(l.ocorrido_em)}</span>
                </div>
                <div class="log-origin">${escapeHtml(l.origem)}</div>
                <div class="log-msg">${escapeHtml(l.mensagem_erro)}</div>
                ${l.contexto ? `<div class="log-ctx">ctx: ${escapeHtml(l.contexto)}</div>` : ""}
              </article>
            `
            )
            .join("");
  }
}

// Inicialização & Delegação Segura de Eventos
document.addEventListener("DOMContentLoaded", () => {
  document.querySelectorAll(".chapter-btn").forEach((btn) => {
    btn.addEventListener("click", () => switchTab(btn.dataset.tab));
  });

  document.getElementById("btn-refresh-all").addEventListener("click", refreshAll);
  document.getElementById("btn-close-banner").addEventListener("click", hideBanner);
  document.getElementById("btn-go-logs").addEventListener("click", () => switchTab("auditoria"));

  document.getElementById("select-participante").addEventListener("change", renderSelectedActorMeta);

  document.getElementById("toggle-demo-mode").addEventListener("change", (e) => {
    state.demoMode = e.target.checked;
    document.getElementById("demo-hints-bar").classList.toggle("hidden", !state.demoMode);
    renderAtividades();
    renderInscricoes();
  });

  document.getElementById("filtro-atividade-insc").addEventListener("change", loadInscricoes);
  document.getElementById("select-atividade-chamada").addEventListener("change", (e) => {
    loadChamada(Number(e.target.value));
  });
  document.getElementById("btn-emitir-certificados").addEventListener("click", (e) => {
    emitirCertificadosAtividade(e.currentTarget);
  });

  document.getElementById("form-validar-cert").addEventListener("submit", (e) => {
    e.preventDefault();
    validarCertificado(document.getElementById("input-codigo-cert").value);
  });

  document.addEventListener("click", (e) => {
    const btn = e.target.closest("[data-action]");
    if (!btn || btn.disabled) return;

    const action = btn.dataset.action;
    if (action === "inscrever") {
      inscreverNaAtividade(Number(btn.dataset.id), btn);
    } else if (action === "cancelar") {
      cancelarInscricao(Number(btn.dataset.id), btn);
    } else if (action === "presenca") {
      togglePresenca(Number(btn.dataset.sessao), Number(btn.dataset.inscricao), btn.dataset.next, btn);
    } else if (action === "validar-cert") {
      preencherEValidar(btn.dataset.codigo);
    }
  });

  refreshAll();
});
