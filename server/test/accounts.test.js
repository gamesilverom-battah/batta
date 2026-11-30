'use strict';
// الحسابات: التحقق من التوكن، الحفظ وحدوده، جهاز واحد، الحذف بعد 14 يوم، والنسخ الاحتياطية
const test = require('node:test');
const assert = require('node:assert');
const crypto = require('crypto');
const fs = require('fs'), os = require('os'), path = require('path');

const tmp = () => fs.mkdtempSync(path.join(os.tmpdir(), 'batta-acc-'));
process.env.PORT = '0';
process.env.DATA_DIR = tmp();
process.env.TEST_LOGIN = '1';
process.env.PING_MS = '150';
process.env.GOOGLE_CLIENT_IDS = ''; // بدون المعرّفات الحقيقية
process.env.APPLE_CLIENT_IDS = '';
const { createVerifier, createApple, sha256 } = require('../src/idtoken');
const { createAccounts, PRICES, worth, DELETE_AFTER } = require('../src/accounts');
const { createBoard } = require('../src/leaderboard');
const { server, accounts } = require('../src/server');
const WebSocket = require('ws');

// ---------- التوكن ----------
const pair = crypto.generateKeyPairSync('rsa', { modulusLength: 2048 });
const other = crypto.generateKeyPairSync('rsa', { modulusLength: 2048 });
const jwks = { keys: [{ ...pair.publicKey.export({ format: 'jwk' }), kid: 'k1', alg: 'RS256', use: 'sig' }] };
const enc = (o) => Buffer.from(JSON.stringify(o)).toString('base64url');
function token(claims, { key = pair.privateKey, kid = 'k1', alg = 'RS256' } = {}) {
  const d = `${enc({ alg, kid })}.${enc(claims)}`;
  return `${d}.${crypto.sign('RSA-SHA256', Buffer.from(d), key).toString('base64url')}`;
}
const T = 1800000000;
const google = { iss: 'https://accounts.google.com', aud: 'g-app', sub: 'user1', iat: T - 5, exp: T + 3000 };
const appleClaims = { iss: 'https://appleid.apple.com', aud: 'com.battah.game', sub: 'apple1', iat: T - 5, exp: T + 3000, nonce: sha256('N') };
const verifier = (extra) => createVerifier({ audiences: { google: ['g-app'], apple: ['com.battah.game'] }, fetchJson: async () => jwks, now: () => T * 1000, ...extra });

test('a good Google or Apple token is accepted once', async () => {
  const v = verifier();
  const t = token(google);
  assert.deepStrictEqual(await v('google', t), { sub: 'user1', aud: 'g-app' });
  await assert.rejects(v('google', t), /already used/);
  assert.strictEqual((await v('apple', token(appleClaims), 'N')).sub, 'apple1');
});

test('forged, foreign, old and malformed tokens are refused', async () => {
  const v = verifier();
  const bad = [
    [token(google, { key: other.privateKey }), /signature/],
    [token(google, { kid: 'nope' }), /unknown key/],
    [token(google, { alg: 'none' }), /alg/],
    [token(google, { alg: 'HS256' }), /alg/],
    [token({ ...google, aud: 'someone-else' }), /audience/],
    [token({ ...google, aud: ['g-app', 'x'] }), /audience/],
    [token({ ...google, iss: 'https://evil.example' }), /issuer/],
    [token({ ...google, exp: T - 1 }), /expired/],
    [token({ ...google, iat: T - 3600 }), /expired/],
    [token({ ...google, iat: T + 3600 }), /expired/],
    [token({ ...google, iat: undefined }), /expired/],
    [token({ ...google, sub: '' }), /subject/],
    ['a.b', /malformed/], ['', /malformed/], [undefined, /malformed/],
  ];
  for (const [t, why] of bad) await assert.rejects(v('google', t), why);
  const good = token(google).split('.');
  await assert.rejects(v('google', `${good[0]}.${enc({ ...google, sub: 'victim' })}.${good[2]}`), /signature/);
  // Apple بدون النونس الصحيح، وتوكن Google على Apple
  await assert.rejects(v('apple', token(appleClaims), 'other'), /nonce/);
  await assert.rejects(v('apple', token(appleClaims)), /nonce/);
  await assert.rejects(v('apple', token(google), 'N'), /issuer/);
  await assert.rejects(verifier({ audiences: {} })('google', token(google)), /provider off/);
  await assert.rejects(v('test', 'x'), /provider off/);
});

test('Apple revoke uses a signed client secret', async () => {
  const ec = crypto.generateKeyPairSync('ec', { namedCurve: 'P-256' });
  const calls = [];
  const a = createApple({ teamId: 'TEAM', keyId: 'KEY', privateKey: ec.privateKey.export({ type: 'pkcs8', format: 'pem' }),
    fetchFn: async (u, o) => { calls.push([u, Object.fromEntries(o.body)]); return { ok: true, json: async () => ({ refresh_token: 'R' }) }; } });
  assert.strictEqual(await a.exchange('CODE', 'com.battah.game'), 'R');
  await a.revoke('R', 'com.battah.game');
  assert.deepStrictEqual(calls.map((c) => c[0]), ['https://appleid.apple.com/auth/token', 'https://appleid.apple.com/auth/revoke']);
  const [h, c, s] = calls[1][1].client_secret.split('.');
  assert.ok(crypto.verify('sha256', Buffer.from(`${h}.${c}`), { key: ec.publicKey, dsaEncoding: 'ieee-p1363' }, Buffer.from(s, 'base64url')));
  assert.strictEqual(JSON.parse(Buffer.from(c, 'base64url')).iss, 'TEAM');
  assert.strictEqual(createApple({}), null);
});

// ---------- الحفظ ----------
const clock = (t = Date.UTC(2026, 10, 24)) => { const f = () => f.t; f.t = t; return f; };
const make = (o = {}) => createAccounts({ cleanName: (n) => String(n || 'لاعب').slice(0, 10), chars: ['aslam'], log: () => {}, ...o });
const saveOf = (o = {}) => ({ name: 'مهند', char: 'aslam', ghawazi: 1000, owned: [], onlineStats: { matches: 10, wins: 4, rounds: 120 }, stats: {}, daily: {}, weekly: {}, friendCode: 'ABC234', friends: [], blocked: [], ...o });

test('prices match the app', () => {
  const dart = fs.readFileSync(path.join(__dirname, '../../app/lib/wallet.dart'), 'utf8');
  const read = (name, kind) => Object.fromEntries([...dart.match(new RegExp(`const (?:Map<String, int> )?${name} = \\{([^}]*)\\}`))[1].matchAll(/'(\w+)': (\d+)/g)].map((m) => [`${kind}:${m[1]}`, Number(m[2])]));
  assert.deepStrictEqual({ ...read('lockedChars', 'char'), ...read('_voicelessCharPrices', 'char'), ...read('_tablePrices', 'table'), ...read('_bgPrices', 'bg') }, PRICES);
});

test('a save is cleaned, and a stale device cannot overwrite a newer one', () => {
  const acc = make(), { account: a } = acc.login('google', 'x');
  const r = acc.put(a, { ...saveOf(), evil: 'x', owned: ['char:khalfan', 'char:nope', '__proto__'], stats: { matches: 3, hack: 9, wins: 'x' }, friends: [{ code: 'bad' }, { code: 'QWE234', name: 'خالد' }], ghawazi: -5 }, 0);
  assert.strictEqual(r.rev, 1);
  assert.deepStrictEqual(r.save.owned, ['char:khalfan']);
  assert.deepStrictEqual(r.save.stats, { matches: 3 });
  assert.strictEqual(r.save.friends.length, 1);
  assert.strictEqual(r.save.ghawazi, 0);
  assert.ok(!('evil' in r.save));
  assert.strictEqual(acc.put(a, saveOf({ ghawazi: 999 }), 0).error, 'conflict');
  assert.strictEqual(a.save.ghawazi, 0);
  assert.strictEqual(acc.put(a, null, 1).error, 'bad');
});

test('impossible gains are trimmed, honest play is not', () => {
  const now = clock(), acc = make({ now }), { account: a } = acc.login('google', 'x');
  // ضيف قديم: هدايا 60 يوم
  assert.strictEqual(acc.put(a, saveOf({ ghawazi: 28000 }), 0).adjusted, false);
  // يزوّد رصيده
  now.t += 60e3;
  let r = acc.put(a, saveOf({ ghawazi: 9e8 }), 1);
  assert.ok(r.adjusted);
  assert.ok(r.save.ghawazi <= 28000 + 3000);
  // ويعيدها على طول: الجردل فاضي
  const before = r.save.ghawazi;
  r = acc.put(a, saveOf({ ghawazi: 9e8 }), 2);
  assert.ok(r.save.ghawazi <= before + 1);
  // غرض بدون ما يدفع
  r = acc.put(a, saveOf({ ghawazi: before, owned: ['char:khalfan'] }), 3);
  assert.ok(worth(r.save) <= before + 1, `${worth(r.save)}`);
  // شراء عادي: الرصيد ينقص والغرض يجي
  now.t += 3600e3;
  const cur = a.save.ghawazi;
  if (!a.save.owned.includes('bg:sand')) {
    r = acc.put(a, saveOf({ ghawazi: cur - 300, owned: [...a.save.owned, 'bg:sand'] }), 4);
    assert.strictEqual(r.adjusted, false);
    assert.ok(r.save.owned.includes('bg:sand'));
  }
  // يوم لعب كامل: مباراة كل 8 دقايق يفوز بها كلها وتحدياته
  let g = a.save.ghawazi, m = 10;
  for (let i = 0; i < 90; i++) {
    now.t += 8 * 60e3;
    g += 280;
    m += 1;
    if (i === 5) g += 400; // تحديات اليوم
    if (i === 20) g += 2400; // تحديات الأسبوع
    r = acc.put(a, saveOf({ ghawazi: g, owned: a.save.owned, onlineStats: { matches: m, wins: 4 + (m - 10), rounds: m * 12 } }), a.rev);
    assert.strictEqual(r.adjusted, false, `match ${i}`);
  }
  // خبرة مستحيلة
  now.t += 60e3;
  r = acc.put(a, saveOf({ ghawazi: g, owned: a.save.owned, onlineStats: { matches: 99999, wins: 99999, bawanMade: 99999 }, daily: { wins: 99999 } }), a.rev);
  assert.ok(r.adjusted);
  assert.ok(r.save.onlineStats.matches < m + 41);
  assert.ok(r.save.onlineStats.wins <= r.save.onlineStats.matches);
  assert.ok(r.save.onlineStats.bawanMade < 200);
  assert.ok(r.save.daily.wins <= r.save.onlineStats.wins);
});

test('buying with the real balance is never trimmed, even right after another save', () => {
  const now = clock(), acc = make({ now }), { account: a } = acc.login('google', 'x');
  acc.put(a, saveOf({ ghawazi: 5000 }), 0);
  const r = acc.put(a, saveOf({ ghawazi: 2000, owned: ['char:khalfan'] }), 1);
  assert.strictEqual(r.adjusted, false);
  assert.deepStrictEqual([r.save.ghawazi, r.save.owned], [2000, ['char:khalfan']]);
});

test('accounts survive a restart; a broken file is kept aside and the last backup is used', () => {
  const dir = tmp(), file = path.join(dir, 'accounts.json'), now = clock();
  let acc = make({ file, now });
  const { account: a } = acc.login('apple', 'z');
  const session = acc.openSession(a);
  acc.put(a, saveOf(), 0);
  acc.flush();
  acc.backup();
  acc = make({ file, now });
  assert.strictEqual(acc.resume(session).save.name, 'مهند');
  assert.ok(!fs.readFileSync(file, 'utf8').includes(session), 'الجلسة ما تنحفظ مثل ما هي');
  fs.writeFileSync(file, '{broken');
  acc = make({ file, now });
  assert.strictEqual(acc.resume(session).save.name, 'مهند');
  assert.ok(fs.readdirSync(dir).some((f) => f.includes('.corrupt-')));
  for (let i = 0; i < 12; i++) { now.t += 86400e3; acc.flush(); acc.backup(); }
  assert.strictEqual(fs.readdirSync(path.join(dir, 'backups')).length, 7);
});

test('deletion: stops at once, can be undone, then everything goes after 14 days', async () => {
  const now = clock(), purged = [], revoked = [];
  const acc = make({ now, onPurge: (a) => purged.push(a.save.friendCode), apple: { revoke: async (t) => { revoked.push(t); } } });
  const { account: a } = acc.login('apple', 'z');
  const session = acc.openSession(a);
  acc.put(a, saveOf(), 0);
  a.appleRefresh = 'R';
  assert.strictEqual(acc.requestDelete(a), now.t + DELETE_AFTER);
  assert.strictEqual(acc.resume(session), null);
  assert.strictEqual(acc.put(a, saveOf(), 1).error, 'deleting');
  now.t += 13 * 86400e3;
  await acc.purge();
  assert.strictEqual(acc.login('apple', 'z').account, a); // يقدر يتراجع
  acc.cancelDelete(a);
  now.t += 30 * 86400e3;
  await acc.purge();
  assert.strictEqual(acc.size, 1);
  acc.requestDelete(a);
  now.t += DELETE_AFTER + 1;
  // سجل دخول بعد المدة وقبل ما يمر التنظيف: حساب جديد، مو القديم
  const again = acc.login('apple', 'z');
  assert.ok(again.created);
  assert.notStrictEqual(again.account, a);
  await acc.purge();
  assert.deepStrictEqual([purged, revoked], [['ABC234'], ['R']]);
  assert.strictEqual(acc.size, 1);
  assert.strictEqual(acc.login('apple', 'z').account, again.account, 'الجديد باقي');
});

test('if Apple refuses the revoke, the data is already gone and we keep trying for 7 days', async () => {
  const now = clock();
  let tries = 0;
  const acc = make({ now, apple: { revoke: async () => { tries++; throw new Error('down'); } } });
  const { account: a } = acc.login('apple', 'z');
  acc.put(a, saveOf(), 0);
  a.appleRefresh = 'R';
  acc.requestDelete(a);
  now.t += DELETE_AFTER + 1;
  await acc.purge();
  assert.strictEqual(a.save, null);
  assert.strictEqual(acc.size, 1);
  now.t += 8 * 86400e3;
  await acc.purge();
  assert.strictEqual(acc.size, 0);
  assert.strictEqual(tries, 2);
});

test('only the last 5 devices stay signed in', () => {
  const now = clock(), acc = make({ now }), { account: a } = acc.login('google', 'x');
  const s = [];
  for (let i = 0; i < 7; i++) { now.t += 1000; s.push(acc.openSession(a)); }
  assert.deepStrictEqual(s.map((x) => !!acc.resume(x)), [false, false, true, true, true, true, true]);
});

test('leaderboard: impossible experience is capped and a deleted player disappears', () => {
  const b = createBoard({});
  b.update('AAAAAA', { name: 'غشاش', xpDay: 9e9, xpWeek: 9e9 });
  b.refresh();
  assert.strictEqual(b.view('AAAAAA').day[0].value, 10000);
  b.remove('AAAAAA');
  assert.strictEqual(b.view('AAAAAA').day.length, 0);
});

// ---------- على الاتصال ----------
const ready = () => new Promise((r) => (server.listening ? r() : server.once('listening', r)));
const until = (fn, ms = 4000) => new Promise((resolve, reject) => {
  const t0 = Date.now();
  const poll = setInterval(() => {
    const v = fn();
    if (v) { clearInterval(poll); resolve(v); } else if (Date.now() - t0 > ms) { clearInterval(poll); reject(new Error('timeout')); }
  }, 10);
});
async function device() {
  await ready();
  const ws = new WebSocket(`ws://localhost:${server.address().port}`);
  ws.msgs = [];
  ws.on('message', (r) => ws.msgs.push(JSON.parse(r)));
  ws.ask = async (m, t) => {
    const n = ws.msgs.length;
    ws.send(JSON.stringify(m));
    return until(() => ws.msgs.slice(n).find((x) => x.t === t));
  };
  await new Promise((r) => ws.on('open', r));
  return ws;
}

test('sign in, save, come back on another device, one device at a time', async () => {
  const a = await device();
  assert.deepStrictEqual((await a.ask({ t: 'hello' }, 'hello')).login, { google: false, apple: false, test: true });
  const first = await a.ask({ t: 'login', provider: 'test', idToken: 'ali' }, 'account');
  assert.ok(first.ok && first.created && first.save === null && first.session.length > 30);
  const saved = await a.ask({ t: 'accountSave', rev: 0, save: saveOf({ ghawazi: 1200 }) }, 'accountSaved');
  assert.strictEqual(saved.rev, 1);
  // جهاز ثاني بنفس الوقت: ينمنع
  const b = await device();
  assert.strictEqual((await b.ask({ t: 'login', provider: 'test', idToken: 'ali' }, 'account')).error, 'busy');
  assert.strictEqual((await b.ask({ t: 'accountSave', rev: 1, save: saveOf() }, 'account')).error, 'session');
  // نفس الجهاز رجع واتصاله القديم للحين معلق: يدخل
  const a2 = await device();
  assert.ok((await a2.ask({ t: 'resume', session: first.session }, 'account')).ok);
  assert.strictEqual((await a.ask({ t: 'accountSave', rev: 1, save: saveOf({ ghawazi: 5 }) }, 'account')).error, 'session');
  // الأول طلع: الثاني يدخل وياخذ تقدمه
  a2.close();
  await until(() => a2.readyState === a2.CLOSED);
  await new Promise((r) => setTimeout(r, 50));
  const second = await b.ask({ t: 'login', provider: 'test', idToken: 'ali' }, 'account');
  assert.ok(second.ok && !second.created);
  assert.strictEqual(second.save.ghawazi, 1200);
  a.close(); b.close();
});

test('a phone that died without closing frees the account', async () => {
  const a = await device();
  const s = await a.ask({ t: 'login', provider: 'test', idToken: 'dead' }, 'account');
  assert.ok(s.ok);
  a.pong = () => {};
  const b = await device();
  assert.strictEqual((await b.ask({ t: 'login', provider: 'test', idToken: 'dead' }, 'account')).error, 'busy');
  await new Promise((r) => setTimeout(r, 600));
  assert.ok((await b.ask({ t: 'login', provider: 'test', idToken: 'dead' }, 'account')).ok);
  a.terminate(); b.close();
});

test('logout ends the session; deleting needs confirmation, and can be undone by signing in', async () => {
  const a = await device();
  let s = await a.ask({ t: 'login', provider: 'test', idToken: 'omar' }, 'account');
  await a.ask({ t: 'accountSave', rev: 0, save: saveOf() }, 'accountSaved');
  await a.ask({ t: 'logout' }, 'loggedOut');
  assert.strictEqual((await a.ask({ t: 'resume', session: s.session }, 'account')).error, 'session');
  s = await a.ask({ t: 'login', provider: 'test', idToken: 'omar' }, 'account');
  a.send(JSON.stringify({ t: 'deleteAccount' })); // بدون تأكيد: ما يصير شي
  assert.strictEqual((await a.ask({ t: 'accountSave', rev: s.rev, save: saveOf() }, 'accountSaved')).rev, 2);
  const del = await a.ask({ t: 'deleteAccount', confirm: true }, 'accountDeleting');
  assert.ok(del.at > Date.now() + 13.9 * 86400e3);
  s = await a.ask({ t: 'login', provider: 'test', idToken: 'omar' }, 'account');
  assert.ok(s.deleteAt);
  assert.strictEqual((await a.ask({ t: 'accountSave', rev: s.rev, save: saveOf() }, 'accountSaved')).error, 'deleting');
  const back = await a.ask({ t: 'cancelDelete' }, 'account');
  assert.strictEqual(back.deleteAt, null);
  assert.strictEqual(back.save.name, 'مهند');
  a.close();
});

test('wrong sign-ins are refused', async () => {
  const a = await device();
  for (const m of [{ provider: 'google', idToken: 'x.y.z' }, { provider: 'apple', idToken: 'x.y.z' }, { provider: 'test', idToken: '../x' }, { provider: '__proto__', idToken: 'x' }, {}]) {
    assert.strictEqual((await a.ask({ t: 'login', ...m }, 'account')).error, 'failed');
  }
  assert.strictEqual((await a.ask({ t: 'cancelDelete' }, 'account')).error, 'session');
  assert.strictEqual((await a.ask({ t: 'resume', session: 'guess' }, 'account')).error, 'session');
  for (let i = 0; i < 6; i++) await a.ask({ t: 'login', provider: 'google', idToken: 'x' }, 'account');
  assert.strictEqual((await a.ask({ t: 'login', provider: 'test', idToken: 'late' }, 'account')).error, 'failed', 'محاولات كثيرة');
  a.close();
});

test('the Google id in app/client-ids.json turns Google sign-in on, and only that audience', () => {
  const want = JSON.parse(fs.readFileSync(path.join(__dirname, '../../app/client-ids.json'), 'utf8')).GOOGLE_SERVER_CLIENT_ID;
  assert.match(want, /^\d+-\w+\.apps\.googleusercontent\.com$/);
  const env = { ...process.env, DATA_DIR: tmp() };
  delete env.GOOGLE_CLIENT_IDS;
  const out = require('child_process').execFileSync(process.execPath, ['-e', "process.env.PORT='0';const s=require('./src/server');const W=require('ws');s.server.once('listening',()=>{const w=new W('ws://localhost:'+s.server.address().port);w.on('open',()=>w.send(JSON.stringify({t:'hello'})));w.on('message',m=>{console.log(String(m));process.exit(0);});});"],
    { cwd: path.join(__dirname, '..'), env, stdio: ['ignore', 'pipe', 'ignore'] }).toString();
  assert.match(out, /"login":\{"google":true,"apple":false,"test":false\}/);
});

test('delete page, Apple return page, and test login is off when real sign-in is set', async () => {
  const base = `http://localhost:${server.address().port}`;
  assert.match(await (await fetch(`${base}/delete-account`)).text(), /14 يوم/);
  assert.strictEqual(await (await fetch(`${base}/app-ads.txt`)).text(), 'google.com, pub-7495343035037988, DIRECT, f08c47fec0942fa0\n');
  const r = await fetch(`${base}/apple-callback`, { method: 'POST', redirect: 'manual', body: 'code=abc&state=a%23Intent%3Bpackage%3Devil%3Bend' });
  assert.strictEqual(r.status, 307);
  const loc = r.headers.get('location');
  assert.ok(loc.startsWith('intent://callback?code=abc&state=a%23Intent%3Bpackage%3Devil%3Bend#Intent;package=com.battah.game;'), loc);
  const out = require('child_process').execFileSync(process.execPath, ['-e', "process.env.PORT='0';const s=require('./src/server');const W=require('ws');s.server.once('listening',()=>{const w=new W('ws://localhost:'+s.server.address().port);w.on('open',()=>{w.send(JSON.stringify({t:'hello'}));w.send(JSON.stringify({t:'login',provider:'test',idToken:'x'}));});w.on('message',m=>{console.log(String(m));if(String(m).includes('account'))process.exit(0);});});"],
    { cwd: path.join(__dirname, '..'), env: { ...process.env, TEST_LOGIN: '1', GOOGLE_CLIENT_IDS: 'real-id', DATA_DIR: tmp() }, stdio: ['ignore', 'pipe', 'ignore'] }).toString();
  assert.match(out, /"test":false/);
  assert.match(out, /"error":"failed"/);
  assert.ok(accounts.size >= 3);
  server.close();
});
