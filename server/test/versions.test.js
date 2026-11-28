'use strict';
// التحديث الإجباري للأونلاين
const test = require('node:test');
const assert = require('node:assert');
const fs = require('fs'), os = require('os'), path = require('path');

const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'batta-ver-'));
const file = path.join(dir, 'min.json'), web = path.join(dir, 'web');
fs.mkdirSync(web);
fs.writeFileSync(path.join(web, 'version.json'), '{"version":"1.2.0"}');
fs.writeFileSync(path.join(web, 'index.html'), '<p>x</p>');
const set = (o) => fs.writeFileSync(file, JSON.stringify(o));
set({ web: { min: 'auto' }, android: { min: '1.1.0', url: 'https://play.example/x' }, ios: { min: '', url: '' } });
process.env.PORT = '0';
process.env.DATA_DIR = dir;
process.env.MIN_VERSION_FILE = file;
process.env.STATIC_DIR = web;
process.env.BOT_DELAY_MS = '0';
const { createVersions, compare } = require('../src/versions');
const { server, rooms } = require('../src/server');
const WebSocket = require('ws');

test('versions compare as numbers, not text', () => {
  assert.ok(compare('1.0.10', '1.0.9') > 0);
  assert.ok(compare('1.1.0', '1.0.99') > 0);
  assert.strictEqual(compare('1.0.0', '1.0.0'), 0);
  assert.ok(compare('', '0.0.1') < 0);
});

test('each device has its own minimum, and nothing set means nobody is blocked', () => {
  const f2 = path.join(dir, 'm2.json');
  const at = (o, webDir) => { fs.writeFileSync(f2, JSON.stringify(o)); return createVersions({ file: f2, webDir }); };
  const v = at({ web: { min: 'auto' }, android: { min: '1.1.0', url: 'U' }, ios: { min: '', url: '' } }, web);
  assert.strictEqual(v.outdated({ v: '1.1.0', os: 'android' }), null);
  assert.strictEqual(v.outdated({ v: '2.0.0', os: 'android' }), null);
  assert.deepStrictEqual(v.outdated({ v: '1.0.9', os: 'android' }), { os: 'android', min: '1.1.0', url: 'U' });
  assert.strictEqual(v.outdated({ v: '0.0.1', os: 'ios' }), null, 'آيفون ما عليه إجبار');
  assert.strictEqual(v.outdated({ v: '1.1.9', os: 'web' }).min, '1.2.0');
  assert.strictEqual(v.outdated({ v: '1.2.0', os: 'web' }), null);
  for (const m of [{}, undefined, { v: '9.9.9', os: 'toaster' }, { v: '9.9.9' }]) assert.strictEqual(v.outdated(m).os, null, 'ما نعرف نسخته');
  assert.ok(v.outdated({ v: 'abc', os: 'android' }), 'رقم مو صحيح');
  // ما فيه إجبار لأي تطبيق: النسخ القديمة تلعب
  const off = at({ web: { min: '' }, android: { min: '' }, ios: { min: '' } }, web);
  for (const m of [{}, { v: '0.1.0', os: 'android' }, { v: '0.1.0', os: 'web' }]) assert.strictEqual(off.outdated(m), null);
  // ملف خربان أو مو موجود: ما ينقفل الأونلاين على أحد
  fs.writeFileSync(f2, '{broken');
  assert.strictEqual(createVersions({ file: f2 }).outdated({}), null);
  assert.strictEqual(createVersions({ file: path.join(dir, 'none.json') }).outdated({}), null);
});

test('the shipped file does not block anyone yet', () => {
  const j = JSON.parse(fs.readFileSync(path.join(__dirname, '../min-version.json'), 'utf8'));
  for (const os of ['android', 'ios']) assert.match(j[os].min, /^(\d+\.\d+\.\d+)?$/);
});

const until = (fn) => new Promise((resolve, reject) => {
  const t0 = Date.now();
  const poll = setInterval(() => { const v = fn(); if (v) { clearInterval(poll); resolve(v); } else if (Date.now() - t0 > 4000) { clearInterval(poll); reject(new Error('timeout')); } }, 10);
});
async function player() {
  if (!server.listening) await new Promise((r) => server.once('listening', r));
  const ws = new WebSocket(`ws://localhost:${server.address().port}`);
  ws.msgs = [];
  ws.on('message', (r) => ws.msgs.push(JSON.parse(r)));
  ws.say = (m) => ws.send(JSON.stringify(m));
  ws.last = (t) => [...ws.msgs].reverse().find((m) => m.t === t);
  await new Promise((r) => ws.on('open', r));
  return ws;
}
const NEW = { v: '1.1.0', os: 'android' }, OLD = { v: '1.0.9', os: 'android' };

test('an old app cannot search, create or join; practice still works; hello says so', async () => {
  const host = await player();
  host.say({ t: 'create', ...NEW, name: 'أ' });
  const code = (await until(() => host.last('joined'))).code;
  for (const m of [{ t: 'search', mode: 4, score: 34 }, { t: 'create' }, { t: 'join', code }]) {
    const p = await player();
    p.say({ ...m, ...OLD, name: 'ق' });
    assert.strictEqual((await until(() => p.last('update'))).url, 'https://play.example/x');
    assert.strictEqual(p.last('joined'), undefined);
    p.close();
    // نسخة ما ترسل رقمها (لين 1.0.24): رسالة خطأ تفهمها
    const q = await player();
    q.say({ ...m, name: 'ق' });
    assert.match((await until(() => q.last('error'))).msg, /حدّث/);
    q.close();
  }
  const p = await player();
  p.say({ t: 'practice', mode: 4, ...OLD, name: 'ق' });
  await until(() => p.last('state'));
  p.close();
  const h = await player();
  h.say({ t: 'hello', ...OLD, name: 'ق' });
  assert.strictEqual((await until(() => h.last('hello'))).update.min, '1.1.0');
  h.say({ t: 'hello', ...NEW, name: 'ق' });
  await until(() => h.msgs.filter((m) => m.t === 'hello').length === 2);
  assert.strictEqual(h.last('hello').update, undefined);
  h.close(); host.close();
});

test('someone already in a game can finish it after the minimum goes up', async () => {
  const a = await player();
  a.say({ t: 'create', ...NEW, name: 'أ' });
  const j = await until(() => a.last('joined'));
  a.say({ t: 'addBots' });
  await until(() => a.last('room')?.seats.every(Boolean));
  a.say({ t: 'start' });
  await until(() => a.last('state'));
  a.close();
  await until(() => !rooms.get(j.code).seats[0].ws);
  const b = await player();
  b.say({ t: 'rejoinCheck', code: j.code, token: j.token });
  assert.ok((await until(() => b.last('rejoinInfo'))).ok);
  b.say({ t: 'join', code: j.code, token: j.token, name: 'أ', inGame: true, ...OLD });
  await until(() => b.last('joined'));
  b.close();
});

test('the page files are never served stale', async () => {
  const r = await fetch(`http://localhost:${server.address().port}/`);
  assert.strictEqual(r.headers.get('cache-control'), 'no-cache');
  server.close();
});
