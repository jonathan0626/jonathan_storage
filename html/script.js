'use strict';

const get = id => document.getElementById(id);
const panel = get('panel');
const count = get('count');
const amount = value => Number(value).toLocaleString('zh-TW');
const positive = value => Number.isSafeInteger(value) && value > 0;
const items = rows => Array.isArray(rows) ? rows.filter(row =>
  positive(row?.slot) && positive(row.count) && typeof row.label === 'string') : [];
let view;

async function post(action, data) {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), 4000);
  try {
    const response = await fetch('https://' + GetParentResourceName() + '/' + action, {
      signal: controller.signal,
      method: 'POST',
      headers: {'Content-Type': 'application/json'},
      body: JSON.stringify(data)
    });
    if (!response.ok) throw new Error(action);
    return (await response.json()).ok;
  } finally {
    clearTimeout(timer);
  }
}

function hint({state, label}) {
  const verb = {buy: '購買', open: '開啟', loading: '讀取中…'}[state];
  get('hint').hidden = !!view || typeof verb !== 'string';
  get('hint-key').hidden = state === 'loading';
  get('hint-action').textContent = state === 'loading' ? verb : (verb || '') + (label || '儲物箱');
}

function message(text) {
  get('message').textContent = text || '';
  get('message').hidden = !text;
}

function quantity() {
  const value = Number(count.value);
  return positive(value) && value <= view?.selection?.item.count ? value : 0;
}

function controls() {
  if (!view) return;
  const {pending, closing, selection, custom} = view;
  const locked = pending || closing;
  panel.setAttribute('aria-busy', String(locked));
  get('confirm').disabled = locked;
  get('cancel').disabled = closing;
  get('cancel-text').textContent = custom || pending ? '關閉' : '取消';
  get('transfer').disabled = locked || !quantity();
  count.disabled = get('all').disabled = locked || !selection;
  for (const button of panel.querySelectorAll('[data-slot]')) {
    button.disabled = locked;
    button.setAttribute('aria-pressed', String(button === selection?.button));
  }
}

function select(item, from, button) {
  if (!view?.custom || view.pending || view.closing) return;
  view.selection = {item, from, button};
  count.value = '1';
  count.max = item.count;
  const origin = from === 'inventory' ? '背包' : '儲物箱';
  get('selection').textContent = origin + ' #' + item.slot + ' · ' + item.label + ' × ' + amount(item.count);
  get('transfer').textContent = from === 'inventory' ? '存入儲物箱' : '取回背包';
  message('');
  controls();
}

function list(target, from, rows) {
  const current = view;
  get(target).replaceChildren(...rows.map(item => {
    const button = document.createElement('button');
    button.type = 'button';
    button.dataset.slot = item.slot;
    button.textContent = item.label;
    button.setAttribute('aria-label', item.label + '，第 ' + item.slot + ' 格，數量 ' + item.count);
    const badge = document.createElement('span');
    badge.textContent = '×' + amount(item.count);
    button.append(badge);
    button.addEventListener('click', () => {
      if (view === current) select(item, from, button);
    });
    return button;
  }));
}

function inventory(data) {
  const stash = items(data.stash);
  const kg = amount(data.weight / 1000) + ' / ' + amount(data.capacity / 1000);
  get('usage').textContent = kg + ' 公斤 · ' + stash.length + ' / ' + data.slot + ' 格';
  list('bag', 'inventory', items(data.inventory));
  list('stash', 'stash', stash);
  count.value = '1';
  get('selection').textContent = '選擇要存入或取回的物品';
  get('transfer').textContent = '轉移物品';
}

function purchase(data) {
  const money = data.purchaseType === 'money';
  get('description').textContent = data.desc || '';
  get('price').textContent = amount(money ? data.cost : data.itemCount);
  get('unit').textContent = money ? data.currencyName || '點' : '× ' + data.itemName;
  get('capacity').textContent = amount(data.capacity / 1000);
  get('slots').textContent = amount(data.slot);
  get('sites').textContent = amount(data.locations);
}

function show(data, custom) {
  if (!positive(data.id) || !positive(data.capacity) || !positive(data.slot)) return;
  if (!custom && !(data.purchaseType === 'money' ? positive(data.cost) :
    data.purchaseType === 'item' && data.itemName && positive(data.itemCount))) return;
  const current = {id: data.id, custom, pending: !!data.pending, closing: false};
  view = current;
  get('hint').hidden = true;
  panel.classList.toggle('custom', custom);
  get('mode').textContent = custom ? '物品管理' : '購買確認';
  get('title').textContent = data.label || '儲物箱';
  for (const id of ['description', 'invoice', 'art', 'purchase', 'confirm']) get(id).hidden = custom;
  get('inventory').hidden = get('transfer').hidden = !custom;
  if (custom) inventory(data);
  else purchase(data);
  message(data.pending ? '處理中，關閉視窗不會取消操作。' : data.message);
  controls();
  panel.hidden = false;
  panel.focus({preventScroll: true});
  post('rendered', {id: data.id}).catch(() => false).then(ok => {
    if (!ok && view === current && !current.pending && !current.closing) message('無法連線，請重新開啟儲物箱。');
  });
}

async function request(action, payload = {}) {
  const current = view;
  const closing = action === 'closeUI';
  if (!current || current.closing || (!closing && current.pending)) return;
  if (closing) current.closing = true;
  else current.pending = true;
  controls();
  message(closing ? '' : '處理中，關閉視窗不會取消操作。');
  // A missing acknowledgement does not mean a purchase or transfer failed.
  const accepted = await post(action, {id: current.id, ...payload}).catch(() => null);
  if (view !== current || accepted === true) return;
  if (closing) current.closing = false;
  else if (accepted === false) current.pending = false;
  controls();
  if (!current.closing) {
    message(current.pending && !closing ? '尚未收到確認，請關閉並重新開啟儲物箱核對。' : '操作未完成，請再試一次。');
  }
}

get('cancel').addEventListener('click', () => request('closeUI'));
get('confirm').addEventListener('click', () => {
  if (view && !view.custom) request('purchaseConfirm');
});
get('all').addEventListener('click', () => {
  if (!view?.selection) return;
  count.value = String(view.selection.item.count);
  controls();
});
count.addEventListener('input', controls);
get('transfer').addEventListener('click', () => {
  if (!quantity()) return;
  const {item, from} = view.selection;
  request('transfer', {from, slot: item.slot, count: quantity()});
});
document.addEventListener('keydown', event => {
  if (view && event.key === 'Escape' && !event.repeat) request('closeUI');
});
window.addEventListener('message', ({data}) => {
  switch (data?.action) {
    case 'hint': hint(data); break;
    case 'openPurchaseUI': show(data, false); break;
    case 'openCustomInventory': show(data, true); break;
    case 'closeUI':
      view = null;
      panel.hidden = true;
      get('hint').hidden = true;
      break;
  }
});

function ready(retries = 3) {
  post('ready', {}).catch(() => false).then(ok => {
    if (!ok && retries > 0) setTimeout(() => { if (!view) ready(retries - 1); }, 500);
  });
}
if (typeof GetParentResourceName === 'function') ready();
