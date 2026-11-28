'use strict';
// متطلبات الستورات: فلتر الأسماء، صفحة الخصوصية، البلاغات
const test = require('node:test');
const assert = require('node:assert');
const fs = require('fs'), os = require('os'), path = require('path');

process.env.PORT = '0';
process.env.DATA_DIR = fs.mkdtempSync(path.join(os.tmpdir(), 'batta-'));
process.env.CONTACT_EMAIL = 'x@example.com';
const { server, cleanName } = require('../src/server');
const { badName, WORDS, PARTS } = require('../src/names');
const WebSocket = require('ws');

const ready = () => new Promise((r) => (server.listening ? r() : server.once('listening', r)));
const until = (fn) => new Promise((resolve, reject) => {
  const t0 = Date.now();
  const poll = setInterval(() => {
    const v = fn();
    if (v) { clearInterval(poll); resolve(v); } else if (Date.now() - t0 > 3000) { clearInterval(poll); reject(new Error('timeout')); }
  }, 10);
});
async function player() {
  const ws = new WebSocket(`ws://localhost:${server.address().port}`);
  ws.msgs = [];
  ws.on('message', (r) => ws.msgs.push(JSON.parse(r)));
  ws.say = (m) => ws.send(JSON.stringify(m));
  ws.last = (t) => [...ws.msgs].reverse().find((m) => m.t === t);
  await new Promise((r) => ws.on('open', r));
  return ws;
}

test('offensive names are refused, normal ones pass', () => {
  for (const n of ['fuck', 'FuCk you', 'f u c k', 'fuuuck', 'sh1t', 'شرموطة', 'شـرمـوط', 'ق ح ب ة', 'كس']) assert.ok(badName(n), n);
  for (const n of ['مهند', 'خصيب', 'ود عمتيه', 'كسار', 'العنود', 'زبير', 'زبيدة', 'العنزي', 'Hassan', 'Cassie', 'بو سالم', 'المنضغط', 'Titan', 'نيكول', 'يوسف 99', 'Crisis', 'عبدو اليابس', 'Classic']) assert.ok(!badName(n), n);
  assert.strictEqual(cleanName('fuck'), 'لاعب');
});

test('the app has the same word list', () => {
  const dart = fs.readFileSync(path.join(__dirname, '../../app/lib/bad_names.dart'), 'utf8');
  for (const w of [...WORDS, ...PARTS]) assert.ok(dart.includes(`'${w}'`), w);
});

test('privacy page is served with the contact', async () => {
  await ready();
  const r = await fetch(`http://localhost:${server.address().port}/privacy`);
  const t = await r.text();
  assert.strictEqual(r.status, 200);
  assert.match(t, /سياسة الخصوصية/);
  assert.match(t, /x@example\.com/);
  assert.doesNotMatch(t, /\{\{/);
});

test('reporting a player is saved once; bots, me and unknown reasons are refused', async () => {
  const a = await player(), b = await player();
  a.say({ t: 'create', name: 'أ', fc: 'AAAAAA' });
  const code = (await until(() => a.last('joined'))).code;
  b.say({ t: 'join', code, name: 'ب', fc: 'BBBBBB' });
  await until(() => a.last('room')?.seats.filter(Boolean).length === 2);
  a.say({ t: 'addBots' });
  await until(() => a.last('room')?.seats.every(Boolean));
  a.say({ t: 'report', seat: 0, reason: 'name' });
  a.say({ t: 'report', seat: 2, reason: 'name' });
  a.say({ t: 'report', seat: 1, reason: 'zzz' });
  await until(() => a.msgs.filter((m) => m.t === 'error').length === 3);
  a.say({ t: 'report', seat: 1, reason: 'abuse' });
  a.say({ t: 'report', seat: 1, reason: 'abuse' });
  await until(() => a.msgs.filter((m) => m.t === 'reported').length === 2);
  const lines = fs.readFileSync(path.join(process.env.DATA_DIR, 'reports.jsonl'), 'utf8').trim().split('\n').map((l) => JSON.parse(l));
  assert.strictEqual(lines.length, 1);
  assert.deepStrictEqual([lines[0].by, lines[0].target, lines[0].name, lines[0].reason], ['AAAAAA', 'BBBBBB', 'ب', 'abuse']);
  a.close();
  b.close();
  server.close();
});
