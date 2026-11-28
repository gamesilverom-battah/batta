'use strict';
// يولّد مباريات من محرك السيرفر عشان نتأكد إن محرك التطبيق (app/lib/engine.dart و bot.dart) نفسه بالضبط:
//   node server/tools/make-traces.js <عدد المباريات> <بذرة> > app/test/fixtures/engine_traces.txt
// لازم ينعاد تشغيله بعد أي تعديل بـ engine.js أو bot.js
const E = require('../src/engine');
const Bot = require('../src/bot');

function mulberry32(a) {
  return () => {
    a = (a + 0x6D2B79F5) | 0;
    let t = Math.imul(a ^ (a >>> 15), 1 | a);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}
// FNV-1a 32 على النص
function hash(s) {
  let h = 0x811c9dc5;
  for (let i = 0; i < s.length; i++) h = Math.imul(h ^ s.charCodeAt(i), 0x01000193) >>> 0;
  return h.toString(36);
}

const count = Number(process.argv[2] || 16), seed0 = Number(process.argv[3] || 1);
const out = [];
for (let m = 0; m < count; m++) {
  const seed = seed0 + m, players = m % 2 ? 4 : 6, winScore = m % 4 < 2 ? 34 : 54, signals = m % 3 !== 0;
  const rng = mulberry32(seed);
  const pick = mulberry32(seed + 1000003); // قرارات غير البوت، بعشوائية لحالها
  const botShare = [1, 0.85, 0.5, 0][m % 4]; // مباريات كلها بوتات، ومختلطة، وعشوائية
  const g = E.createMatch({ players, winScore, signals, rng });
  out.push(`M ${seed} ${players} ${winScore} ${signals ? 1 : 0}`);
  const snap = () => hash(JSON.stringify(Array.from({ length: players }, (_, s) => E.viewFor(g, s))) + JSON.stringify(g.resolvedSignal));
  for (let step = 0; g.phase !== 'matchEnd' && step < 4000; step++) {
    if (g.phase === 'roundEnd') { E.nextRound(g, rng); out.push(`N ${snap()}`); continue; }
    const seat = g.phase === 'bawanOffer' || g.phase === 'trump' ? g.buyer : g.turn;
    if (g.phase === 'playing' && signals && pick() < 0.15) {
      const list = [...E.SUITS, 'J'].filter(() => pick() < 0.3);
      let r;
      try { r = JSON.stringify(E.signal(g, seat, list)); } catch (e) { r = e.message; }
      out.push(`S ${seat} ${list.join('') || '-'} ${hash(r)} ${snap()}`);
    }
    const bot = Bot.decide(g, seat);
    let a = bot;
    if (pick() >= botShare) {
      const any = (l) => l[Math.floor(pick() * l.length)];
      if (g.phase === 'bidding') a = { type: 'bid', value: any(E.legalBids(g, seat)) };
      else if (g.phase === 'trump') a = { type: 'trump', suit: any(E.SUITS) };
      else if (g.phase === 'bawanOffer') a = { type: 'bawan', accept: pick() < 0.5 };
      else a = { type: 'play', card: any(E.legalCards(g, seat)) };
    }
    const val = (x) => x.value ?? x.suit ?? x.card ?? x.accept;
    Bot.apply(g, seat, a);
    out.push(`A ${seat} ${a.type} ${val(bot)} ${val(a)} ${snap()}`);
  }
}
process.stdout.write(out.join('\n') + '\n');
