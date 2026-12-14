const PRIVACY_KEY = 'ledger-hide-balance';
const STORAGE_KEY = 'pocket-ledger-v1';

const state = {
  transactions: [],
  subscriptions: [],
  goals: [],
  page: 'overview',
  plansTab: 'subscriptions',
  analyticsMode: 'expense',
  selectedDayIdx: 6,
  hideBalance: (() => {
    try { return localStorage.getItem(PRIVACY_KEY) === '1'; } catch { return false; }
  })()
};

const $ = s => document.querySelector(s);
const money = n => new Intl.NumberFormat('uk-UA', {
  style: 'currency',
  currency: 'UAH',
  maximumFractionDigits: 0
}).format(Number(n) || 0);

function todayLocalISO() {
  return toLocalISO(new Date());
}

function toLocalISO(d) {
  const y = d.getFullYear();
  const m = String(d.getMonth() + 1).padStart(2, '0');
  const day = String(d.getDate()).padStart(2, '0');
  return `${y}-${m}-${day}`;
}

function dateFmt(d) {
  if (!d) return 'Без даты';
  const dt = new Date(d + 'T12:00:00');
  if (Number.isNaN(dt.getTime())) return 'Без даты';
  return dt.toLocaleDateString('ru-RU', { day: 'numeric', month: 'short', year: 'numeric' });
}

function parseAmount(raw) {
  if (raw === null || raw === undefined) return NaN;
  const normalized = String(raw).trim().replace(/\s+/g, '').replace(',', '.');
  if (!normalized) return NaN;
  return Number(normalized);
}

function pluralSubs(n) {
  const abs = Math.abs(n) % 100;
  const last = abs % 10;
  if (abs > 10 && abs < 20) return `${n} активных подписок`;
  if (last === 1) return `${n} активная подписка`;
  if (last >= 2 && last <= 4) return `${n} активные подписки`;
  return `${n} активных подписок`;
}

let editing = null;
let toastTimer;
let isSubmitting = false;
let appBooted = false;
let pendingOTAEvent = null;
let pendingBannerAction = null;
let activeKind = 'transactions';

const PAGE_ORDER = ['overview', 'analytics', 'plans'];
let dockMoveTimer = null;
const segTimers = {};

function postNative(handler, payload) {
  try {
    window.webkit?.messageHandlers?.[handler]?.postMessage(payload);
  } catch {
    // Ignore when previewing outside WKWebView
  }
}

window.addEventListener('error', e => {
  if (!appBooted) {
    postNative('ledgerOTA', { type: 'bootError', message: String(e?.message || 'Boot error') });
  }
});

window.addEventListener('unhandledrejection', e => {
  if (!appBooted) {
    postNative('ledgerOTA', { type: 'bootError', message: String(e?.reason || 'Boot rejection') });
  }
});

function hasAnyEntries(obj) {
  return Boolean(
    (Array.isArray(obj?.transactions) && obj.transactions.length) ||
    (Array.isArray(obj?.subscriptions) && obj.subscriptions.length) ||
    (Array.isArray(obj?.goals) && obj.goals.length)
  );
}

function normalizeStore(parsed) {
  return {
    transactions: Array.isArray(parsed?.transactions) ? parsed.transactions : [],
    subscriptions: Array.isArray(parsed?.subscriptions) ? parsed.subscriptions : [],
    goals: Array.isArray(parsed?.goals) ? parsed.goals : []
  };
}

function readStore() {
  let local = null;
  try {
    const raw = localStorage.getItem(STORAGE_KEY);
    if (raw) local = normalizeStore(JSON.parse(raw));
  } catch {
    local = null;
  }

  let nativeBackup = null;
  try {
    const nativeRaw = window.__LEDGER_NATIVE__?.initialData;
    if (nativeRaw) nativeBackup = normalizeStore(JSON.parse(nativeRaw));
  } catch {
    nativeBackup = null;
  }

  if (local && hasAnyEntries(local)) {
    if (!nativeBackup || !hasAnyEntries(nativeBackup)) {
      postNative('ledgerStorage', { action: 'save', payload: JSON.stringify(local) });
    }
    return local;
  }

  if (nativeBackup && hasAnyEntries(nativeBackup)) {
    try {
      localStorage.setItem(STORAGE_KEY, JSON.stringify(nativeBackup));
    } catch {
      // Keep running from native backup if localStorage is restricted
    }
    return nativeBackup;
  }

  return local || { transactions: [], subscriptions: [], goals: [] };
}

function writeStore() {
  const payload = JSON.stringify({
    transactions: state.transactions,
    subscriptions: state.subscriptions,
    goals: state.goals
  });
  let savedLocal = false;
  try {
    localStorage.setItem(STORAGE_KEY, payload);
    savedLocal = true;
  } catch {
    savedLocal = false;
  }
  postNative('ledgerStorage', { action: 'save', payload });
  if (!savedLocal && !window.webkit?.messageHandlers?.ledgerStorage) {
    throw new Error('Не удалось сохранить данные на устройстве');
  }
}

async function api(collection, method = 'GET', id = null, data = null) {
  if (!['transactions', 'subscriptions', 'goals'].includes(collection)) {
    throw new Error('Неизвестный раздел');
  }
  const rows = state[collection];
  if (method === 'GET') return rows;
  if (method === 'POST') {
    const item = {
      ...data,
      id: (typeof crypto !== 'undefined' && crypto.randomUUID)
        ? crypto.randomUUID()
        : String(Date.now()) + Math.random().toString(16).slice(2)
    };
    rows.unshift(item);
    writeStore();
    return item;
  }
  const index = rows.findIndex(x => String(x.id) === String(id));
  if (index < 0) throw new Error('Запись не найдена');
  if (method === 'PATCH') {
    rows[index] = { ...rows[index], ...data, id: rows[index].id };
    writeStore();
    return rows[index];
  }
  if (method === 'DELETE') {
    rows.splice(index, 1);
    writeStore();
    return { ok: true };
  }
  throw new Error('Недопустимое действие');
}

async function load() {
  const saved = readStore();
  state.transactions = saved.transactions;
  state.subscriptions = saved.subscriptions;
  state.goals = saved.goals;
  render();
}

function toast(msg) {
  $('#toastText').textContent = msg;
  $('#toast').classList.add('show');
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => $('#toast').classList.remove('show'), 2400);
}

/* ===== Motion-Only Liquid Glass Controller ===== */
function moveBubbleWithGlass(bubbleEl, targetIndex, animate) {
  if (!bubbleEl) return;
  bubbleEl.style.transform = `translateX(${targetIndex * 100}%)`;
  if (!animate) return;
  bubbleEl.classList.remove('is-moving');
  void bubbleEl.offsetWidth;
  bubbleEl.classList.add('is-moving');
  clearTimeout(dockMoveTimer);
  dockMoveTimer = setTimeout(() => {
    bubbleEl.classList.remove('is-moving');
  }, 450);
}

function moveSegThumb(segId, targetIndex, animate) {
  const seg = document.getElementById(segId);
  if (!seg) return;
  const thumb = seg.querySelector('.seg-thumb');
  if (!thumb) return;
  thumb.style.transform = `translateX(${targetIndex * 100}%)`;
  if (!animate) return;
  thumb.classList.remove('is-moving');
  void thumb.offsetWidth;
  thumb.classList.add('is-moving');
  clearTimeout(segTimers[segId]);
  segTimers[segId] = setTimeout(() => {
    thumb.classList.remove('is-moving');
  }, 430);
}

function setPage(page) {
  const normalized = PAGE_ORDER.includes(page) ? page : 'overview';
  const changed = state.page !== normalized;
  state.page = normalized;

  document.querySelectorAll('.page').forEach(p => p.classList.toggle('active', p.id === 'page-' + normalized));
  document.querySelectorAll('.nav-item').forEach(b => b.classList.toggle('active', b.dataset.page === normalized));
  document.querySelectorAll('.dock-item').forEach(b => b.classList.toggle('active', b.dataset.page === normalized));

  const idx = PAGE_ORDER.indexOf(normalized);
  moveBubbleWithGlass($('#dockBubble'), idx, changed);

  const crumb = $('#crumbName');
  if (crumb) {
    crumb.textContent = {
      overview: 'Обзор',
      analytics: 'Аналитика',
      plans: 'Планы'
    }[normalized] || 'Обзор';
  }
  window.scrollTo({ top: 0, behavior: 'smooth' });
}

function setPlansTab(tab) {
  const normalized = tab === 'goals' ? 'goals' : 'subscriptions';
  const changed = state.plansTab !== normalized;
  state.plansTab = normalized;
  document.querySelectorAll('#plansTabSeg .seg-btn').forEach(b => {
    b.classList.toggle('active', b.dataset.plan === normalized);
  });
  $('#pane-subscriptions')?.classList.toggle('active', normalized === 'subscriptions');
  $('#pane-goals')?.classList.toggle('active', normalized === 'goals');
  moveSegThumb('plansTabSeg', normalized === 'goals' ? 1 : 0, changed);
}

function setAnalyticsMode(mode) {
  const normalized = mode === 'income' ? 'income' : 'expense';
  const changed = state.analyticsMode !== normalized;
  state.analyticsMode = normalized;
  document.querySelectorAll('#analyticsModeSeg .seg-btn').forEach(b => {
    b.classList.toggle('active', b.dataset.mode === normalized);
  });
  moveSegThumb('analyticsModeSeg', normalized === 'income' ? 1 : 0, changed);
  renderAnalytics();
}

document.querySelectorAll('[data-page]').forEach(b => b.addEventListener('click', () => setPage(b.dataset.page)));
document.querySelectorAll('[data-goto]').forEach(b => b.addEventListener('click', () => setPage(b.dataset.goto)));
$('#openGoalsLink')?.addEventListener('click', () => {
  setPage('plans');
  setPlansTab('goals');
});
$('.brand')?.addEventListener('click', e => {
  e.preventDefault();
  setPage('overview');
});

document.querySelectorAll('#analyticsModeSeg .seg-btn').forEach(b => {
  b.addEventListener('click', () => setAnalyticsMode(b.dataset.mode));
});
document.querySelectorAll('#plansTabSeg .seg-btn').forEach(b => {
  b.addEventListener('click', () => setPlansTab(b.dataset.plan));
});

/* ===== Privacy Toggle ===== */
function updatePrivacyIcon() {
  const icon = $('#eyeIcon');
  if (!icon) return;
  icon.innerHTML = state.hideBalance
    ? '<path d="M17.94 17.94A10.94 10.94 0 0 1 12 20c-7 0-11-8-11-8a21.8 21.8 0 0 1 5.06-5.94"/><path d="M1 1l22 22"/>'
    : '<path d="M1 12s4-8 11-8 11 8 11 8-4 8-11 8-11-8-11-8z"/><circle cx="12" cy="12" r="3"/>';
}

$('#togglePrivacy')?.addEventListener('click', () => {
  state.hideBalance = !state.hideBalance;
  try { localStorage.setItem(PRIVACY_KEY, state.hideBalance ? '1' : '0'); } catch {}
  updatePrivacyIcon();
  render();
});

function animateValue(el, target, prefix = '') {
  if (!el) return;
  if (el._raf) cancelAnimationFrame(el._raf);
  if (state.hideBalance) {
    el.textContent = prefix ? `${prefix} ••••` : '₴ ••••••';
    return;
  }
  const start = performance.now();
  const duration = 500;
  function tick(now) {
    let p = Math.min(1, (now - start) / duration);
    p = 1 - Math.pow(1 - p, 3);
    el.textContent = prefix + money(target * p);
    if (p < 1) {
      el._raf = requestAnimationFrame(tick);
    } else {
      el._raf = null;
      el.textContent = prefix + money(target);
    }
  }
  el._raf = requestAnimationFrame(tick);
}

/* ===== Render ===== */
function render() {
  updatePrivacyIcon();

  const inc = state.transactions
    .filter(x => x.type === 'income')
    .reduce((a, x) => a + (Number(x.amount) || 0), 0);
  const exp = state.transactions
    .filter(x => x.type === 'expense')
    .reduce((a, x) => a + (Number(x.amount) || 0), 0);

  animateValue($('#balance'), inc - exp);
  animateValue($('#income'), inc, '+');
  animateValue($('#expense'), exp, '−');

  const activeSubs = state.subscriptions.filter(x => x.active !== false);
  const monthly = activeSubs.reduce((a, x) => a + (Number(x.amount) || 0) * (x.period === 'yearly' ? 1 / 12 : 1), 0);

  if ($('#monthlySubs')) $('#monthlySubs').textContent = money(monthly);
  if ($('#subCount')) $('#subCount').textContent = pluralSubs(activeSubs.length);

  renderRecent();
  renderGoals();
  renderSubs(activeSubs, monthly);
  renderAnalytics();
  renderTransactions();
}

function catIcon(tx) {
  if (tx.type === 'income') return '↙';
  const c = String(tx.category || '').toLowerCase();
  if (c.includes('продукт')) return '🛒';
  if (c.includes('транспорт')) return '◈';
  if (c.includes('жиль')) return '⌂';
  if (c.includes('развлеч')) return '♫';
  if (c.includes('здоров')) return '✚';
  if (c.includes('покуп')) return '◫';
  if (c.includes('перевод')) return '⇄';
  return '↗';
}

function txMarkup(x) {
  const amtText = state.hideBalance ? '••••' : `${x.type === 'income' ? '+' : '−'}${money(x.amount)}`;
  return `<div class="transaction-row"><div class="item-icon">${catIcon(x)}</div><div class="item-main"><strong>${esc(x.title)}</strong><small>${esc(x.category || 'Другое')} · ${dateFmt(x.date)}</small></div><div class="amount ${x.type === 'income' ? 'income' : 'expense'}">${amtText}</div><button type="button" class="more-btn" data-delete-kind="transactions" data-delete-id="${esc(x.id)}" title="Удалить">×</button></div>`;
}

function renderRecent() {
  const list = [...state.transactions]
    .sort((a, b) => (b.date || '').localeCompare(a.date || ''))
    .slice(0, 6);
  $('#recentList').innerHTML = list.length
    ? list.map(txMarkup).join('')
    : '<div class="empty-state">Пока нет операций. Нажми «Добавить», чтобы создать первую запись.</div>';
}

function renderAnalytics() {
  const mode = state.analyticsMode;
  const labelEl = $('#weekModeLabel');
  if (labelEl) labelEl.textContent = mode === 'income' ? 'Доходы за неделю' : 'Расходы за неделю';

  // Build last 7 calendar days ending today
  const days = [];
  const now = new Date();
  for (let i = 6; i >= 0; i--) {
    const dt = new Date(now.getFullYear(), now.getMonth(), now.getDate() - i);
    const iso = toLocalISO(dt);
    const shortDay = dt.toLocaleDateString('ru-RU', { weekday: 'short' }).replace('.', '');
    const dayCap = shortDay.charAt(0).toUpperCase() + shortDay.slice(1);
    const sum = state.transactions
      .filter(t => t.type === mode && t.date === iso)
      .reduce((acc, t) => acc + (Number(t.amount) || 0), 0);
    days.push({ iso, label: dayCap, sum });
  }

  const weekSum = days.reduce((a, d) => a + d.sum, 0);
  if ($('#weekTotal')) {
    $('#weekTotal').textContent = state.hideBalance ? '₴ ••••••' : money(weekSum);
  }

  const maxDay = Math.max(1, ...days.map(d => d.sum));
  if (state.selectedDayIdx < 0 || state.selectedDayIdx >= days.length) {
    state.selectedDayIdx = days.length - 1;
  }

  const weekChart = $('#weekChart');
  if (weekChart) {
    weekChart.innerHTML = days.map((d, idx) => {
      const pct = d.sum > 0 ? Math.max(18, Math.round((d.sum / maxDay) * 100)) : 14;
      const active = idx === state.selectedDayIdx;
      const tip = state.hideBalance ? '••••' : money(d.sum);
      return `<button type="button" class="bar-col ${active ? 'active' : ''}" data-day-idx="${idx}">${active ? `<span class="bar-tooltip">${tip}</span>` : ''}<div class="bar-pill" style="height:${pct}%"></div><span class="bar-day">${esc(d.label)}</span></button>`;
    }).join('');
  }

  // Category breakdown (2x3 grid)
  const baseCats = mode === 'income'
    ? ['Зарплата', 'Перевод', 'Другое', 'Покупки', 'Развлечения', 'Продукты']
    : ['Продукты', 'Транспорт', 'Жильё', 'Развлечения', 'Покупки', 'Другое'];

  const totals = new Map();
  state.transactions
    .filter(t => t.type === mode)
    .forEach(t => {
      const c = t.category || 'Другое';
      totals.set(c, (totals.get(c) || 0) + (Number(t.amount) || 0));
    });

  const merged = [];
  totals.forEach((sum, name) => merged.push({ name, sum }));
  merged.sort((a, b) => b.sum - a.sum);
  for (const name of baseCats) {
    if (merged.length >= 6) break;
    if (!merged.some(x => x.name === name)) merged.push({ name, sum: 0 });
  }
  const top6 = merged.slice(0, 6);

  const catGrid = $('#categoryGrid');
  if (catGrid) {
    catGrid.innerHTML = top6.map(c =>
      `<div class="cat-card"><span>${esc(c.name)}</span><strong>${state.hideBalance ? '••••' : money(c.sum)}</strong></div>`
    ).join('');
  }
}

function renderTransactions() {
  const q = ($('#transactionSearch')?.value || '').toLowerCase();
  const f = $('#typeFilter')?.value || 'all';
  const items = [...state.transactions]
    .filter(x => (f === 'all' || x.type === f) && (`${x.title || ''} ${x.category || ''}`.toLowerCase().includes(q)))
    .sort((a, b) => (b.date || '').localeCompare(a.date || ''));
  if ($('#txCountLabel')) $('#txCountLabel').textContent = String(items.length);
  $('#transactionList').innerHTML = items.length
    ? items.map(txMarkup).join('')
    : '<div class="empty-state">Ничего не найдено. Попробуй изменить запрос.</div>';
}

function renderGoals() {
  const goals = state.goals;
  const previewEl = $('#goalPreview');
  if (previewEl) {
    if (goals.length) {
      const g = goals[0];
      const pct = Math.min(100, Math.max(0, Math.round((Number(g.saved) || 0) / Math.max(1, Number(g.target) || 1) * 100)));
      previewEl.innerHTML = `<div class="goal-bento-row"><strong>${esc(g.name)}</strong><span>${pct}%</span></div><div class="progress-track"><div class="progress-fill" style="width:${pct}%"></div></div><div class="goal-bento-meta"><span>${state.hideBalance ? '••••' : money(g.saved)} собрано</span><span>Цель: ${state.hideBalance ? '••••' : money(g.target)}</span></div>`;
    } else {
      previewEl.innerHTML = '<div class="empty-inline">Создай цель, чтобы следить за прогрессом.</div>';
    }
  }

  $('#goalsList').innerHTML = goals.length
    ? goals.map(g => {
      const pct = Math.min(100, Math.max(0, Math.round((Number(g.saved) || 0) / Math.max(1, Number(g.target) || 1) * 100)));
      return `<article class="goal-card"><div class="card-top"><div class="service-mark">◎</div><button type="button" class="more-btn" data-delete-kind="goals" data-delete-id="${esc(g.id)}" title="Удалить">×</button></div><h3>${esc(g.name)}</h3><p>${esc(g.note || 'Финансовая цель')}</p><div class="goal-amount">${state.hideBalance ? '••••' : money(g.saved)} <small>из ${state.hideBalance ? '••••' : money(g.target)}</small></div><div class="progress-track"><div class="progress-fill" style="width:${pct}%"></div></div><div class="card-foot"><span>${pct}% накоплено</span><button type="button" data-contribute="${esc(g.id)}">＋ Пополнить</button></div></article>`;
    }).join('')
    : '<div class="empty-state">Пока нет целей. Нажми «＋ Новая цель» и начни копить.</div>';
}

function renderSubs(activeSubs, monthly) {
  if ($('#subsTotal')) $('#subsTotal').textContent = state.hideBalance ? '₴ ••••••' : money(monthly);
  if ($('#subsNumber')) $('#subsNumber').textContent = String(activeSubs.length);
  if ($('#subsYear')) $('#subsYear').textContent = state.hideBalance ? '••••' : money(monthly * 12);

  $('#subscriptionList').innerHTML = state.subscriptions.length
    ? state.subscriptions.map(s => `<article class="subscription-card"><div class="card-top"><div class="service-mark">${esc((s.name || '?').slice(0, 1).toUpperCase())}</div><button type="button" class="more-btn" data-delete-kind="subscriptions" data-delete-id="${esc(s.id)}" title="Удалить">×</button></div><h3>${esc(s.name)}</h3><p>${s.active === false ? 'Приостановлена' : 'Активная подписка'} · ${s.period === 'yearly' ? 'Ежегодно' : 'Ежемесячно'}</p><div class="card-price">${state.hideBalance ? '••••' : money(s.amount)}<span> / ${s.period === 'yearly' ? 'год' : 'мес.'}</span></div><div class="card-foot"><span>Следующий платёж: ${dateFmt(s.nextDate)}</span><span>${s.active === false ? 'Пауза' : '● Активна'}</span></div></article>`).join('')
    : '<div class="empty-state">Подписок пока нет. Добавь регулярные списания, чтобы держать их под контролем.</div>';
}

function esc(s = '') {
  return String(s).replace(/[&<>"']/g, c => ({
    '&': '&amp;',
    '<': '&lt;',
    '>': '&gt;',
    '"': '&quot;',
    "'": '&#39;'
  }[c]));
}

/* ===== Modal & Live Amount Preview ===== */
function fields(kind, item = {}) {
  const common = (label, name, type = 'text', placeholder = '', value = '', isRequired = true, extra = '') =>
    `<div class="field"><label>${label}</label><input name="${name}" type="${type}" placeholder="${placeholder}" value="${esc(value)}" ${extra} ${isRequired ? 'required' : ''}></div>`;
  const numAttrs = 'step="any" min="0" inputmode="decimal"';
  const today = todayLocalISO();

  if (kind === 'transactions') {
    return `<div class="field"><label>Тип операции</label><select name="type"><option value="expense" ${item.type !== 'income' ? 'selected' : ''}>Расход</option><option value="income" ${item.type === 'income' ? 'selected' : ''}>Доход</option></select></div>${common('Сумма, ₴', 'amount', 'number', '0', item.amount ?? '', true, numAttrs)}${common('Название', 'title', 'text', 'Например, Продукты', item.title || '')}<div class="field"><label>Категория</label><select name="category"><option>Другое</option><option>Продукты</option><option>Транспорт</option><option>Жильё</option><option>Развлечения</option><option>Здоровье</option><option>Зарплата</option><option>Покупки</option><option>Перевод</option></select></div>${common('Дата', 'date', 'date', '', item.date || today)}`;
  }
  if (kind === 'subscriptions') {
    return `${common('Стоимость, ₴', 'amount', 'number', '0', item.amount ?? '', true, numAttrs)}${common('Название сервиса', 'name', 'text', 'Например, Spotify', item.name || '')}<div class="field"><label>Период оплаты</label><select name="period"><option value="monthly">Ежемесячно</option><option value="yearly">Ежегодно</option></select></div>${common('Следующий платёж', 'nextDate', 'date', '', item.nextDate || today)}`;
  }
  return `${common('Желаемая сумма, ₴', 'target', 'number', '0', item.target ?? '', true, numAttrs)}${common('Название цели', 'name', 'text', 'Например, Новый ноутбук', item.name || '')}${common('Уже накоплено, ₴', 'saved', 'number', '0', item.saved ?? '0', true, numAttrs)}${common('Заметка (необязательно)', 'note', 'text', 'Для чего копишь', item.note || '', false)}`;
}

function syncModalHero(kind) {
  const amtInput = $('#modalFields input[name="amount"]') || $('#modalFields input[name="target"]');
  const val = parseAmount(amtInput?.value);
  $('#modalAmountPreview').textContent = Number.isFinite(val) && val > 0 ? money(val) : '₴0';

  const pill = $('#modalKindPill');
  const toggleBtn = $('#modalQuickToggle');
  if (kind === 'transactions') {
    const typeVal = $('#modalFields select[name="type"]')?.value || 'expense';
    pill.textContent = typeVal === 'income' ? 'Доход' : 'Расход';
    if (toggleBtn) {
      toggleBtn.style.display = 'grid';
      toggleBtn.textContent = typeVal === 'income' ? 'Расход ⇄' : 'Доход ⇄';
    }
  } else if (kind === 'subscriptions') {
    const per = $('#modalFields select[name="period"]')?.value || 'monthly';
    pill.textContent = per === 'yearly' ? 'Ежегодно' : 'Ежемесячно';
    if (toggleBtn) {
      toggleBtn.style.display = 'grid';
      toggleBtn.textContent = per === 'yearly' ? 'Мес ⇄' : 'Год ⇄';
    }
  } else {
    pill.textContent = 'Финансовая цель';
    if (toggleBtn) toggleBtn.style.display = 'none';
  }
}

function openModal(kind, title, item = null, defaultTxType = 'expense') {
  editing = item ? { kind, id: item.id } : null;
  activeKind = kind;
  $('#modalEyebrow').dataset.kind = kind;
  $('#modalEyebrow').textContent = kind === 'transactions'
    ? 'УЧЁТ ДЕНЕГ'
    : kind === 'subscriptions'
      ? 'РЕГУЛЯРНЫЕ ПЛАТЕЖИ'
      : 'ФИНАНСОВАЯ ЦЕЛЬ';
  $('#modalTitle').textContent = title;

  const initialItem = item || (kind === 'transactions' ? { type: defaultTxType } : {});
  $('#modalFields').innerHTML = fields(kind, initialItem);

  if (item) {
    const sel = $('#modalFields select[name="period"]');
    if (sel) sel.value = item.period || 'monthly';
    const cat = $('#modalFields select[name="category"]');
    if (cat) cat.value = item.category || 'Другое';
  }

  const amtInput = $('#modalFields input[name="amount"]') || $('#modalFields input[name="target"]');
  amtInput?.addEventListener('input', () => syncModalHero(kind));
  $('#modalFields select[name="type"]')?.addEventListener('change', () => syncModalHero(kind));
  $('#modalFields select[name="period"]')?.addEventListener('change', () => syncModalHero(kind));
  syncModalHero(kind);

  $('#modalBackdrop').classList.add('open');
  setTimeout(() => amtInput?.focus(), 100);
}

function closeModal() {
  if (document.activeElement instanceof HTMLElement) {
    document.activeElement.blur();
  }
  $('#modalBackdrop').classList.remove('open');
  editing = null;
  if (pendingOTAEvent) {
    const ev = pendingOTAEvent;
    pendingOTAEvent = null;
    handleOTAEvent(ev);
  }
}

$('#closeModal')?.addEventListener('click', closeModal);
$('#cancelModal')?.addEventListener('click', closeModal);
$('#modalBackdrop')?.addEventListener('click', e => {
  if (e.target === $('#modalBackdrop')) closeModal();
});

$('#modalQuickToggle')?.addEventListener('click', () => {
  const kind = editing?.kind || $('#modalEyebrow').dataset.kind || activeKind;
  if (kind === 'transactions') {
    const sel = $('#modalFields select[name="type"]');
    if (sel) {
      sel.value = sel.value === 'income' ? 'expense' : 'income';
      syncModalHero(kind);
    }
  } else if (kind === 'subscriptions') {
    const sel = $('#modalFields select[name="period"]');
    if (sel) {
      sel.value = sel.value === 'yearly' ? 'monthly' : 'yearly';
      syncModalHero(kind);
    }
  }
});

$('#entryForm')?.addEventListener('submit', async e => {
  e.preventDefault();
  if (isSubmitting) return;
  const form = new FormData(e.currentTarget);
  const data = Object.fromEntries(form.entries());
  const kind = editing?.kind || $('#modalEyebrow').dataset.kind || activeKind;

  if (kind === 'transactions') {
    data.title = String(data.title || '').trim();
    data.amount = parseAmount(data.amount);
    if (!data.title || !Number.isFinite(data.amount) || data.amount <= 0) {
      return toast('Проверь сумму и название');
    }
  } else if (kind === 'subscriptions') {
    data.name = String(data.name || '').trim();
    data.amount = parseAmount(data.amount);
    data.active = true;
    if (!data.name || !Number.isFinite(data.amount) || data.amount <= 0) {
      return toast('Проверь стоимость и название');
    }
  } else {
    data.name = String(data.name || '').trim();
    data.note = String(data.note || '').trim();
    data.target = parseAmount(data.target);
    data.saved = parseAmount(data.saved);
    if (!data.name || !Number.isFinite(data.target) || data.target <= 0) {
      return toast('Укажи название и целевую сумму');
    }
    if (!Number.isFinite(data.saved) || data.saved < 0) {
      return toast('Накопления не могут быть отрицательными');
    }
  }

  isSubmitting = true;
  try {
    if (editing) await api(kind, 'PATCH', editing.id, data);
    else await api(kind, 'POST', null, data);
    closeModal();
    await load();
    toast(editing ? 'Изменения сохранены' : 'Успешно добавлено');
  } catch (err) {
    toast(err.message);
  } finally {
    isSubmitting = false;
  }
});

/* ===== Action Buttons ===== */
$('#addIncome')?.addEventListener('click', () => openModal('transactions', 'Новая операция', null, 'expense'));
$('#addTransaction')?.addEventListener('click', () => openModal('transactions', 'Новая операция', null, 'expense'));
$('#quickAdd')?.addEventListener('click', () => openModal('transactions', 'Новая операция', null, 'expense'));
$('#desktopQuickAdd')?.addEventListener('click', () => openModal('transactions', 'Новая операция', null, 'expense'));
$('#quickExpense')?.addEventListener('click', () => openModal('transactions', 'Новый расход', null, 'expense'));
$('#quickIncome')?.addEventListener('click', () => openModal('transactions', 'Новый доход', null, 'income'));

$('#addGoal')?.addEventListener('click', () => openModal('goals', 'Новая цель'));
$('#addGoalPage')?.addEventListener('click', () => openModal('goals', 'Новая цель'));
$('#addSubscription')?.addEventListener('click', () => openModal('subscriptions', 'Новая подписка'));
$('#addPlanBtn')?.addEventListener('click', () => {
  if (state.plansTab === 'goals') openModal('goals', 'Новая цель');
  else openModal('subscriptions', 'Новая подписка');
});

$('#transactionSearch')?.addEventListener('input', renderTransactions);
$('#typeFilter')?.addEventListener('change', renderTransactions);

document.addEventListener('click', async e => {
  const dayBtn = e.target.closest('[data-day-idx]');
  if (dayBtn) {
    state.selectedDayIdx = Number(dayBtn.dataset.dayIdx);
    renderAnalytics();
    return;
  }

  const del = e.target.closest('[data-delete-kind]');
  if (del) {
    const kind = del.dataset.deleteKind;
    const id = del.dataset.deleteId;
    if (!confirm('Удалить эту запись?')) return;
    try {
      await api(kind, 'DELETE', id);
      await load();
      toast('Запись удалена');
    } catch (err) {
      toast(err.message);
    }
    return;
  }

  const add = e.target.closest('[data-contribute]');
  if (add) {
    const g = state.goals.find(x => String(x.id) === String(add.dataset.contribute));
    if (!g) return;
    const amount = prompt(`Сколько добавить к цели «${g.name}»?`);
    if (amount === null) return;
    const n = parseAmount(amount);
    if (!Number.isFinite(n) || n <= 0) return toast('Введи корректную сумму');
    try {
      await api('goals', 'PATCH', g.id, { saved: (Number(g.saved) || 0) + n });
      await load();
      toast('Цель пополнена');
    } catch (err) {
      toast(err.message);
    }
  }
});

/* ===== OTA Update UI ===== */
function showOTABanner(title, sub, actionLabel, onAction) {
  const banner = $('#otaBanner');
  if (!banner) return;
  $('#otaBannerTitle').textContent = title;
  $('#otaBannerSub').textContent = sub || '';
  $('#otaApplyBtn').textContent = actionLabel;
  pendingBannerAction = onAction;
  banner.classList.add('show');
}

function hideOTABanner() {
  $('#otaBanner')?.classList.remove('show');
  pendingBannerAction = null;
}

function handleOTAEvent(ev) {
  if (!ev || !ev.type) return;
  if (ev.type === 'checking') {
    toast('Проверяю обновления...');
    return;
  }
  if (ev.type === 'upToDate') {
    toast(`Установлена последняя версия v${ev.version || ''}`);
    return;
  }
  if (ev.type === 'failed') {
    toast(ev.message || 'Ошибка проверки обновлений');
    return;
  }
  if (ev.type === 'rolledBack') {
    toast(`Откат с v${ev.failedVersion} на v${ev.activeVersion}`);
    return;
  }
  if ($('#modalBackdrop')?.classList.contains('open')) {
    pendingOTAEvent = ev;
    return;
  }
  if (ev.type === 'updateReady') {
    showOTABanner(
      `Доступно обновление v${ev.version}`,
      ev.notes || 'Загружено и проверено. Нажми «Обновить» для применения.',
      'Обновить',
      () => {
        hideOTABanner();
        postNative('ledgerOTA', { type: 'applyUpdate' });
      }
    );
    return;
  }
  if (ev.type === 'nativeUpdateRequired') {
    showOTABanner(
      `Нужна новая сборка IPA (v${ev.minAppVersion}+)`,
      'Это обновление содержит нативные изменения iOS.',
      'Открыть релиз',
      () => {
        hideOTABanner();
        postNative('ledgerOTA', { type: 'openURL', url: ev.releaseUrl });
      }
    );
  }
}

window.__ledgerOTAEvent = handleOTAEvent;

$('#otaDismissBtn')?.addEventListener('click', hideOTABanner);
$('#otaApplyBtn')?.addEventListener('click', () => {
  if (typeof pendingBannerAction === 'function') pendingBannerAction();
});
$('#checkUpdateBtn')?.addEventListener('click', () => {
  if (window.webkit?.messageHandlers?.ledgerOTA) {
    postNative('ledgerOTA', { type: 'checkUpdate' });
  } else {
    toast('OTA-обновления доступны в iOS-приложении');
  }
});

const nativeInfo = window.__LEDGER_NATIVE__;
if (nativeInfo && $('#appVersionLabel')) {
  $('#appVersionLabel').textContent = `v${nativeInfo.webVersion || nativeInfo.appVersion || '1.0.4'}${nativeInfo.isOTA ? ' · OTA' : ''}`;
}

const todayLabel = new Intl.DateTimeFormat('ru-RU', {
  day: 'numeric',
  month: 'short',
  weekday: 'short'
}).format(new Date());
if ($('#today')) $('#today').textContent = todayLabel;
if ($('#todayMobile')) $('#todayMobile').textContent = todayLabel;

setPage('overview');
setPlansTab('subscriptions');
setAnalyticsMode('expense');

load().then(() => {
  appBooted = true;
  postNative('ledgerOTA', { type: 'ready' });
});
