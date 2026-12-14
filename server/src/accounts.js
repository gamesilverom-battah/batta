'use strict';
// الحسابات: تنحفظ بملف DATA_DIR/accounts.json. ما نحفظ اسم ولا بريد من Google أو Apple، بس الرقم اللي يعرّف الحساب عندهم.
// الجوال يحسب الغوازي والخبرة، والسيرفر يحفظ ويقص الزيادات المستحيلة.
const crypto = require('crypto');
const fs = require('fs');
const path = require('path');
const { sha256 } = require('./idtoken');

const DAY = 86400e3;
const DELETE_AFTER = 14 * DAY;
const BACKUPS = 7; // نسخ احتياطية يومية
const MAX_SESSIONS = 5;

// نفس أسعار app/lib/wallet.dart (اختبار يتأكد)
const PRICES = {
  'char:khalfan': 3000, 'char:marhoon': 2000, 'char:mundaghit': 1500, 'char:buhamdan': 1000,
  'table:blue': 300, 'table:maroon': 600, 'table:black': 1000,
  'bg:sand': 300, 'bg:navy': 600, 'bg:wood': 1000,
};
const START = 1000;
// حدود الزيادة: «جردل» يمتلي مع الوقت. 60 غوازي بالدقيقة (أعلى فوز 280 بمباراة ~8 دقايق) وسعته 3000 (تحديات الأسبوع كلها مع بعض)
const WORTH_CAP = 3000, WORTH_PER_MIN = 60;
const MATCH_CAP = 40, MATCH_PER_MIN = 0.25;
const GUEST_SLACK = 30000; // اللي كان ضيف فترة طويلة (هدايا وإعلانات يومية) ما ينقص عليه شي

const STATS = ['matches', 'wins', 'losses', 'rounds', 'bought', 'boughtMade', 'boughtFailed', 'bigBidMade', 'bawanMade', 'bawanFailed', 'bawanBroken', 'points', 'jokerPenalty', 'ghawaziWon'];
const int = (v, max = 1e9) => (Number.isFinite(v) ? Math.min(Math.max(Math.floor(v), 0), max) : 0);
const str = (v, max) => (typeof v === 'string' ? v.slice(0, max) : undefined);
const arr = (v, max) => (Array.isArray(v) ? v.slice(0, max) : []);
const code = (v) => (typeof v === 'string' && /^[A-Z0-9]{6}$/.test(v) ? v : undefined);
const map = (m) => Object.fromEntries(STATS.filter((k) => Number.isFinite(m?.[k])).map((k) => [k, int(m[k])]));

/// ننظف اللي وصل من التطبيق: بس الأشياء اللي نعرفها
function cleanSave(s, { cleanName, chars }) {
  if (!s || typeof s !== 'object') return null;
  return {
    name: cleanName(s.name),
    char: chars.includes(s.char) ? s.char : undefined,
    nameChanges: int(s.nameChanges, 1000),
    birthYear: Number.isInteger(s.birthYear) && s.birthYear >= 1900 && s.birthYear <= new Date().getFullYear() ? s.birthYear : undefined,
    ghawazi: int(s.ghawazi),
    owned: [...new Set(arr(s.owned, 100))].filter((o) => Object.hasOwn(PRICES, o)),
    tableTheme: str(s.tableTheme, 20), bgTheme: str(s.bgTheme, 20),
    giftAt: int(s.giftAt, 1e14), adsAt: arr(s.adsAt, 5).map((x) => int(x, 1e14)),
    stats: map(s.stats), daily: map(s.daily), weekly: map(s.weekly), onlineStats: map(s.onlineStats),
    dailyDay: str(s.dailyDay, 12), weeklyWeek: str(s.weeklyWeek, 12),
    claimed: arr(s.claimed, 30).filter((c) => typeof c === 'string' && /^[dw]_\w{1,20}$/.test(c)),
    friendCode: code(s.friendCode),
    friends: arr(s.friends, 200).filter((f) => code(f?.code)).map((f) => ({ code: f.code, name: cleanName(f.name), char: chars.includes(f.char) ? f.char : null })),
    blocked: arr(s.blocked, 500).filter(code),
  };
}

const worth = (s) => s.ghawazi + s.owned.reduce((n, o) => n + PRICES[o], 0);

/// يقص الزيادات المستحيلة (ما يرفض الحفظ كله). يرجّع true إذا قص شي
function limit(save, old, budget) {
  let cut = false;
  const on = save.onlineStats, was = old?.onlineStats ?? {};
  const cap = (k, max) => { if ((on[k] ?? 0) > max) { on[k] = Math.max(0, Math.floor(max)); cut = true; } };
  if (old) {
    cap('matches', (was.matches ?? 0) + budget.matches);
    budget.matches -= Math.max(0, (on.matches ?? 0) - (was.matches ?? 0));
  } else cap('matches', 20000);
  const played = Math.max(0, (on.matches ?? 0) - (was.matches ?? 0));
  cap('wins', (was.wins ?? 0) + played);
  // الجولات تنحسب قبل ما تخلص المباراة: نسمح بجولات مباراة ما خلصت
  for (const k of ['rounds', 'bought', 'boughtMade', 'boughtFailed', 'bigBidMade']) cap(k, (was[k] ?? 0) + played * 40 + 40);
  for (const k of ['bawanMade', 'bawanFailed', 'bawanBroken']) cap(k, (was[k] ?? 0) + played * 4 + 4);
  for (const m of [save.daily, save.weekly]) for (const k of Object.keys(m)) if (m[k] > (on[k] ?? 0)) { m[k] = on[k] ?? 0; cut = true; }

  const max = old ? worth(old) + budget.worth : START + 400 * (on.matches ?? 0) + GUEST_SLACK;
  // أغراض جديدة ما يكفيها رصيده
  const fresh = save.owned.filter((o) => !old?.owned.includes(o));
  while (worth(save) - save.ghawazi > max && fresh.length) { const o = fresh.pop(); save.owned = save.owned.filter((x) => x !== o); cut = true; }
  if (worth(save) > max) { save.ghawazi = Math.max(0, Math.floor(max - (worth(save) - save.ghawazi))); cut = true; }
  if (old) budget.worth -= Math.max(0, worth(save) - worth(old));
  return cut;
}

function createAccounts({ file, now = () => Date.now(), cleanName = (n) => n, chars = [], apple = null, onPurge = () => {}, log = console.error } = {}) {
  let accounts = {}; // id -> حساب
  const byProvider = new Map(), bySession = new Map();
  let timer = null, lastBackup = '';
  const backupDir = file && path.join(path.dirname(file), 'backups');

  const index = (a) => {
    for (const [p, sub] of Object.entries(a.providers)) byProvider.set(`${p}:${sub}`, a);
    for (const h of Object.keys(a.sessions)) bySession.set(h, a);
  };
  const read = (f) => {
    const d = JSON.parse(fs.readFileSync(f, 'utf8'));
    if (!d.accounts || typeof d.accounts !== 'object') throw new Error('not an accounts file');
    return d.accounts;
  };
  function load() {
    if (!file || !fs.existsSync(file)) return;
    try {
      accounts = read(file);
    } catch (e) {
      // ملف خربان: ما نكتب فوقه أبد. نحفظه على جنب ونرجع لآخر نسخة احتياطية
      const aside = `${file}.corrupt-${now()}`;
      fs.renameSync(file, aside);
      log(`accounts file was unreadable (${e.message}), kept as ${aside}`);
      const list = fs.existsSync(backupDir) ? fs.readdirSync(backupDir).filter((f) => /^accounts-.*\.json$/.test(f)).sort().reverse() : [];
      for (const b of list) {
        try { accounts = read(path.join(backupDir, b)); log(`restored accounts from ${b}`); break; } catch { /* اللي قبلها */ }
      }
    }
    Object.values(accounts).forEach(index);
  }
  function flush() {
    clearTimeout(timer);
    timer = null;
    if (!file) return;
    fs.mkdirSync(path.dirname(file), { recursive: true });
    fs.writeFileSync(`${file}.tmp`, JSON.stringify({ accounts }), { mode: 0o600 });
    fs.renameSync(`${file}.tmp`, file);
  }
  function save() {
    if (!file || timer) return;
    timer = setTimeout(() => { try { flush(); } catch (e) { log('accounts save failed', e.message); } }, 1000);
    timer.unref?.();
  }
  /// نسخة احتياطية يومية (7 أيام)
  function backup() {
    const day = new Date(now()).toISOString().slice(0, 10);
    if (!file || lastBackup === day || !fs.existsSync(file)) return;
    if (timer) flush();
    fs.mkdirSync(backupDir, { recursive: true });
    fs.copyFileSync(file, path.join(backupDir, `accounts-${day}.json`));
    lastBackup = day;
    for (const old of fs.readdirSync(backupDir).filter((f) => /^accounts-.*\.json$/.test(f)).sort().slice(0, -BACKUPS)) fs.unlinkSync(path.join(backupDir, old));
  }

  /// دخول (بعد ما تأكدنا من التوكن): يلقى الحساب أو يسويه
  function login(provider, sub) {
    let a = byProvider.get(`${provider}:${sub}`);
    // خلصت مدة حذفه (وما مر عليه التنظيف بعد): القديم راح، وهذا حساب جديد
    if (a?.deleteAt && a.deleteAt <= now()) { a.providers = {}; byProvider.delete(`${provider}:${sub}`); a = undefined; }
    const created = !a;
    if (!a) {
      a = { id: crypto.randomUUID(), providers: { [provider]: sub }, sessions: {}, createdAt: now(), rev: 0, save: null, deleteAt: null, budget: { worth: WORTH_CAP, matches: MATCH_CAP, at: now() } };
      accounts[a.id] = a;
      index(a);
    }
    save();
    return { account: a, created };
  }
  function openSession(a) {
    const token = crypto.randomBytes(32).toString('base64url');
    const h = sha256(token);
    a.sessions[h] = now();
    bySession.set(h, a);
    // آخر 5 أجهزة بس
    for (const old of Object.entries(a.sessions).sort((x, y) => y[1] - x[1]).slice(MAX_SESSIONS)) { delete a.sessions[old[0]]; bySession.delete(old[0]); }
    flushNow(); // الدخول نادر، فينحفظ على طول (لو طاح السيرفر ما تضيع الجلسة)
    return token;
  }
  function resume(token) {
    const h = sha256(String(token || ''));
    const a = bySession.get(h);
    if (!a) return null;
    a.sessions[h] = now();
    save();
    return a;
  }
  function closeSession(token) {
    const h = sha256(String(token || ''));
    const a = bySession.get(h);
    if (!a) return;
    delete a.sessions[h];
    bySession.delete(h);
    save();
  }

  /// حفظ التقدم. baseRev: النسخة اللي بنى عليها الجهاز، وإذا تغيرت من جهاز ثاني ما نكتب فوقها
  function put(a, raw, baseRev) {
    if (a.deleteAt) return { error: 'deleting' };
    if (baseRev !== a.rev) return { error: 'conflict', rev: a.rev, save: a.save };
    const s = cleanSave(raw, { cleanName, chars });
    if (!s) return { error: 'bad' };
    const t = now(), min = Math.max(0, t - a.budget.at) / 60e3;
    a.budget = { worth: Math.min(WORTH_CAP, a.budget.worth + min * WORTH_PER_MIN), matches: Math.min(MATCH_CAP, a.budget.matches + min * MATCH_PER_MIN), at: t };
    // المشتريات بالدولار: ما تنحسب من حدود الغوازي، ودايماً تبقى له
    const paid = new Set(a.paid ?? []);
    const strip = (x) => x && { ...x, owned: x.owned.filter((o) => !paid.has(o)) };
    const mine = strip(s);
    const adjusted = limit(mine, strip(a.save), a.budget);
    Object.assign(s, mine, { owned: [...new Set([...mine.owned, ...paid])] });
    a.save = s;
    a.rev += 1;
    a.savedAt = t;
    save();
    return { rev: a.rev, save: s, adjusted };
  }

  /// غرض انشرى بالدولار (بعد ما تأكدنا من Google)
  function grant(a, item) {
    if (!Object.hasOwn(PRICES, item)) return;
    a.paid = [...new Set([...(a.paid ?? []), item])];
    if (a.save && !a.save.owned.includes(item)) a.save.owned.push(item);
    flushNow();
  }

  /// طلب حذف: يتوقف الحساب 14 يوم ويقدر يتراجع
  function requestDelete(a) {
    a.deleteAt ??= now() + DELETE_AFTER;
    for (const h of Object.keys(a.sessions)) bySession.delete(h);
    a.sessions = {};
    flushNow();
    return a.deleteAt;
  }
  function cancelDelete(a) {
    a.deleteAt = null;
    flushNow();
  }
  const flushNow = () => { try { flush(); } catch (e) { log('accounts save failed', e.message); } };

  /// اللي خلصت مدتهم: ينمسحون نهائي (والمتصدرين والبلاغات عن طريق onPurge)، ويلغى ربط Apple
  async function purge() {
    for (const a of Object.values(accounts)) {
      if (!a.deleteAt || a.deleteAt > now()) continue;
      if (a.save) {
        onPurge(a);
        a.save = null;
        flushNow();
      }
      if (a.appleRefresh && apple) {
        try {
          await apple.revoke(a.appleRefresh, a.appleClient);
        } catch (e) {
          // نحاول مرة ثانية كل ساعة لين 7 أيام، وبعدها ينمسح
          log('apple revoke failed', e.message);
          if (now() - a.deleteAt < 7 * DAY) continue;
        }
      }
      for (const [p, sub] of Object.entries(a.providers)) byProvider.delete(`${p}:${sub}`);
      for (const h of Object.keys(a.sessions)) bySession.delete(h);
      delete accounts[a.id];
      flushNow();
    }
  }

  load();
  return { login, openSession, resume, closeSession, put, grant, requestDelete, cancelDelete, purge, backup, flush, save, get size() { return Object.keys(accounts).length; }, get all() { return accounts; } };
}

module.exports = { createAccounts, cleanSave, limit, worth, PRICES, DELETE_AFTER };
