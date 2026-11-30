'use strict';
const test = require('node:test');
const assert = require('node:assert');

process.env.PORT = '0';
const { server } = require('../src/server');
const WebSocket = require('ws');

const ready = () => new Promise((r) => (server.listening ? r() : server.once('listening', r)));

async function client() {
  const ws = new WebSocket(`ws://localhost:${server.address().port}`);
  await new Promise((r) => ws.once('open', r));
  const inbox = [], waiters = [];
  ws.on('message', (raw) => {
    const m = JSON.parse(raw);
    const i = waiters.findIndex((w) => w.t === m.t);
    if (i >= 0) waiters.splice(i, 1)[0].resolve(m);
    else inbox.push(m);
  });
  return {
    ws,
    send: (m) => ws.send(JSON.stringify(m)),
    next: (t) => {
      const i = inbox.findIndex((m) => m.t === t);
      if (i >= 0) return Promise.resolve(inbox.splice(i, 1)[0]);
      return new Promise((resolve) => waiters.push({ t, resolve }));
    },
  };
}

const VOICELESS = ['khalfan', 'marhoon', 'abdo', 'mundaghit', 'buhamdan'];

test('players may share a character, bots never do, and voiceless characters are hidden', async () => {
  await ready();
  const a = await client(), b = await client();
  a.send({ t: 'create', name: 'مهند', char: 'aslam' });
  const { code } = await a.next('joined');
  await a.next('room');
  b.send({ t: 'join', code, name: 'سالم', char: 'aslam' });
  await b.next('joined');
  await b.next('room');
  a.send({ t: 'addBots' });
  let room = await b.next('room');
  const humans = room.seats.filter((s) => s && !s.bot);
  assert.deepStrictEqual(humans.map((s) => s.char), ['aslam', 'aslam']);

  // يغيّر لشخصية بوت: ياخذها، والبوت ياخذ غيرها
  const bot = room.seats.find((s) => s && s.bot);
  b.send({ t: 'char', char: bot.char });
  room = await b.next('room');
  const bots = room.seats.filter((s) => s && s.bot);
  assert.ok(!bots.some((s) => s.char === bot.char), 'البوت ترك الشخصية');
  assert.strictEqual(new Set(bots.map((s) => s.char)).size, bots.length, 'البوتات ما تتكرر');
  for (const s of room.seats) if (s) assert.ok(!VOICELESS.includes(s.char), s.char);

  // شخصية بدون صوت ما تنختار
  b.send({ t: 'char', char: 'khalfan' });
  assert.strictEqual((await b.next('error')).t, 'error');
  a.ws.close(); b.ws.close();
  server.close();
});
