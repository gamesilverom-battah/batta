'use strict';
// الأونلاين: تصويت على دور ثاني بعد المباراة، البوتات مقاعدها مفتوحة للي يدوّرون، والأصدقاء اللي يدوّرون سوا ما ينفصلون
const test = require('node:test');
const assert = require('node:assert');

process.env.PORT = '0';
process.env.BOT_DELAY_MS = '0';
process.env.DEAL_PAUSE_MS = '0';
process.env.TRICK_PAUSE_MS = '0';
process.env.SEARCH_MS = '400';
process.env.SUB_DELAY_MS = '60';
process.env.VOTE_MS = '500';
process.env.REFILL_MS = '400';
process.env.PING_MS = '150';
process.env.TURN_MS = '5000';
const { server, rooms, schedule } = require('../src/server');
const WebSocket = require('ws');

const ready = () => new Promise((r) => (server.listening ? r() : server.once('listening', r)));
function player() {
  const ws = new WebSocket(`ws://localhost:${server.address().port}`);
  ws.msgs = [];
  ws.on('message', (raw) => ws.msgs.push(JSON.parse(raw)));
  ws.say = (m) => ws.send(JSON.stringify(m));
  ws.last = (t) => [...ws.msgs].reverse().find((m) => m.t === t);
  return new Promise((r) => ws.on('open', () => r(ws)));
}
const until = (fn, ms = 4000) => new Promise((resolve, reject) => {
  const timer = setTimeout(() => { clearInterval(poll); reject(new Error('timeout')); }, ms);
  const poll = setInterval(() => {
    const v = fn();
    if (v) { clearTimeout(timer); clearInterval(poll); resolve(v); }
  }, 10);
});
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

// لاعبين يدوّرون (4 لاعبين) والبوتات تكمّل
async function onlineGame(opts, names = ['أ', 'ب']) {
  const ps = [];
  for (const name of names) {
    const p = await player();
    p.say({ t: 'search', mode: 4, name, ...opts, noSub: true });
    await until(() => p.last('joined'));
    ps.push(p);
  }
  await until(() => ps[0].last('room')?.started);
  const room = rooms.get(ps[0].last('joined').code);
  return { ps, room };
}
const seatOfWs = (room, p) => room.seats.findIndex((s) => s && s.token === p.last('joined').token);
function endMatch(room) {
  clearTimeout(room.timer);
  room.game.phase = 'matchEnd';
  room.game.winner = 0;
  schedule(room);
}

test.before(ready);
test.after(() => server.close());

test('everyone says yes and no seat is empty: a new match starts at once in the same room', async () => {
  const { ps, room } = await onlineGame({ score: 54 }, ['أ', 'ب', 'ج', 'د']);
  const first = room.game;
  endMatch(room);
  assert.ok(room.vote);
  ps[0].say({ t: 'vote', yes: true });
  await until(() => ps[0].last('room')?.vote?.yes?.length === 1);
  assert.strictEqual(room.game, first); // ينتظر الباقين
  for (const p of ps.slice(1)) p.say({ t: 'vote', yes: true });
  await until(() => room.game !== first);
  assert.strictEqual(room.search, null);
  assert.notStrictEqual(room.game.phase, 'matchEnd');
  assert.strictEqual(room.vote, null);
  for (const p of ps) p.close();
});

test('a player who says no leaves; the room searches 20 seconds to fill the empty seats before the new match', async () => {
  const { ps: [a, b], room } = await onlineGame({ score: 34 });
  const seatB = seatOfWs(room, b);
  endMatch(room);
  b.say({ t: 'vote', yes: false });
  await until(() => b.last('voteOut'));
  assert.strictEqual(b.last('voteOut').why, 'no');
  assert.ok(a.msgs.some((m) => m.t === 'seatEvent' && m.kind === 'left' && m.seat === seatB));
  // اللي باقي وافق: الغرفة ترجع تدوّر (المقاعد الفاضية = اللي طلع والبوتات)
  a.say({ t: 'vote', yes: true });
  const info = await until(() => a.msgs.filter((m) => m.t === 'room' && m.search).pop());
  assert.strictEqual(info.started, false);
  assert.ok(info.searchMsLeft > 0);
  assert.strictEqual(room.seats.filter(Boolean).length, 1);
  // واحد يدوّر بنفس الاختيارات: يدخل الغرفة نفسها على طول
  const c = await player();
  c.say({ t: 'search', mode: 4, score: 34, name: 'ج' });
  assert.strictEqual((await until(() => c.last('joined'))).code, room.code);
  // خلص الوقت: البوتات تكمّل الباقي ويبدأ الدور
  await until(() => room.game && room.game.phase !== 'matchEnd');
  assert.strictEqual(room.seats.filter((s) => !s.bot).length, 2);
  assert.strictEqual(room.seats.filter((s) => s.bot).length, 2);
  a.close(); b.close(); c.close();
});

test('players already searching join the room after the vote, and it starts when full', async () => {
  const { ps: [a, b], room } = await onlineGame({ score: 54, signals: false });
  endMatch(room);
  // اثنين يدوّرون من قبل (ما يقبلون عروض البوتات)
  const c = await player(), d = await player();
  c.say({ t: 'search', mode: 4, score: 54, signals: false, name: 'ج', noSub: true });
  d.say({ t: 'search', mode: 4, score: 54, signals: false, name: 'د', noSub: true });
  await until(() => c.last('joined') && d.last('joined'));
  a.say({ t: 'vote', yes: true });
  b.say({ t: 'vote', yes: true });
  await until(() => c.last('joined')?.code === room.code && d.last('joined')?.code === room.code);
  await until(() => room.game && room.game.phase !== 'matchEnd');
  assert.strictEqual(room.seats.filter((s) => !s.bot).length, 4);
  a.close(); b.close(); c.close(); d.close();
});

test('nobody answers in time: they are taken out, and with nobody left the room closes', async () => {
  const { ps: [a, b], room } = await onlineGame({ score: 34, signals: false }, ['أ', 'ب']);
  endMatch(room);
  await until(() => a.last('voteOut') && b.last('voteOut'), 2000);
  assert.strictEqual(a.last('voteOut').why, 'time');
  assert.strictEqual(rooms.has(room.code), false);
  a.close(); b.close();
});

test('only the one who said yes stays when the other leaves the game', async () => {
  const { ps: [a, b], room } = await onlineGame({ score: 34, signals: false });
  const first = room.game;
  endMatch(room);
  a.say({ t: 'vote', yes: true });
  await until(() => a.last('room')?.vote?.yes?.length === 1);
  b.close(); // فصل بدون ما يصوّت: اللي باقين كلهم وافقوا
  await until(() => room.game && room.game !== first, 3000);
  assert.strictEqual(room.seats.filter((s) => !s.bot).length, 1);
  a.close();
});

test('bots in an online game are offered to a new searcher, after a short wait', async () => {
  const { ps: [a], room } = await onlineGame({ score: 54 }, ['أ']);
  assert.strictEqual(room.seats.filter((s) => s.bot).length, 3);
  const c = await player();
  c.say({ t: 'search', mode: 4, score: 54, name: 'ج' });
  await until(() => c.last('room')?.search);
  assert.strictEqual(c.last('subOffer'), undefined); // ينتظر شوي أول
  const offer = await until(() => c.last('subOffer'));
  assert.ok(room.seats[offer.seat].bot);
  // رفض: يكمل بحثه، ويعرض عليه بوت ثاني
  c.say({ t: 'subDecline', code: room.code, seat: offer.seat });
  const next = await until(() => c.msgs.filter((m) => m.t === 'subOffer')[1]);
  assert.notStrictEqual(next.seat, offer.seat);
  assert.ok(c.last('room')?.search);
  a.close(); c.close();
});

test('two friends searching together are kept together, not offered a seat', async () => {
  const { ps: [a], room } = await onlineGame({ score: 34 }, ['أ']);
  const f1 = await player(), f2 = await player();
  f1.say({ t: 'hello', fc: 'FRND01' });
  f2.say({ t: 'hello', fc: 'FRND02' });
  // واحد ضايف الثاني بس يكفي
  f1.say({ t: 'search', mode: 4, score: 34, name: 'ص1', fc: 'FRND01', friends: ['FRND02'] });
  f2.say({ t: 'search', mode: 4, score: 34, name: 'ص2', fc: 'FRND02' });
  await until(() => f1.last('room')?.seats?.filter(Boolean).length === 2);
  await sleep(300);
  assert.strictEqual(f1.last('subOffer'), undefined);
  assert.strictEqual(f2.last('subOffer'), undefined);
  assert.strictEqual(f1.last('joined').code, f2.last('joined').code);
  assert.ok(room.seats.some((s) => s.bot));
  a.close(); f1.close(); f2.close();
});

test('the custom-room host rematch still works, and online rooms refuse it', async () => {
  const { ps: [a], room } = await onlineGame({ score: 54, signals: false }, ['أ']);
  endMatch(room);
  a.say({ t: 'rematch' });
  await until(() => a.last('error'));
  assert.match(a.last('error').msg, /التصويت/);
  a.close();
});
