const test = require('node:test');
const assert = require('node:assert/strict');
const {readFileSync} = require('node:fs');
const {join} = require('node:path');
const {runInNewContext} = require('node:vm');

const purchase = {
  action: 'openPurchaseUI', id: 17, label: '時空儲物箱', desc: '跨據點共用',
  purchaseType: 'money', cost: 3000, currencyName: '生存點數',
  capacity: 10000, slot: 5, locations: 3
};
const custom = {
  action: 'openCustomInventory', id: 18, label: '儲物箱', weight: 1500, capacity: 10000, slot: 5,
  inventory: [{slot: 4, name: 'water', label: '水', count: 9}],
  stash: [{slot: 2, name: 'bread', label: '麵包', count: 3}]
};
const asset = name => readFileSync(join(__dirname, '../html', name), 'utf8');
const settle = () => new Promise(resolve => setImmediate(resolve));

function element() {
  const el = new EventTarget();
  return Object.assign(el, {
    dataset: {}, children: [], classList: {toggle() {}},
    emit(name, fields) { this.dispatchEvent(Object.assign(new Event(name), fields)); },
    append(child) { this.children.push(child); },
    replaceChildren(...children) { this.children = children; },
    setAttribute(key, value) { this[key] = value; },
    focus() {}
  });
}

function fixture(reply = () => ({ok: true})) {
  const nodes = {};
  for (const [tag, id] of asset('index.html').matchAll(/<[^>]*?\bid="([^"]+)"[^>]*>/g)) {
    nodes[id] = Object.assign(element(), {hidden: /\bhidden\b/.test(tag)});
  }
  nodes.panel.querySelectorAll = () => [...nodes.bag.children, ...nodes.stash.children];
  const window = element();
  const document = Object.assign(element(), {
    getElementById: id => nodes[id], createElement: element
  });
  const requests = [];
  const timers = new Set();
  runInNewContext(asset('script.js'), {
    AbortController,
    setTimeout(fn) { timers.add(fn); return fn; },
    clearTimeout(fn) { timers.delete(fn); },
    window, document, GetParentResourceName: () => 'renamed_lockers',
    async fetch(url, options) {
      requests.push({url, method: options.method, body: JSON.parse(options.body)});
      return {ok: true, json: async () => reply(url.split('/').pop(), options.signal)};
    }
  });
  return {
    nodes, requests, timers,
    send: data => window.emit('message', {data}),
    esc: repeat => document.emit('keydown', {key: 'Escape', repeat}),
    calls: action => requests.filter(req => req.url === 'https://renamed_lockers/' + action).map(req => req.body)
  };
}

test('ready and zone prompts respect hidden, loading and modal states', () => {
  const {nodes, calls, send} = fixture();
  assert.deepEqual(calls('ready'), [{}]);
  send({action:'hint', state:'loading'});
  assert.equal(nodes['hint-key'].hidden, true);
  send({action:'hint', state:'open', label:'箱子'});
  assert.equal(nodes.hint.hidden, false);
  assert.equal(nodes['hint-action'].textContent, '開啟箱子');
  send({action:'hint', state:'hidden'});
  assert.equal(nodes.hint.hidden, true);
  send({...purchase, id: null});
  assert.equal(nodes.panel.hidden, true);
  send(purchase);
  send({action:'hint', state:'buy'});
  assert.equal(nodes.hint.hidden, true);
  assert.deepEqual(calls('rendered'), [{id:17}]);
});

test('purchase sends only the ticket once and waits for the server', () => {
  const {nodes, send, calls, requests} = fixture();
  send(purchase);
  assert.equal(nodes.price.textContent, '3,000');
  assert.equal(nodes.unit.textContent, '生存點數');
  assert.equal(nodes.capacity.textContent, '10');
  assert.equal(nodes.sites.textContent, '3');
  nodes.confirm.emit('click');
  nodes.confirm.emit('click');
  assert.deepEqual(calls('purchaseConfirm'), [{id:17}]);
  assert.ok(requests.every(req => req.method === 'POST'));
  assert.equal(nodes.confirm.disabled, true);
  assert.equal(nodes.panel.hidden, false);
  send({...purchase, id:19, message:'點數不足'});
  assert.equal(nodes.message.textContent, '點數不足');
  assert.equal(nodes.confirm.disabled, false);
  nodes.confirm.emit('click');
  assert.deepEqual(calls('purchaseConfirm'), [{id:17}, {id:19}]);
  send({action:'closeUI'});
  assert.equal(nodes.panel.hidden, true);
});

test('item prices, pending reload, Esc and cancel share a single close path', () => {
  const {nodes, send, calls, esc} = fixture();
  esc(false);
  send({...purchase, pending:true, purchaseType:'item', itemName:'兌換券', itemCount:3});
  assert.equal(nodes.price.textContent, '3');
  assert.equal(nodes.unit.textContent, '× 兌換券');
  nodes.confirm.emit('click');
  assert.deepEqual(calls('purchaseConfirm'), []);
  esc(true);
  assert.deepEqual(calls('closeUI'), []);
  esc(false);
  nodes.cancel.emit('click');
  assert.deepEqual(calls('closeUI'), [{id:17}]);
});

test('inventory sends the source, slot and a valid integer count from the current snapshot', () => {
  const {nodes, send, calls} = fixture();
  send(custom);
  assert.equal(nodes.usage.textContent, '1.5 / 10 公斤 · 1 / 5 格');
  assert.equal(nodes.transfer.disabled, true);
  nodes.bag.children[0].emit('click');
  for (const value of ['0', '-1', '', '10', '2.5', 'NaN']) {
    nodes.count.value = value;
    nodes.count.emit('input');
    assert.equal(nodes.transfer.disabled, true);
    nodes.transfer.emit('click');
  }
  assert.deepEqual(calls('transfer'), []);
  nodes.all.emit('click');
  nodes.transfer.emit('click');
  nodes.transfer.emit('click');
  send({...custom, id:21, inventory:{}});
  assert.equal(nodes.bag.children.length, 0);
  assert.equal(nodes.transfer.disabled, true);
  nodes.stash.children[0].emit('click');
  nodes.count.value = '2';
  nodes.count.emit('input');
  nodes.transfer.emit('click');
  assert.deepEqual(calls('transfer'), [
    {id:18, from:'inventory', slot:4, count:9},
    {id:21, from:'stash', slot:2, count:2}
  ]);
});

test('same-name stacks show their side and slot and cannot carry a selection into a refresh', () => {
  const {nodes, send, calls} = fixture();
  const water = custom.inventory[0];
  send({...custom, inventory:[water, {...water, slot:18}]});
  const oldButton = nodes.bag.children[1];
  oldButton.emit('click');
  assert.equal(nodes.selection.textContent, '背包 #18 · 水 × 9');
  assert.equal(oldButton['aria-pressed'], 'true');
  send({...custom, id:19, message:'物品已變更，請重新選擇。'});
  oldButton.emit('click');
  nodes.transfer.emit('click');
  assert.deepEqual(calls('transfer'), []);
  assert.equal(nodes.transfer.disabled, true);
  assert.equal(nodes.message.hidden, false);
  nodes.stash.children[0].emit('click');
  assert.equal(nodes.selection.textContent, '儲物箱 #2 · 麵包 × 3');
  nodes.transfer.emit('click');
  assert.deepEqual(calls('transfer'), [{id:19, from:'stash', slot:2, count:1}]);
});

test('empty inventories and untrusted labels render as plain text', () => {
  const {nodes, send} = fixture();
  send({...custom, inventory:{}, stash:{}});
  assert.equal(nodes.count.disabled, true);
  assert.equal(nodes.stash.children.length, 0);
  send({...custom, inventory:[{...custom.inventory[0], label:'<img src=x>'}]});
  assert.equal(nodes.bag.children[0].textContent, '<img src=x>');
});

test('a rejected callback enables retry without changing a newer view', async () => {
  const {nodes, send} = fixture(action => ({ok:action !== 'purchaseConfirm'}));
  send(purchase);
  nodes.confirm.emit('click');
  await settle();
  assert.equal(nodes.message.hidden, false);
  assert.equal(nodes.confirm.disabled, false);
  nodes.confirm.emit('click');
  send(custom);
  await settle();
  assert.equal(nodes.message.hidden, true);
  assert.equal(nodes.confirm.hidden, true);
});

test('an interrupted transfer stays locked until a fresh snapshot, but Escape still works', async () => {
  const {nodes, send, calls, esc, timers} = fixture((route, signal) =>
    route === 'transfer' ? new Promise((_, reject) => signal.addEventListener('abort', reject)) : {ok:true});
  send(custom);
  nodes.bag.children[0].emit('click');
  nodes.transfer.emit('click');
  await settle();
  assert.equal(timers.size, 1);
  for (const fn of timers) fn();
  await settle();
  assert.equal(timers.size, 0);
  assert.match(nodes.message.textContent, /核對/);
  assert.equal(nodes.transfer.disabled, true);
  nodes.transfer.emit('click');
  assert.equal(calls('transfer').length, 1);
  esc();
  assert.deepEqual(calls('closeUI'), [{id:18}]);
  send({...custom, id:19});
  nodes.bag.children[0].emit('click');
  assert.equal(nodes.transfer.disabled, false);
});
