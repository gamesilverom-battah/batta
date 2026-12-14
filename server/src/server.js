'use strict';
// سيرفر الغرف: كل غرفة لها كود، 6 أو 4 مقاعد، والسيرفر هو الحكم الوحيد على القوانين.
const http = require('http');
const crypto = require('crypto');
const fs = require('fs');
const path = require('path');
const { WebSocketServer } = require('ws');
const E = require('./engine');
const Bot = require('./bot');
const { createBoard } = require('./leaderboard');
const { badName } = require('./names');
const { createAccounts } = require('./accounts');
const { createVersions } = require('./versions');
const { createVerifier, createApple } = require('./idtoken');
const { createPlay } = require('./play');

const PORT = Number(process.env.PORT ?? 8080);
const BOT_DELAY_MS = Number(process.env.BOT_DELAY_MS ?? 900);
const TRICK_PAUSE_MS = Number(process.env.TRICK_PAUSE_MS ?? 2400); // وقت أنميشن لمّ اللمّة (2.2 ثانية بالتطبيق)
const DEAL_PAUSE_MS = Number(process.env.DEAL_PAUSE_MS ?? 2800); // وقت أنميشن التوزيع
const NEXT_ROUND_MS = Number(process.env.NEXT_ROUND_MS ?? 7200); // آخر لمّة 2.2 ثانية، وبعدها النتيجة 5 ثواني
const LAST_CARD_MS = Number(process.env.LAST_CARD_MS ?? 300); // رمي آخر ورقة باليد تلقائياً (كان 900)
const MAJBUR_TALK_MS =Number(process.env.MAJBUR_TALK_MS ?? 1200); // وقت إضافي لعبارة «6 مجبور» قبل اختيار الحكم
const TURN_MS =Number(process.env.TURN_MS ?? 12500); // وقت كل لاعب للمزايدة واللعب (12.5 ثانية)
const TRUMP_MS = Number(process.env.TRUMP_MS ?? 10000); // وقت اختيار الحكم
const SEARCH_MS = Number(process.env.SEARCH_MS ?? 90000); // أقصى وقت بحث عن لاعبين، وبعدها البوتات تكمّل
const SUB_AFTER_MS = Number(process.env.SUB_AFTER_MS ?? 120000); // لاعب أونلاين فصل: بعد دقيقتين ندوّر بديل (والبوت يلعب مكانه من أول ما يفصل)
const CANCEL_MS = Number(process.env.CANCEL_MS ?? 120000); // كل اللاعبين فصلوا: بعد دقيقتين ينلغي الدور (خسارة للكل)
const VOTE_MS = Number(process.env.VOTE_MS ?? 20000); // بعد مباراة أونلاين: وقت التصويت على دور ثاني
const REFILL_MS = Number(process.env.REFILL_MS ?? 20000); // بعد التصويت: إذا فيه مكان فاضي ندوّر لاعبين قبل ما يبدأ الدور الجديد
const SUB_DELAY_MS = Number(process.env.SUB_DELAY_MS ?? 3000); // اللي يبدأ يدوّر: ننتظر شوي قبل ما نعرض عليه مقعد بدور شغّال (عشان لو صديقه يدوّر معاه يدخلون سوا)
const PING_MS = Number(process.env.PING_MS ?? 10000); // فحص الاتصال: اللي ما يرد لين الفحص الجاي ينحسب فاصل (10 لين 20 ثانية)
const NAME_MAX = 13; // أطول اسم (حروف وأرقام ومسافات ورموز)

// الشخصيات: البوت ياخذ اسم الشخصية، واللاعب ياخذ وجهها ويبقى اسمه
const CHARACTERS = [
  { id: 'khusaib', name: 'خصيب' },
  { id: 'musabbah', name: 'سعيد' },
  { id: 'bodhirs', name: 'بو شنب' },
  { id: 'aslam', name: 'أسلم' },
  { id: 'wadamtih', name: 'ود عمتيه' },
  { id: 'fares', name: 'فارس' },
  { id: 'sulaiman', name: 'سليمان' },
  { id: 'medhat', name: 'مدحت' },
  { id: 'bakheet', name: 'بخيت' },
  { id: 'hameed', name: 'حميد' },
  { id: 'suroor', name: 'سرور' },
];
// شخصيات بدون أصوات: مخفية لين نسجّل لها (ترجع لـ CHARACTERS). المشتريات القديمة فيها تبقى محفوظة بالحساب
const VOICELESS = [
  { id: 'khalfan', name: 'خلفان' },
  { id: 'marhoon', name: 'مرهون' },
  { id: 'abdo', name: 'عبدو اليابس' },
  { id: 'mundaghit', name: 'المنضغط' },
  { id: 'buhamdan', name: 'بو حمدان' },
];

// المتصدرين: ينحفظون بملف (DATA_DIR)، والقائمة تنحسب كل 3 ساعات
const board = createBoard({ file: path.join(process.env.DATA_DIR || path.join(__dirname, '..', 'data'), 'leaderboard.json') });
board.schedule();

const versions = createVersions();
/// نسخته قديمة: ما يبدأ أونلاين (واللي بدور شغّال يكمله)
function refuseOld(ws, msg) {
  const u = versions.outdated(msg);
  if (!u) return false;
  // النسخ القديمة ما تعرف رسالة update، فتطلع لها رسالة خطأ عادية
  send(ws, u.os ? { t: 'update', ...u } : { t: 'error', msg: 'حدّث اللعبة لآخر نسخة عشان تلعب أونلاين' });
  return true;
}

// ---------- الحسابات ----------
// المعرّفات المسموحة من app/client-ids.json (نفس ملف بناء التطبيق، مو سرية).
// GOOGLE_CLIENT_IDS / APPLE_CLIENT_IDS تغلب عليها (مفصولة بفاصلة، وفاضية = مقفول)
// TEST_LOGIN=1: دخول تجريبي للتطوير بس، وما يشتغل أبد إذا فيه معرّفات حقيقية
const DATA_DIR = process.env.DATA_DIR || path.join(__dirname, '..', 'data');
const ids = (v) => String(v || '').split(',').map((s) => s.trim()).filter(Boolean);
const CLIENT_IDS = (() => {
  try { return JSON.parse(fs.readFileSync(path.join(__dirname, '../../app/client-ids.json'), 'utf8')); } catch { return {}; }
})();
const AUDIENCES = { google: ids(process.env.GOOGLE_CLIENT_IDS ?? CLIENT_IDS.GOOGLE_SERVER_CLIENT_ID), apple: ids(process.env.APPLE_CLIENT_IDS) };
const TEST_LOGIN = process.env.TEST_LOGIN === '1' && !AUDIENCES.google.length && !AUDIENCES.apple.length;
const verifyId = createVerifier({ audiences: AUDIENCES });
const apple = createApple({
  teamId: process.env.APPLE_TEAM_ID, keyId: process.env.APPLE_KEY_ID,
  privateKey: process.env.APPLE_KEY_FILE ? fs.readFileSync(process.env.APPLE_KEY_FILE, 'utf8') : null,
});
const accounts = createAccounts({
  file: path.join(DATA_DIR, 'accounts.json'), cleanName: (n) => cleanName(n), chars: [...CHARACTERS, ...VOICELESS].map((c) => c.id), apple,
  onPurge: (a) => { const fc = a.save?.friendCode; if (fc) { board.remove(fc); forgetReports(fc); } },
});
const online = new Map(); // حساب -> { ws, session }: جهاز واحد بس بنفس الوقت
function accountJob() {
  try { accounts.backup(); } catch (e) { console.error('backup failed', e.message); }
  accounts.purge().catch((e) => console.error('purge failed', e.message));
}
setTimeout(accountJob, 5000).unref();
setInterval(accountJob, 3600e3).unref();

/// الحساب مفتوح على جهاز ثاني؟ (نفس الجلسة تاخذ مكان اتصالها القديم: النت انقطع ورجع)
function busy(a, session, ws) {
  const o = online.get(a.id);
  if (!o || o.ws === ws || o.ws.readyState !== o.ws.OPEN) return false;
  if (session && o.session === session) { o.ws.ctx.account = null; return false; }
  return true;
}
function bind(ws, a, session) {
  online.set(a.id, { ws, session });
  ws.ctx.account = a;
  ws.ctx.session = session;
}
function unbind(ws) {
  const a = ws.ctx.account;
  if (a && online.get(a.id)?.ws === ws) online.delete(a.id);
  ws.ctx.account = null;
}
const accountInfo = (a, extra) => ({ t: 'account', ok: true, rev: a.rev, save: a.save, deleteAt: a.deleteAt, providers: Object.keys(a.providers), paid: a.paid ?? [], ...extra });

// الشراء بالدولار (Google Play): السيرفر يتأكد من Google، وإذا اللاعب داخل بحساب ينحفظ الغرض بحسابه
const play = createPlay({ file: path.join(DATA_DIR, 'purchases.json') });
async function purchase(ws, msg) {
  const ctx = ws.ctx;
  ctx.purchases = (ctx.purchases || 0) + 1;
  const reply = (r) => send(ws, { t: 'purchased', product: String(msg.product).slice(0, 40), token: msg.token, ...r });
  if (ctx.purchases > 30) return reply({ ok: false, error: 'busy' });
  let r;
  try {
    r = await play.verify(msg.product, msg.token, ctx.account?.id ?? null);
  } catch (e) {
    console.error('purchase check failed', e.message);
    return reply({ ok: false, error: 'retry' });
  }
  if (r.ok && ctx.account && r.grant !== 'name') accounts.grant(ctx.account, r.grant);
  return reply(r);
}

async function login(ws, msg) {
  const ctx = ws.ctx;
  ctx.logins = (ctx.logins || 0) + 1;
  if (ctx.logins > 10) return send(ws, { t: 'account', ok: false, error: 'failed' });
  const nonce = ctx.nonce;
  ctx.nonce = null; // مرة وحدة
  let sub, aud;
  try {
    if (msg.provider === 'test') {
      if (!TEST_LOGIN || !/^[a-z0-9]{1,20}$/.test(msg.idToken || '')) throw new Error('test login off');
      sub = msg.idToken;
    } else ({ sub, aud } = await verifyId(msg.provider, msg.idToken, nonce));
  } catch (e) {
    console.error('login refused', String(msg.provider).slice(0, 10), e.message);
    return send(ws, { t: 'account', ok: false, error: 'failed' });
  }
  if (ws.readyState !== ws.OPEN) return;
  const { account: a, created } = accounts.login(msg.provider, sub);
  if (busy(a, null, ws)) return send(ws, { t: 'account', ok: false, error: 'busy' });
  unbind(ws);
  const session = accounts.openSession(a);
  bind(ws, a, session);
  send(ws, accountInfo(a, { session, created, fresh: true }));
  // Apple: نحتاج توكن عشان نلغي الربط لما ينحذف الحساب
  if (msg.provider === 'apple' && apple && msg.authCode) {
    try {
      a.appleRefresh = await apple.exchange(String(msg.authCode), aud, msg.redirectUri && String(msg.redirectUri));
      a.appleClient = aud;
      accounts.save();
    } catch (e) { console.error('apple exchange failed', e.message); }
  }
}

function accountMessage(ws, msg) {
  const ctx = ws.ctx;
  if (msg.t === 'loginStart') {
    ctx.nonce = crypto.randomBytes(24).toString('base64url');
    return send(ws, { t: 'loginNonce', nonce: ctx.nonce });
  }
  if (msg.t === 'login') return login(ws, msg).catch((e) => { console.error(e); send(ws, { t: 'account', ok: false, error: 'failed' }); });
  if (msg.t === 'resume') {
    const a = accounts.resume(msg.session);
    if (!a) return send(ws, { t: 'account', ok: false, error: 'session' }); // طلع من جهاز ثاني أو انحذف
    if (busy(a, msg.session, ws)) return send(ws, { t: 'account', ok: false, error: 'busy' });
    unbind(ws);
    bind(ws, a, msg.session);
    return send(ws, accountInfo(a, { fresh: false }));
  }
  const a = ctx.account;
  if (!a) return send(ws, { t: 'account', ok: false, error: 'session' });
  switch (msg.t) {
    case 'accountSave': return send(ws, { t: 'accountSaved', ...accounts.put(a, msg.save, msg.rev) });
    case 'logout':
      accounts.closeSession(ctx.session);
      unbind(ws);
      return send(ws, { t: 'loggedOut' });
    case 'deleteAccount': {
      if (msg.confirm !== true) return;
      const at = accounts.requestDelete(a);
      unbind(ws);
      return send(ws, { t: 'accountDeleting', at });
    }
    case 'cancelDelete':
      accounts.cancelDelete(a);
      return send(ws, accountInfo(a, { fresh: true }));
  }
}

// دخول الغرفة المخصصة بالغوازي: 70% من مبالغ الأونلاين (الدور الكامل 160/400، والسريع 100/250)، والمضيف يختار
const CUSTOM_STAKES = { 54: [112, 280], 34: [70, 175] };

const rooms = new Map(); // code -> room
const searching = new Map(); // `${mode}-${score}` -> الغرفة اللي تدور لاعبين

function newCode() {
  let code;
  do code = String(Math.floor(1000 + Math.random() * 9000)); while (rooms.has(code));
  return code;
}

function createRoom(mode = E.PLAYERS, winScore = E.WIN_SCORE, signals = true) {
  const room = {
    code: newCode(),
    mode,
    winScore,
    seats: Array(mode).fill(null), // {name, token, bot, ws, char}
    host: null, // token
    search: null, // مفتاح البحث إذا الغرفة تدور لاعبين
    searchEnds: null,
    practice: false, // تدريب: بوتات وبدون وقت
    signals, // «مع إشارة ميدان» أو «بدون إشارة»
    game: null,
    timer: null,
    deadline: null, // متى يخلص وقت اللاعب الحالي
    touched: Date.now(),
  };
  rooms.set(room.code, room);
  return room;
}

// شخصية عشوائية ما أحد ماخذها بالغرفة (وإذا كلها مأخوذة، أي وحدة)
function freeCharacter(room) {
  const used = new Set(room.seats.filter(Boolean).map((s) => s.char));
  const free = CHARACTERS.filter((c) => !used.has(c.id));
  const from = free.length ? free : CHARACTERS;
  return from[Math.floor(Math.random() * from.length)];
}

// اللاعب ياخذ شخصيته حتى لو لاعب ثاني ماخذها (عادي يتكررون). البوت اللي معاه نفس الشخصية ياخذ غيرها
function takeChar(room, seat, id) {
  seat.char = id;
  for (const s of room.seats) {
    if (s && s !== seat && s.bot && s.char === id) {
      const other = freeCharacter(room);
      s.char = other.id;
      s.name = other.name;
    }
  }
}

// want: الشخصية اللي اختارها اللاعب (إذا موجودة)، وإلا وحدة عشوائية. البوتات ما تتكرر
function newSeat(room, { name, ws = null, bot = false, want = null }) {
  const mine = !bot && CHARACTERS.find((c) => c.id === want);
  if (mine) {
    const seat = { name, token: crypto.randomUUID(), bot, ws, char: null };
    takeChar(room, seat, mine.id);
    return seat;
  }
  const ch = freeCharacter(room);
  return { name: bot ? ch.name : name, token: crypto.randomUUID(), bot, ws, char: ch.id };
}

function send(ws, msg) {
  if (ws && ws.readyState === ws.OPEN) ws.send(JSON.stringify(msg));
}

function lobbyInfo(room) {
  for (const s of room.seats) if (s && !s.bot && s.ws?.ctx?.fc) s.fc = s.ws.ctx.fc; // يبقى حتى لو فصل (للبلاغ والحظر)
  return {
    t: 'room',
    code: room.code,
    mode: room.mode,
    started: !!room.game,
    winScore: room.winScore,
    search: !!room.search,
    searchMsLeft: room.search ? Math.max(0, room.searchEnds - Date.now()) : null,
    practice: room.practice,
    signals: room.signals,
    online: !!room.online, // دور أونلاين (من البحث)
    // التصويت على دور ثاني (بعد مباراة أونلاين): المقاعد اللي وافقت واللي رفضت
    vote: room.vote ? { msLeft: Math.max(0, room.vote.ends - Date.now()), yes: [...room.vote.yes], no: [...room.vote.no] } : null,
    stake: room.stake ?? null, // الغرفة المخصصة: مبلغ الدخول (والفايز ياخذه وفوقه 70%)
    stakes: room.stake ? CUSTOM_STAKES[room.winScore] : null,
    // fc: كود الصداقة للاعب (عشان يقدر الباقين يضيفونه)
    seats: room.seats.map((s) => s && { name: s.name, bot: s.bot, connected: s.bot || !!s.ws, char: s.char, level: s.bot ? undefined : s.ws?.ctx?.profile?.level /* البوت بدون مستوى */, fc: s.bot ? undefined : s.fc, profile: s.bot ? undefined : s.ws?.ctx?.profile }),
  };
}

function broadcast(room) {
  room.touched = Date.now();
  // إشارة جوكر تحددت مع الورقة (صاحب الجوكرين): توصل قبل الحالة عشان الكف يلحق الورقة
  const resolved = room.game?.resolvedSignal;
  if (resolved) {
    room.game.resolvedSignal = null;
    emitAll(room, { t: 'signal', ...resolved });
  }
  const info = lobbyInfo(room);
  const turnMsLeft = room.deadline ? Math.max(0, room.deadline - Date.now()) : null;
  room.seats.forEach((s, seat) => {
    if (!s || s.bot) return;
    send(s.ws, { ...info, you: seat, isHost: s.token === room.host });
    if (room.game) send(s.ws, { t: 'state', view: { ...E.viewFor(room.game, seat), turnMsLeft } });
  });
}

function emitAll(room, msg) {
  room.seats.forEach((s) => s && !s.bot && send(s.ws, msg));
}

function actor(game) {
  if (game.phase === 'bawanOffer' || game.phase === 'trump') return game.buyer;
  if (game.phase === 'bidding' || game.phase === 'playing') return game.turn;
  return null;
}

// بعد كل حركة: نعطي وقت للأنميشن، نشغّل البوتات، نحسب وقت اللاعب، ونبدأ الجولة التالية تلقائياً
function schedule(room) {
  clearTimeout(room.timer);
  room.deadline = null;
  const g = room.game;
  if (!g) return;
  // ما بقى أحد متصل (كلهم فصلوا): الدور يوقف، وإذا محد رجع (ولا دخل بديل) خلال دقيقتين ينلغي
  room.paused = !room.practice && !room.seats.some((s) => s && !s.bot && s.ws);
  if (room.paused) {
    room.cancelTimer ??= setTimeout(() => cancelRoom(room), CANCEL_MS);
    return;
  }
  clearTimeout(room.cancelTimer);
  room.cancelTimer = null;
  if (g.phase === 'roundEnd') {
    room.timer = setTimeout(() => { E.nextRound(g); schedule(room); broadcast(room); }, NEXT_ROUND_MS);
    return;
  }
  if (g.phase === 'matchEnd' && room.online && !room.vote && rooms.get(room.code) === room) return startVote(room);
  const seat = actor(g);
  if (seat === null) return;
  const justFinishedTrick = g.phase === 'playing' && g.trick.length === 0 && g.lastTrick && g.trickNo > 0;
  const justDealt = g.phase === 'bidding' && g.bids.length === 0;
  // البوت اللي راح «6 مجبور» يكمّل عبارته قبل ما يختار الحكم (أطول عبارة 1.4 ثانية)
  const majburTalk = g.phase === 'trump' && g.majbur ? MAJBUR_TALK_MS : 0;
  const pause = (justFinishedTrick ? TRICK_PAUSE_MS : 0) + (justDealt ? DEAL_PAUSE_MS : 0) + majburTalk;
  const act = (opts) => {
    const action = Bot.decide(g, seat, opts);
    if (!action) return;
    Bot.apply(g, seat, action);
    schedule(room);
    broadcast(room);
  };
  // البوت، أو لاعب فصل عليه النت (البوت يلعب مكانه لين يرجع أو يجي بديل)
  if (room.seats[seat]?.bot || isGone(room, room.seats[seat])) {
    room.timer = setTimeout(() => act({}), BOT_DELAY_MS + pause);
    return;
  }
  // آخر ورقة باليد ما فيها خيار، فتنرمى لحالها بسرعة
  if (g.phase === 'playing' && g.hands[seat].length === 1) {
    room.timer = setTimeout(() => act({}), LAST_CARD_MS + pause);
    return;
  }
  if (room.practice) return; // التدريب بدون وقت
  // اللاعب عنده 12.5 ثانية يزايد أو يلعب، وإذا خلص الوقت السيرفر يلعب عنه
  if (g.phase === 'bidding' || g.phase === 'playing') {
    room.deadline = Date.now() + TURN_MS + pause;
    room.timer = setTimeout(() => act({ timeout: true }), TURN_MS + pause);
  } else if (g.phase === 'trump') {
    // 10 ثواني لاختيار الحكم، وبعدها السيرفر يختار النوع اللي عنده منه أكثر
    room.deadline = Date.now() + TRUMP_MS;
    room.timer = setTimeout(() => act({ timeout: true }), TRUMP_MS);
  }
}

// البحث خلص (الغرفة امتلت أو الوقت انتهى): البوتات تكمّل النقص واللعب يبدأ
function startSearched(room) {
  clearTimeout(room.searchTimer);
  searching.delete(room.search);
  room.online = room.search; // دور أونلاين: البديل يجي من اللي يدوّرون بنفس الاختيارات
  room.search = null;
  room.searchEnds = null;
  room.seats.forEach((s, i) => { if (!s) room.seats[i] = newSeat(room, { bot: true }); });
  room.host = room.seats.find((s) => !s.bot)?.token ?? null;
  room.game = E.createMatch({ players: room.mode, winScore: room.winScore, signals: room.signals });
  openBots(room);
  schedule(room);
  broadcast(room);
}

function seatOf(room, token) {
  return room.seats.findIndex((s) => s && s.token === token);
}

/// كم لاعب متصل بكل خيارات أونلاين («6-54-sig»...): اللي يلعبون أدوار أونلاين واللي يدوّرون
function onlineCounts() {
  const out = {};
  for (const room of rooms.values()) {
    const key = room.search || (running(room) && room.online);
    if (!key) continue;
    const n = room.seats.filter((s) => s && !s.bot && s.ws).length;
    if (n) out[key] = (out[key] || 0) + n;
  }
  return out;
}

// ---------- الرجوع للدور والبديل ----------
// لاعب فصل عليه النت والدور شغّال (مو تدريب): البوت يلعب مكانه
function isGone(room, s) {
  return !!(s && !s.bot && !s.ws && room.game && !room.practice);
}

function running(room) {
  return !!(room.game && room.game.phase !== 'matchEnd');
}

/// فصل لاعب والدور شغّال: البوت مكانه على طول، وبالأونلاين بعد دقيقتين ندوّر بديل
function seatGone(room, i) {
  const s = room.seats[i];
  s.ws = null;
  if (!s.goneAt) emitAll(room, { t: 'seatEvent', kind: 'gone', seat: i, name: s.name }); // تنبيه للباقين
  s.goneAt ??= Date.now();
  if (room.online && !s.open && !s.subTimer) s.subTimer = setTimeout(() => { s.subTimer = null; openSeat(room, s); }, SUB_AFTER_MS);
  if (actor(room.game) === i) schedule(room); // كان دوره: البوت يلعب على طول بدل ما ينتظر وقته
}

/// اللاعب رجع لمقعده
function seatBack(room, i, ws) {
  const s = room.seats[i];
  if (s.goneAt && running(room) && !room.practice) emitAll(room, { t: 'seatEvent', kind: 'back', seat: i, name: s.name });
  s.ws = ws;
  s.goneAt = null;
  s.open = false;
  s.offeredTo = null;
  clearTimeout(s.subTimer);
  s.subTimer = null;
  // دوره (ياخذ وقته كامل)، أو الدور كان واقف لأن ما أحد متصل
  if (running(room) && !room.practice && (actor(room.game) === i || room.paused)) schedule(room);
}

/// المقعد صار مفتوح لبديل (الأونلاين بس)
function openSeat(room, s) {
  if (!room.online || !running(room) || !room.seats.includes(s) || s.ws || s.bot) return;
  s.open = true;
  s.declined ??= new Set();
  offerSub(room, s);
}

/// البوتات بدور أونلاين: مقاعدهم مفتوحة دايماً لأي واحد يدوّر بنفس الاختيارات (الهدف دور بدون بوتات)
function openBots(room) {
  if (!room.online || !running(room)) return;
  for (const s of room.seats) {
    if (!s?.bot) continue;
    s.open = true;
    s.declined ??= new Set();
  }
  for (const s of room.seats) if (s?.bot) offerSub(room, s);
}

const pending = (ws) => !!(ws && ws.readyState === ws.OPEN);
/// معروض عليه مقعد وينتظر رده؟
const hasOffer = (ws) => !!ws.ctx?.offer && pending(ws.ctx.offer.s.offeredTo) && ws.ctx.offer.s.offeredTo === ws;

/// صديق له بنفس غرفة البحث (أي واحد منهم ضايف الثاني): يدخلون دور جديد سوا بدل ما ينعرض عليه مقعد
function friendWaiting(q, ws) {
  const me = ws.ctx;
  return !!q && q.seats.some((x) => x && !x.bot && x.ws && x.ws !== ws && (me.friends?.has(x.ws.ctx?.fc) || x.ws.ctx?.friends?.has(me.fc)));
}

/// اللي يدوّر وينفع ينعرض عليه مقعد
const canOffer = (q, ws, s) => !s.declined.has(ws) && !hasOffer(ws) && !friendWaiting(q, ws) && !ws.ctx.noSub;

/// نعرض المقعد على أول واحد يدوّر بنفس الاختيارات (وما رفضه قبل، وما معاه صديق يدوّر)
function offerSub(room, s) {
  if (!s.open || !running(room)) return;
  if (pending(s.offeredTo)) return; // ينتظر رده
  s.offeredTo = null;
  const q = searching.get(room.online);
  const who = q && q.seats.find((x) => x && !x.bot && x.ws && x.ready && canOffer(q, x.ws, s));
  if (who) sendSubOffer(room, s, who.ws);
}

function sendSubOffer(room, s, ws) {
  s.offeredTo = ws;
  ws.ctx.offer = { room, s };
  const i = room.seats.indexOf(s);
  send(ws, { t: 'subOffer', code: room.code, seat: i, mode: room.mode, winScore: room.winScore, scores: room.game.scores, team: i % 2 });
}

/// مقعد مفتوح بدور أونلاين بنفس الاختيارات (للي يدوّر): مقعد لاعب طلع أول، وبعدين مقاعد البوتات
function openSeatFor(key, ws) {
  const q = searching.get(key);
  let bot = null;
  for (const room of rooms.values()) {
    if (room.online !== key || !running(room) || room.paused) continue; // كلهم فصلوا: ما نعرضه
    for (const x of room.seats) {
      if (!x || !x.open || x.ws || pending(x.offeredTo) || !canOffer(q, ws, x)) continue;
      if (!x.bot) return { room, s: x };
      bot ??= { room, s: x };
    }
  }
  return bot;
}

/// اللي يدوّر صار جاهز ينعرض عليه مقعد (بعد ما ننتظر صديقه شوي)
function offerOpenSeat(ws, key) {
  const room = ws.ctx.room;
  if (!room || room.search !== key || ws.readyState !== ws.OPEN) return;
  const seat = room.seats.find((x) => x && x.ws === ws);
  if (!seat) return;
  seat.ready = true;
  const open = openSeatFor(key, ws);
  if (open) sendSubOffer(open.room, open.s, ws);
}

// ---------- دور ثاني بعد المباراة (أونلاين) ----------
/// المباراة خلصت: كل اللاعبين يصوّتون. اللي يوافق يكمل، واللي يرفض (أو ما يرد) يطلع ومكانه بوت ينعرض على اللي يدوّرون
function startVote(room) {
  room.vote = { ends: Date.now() + VOTE_MS, yes: new Set(), no: new Set() };
  clearTimeout(room.voteTimer);
  room.voteTimer = setTimeout(() => endVote(room), VOTE_MS);
}

function vote(room, seat, yes) {
  const v = room.vote;
  if (!v || v.yes.has(seat) || v.no.has(seat)) return;
  (yes ? v.yes : v.no).add(seat);
  if (!yes) leaveAfterVote(room, seat, 'no');
  // كل المتصلين صوّتوا: ما ننتظر الوقت
  voteCheck(room);
}

/// كل المتصلين وافقوا: ما ننتظر الوقت
function voteCheck(room) {
  const v = room.vote;
  if (!v) return;
  const humans = room.seats.map((s, i) => (s && !s.bot && s.ws ? i : -1)).filter((i) => i >= 0);
  if (humans.every((i) => v.yes.has(i))) endVote(room);
}

/// طلع بعد التصويت: مكانه بوت (ما يقدر يرجع)
function leaveAfterVote(room, i, why) {
  const s = room.seats[i];
  if (!s || s.bot) return;
  if (s.ws) {
    send(s.ws, { t: 'voteOut', why });
    if (s.ws.ctx.room === room) { s.ws.ctx.room = null; s.ws.ctx.token = null; }
  }
  emitAll(room, { t: 'seatEvent', kind: 'left', seat: i, name: s.name });
  room.seats[i] = newSeat(room, { bot: true });
}

function endVote(room) {
  const v = room.vote;
  if (!v || rooms.get(room.code) !== room) return;
  clearTimeout(room.voteTimer);
  room.vote = null;
  room.seats.forEach((s, i) => { if (s && !s.bot && !(v.yes.has(i) && s.ws)) leaveAfterVote(room, i, 'time'); });
  if (!room.seats.some((s) => s && !s.bot)) return cancelRoom(room); // محد وافق
  room.host = room.seats.find((s) => !s.bot).token;
  // كلهم لاعبين: الدور الجديد يبدأ على طول
  if (!room.seats.some((s) => s.bot)) {
    room.game = E.createMatch({ players: room.mode, winScore: room.winScore, signals: room.signals });
    schedule(room);
    return broadcast(room);
  }
  refill(room);
}

/// فيه مكان فاضي (بوت): الغرفة ترجع تدوّر لاعبين (20 ثانية)، وبعدها البوتات تكمّل الناقص ويبدأ الدور
function refill(room) {
  const key = room.online;
  clearTimeout(room.timer);
  room.deadline = null;
  room.game = null;
  room.seats = room.seats.map((s) => (s && !s.bot ? s : null));
  // اللي يدوّرون من قبل بنفس الاختيارات ينتقلون لهالغرفة (الأقدم أول)
  const q = searching.get(key);
  if (q && q !== room) {
    for (const [j, x] of q.seats.entries()) {
      const free = room.seats.indexOf(null);
      if (free < 0) break;
      if (!x || x.bot || !x.ws) continue;
      q.seats[j] = null;
      room.seats[free] = x;
      x.ws.ctx.room = room;
      send(x.ws, { t: 'joined', code: room.code, token: x.token });
    }
    if (!q.seats.some(Boolean)) { clearTimeout(q.searchTimer); rooms.delete(q.code); searching.delete(key); } else broadcast(q);
  }
  if (room.seats.every(Boolean)) {
    room.game = E.createMatch({ players: room.mode, winScore: room.winScore, signals: room.signals });
    schedule(room);
    return broadcast(room);
  }
  // غرفة البحث لهالاختيارات صارت هذي (اللي يدوّرون بعدين يدخلونها)
  searching.set(key, room);
  room.search = key;
  room.searchEnds = Date.now() + REFILL_MS;
  clearTimeout(room.searchTimer);
  room.searchTimer = setTimeout(() => startSearched(room), REFILL_MS);
  broadcast(room);
}

/// الدور انلغى (كلهم فصلوا ومحد رجع): الغرفة تنشال، واللي يرجع ينحسب له خسارة
function cancelRoom(room) {
  clearTimeout(room.timer);
  clearTimeout(room.cancelTimer);
  clearTimeout(room.voteTimer);
  room.seats.forEach((s) => s && clearTimeout(s.subTimer));
  rooms.delete(room.code);
}

/// طلع من غرفة البحث (قبل ما تبدأ)
function leaveSearch(room, i) {
  room.seats[i] = null;
  if (room.seats.some(Boolean)) return broadcast(room);
  clearTimeout(room.searchTimer);
  searching.delete(room.search);
  rooms.delete(room.code);
}

// ---------- الأصدقاء ----------
// كل جهاز له كود صداقة (يولّده التطبيق ويحفظه). التطبيق يفتح اتصال «حضور» وهو بالقوائم،
// ويسأل كل شوي عن أصدقائه: مين متصل، ومين يلعب، ومين بغرفة
function cleanCode(code) {
  return String(code || '').toUpperCase().replace(/[^A-Z0-9]/g, '').slice(0, 8);
}

/// حالة صاحب الكود: playing / room / online، أو null إذا مو متصل
function presenceOf(fc) {
  let best = null, name = null, char = null;
  for (const c of wss.clients) {
    const x = c.ctx;
    if (!x || x.fc !== fc || c.readyState !== c.OPEN) continue;
    name = x.name || name;
    char = x.char || char;
    if (x.room && x.room.game && !x.room.practice) best = { s: 'playing' };
    else if (x.room && !x.room.game && !x.room.search) { if (best?.s !== 'playing') best = { s: 'room' }; }
    else if (!best) best = { s: 'online' };
  }
  return best && { ...best, name, char };
}

// ملخص اللاعب اللي يبينه الباقين لما يضغطون على شخصيته (من «تاريخك» عنده): أرقام بس
const PROFILE_KEYS = ['level', 'matches', 'wins', 'losses', 'rounds', 'bought', 'boughtMade', 'bigBidMade', 'bawanMade', 'bawanFailed', 'bawanBroken', 'points', 'xpDay', 'xpWeek'];
function cleanProfile(p) {
  if (!p || typeof p !== 'object') return undefined;
  const out = {};
  for (const k of PROFILE_KEYS) {
    const v = Math.floor(Number(p[k]));
    if (Number.isFinite(v) && v >= 0) out[k] = Math.min(v, 1e7);
  }
  return out;
}

function handle(ws, msg) {
  const ctx = ws.ctx;
  if (msg.fc) ctx.fc = cleanCode(msg.fc);
  if (msg.profile) ctx.profile = cleanProfile(msg.profile);
  if (msg.name) ctx.name = cleanName(msg.name);
  if (msg.char && CHARACTERS.some((c) => c.id === msg.char)) ctx.char = msg.char;
  // خبرة اليوم والأسبوع للمتصدرين (مع الدخول وبعد كل مباراة)
  if (msg.profile && ctx.fc && ctx.name && ctx.profile && 'xpDay' in ctx.profile) {
    board.update(ctx.fc, { name: ctx.name, char: ctx.char, xpDay: ctx.profile.xpDay, xpWeek: ctx.profile.xpWeek });
  }
  if (['loginStart', 'login', 'resume', 'accountSave', 'logout', 'deleteAccount', 'cancelDelete'].includes(msg.t)) return accountMessage(ws, msg);
  if (msg.t === 'purchase') return purchase(ws, msg);
  switch (msg.t) {
    case 'counts': // كم لاعب أونلاين بكل خيارات (يلعبون + يدوّرون، بدون البوتات)
      return send(ws, { t: 'counts', counts: onlineCounts() });
    case 'leaderboard': // القائمتين وترتيبي
      return send(ws, board.view(ctx.fc));
    case 'xp': // خبرتي تغيرت (بعد مباراة)، ينحفظ فوق
      return;
    case 'hello': // اتصال الحضور من القوائم
      ctx.presence = true;
      return send(ws, { t: 'hello', update: versions.outdated(msg) ?? undefined, login: { google: !!AUDIENCES.google.length, apple: !!AUDIENCES.apple.length, test: TEST_LOGIN } });
    case 'friends': { // مين من أصدقائي متصل
      const online = {};
      for (const code of (Array.isArray(msg.list) ? msg.list : []).slice(0, 100)) {
        const p = presenceOf(cleanCode(code));
        if (p) online[cleanCode(code)] = p;
      }
      return send(ws, { t: 'friends', online });
    }
    case 'invite': { // دعوة صديق متصل لغرفتي
      const room = rooms.get(String(msg.code || ''));
      if (!room || room.game || room.search) return send(ws, { t: 'error', msg: 'الغرفة مو موجودة' });
      const to = cleanCode(msg.to);
      let sent = false;
      for (const c of wss.clients) {
        if (c.ctx && c.ctx.fc === to && c.ctx.presence) { send(c, { t: 'invited', from: ctx.name || 'لاعب', fc: ctx.fc, code: room.code }); sent = true; }
      }
      return send(ws, { t: 'inviteSent', to, ok: sent });
    }
    case 'create': {
      if (refuseOld(ws, msg)) return;
      const room = createRoom(E.PLAYERS, E.WIN_SCORE, msg.signals !== false);
      room.stake = CUSTOM_STAKES[room.winScore][0];
      const seat = newSeat(room, { name: cleanName(msg.name), ws, want: msg.char });
      room.seats[0] = seat;
      room.host = seat.token;
      ctx.room = room; ctx.token = seat.token;
      send(ws, { t: 'joined', code: room.code, token: seat.token });
      return broadcast(room);
    }
    case 'join': {
      const room = rooms.get(String(msg.code));
      const back = room ? seatOf(room, msg.token) : -1;
      // كان بالدور: دخل لاعب مكانه، أو خلص الدور وهو مو موجود
      const lost = msg.token && room?.game && !room.practice && (back < 0 || (room.game.phase === 'matchEnd' && !room.seats[back].ws));
      if (lost) return send(ws, { t: 'seatLost' });
      if (!room && msg.token && msg.inGame) return send(ws, { t: 'seatLost', cancelled: true }); // انلغى
      if (!room) return send(ws, { t: 'error', msg: 'ما فيه غرفة بهالكود' });
      if (msg.token && back >= 0) {
        // رجوع لاعب انقطع اتصاله
        seatBack(room, back, ws);
        ctx.room = room; ctx.token = msg.token;
        send(ws, { t: 'joined', code: room.code, token: msg.token });
        return broadcast(room);
      }
      if (refuseOld(ws, msg)) return;
      if (room.game) return send(ws, { t: 'error', msg: 'اللعبة بدأت' });
      if (room.search) return send(ws, { t: 'error', msg: 'ما فيه غرفة بهالكود' });
      const free = room.seats.findIndex((s) => !s);
      if (free < 0) return send(ws, { t: 'error', msg: 'الغرفة مليانة' });
      const seat = newSeat(room, { name: cleanName(msg.name), ws, want: msg.char });
      room.seats[free] = seat;
      ctx.room = room; ctx.token = seat.token;
      send(ws, { t: 'joined', code: room.code, token: seat.token });
      return broadcast(room);
    }
    case 'search': { // بحث عن لاعبين: 6 أو 4، من 54 أو 34
      if (refuseOld(ws, msg)) return;
      const mode = Number(msg.mode), score = Number(msg.score);
      if (!E.MODES.includes(mode) || !E.WIN_SCORES.includes(score)) return send(ws, { t: 'error', msg: 'خيار غير معروف' });
      // اللي اختاروا «بدون إشارة» يلعبون مع بعض بس
      const signals = msg.signals !== false;
      const key = `${mode}-${score}-${signals ? 'sig' : 'nosig'}`;
      ctx.noSub = !!msg.noSub;
      // أصدقاؤه (أكواد): لو واحد منهم يدوّر معاه يدخلون دور جديد سوا
      ctx.friends = new Set((Array.isArray(msg.friends) ? msg.friends : []).slice(0, 300).map(cleanCode).filter(Boolean));
      let room = searching.get(key);
      if (!room) {
        room = createRoom(mode, score, signals);
        room.search = key;
        room.searchEnds = Date.now() + SEARCH_MS;
        room.searchTimer = setTimeout(() => startSearched(room), SEARCH_MS);
        searching.set(key, room);
      }
      const seat = newSeat(room, { name: cleanName(msg.name), ws, want: msg.char });
      room.seats[room.seats.findIndex((s) => !s)] = seat;
      ctx.room = room; ctx.token = seat.token;
      send(ws, { t: 'joined', code: room.code, token: seat.token });
      if (room.seats.every(Boolean)) return startSearched(room);
      // فيه دور شغّال بنفس الاختيارات فيه بوت أو ناقصه لاعب: نعرضه عليه بعد شوي (وإذا رفض يكمل بحثه)
      setTimeout(() => offerOpenSeat(ws, key), SUB_DELAY_MS);
      return broadcast(room);
    }
    case 'practice': { // تدريب: اللاعب مع البوتات، 6 أو 4 لاعبين
      const room = createRoom(E.MODES.includes(Number(msg.mode)) ? Number(msg.mode) : E.PLAYERS, 34, msg.signals !== false);
      room.practice = true;
      const seat = newSeat(room, { name: cleanName(msg.name), ws, want: msg.char });
      room.seats[0] = seat;
      room.host = seat.token;
      for (let i = 1; i < room.mode; i++) room.seats[i] = newSeat(room, { bot: true });
      room.game = E.createMatch({ players: room.mode, winScore: room.winScore, signals: room.signals });
      ctx.room = room; ctx.token = seat.token;
      send(ws, { t: 'joined', code: room.code, token: seat.token });
      schedule(room);
      return broadcast(room);
    }
    case 'rejoinCheck': { // فتح اللعبة وكان بدور: لسه مقعده له؟
      const room = rooms.get(String(msg.code));
      const i = room ? seatOf(room, msg.token) : -1;
      const ok = i >= 0 && running(room) && !room.practice;
      return send(ws, ok ? { t: 'rejoinInfo', ok, code: room.code, mode: room.mode, winScore: room.winScore, scores: room.game.scores, team: i % 2 } : { t: 'rejoinInfo', ok: false });
    }
    case 'forfeit': { // ما يبي يرجع: يخسر، والبوت يكمل لين يجي بديل
      const room = rooms.get(String(msg.code));
      const i = room ? seatOf(room, msg.token) : -1;
      if (i >= 0 && running(room) && !room.practice) {
        const s = room.seats[i];
        s.token = crypto.randomUUID(); // ما يقدر يرجع
        if (ctx.room === room) { ctx.room = null; ctx.token = null; }
        if (!s.goneAt) emitAll(room, { t: 'seatEvent', kind: 'gone', seat: i, name: s.name });
        s.ws = null;
        s.goneAt ??= Date.now();
        clearTimeout(s.subTimer);
        s.subTimer = null;
        if (actor(room.game) === i) schedule(room);
        openSeat(room, s);
        broadcast(room);
      }
      return send(ws, { t: 'forfeited' });
    }
    case 'report': return report(ws, msg); // بلاغ عن لاعب
    case 'subDecline': { // رفض يدخل الدور الشغّال
      const room = rooms.get(String(msg.code));
      const s = room && room.seats[Number(msg.seat)];
      if (s && s.offeredTo === ws) {
        s.offeredTo = null;
        ctx.offer = null;
        s.declined.add(ws);
        offerSub(room, s);
        // يكمل بحثه: ينعرض عليه مقعد ثاني إذا فيه
        if (ctx.room?.search) offerOpenSeat(ws, ctx.room.search);
      }
      return;
    }
    case 'subAccept': { // دخل بديل: بياناته هو، وياخذ أوراق المقعد ونقاط فريقه
      const room = rooms.get(String(msg.code));
      const i = Number(msg.seat);
      const s = room && room.seats[i];
      if (!s || !s.open || s.ws || !running(room) || s.offeredTo !== ws) return send(ws, { t: 'subGone' });
      if (ctx.room && ctx.room !== room) {
        if (ctx.room.game) return send(ws, { t: 'subGone' }); // بحثه بدأ دور ثاني
        const j = seatOf(ctx.room, ctx.token);
        if (j >= 0) leaveSearch(ctx.room, j);
      }
      clearTimeout(s.subTimer);
      ctx.offer = null;
      const want = CHARACTERS.find((c) => c.id === msg.char) || (!s.bot && CHARACTERS.find((c) => c.id === s.char)) || freeCharacter(room);
      const seat = { name: cleanName(msg.name), token: crypto.randomUUID(), bot: false, ws, char: null };
      room.seats[i] = seat;
      takeChar(room, seat, want.id);
      emitAll(room, { t: 'seatEvent', kind: 'sub', seat: i, name: seat.name, old: s.name, fc: ctx.fc, oldFc: s.fc }); // تنبيه للباقين (يوصل قبل ما ينضم البديل)
      ctx.room = room; ctx.token = seat.token;
      send(ws, { t: 'joined', code: room.code, token: seat.token });
      if (actor(room.game) === i || room.paused) schedule(room);
      return broadcast(room);
    }
  }

  const room = ctx.room;
  if (!room) return send(ws, { t: 'error', msg: 'ادخل غرفة أول' });
  const seat = seatOf(room, ctx.token);
  if (seat < 0) return send(ws, { t: 'error', msg: 'مو موجود بالغرفة' });
  const isHost = ctx.token === room.host;

  try {
    switch (msg.t) {
      case 'sit': { // تغيير المقعد في اللوبي (لاختيار الفريق)
        const to = Number(msg.seat);
        if (room.game || !(to >= 0 && to < room.mode)) throw illegal('ما تقدر تغير المقعد');
        const other = room.seats[to];
        if (other && !other.bot) throw illegal('المقعد محجوز');
        room.seats[to] = room.seats[seat];
        room.seats[seat] = other || null;
        break;
      }
      case 'char': { // اختيار الشخصية في اللوبي: عادي نفس شخصية لاعب ثاني، وإذا معاها بوت ياخذ غيرها
        const ch = CHARACTERS.find((c) => c.id === msg.char);
        if (room.game || !ch) throw illegal('ما تقدر تغير الشخصية');
        takeChar(room, room.seats[seat], ch.id);
        break;
      }
      case 'mode': { // 6 أو 4 لاعبين
        const mode = Number(msg.mode);
        if (!isHost || room.game) throw illegal('للمضيف قبل البداية');
        if (!E.MODES.includes(mode)) throw illegal('نمط غير معروف');
        const extra = room.seats.slice(mode).filter(Boolean);
        if (extra.some((s) => !s.bot)) throw illegal('فيه لاعبين بالمقاعد اللي بتنشال، خلهم ينتقلون أول');
        room.seats = Array.from({ length: mode }, (_, i) => room.seats[i] || null);
        room.mode = mode;
        break;
      }
      case 'signals': { // الغرفة المخصصة: المضيف يختار مع إشارة ميدان أو بدون
        if (!isHost || room.game) throw illegal('للمضيف قبل البداية');
        room.signals = msg.on !== false;
        break;
      }
      case 'stake': { // الغرفة المخصصة: المضيف يختار مبلغ الدخول
        if (!isHost || room.game) throw illegal('للمضيف قبل البداية');
        const v = Number(msg.value);
        if (!(CUSTOM_STAKES[room.winScore] || []).includes(v)) throw illegal('مبلغ غير معروف');
        room.stake = v;
        break;
      }
      case 'addBots':
        if (!isHost || room.game) throw illegal('للمضيف قبل البداية');
        room.seats.forEach((s, i) => { if (!s) room.seats[i] = newSeat(room, { bot: true }); });
        break;
      case 'kick': {
        if (!isHost || room.game) throw illegal('للمضيف قبل البداية');
        const i = Number(msg.seat);
        if (room.seats[i] && room.seats[i].token !== room.host) {
          send(room.seats[i].ws, { t: 'kicked' });
          room.seats[i] = null;
        }
        break;
      }
      case 'start':
        if (!isHost || room.game) throw illegal('للمضيف قبل البداية');
        if (room.seats.some((s) => !s)) throw illegal(`لازم ${room.mode} لاعبين (أو عبّي بالبوتات)`);
        room.game = E.createMatch({ players: room.mode, winScore: room.winScore, signals: room.signals });
        break;
      case 'bid': E.bid(game(room), seat, msg.value === 'pass' || msg.value === E.MAJBUR ? msg.value : Number(msg.value)); break;
      case 'trump': E.chooseTrump(game(room), seat, msg.suit); break;
      case 'play': E.playCard(game(room), seat, msg.card); break;
      case 'bawan': E.answerBawan(game(room), seat, !!msg.accept); break;
      case 'signal': {
        const sig = E.signal(game(room), seat, msg.suits ?? msg.suit);
        if (sig.suits.length) emitAll(room, { t: 'signal', ...sig });
        return broadcast(room); // عشان تتحدث لوحة الإشارة عند صاحبها
      }
      case 'vote': // دور ثاني بعد مباراة أونلاين: نعم أو لا
        if (!room.vote) throw illegal('ما فيه تصويت');
        vote(room, seat, msg.yes === true);
        break;
      case 'rematch':
        if (room.online) throw illegal('الأونلاين بالتصويت');
        if (!isHost || room.game?.phase !== 'matchEnd') throw illegal('للمضيف بعد نهاية المباراة');
        room.game = E.createMatch({ players: room.mode, winScore: room.winScore, signals: room.signals });
        break;
      default:
        throw illegal('رسالة غير معروفة');
    }
  } catch (e) {
    if (e.code !== 'ILLEGAL') throw e;
    return send(ws, { t: 'error', msg: e.message });
  }
  schedule(room);
  broadcast(room);
}

function game(room) {
  if (!room.game) throw illegal('اللعبة ما بدأت');
  return room.game;
}

function illegal(msg) {
  const e = new Error(msg);
  e.code = 'ILLEGAL';
  return e;
}

// ---------- البلاغات ----------
// بلاغ عن لاعب (من بروفايله باللعب): ينحفظ بملف DATA_DIR/reports.jsonl، سطر لكل بلاغ
const REPORT_REASONS = ['name', 'cheat', 'abuse', 'other'];
const REPORTS_FILE = path.join(process.env.DATA_DIR || path.join(__dirname, '..', 'data'), 'reports.jsonl');
function report(ws, msg) {
  const ctx = ws.ctx, room = ctx.room;
  const s = room && room.seats[Number(msg.seat)];
  if (!s || s.bot || s.token === ctx.token || !REPORT_REASONS.includes(msg.reason)) return send(ws, { t: 'error', msg: 'ما انرسل البلاغ' });
  // بلاغ واحد عن نفس اللاعب بنفس الاتصال، و10 بالكثير
  ctx.reported ??= new Set();
  if (!ctx.reported.has(s.token) && ctx.reported.size < 10) {
    const line = { at: new Date().toISOString(), by: ctx.fc || null, target: s.fc || null, name: s.name, reason: msg.reason, room: room.code };
    try {
      fs.mkdirSync(path.dirname(REPORTS_FILE), { recursive: true });
      fs.appendFileSync(REPORTS_FILE, JSON.stringify(line) + '\n');
      ctx.reported.add(s.token);
    } catch (e) {
      console.error('report save failed', e.message);
      return send(ws, { t: 'error', msg: 'ما انرسل البلاغ' });
    }
  }
  send(ws, { t: 'reported' });
}

/// حساب انمسح: كوده واسمه ينشالون من البلاغات
function forgetReports(fc) {
  try {
    if (!fs.existsSync(REPORTS_FILE)) return;
    const out = fs.readFileSync(REPORTS_FILE, 'utf8').split('\n').filter(Boolean).map((l) => {
      let r;
      try { r = JSON.parse(l); } catch { return l; }
      if (r.by === fc) r.by = null;
      if (r.target === fc) { r.target = null; r.name = null; }
      return JSON.stringify(r);
    });
    fs.writeFileSync(REPORTS_FILE + '.tmp', out.map((l) => l + '\n').join(''));
    fs.renameSync(REPORTS_FILE + '.tmp', REPORTS_FILE);
  } catch (e) { console.error('reports cleanup failed', e.message); }
}

function cleanName(name) {
  const n = Array.from(String(name || 'لاعب').trim()).slice(0, NAME_MAX).join('').trim();
  return !n || badName(n) ? 'لاعب' : n; // الاسم المسيء ما يطلع لأحد
}

// اختياري: STATIC_DIR يخلي السيرفر يقدّم نسخة الويب من التطبيق (flutter build web)
const STATIC_DIR = process.env.STATIC_DIR && path.resolve(process.env.STATIC_DIR);
const MIME = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript', '.json': 'application/json', '.css': 'text/css',
  '.png': 'image/png', '.ico': 'image/x-icon', '.wasm': 'application/wasm', '.otf': 'font/otf', '.ttf': 'font/ttf', '.svg': 'image/svg+xml',
  '.wav': 'audio/wav', '.apk': 'application/vnd.android.package-archive' };

// سياسة الخصوصية (إجبارية بالستورين). بريد التواصل من CONTACT_EMAIL
const page = (name) => fs.readFileSync(path.join(__dirname, name), 'utf8').replaceAll('{{CONTACT}}', process.env.CONTACT_EMAIL || 'support@battah.app');
const PAGES = { '/privacy': page('privacy.html'), '/delete-account': page('delete-account.html') };
const server = http.createServer((req, res) => {
  const route = (req.url || '').split('?')[0].replace(/\/$/, '');
  if (Object.hasOwn(PAGES, route)) {
    res.writeHead(200, { 'content-type': 'text/html; charset=utf-8' });
    return res.end(PAGES[route]);
  }
  // AdMob: يتأكد إن الإعلانات من حسابنا (على الدومين)
  if (route === '/app-ads.txt') {
    const pub = /^pub-\d{16}$/.test(CLIENT_IDS.ADMOB_PUBLISHER_ID || '') ? CLIENT_IDS.ADMOB_PUBLISHER_ID : null;
    res.writeHead(pub ? 200 : 404, { 'content-type': 'text/plain; charset=utf-8' });
    return res.end(pub ? `google.com, ${pub}, DIRECT, f08c47fec0942fa0\n` : '');
  }
  // Apple على أندرويد: ترجع هنا، ونرجعها للتطبيق
  if (route === '/apple-callback' && req.method === 'POST') {
    let body = '';
    req.on('data', (d) => { body += d; if (body.length > 16384) req.destroy(); });
    req.on('end', () => {
      const q = new URLSearchParams(body).toString(); // نعيد ترميزه عشان ما ينحط شي ثاني بالرابط
      res.writeHead(307, { location: `intent://callback?${q}#Intent;package=com.battah.game;scheme=signinwithapple;end` });
      res.end();
    });
    return;
  }
  if (!STATIC_DIR) {
    res.writeHead(200, { 'content-type': 'text/plain; charset=utf-8' });
    return res.end(`kout server ok - rooms: ${rooms.size}\n`);
  }
  const urlPath = decodeURIComponent(new URL(req.url, 'http://x').pathname);
  let file = path.join(STATIC_DIR, urlPath === '/' ? 'index.html' : urlPath);
  if (!file.startsWith(STATIC_DIR)) { res.writeHead(403); return res.end(); }
  if (!fs.existsSync(file) || fs.statSync(file).isDirectory()) file = path.join(STATIC_DIR, 'index.html');
  // ملفات اللعبة نفسها دايماً الجديدة (عشان «حدّث الصفحة» يجيب آخر نسخة)
  const fresh = ['.html', '.js', '.json'].includes(path.extname(file)) ? { 'cache-control': 'no-cache' } : {};
  res.writeHead(200, { 'content-type': MIME[path.extname(file)] || 'application/octet-stream', ...fresh });
  fs.createReadStream(file).pipe(res);
});
const wss = new WebSocketServer({ server, maxPayload: 64 * 1024 });

wss.on('connection', (ws) => {
  ws.ctx = {};
  ws.alive = true;
  ws.on('pong', () => { ws.alive = true; });
  ws.on('message', (data) => {
    let msg;
    try { msg = JSON.parse(data); } catch { return send(ws, { t: 'error', msg: 'رسالة غير صالحة' }); }
    try { handle(ws, msg); } catch (e) {
      console.error(e);
      send(ws, { t: 'error', msg: 'خطأ في السيرفر' });
    }
  });
  ws.on('close', () => {
    unbind(ws);
    const room = ws.ctx.room;
    if (!room) return;
    const i = seatOf(room, ws.ctx.token);
    if (i < 0 || room.seats[i].ws !== ws) return;
    if (room.search) return leaveSearch(room, i); // طلع من البحث: إذا ما بقى أحد تنشال الغرفة
    if (running(room) && !room.practice) seatGone(room, i); // يبقى مقعده محجوز لين يرجع، والبوت يلعب مكانه
    else if (room.game) {
      room.seats[i].ws = null;
      if (room.vote) return voteCheck(room) ?? broadcast(room);
    }
    else if (ws.ctx.token !== room.host) room.seats[i] = null;
    else room.seats[i].ws = null;
    broadcast(room);
  });
});

// النت انقطع فجأة (ما وصل إغلاق): نكتشفه بالفحص، وينقفل الاتصال مثل أي لاعب فصل
setInterval(() => {
  for (const ws of wss.clients) {
    if (!ws.alive) { ws.terminate(); continue; }
    ws.alive = false;
    ws.ping();
  }
}, PING_MS).unref();

// تنظيف الغرف المهجورة كل 10 دقائق
setInterval(() => {
  const cutoff = Date.now() - 60 * 60 * 1000;
  for (const [code, room] of rooms) {
    const anyone = room.seats.some((s) => s && !s.bot && s.ws);
    if (!anyone && room.touched < cutoff) { clearTimeout(room.timer); rooms.delete(code); }
  }
}, 10 * 60 * 1000).unref();

server.listen(PORT, () => console.log(`kout server listening on :${PORT}`));

// إعادة تشغيل السيرفر: نحفظ الحسابات قبل ما يقفل
if (require.main === module) for (const sig of ['SIGTERM', 'SIGINT']) process.on(sig, () => { try { accounts.flush(); } catch (e) { console.error(e); } process.exit(0); });

module.exports = { server, rooms, schedule, cleanName, accounts };
