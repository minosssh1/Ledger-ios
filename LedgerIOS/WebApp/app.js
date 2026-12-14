const state = { transactions: [], subscriptions: [], goals: [], page: 'overview' };
const $ = s => document.querySelector(s);
const money = n => new Intl.NumberFormat('uk-UA', {
  style: 'currency',
  currency: 'UAH',
  maximumFractionDigits: 0
}).format(Number(n) || 0);

function todayLocalISO() {
  const d = new Date();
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
const STORAGE_KEY = 'pocket-ledger-v1';

function postNative(handler, payload) {
  try {
    window.webkit?.messageHandlers?.[handler]?.postMessage(payload);
  } catch {
    // Ignore when running outside WKWebView (e.g., desktop browser preview)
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
      // Even if localStorage is unavailable, keep working from native backup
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

function setPage(page) {
  state.page = page;
  document.querySelectorAll('.page').forEach(p => p.classList.toggle('active', p.id === 'page-' + page));
  document.querySelectorAll('.nav-item').forEach(b => b.classList.toggle('active', b.dataset.page === page));
  $('#crumbName').textContent = {
    overview: 'Обзор',
    transactions: 'Операции',
    subscriptions: 'Подписки',
    goals: 'Накопления'
  }[page] || 'Обзор';
  window.scrollTo({ top: 0, behavior: 'smooth' });
}

document.querySelectorAll('[data-page]').forEach(b => b.onclick = () => setPage(b.dataset.page));
document.querySelectorAll('[data-goto]').forEach(b => b.onclick = () => setPage(b.dataset.goto));
const brandLink = $('.brand');
if (brandLink) {
  brandLink.onclick = e => {
    e.preventDefault();
    setPage('overview');
  };
}

function animateValue(el, target) {
  if (!el) return;
  if (el._raf) cancelAnimationFrame(el._raf);
  const start = performance.now();
  const duration = 650;
  function tick(now) {
    let p = Math.min(1, (now - start) / duration);
    p = 1 - Math.pow(1 - p, 3);
    el.textContent = money(target * p);
    if (p < 1) {
      el._raf = requestAnimationFrame(tick);
    } else {
      el._raf = null;
      el.textContent = money(target);
    }
  }
  el._raf = requestAnimationFrame(tick);
}

function render() {
  const inc = state.transactions
    .filter(x => x.type === 'income')
    .reduce((a, x) => a + (Number(x.amount) || 0), 0);
  const exp = state.transactions
    .filter(x => x.type === 'expense')
    .reduce((a, x) => a + (Number(x.amount) || 0), 0);
  animateValue($('#balance'), inc - exp);
  animateValue($('#income'), inc);
  animateValue($('#expense'), exp);

  const active = state.subscriptions.filter(x => x.active !== false);
  const monthly = active.reduce((a, x) => a + (Number(x.amount) || 0) * (x.period === 'yearly' ? 1 / 12 : 1), 0);
  animateValue($('#monthlySubs'), monthly);
  $('#subCount').textContent = pluralSubs(active.length);

  renderRecent();
  renderGoals();
  renderSubs();
  renderTransactions();

  $('#subsTotal').textContent = money(monthly);
  $('#subsNumber').textContent = active.length;
  $('#subsYear').textContent = money(monthly * 12);
}

function txMarkup(x) {
  return `<div class="transaction-row"><div class="item-icon">${x.type === 'income' ? '↙' : '↗'}</div><div class="item-main"><strong>${esc(x.title)}</strong><small>${esc(x.category || 'Другое')} · ${dateFmt(x.date)}</small></div><div class="amount ${x.type === 'income' ? 'income' : 'expense'}">${x.type === 'income' ? '+' : '−'}${money(x.amount)}</div><button class="more-btn" data-delete-kind="transactions" data-delete-id="${esc(x.id)}" title="Удалить">×</button></div>`;
}

function renderRecent() {
  const list = [...state.transactions]
    .sort((a, b) => (b.date || '').localeCompare(a.date || ''))
    .slice(0, 5);
  $('#recentList').innerHTML = list.length
    ? list.map(txMarkup).join('')
    : '<div class="empty-state">Пока нет операций. Добавь первую — и здесь появится история.</div>';
}

function renderTransactions() {
  const q = ($('#transactionSearch')?.value || '').toLowerCase();
  const f = $('#typeFilter')?.value || 'all';
  const items = [...state.transactions]
    .filter(x => (f === 'all' || x.type === f) && (`${x.title || ''} ${x.category || ''}`.toLowerCase().includes(q)))
    .sort((a, b) => (b.date || '').localeCompare(a.date || ''));
  $('#transactionList').innerHTML = items.length
    ? items.map(txMarkup).join('')
    : '<div class="empty-state">Ничего не найдено. Попробуй изменить запрос.</div>';
}

function renderGoals() {
  const goals = state.goals;
  const mini = goals.slice(0, 2);
  $('#goalPreview').innerHTML = mini.length
    ? mini.map(g => goalMini(g)).join('')
    : '<div class="empty-state">Создай цель, чтобы следить за прогрессом.</div>';
  $('#goalsList').innerHTML = goals.length
    ? goals.map(g => {
      const pct = Math.min(100, Math.max(0, Math.round((Number(g.saved) || 0) / Math.max(1, Number(g.target) || 1) * 100)));
      return `<article class="goal-card tilt"><div class="card-top"><div class="service-mark">◎</div><button class="more-btn" data-delete-kind="goals" data-delete-id="${esc(g.id)}" title="Удалить">×</button></div><h3>${esc(g.name)}</h3><p>${esc(g.note || 'Твоя следующая большая цель')}</p><div class="goal-amount">${money(g.saved)} <small>из ${money(g.target)}</small></div><div class="progress-track"><div class="progress-fill" style="width:${pct}%"></div></div><div class="card-foot"><span>${pct}% накоплено</span><button data-contribute="${esc(g.id)}">＋ Пополнить</button></div></article>`;
    }).join('')
    : '<div class="empty-state">Пока нет целей. Создай первую и начни копить.</div>';
  bindTilt();
}

function goalMini(g) {
  const pct = Math.min(100, Math.max(0, Math.round((Number(g.saved) || 0) / Math.max(1, Number(g.target) || 1) * 100)));
  return `<div class="goal-mini"><div class="goal-line"><strong>${esc(g.name)}</strong><span>${pct}%</span></div><div class="progress-track"><div class="progress-fill" style="width:${pct}%"></div></div><div class="goal-meta"><span>${money(g.saved)} собрано</span><span>${money(g.target)}</span></div></div>`;
}

function renderSubs() {
  const active = state.subscriptions.filter(x => x.active !== false);
  $('#subPreview').innerHTML = active.length
    ? active.slice(0, 3).map(s => `<div class="sub-chip"><div class="sub-logo">${esc((s.name || '?').slice(0, 1).toUpperCase())}</div><div><strong>${esc(s.name)}</strong><small>${s.period === 'yearly' ? 'Раз в год' : 'Каждый месяц'}</small></div><div class="sub-price">${money(s.amount)}</div></div>`).join('')
    : '<div class="empty-state">Добавь подписки, чтобы не забывать о платежах.</div>';
  $('#subscriptionList').innerHTML = state.subscriptions.length
    ? state.subscriptions.map(s => `<article class="subscription-card"><div class="card-top"><div class="service-mark">${esc((s.name || '?').slice(0, 1).toUpperCase())}</div><button class="more-btn" data-delete-kind="subscriptions" data-delete-id="${esc(s.id)}" title="Удалить">×</button></div><h3>${esc(s.name)}</h3><p>${s.active === false ? 'Приостановлена' : 'Активная подписка'} · ${s.period === 'yearly' ? 'Ежегодно' : 'Ежемесячно'}</p><div class="card-price">${money(s.amount)}<span style="font:400 10px -apple-system,sans-serif;color:#899282"> / ${s.period === 'yearly' ? 'год' : 'мес.'}</span></div><div class="card-foot"><span>Следующий платёж: ${dateFmt(s.nextDate)}</span><span>${s.active === false ? 'Пауза' : '●'}</span></div></article>`).join('')
    : '<div class="empty-state">Подписок пока нет.</div>';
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

function fields(kind, item = {}) {
  const common = (label, name, type = 'text', placeholder = '', value = '', isRequired = true, extra = '') =>
    `<div class="field"><label>${label}</label><input name="${name}" type="${type}" placeholder="${placeholder}" value="${esc(value)}" ${extra} ${isRequired ? 'required' : ''}></div>`;
  const numAttrs = 'step="any" min="0" inputmode="decimal"';
  const today = todayLocalISO();

  if (kind === 'transactions') {
    return `<div class="field"><label>Тип операции</label><select name="type"><option value="expense" ${item.type !== 'income' ? 'selected' : ''}>Расход</option><option value="income" ${item.type === 'income' ? 'selected' : ''}>Доход</option></select></div>${common('Название', 'title', 'text', 'Например, Продукты', item.title || '')}${common('Сумма, ₴', 'amount', 'number', '0', item.amount ?? '', true, numAttrs)}<div class="field"><label>Категория</label><select name="category"><option>Другое</option><option>Продукты</option><option>Транспорт</option><option>Жильё</option><option>Развлечения</option><option>Здоровье</option><option>Зарплата</option><option>Покупки</option><option>Перевод</option></select></div>${common('Дата', 'date', 'date', '', item.date || today)}`;
  }
  if (kind === 'subscriptions') {
    return `${common('Название сервиса', 'name', 'text', 'Например, Spotify', item.name || '')}${common('Стоимость, ₴', 'amount', 'number', '0', item.amount ?? '', true, numAttrs)}<div class="field"><label>Период оплаты</label><select name="period"><option value="monthly">Ежемесячно</option><option value="yearly">Ежегодно</option></select></div>${common('Следующий платёж', 'nextDate', 'date', '', item.nextDate || today)}`;
  }
  return `${common('Название цели', 'name', 'text', 'Например, Новый ноутбук', item.name || '')}${common('Желаемая сумма, ₴', 'target', 'number', '0', item.target ?? '', true, numAttrs)}${common('Уже накоплено, ₴', 'saved', 'number', '0', item.saved ?? '0', true, numAttrs)}${common('Заметка (необязательно)', 'note', 'text', 'Для чего копишь', item.note || '', false)}`;
}

function openModal(kind, title, item = null) {
  editing = item ? { kind, id: item.id } : null;
  $('#modalEyebrow').textContent = kind === 'transactions'
    ? 'УЧЁТ ДЕНЕГ'
    : kind === 'subscriptions'
      ? 'РЕГУЛЯРНЫЕ ПЛАТЕЖИ'
      : 'ФИНАНСОВАЯ ЦЕЛЬ';
  $('#modalTitle').textContent = title;
  $('#modalFields').innerHTML = fields(kind, item || {});
  if (item) {
    const sel = $('#modalFields select[name="period"]');
    if (sel) sel.value = item.period || 'monthly';
    const cat = $('#modalFields select[name="category"]');
    if (cat) cat.value = item.category || 'Другое';
  }
  $('#modalBackdrop').classList.add('open');
  setTimeout(() => $('#modalFields input')?.focus(), 100);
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

$('#closeModal').onclick = $('#cancelModal').onclick = closeModal;
$('#modalBackdrop').onclick = e => {
  if (e.target === $('#modalBackdrop')) closeModal();
};

$('#entryForm').onsubmit = async e => {
  e.preventDefault();
  if (isSubmitting) return;
  const form = new FormData(e.currentTarget);
  const data = Object.fromEntries(form.entries());
  const kind = editing?.kind || $('#modalEyebrow').dataset.kind || activeKind;

  if (kind === 'transactions') {
    data.title = String(data.title || '').trim();
    data.amount = parseAmount(data.amount);
    if (!data.title || !Number.isFinite(data.amount) || data.amount <= 0) {
      return toast('Проверь название и сумму');
    }
  } else if (kind === 'subscriptions') {
    data.name = String(data.name || '').trim();
    data.amount = parseAmount(data.amount);
    data.active = true;
    if (!data.name || !Number.isFinite(data.amount) || data.amount <= 0) {
      return toast('Проверь название и сумму');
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
      return toast('Сумма накоплений не может быть отрицательной');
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
};

let activeKind = 'transactions';
function create(kind, title) {
  activeKind = kind;
  $('#modalEyebrow').dataset.kind = kind;
  openModal(kind, title);
}

$('#addIncome').onclick = $('#addTransaction').onclick = $('#quickAdd').onclick = () => {
  setPage('transactions');
  create('transactions', 'Новая операция');
};
$('#addGoal').onclick = $('#addGoalPage').onclick = () => {
  setPage('goals');
  create('goals', 'Новая цель');
};
$('#addSubscription').onclick = () => create('subscriptions', 'Новая подписка');
$('#transactionSearch').oninput = renderTransactions;
$('#typeFilter').onchange = renderTransactions;

document.addEventListener('click', async e => {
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

function bindTilt() {
  if (matchMedia('(hover:hover) and (pointer:fine)').matches) {
    document.querySelectorAll('.tilt').forEach(card => {
      if (card.dataset.tiltBound) return;
      card.dataset.tiltBound = '1';
      card.addEventListener('mousemove', e => {
        const r = card.getBoundingClientRect();
        const x = (e.clientX - r.left) / r.width - 0.5;
        const y = (e.clientY - r.top) / r.height - 0.5;
        card.style.transform = `perspective(800px) rotateX(${-y * 3}deg) rotateY(${x * 4}deg) translateY(-2px)`;
      });
      card.addEventListener('mouseleave', () => {
        card.style.transform = '';
      });
    });
  }
}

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
  $('#appVersionLabel').textContent = `v${nativeInfo.webVersion || nativeInfo.appVersion || '1.0.2'}${nativeInfo.isOTA ? ' · OTA' : ''}`;
}

$('#today').textContent = new Intl.DateTimeFormat('ru-RU', {
  day: 'numeric',
  month: 'long',
  weekday: 'short'
}).format(new Date());

load().then(() => {
  appBooted = true;
  postNative('ledgerOTA', { type: 'ready' });
});
