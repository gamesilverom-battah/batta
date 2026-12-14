'use strict';
// الشراء بالدولار: السيرفر يتأكد من Google Play (بـ Google وهمي هنا)، والاستهلاكي ما ينحسب مرتين، والمشتريات بالحساب ما تنقص
const test = require('node:test');
const assert = require('node:assert');
const crypto = require('crypto');
const fs = require('fs'), os = require('os'), path = require('path');
const { createPlay } = require('../src/play');
const { createAccounts } = require('../src/accounts');

const dir = () => fs.mkdtempSync(path.join(os.tmpdir(), 'batta-play-'));

function fakeGoogle(purchases) {
  const calls = [];
  const fetchFn = async (url, opts = {}) => {
    calls.push({ url, opts });
    if (url.includes('oauth2')) {
      // الـ JWT لازم يكون موقّع بمفتاح حساب الخدمة
      const assertion = new URLSearchParams(String(opts.body)).get('assertion');
      const [h, b, s] = assertion.split('.');
      assert.ok(crypto.createVerify('RSA-SHA256').update(`${h}.${b}`).verify(fakeGoogle.pub, Buffer.from(s, 'base64url')));
      return { ok: true, json: async () => ({ access_token: 'T', expires_in: 3600 }) };
    }
    assert.strictEqual(opts.headers.authorization, 'Bearer T');
    if (url.endsWith(':acknowledge')) return { ok: true, json: async () => ({}) };
    const token = decodeURIComponent(url.split('/tokens/')[1]);
    const p = purchases[token];
    return p ? { ok: true, status: 200, json: async () => p } : { ok: false, status: 404, json: async () => ({}) };
  };
  return { fetchFn, calls };
}

function setup(purchases) {
  const { publicKey, privateKey } = crypto.generateKeyPairSync('rsa', { modulusLength: 2048 });
  fakeGoogle.pub = publicKey;
  const d = dir();
  const keyFile = path.join(d, 'key.json');
  fs.writeFileSync(keyFile, JSON.stringify({ client_email: 'x@y.iam.gserviceaccount.com', private_key: privateKey.export({ type: 'pkcs8', format: 'pem' }), token_uri: 'https://oauth2.googleapis.com/token' }));
  const g = fakeGoogle(purchases);
  const file = path.join(d, 'purchases.json');
  return { play: createPlay({ keyFile, file, fetchFn: g.fetchFn, log: () => {} }), g, keyFile, file };
}

test('a real purchase is granted and acknowledged; fake or unknown ones are refused', async () => {
  const { play, g } = setup({ tok_blue_1234: { purchaseState: 0, acknowledgementState: 0, orderId: 'GPA.1' } });
  assert.deepStrictEqual(await play.verify('table_blue', 'tok_blue_1234', null), { ok: true, grant: 'table:blue' });
  await new Promise((r) => setImmediate(r));
  assert.ok(g.calls.some((c) => c.url.endsWith(':acknowledge')));
  assert.deepStrictEqual(await play.verify('table_blue', 'tok_fake_9999', null), { ok: false, error: 'invalid' });
  assert.deepStrictEqual(await play.verify('coins_1000', 'tok_blue_1234', null), { ok: false, error: 'product' });
});

test('pending and cancelled purchases give nothing', async () => {
  const { play } = setup({ tok_pending_1: { purchaseState: 2 }, tok_cancel_11: { purchaseState: 1 } });
  assert.strictEqual((await play.verify('bg_wood', 'tok_pending_1', null)).error, 'pending');
  assert.strictEqual((await play.verify('bg_wood', 'tok_cancel_11', null)).error, 'invalid');
});

test('a name change is used once; a colour can be restored but not moved to another account', async () => {
  const { play, keyFile, file, g } = setup({ tok_name_0001: { purchaseState: 0, acknowledgementState: 1 }, tok_sand_0001: { purchaseState: 0, acknowledgementState: 1 } });
  assert.strictEqual((await play.verify('name_change', 'tok_name_0001', 'acc1')).ok, true);
  assert.strictEqual((await play.verify('name_change', 'tok_name_0001', 'acc1')).error, 'used');
  assert.strictEqual((await play.verify('bg_sand', 'tok_sand_0001', null)).ok, true); // ضيف
  assert.strictEqual((await play.verify('bg_sand', 'tok_sand_0001', 'acc1')).ok, true); // سجّل دخول بعدين
  assert.strictEqual((await play.verify('bg_sand', 'tok_sand_0001', 'acc2')).error, 'used'); // صار لحساب acc1: ما ينتقل لحساب ثاني
  // بعد إعادة تشغيل السيرفر: التوكنات المستخدمة محفوظة
  const again = createPlay({ keyFile, file, fetchFn: g.fetchFn, log: () => {} });
  assert.strictEqual((await again.verify('name_change', 'tok_name_0001', 'acc1')).error, 'used');
});

test('no service account: purchases are off', async () => {
  const play = createPlay({ keyFile: undefined, log: () => {} });
  assert.strictEqual(play.enabled, false);
  assert.strictEqual((await play.verify('table_blue', 'tok_blue_1234', null)).error, 'off');
});

test('paid items stay in the account and do not count against the ghawazi limits', () => {
  const accounts = createAccounts({ file: null, chars: ['musabbah'] });
  const { account: a } = accounts.login('test', 'p1');
  const base = { name: 'لاعب', ghawazi: 1000, owned: [], onlineStats: {} };
  assert.strictEqual(accounts.put(a, base, 0).rev, 1);
  accounts.grant(a, 'table:black');
  accounts.grant(a, 'nope');
  assert.deepStrictEqual(a.paid, ['table:black']);
  // الجوال يحفظ بدون الغرض (نسخة قديمة): يرجع له
  let r = accounts.put(a, { ...base }, 1);
  assert.deepStrictEqual(r.save.owned, ['table:black']);
  assert.strictEqual(r.save.ghawazi, 1000);
  assert.strictEqual(r.adjusted, false);
  // مع الأغراض المدفوعة الرصيد ما ينقص
  r = accounts.put(a, { ...base, owned: ['table:black'] }, 2);
  assert.strictEqual(r.save.ghawazi, 1000);
  assert.strictEqual(r.adjusted, false);
});
