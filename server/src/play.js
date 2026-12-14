'use strict';
// الشراء بالدولار من Google Play: السيرفر يتأكد من Google نفسها إن الشراء حقيقي قبل ما يعطي الغرض.
// يحتاج حساب خدمة (service account) من Google Cloud مربوط بـ Play Console بصلاحية «عرض البيانات المالية والطلبات».
// ملف مفتاحه على السيرفر بس (برا المشروع)، ومكانه بـ PLAY_SERVICE_ACCOUNT.
const crypto = require('crypto');
const fs = require('fs');
const path = require('path');

const PACKAGE = 'com.battah.game';
const SCOPE = 'https://www.googleapis.com/auth/androidpublisher';

// المنتجات بـ Play Console (نفس الأسماء بالضبط) → وش تعطي. الاسم: استهلاكي (ينشرى أكثر من مرة)
const PRODUCTS = {
  table_blue: 'table:blue', table_maroon: 'table:maroon', table_black: 'table:black',
  bg_sand: 'bg:sand', bg_navy: 'bg:navy', bg_wood: 'bg:wood',
  name_change: 'name',
};
const CONSUMABLE = new Set(['name_change']);

const b64 = (x) => Buffer.from(typeof x === 'string' ? x : JSON.stringify(x)).toString('base64url');

/// توكن دخول لـ Google API من مفتاح حساب الخدمة (JWT موقّع، صالح ساعة)
function tokenSource(key, { fetchFn = fetch, now = () => Date.now() } = {}) {
  let cached = null;
  return async () => {
    if (cached && cached.until > now() + 60e3) return cached.token;
    const t = Math.floor(now() / 1000);
    const head = b64({ alg: 'RS256', typ: 'JWT' });
    const body = b64({ iss: key.client_email, scope: SCOPE, aud: key.token_uri || 'https://oauth2.googleapis.com/token', iat: t, exp: t + 3600 });
    const sig = crypto.createSign('RSA-SHA256').update(`${head}.${body}`).sign(key.private_key).toString('base64url');
    const r = await fetchFn(key.token_uri || 'https://oauth2.googleapis.com/token', {
      method: 'POST',
      headers: { 'content-type': 'application/x-www-form-urlencoded' },
      body: new URLSearchParams({ grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer', assertion: `${head}.${body}.${sig}` }),
    });
    if (!r.ok) throw new Error(`google token ${r.status}`);
    const j = await r.json();
    cached = { token: j.access_token, until: now() + (j.expires_in ?? 3600) * 1000 };
    return cached.token;
  };
}

/// purchases: ملف التوكنات اللي انستخدمت (عشان شراء استهلاكي ما ينحسب مرتين، وشراء واحد ما ينتقل لحسابات كثيرة)
function createPlay({ keyFile = process.env.PLAY_SERVICE_ACCOUNT, file, fetchFn = fetch, now = () => Date.now(), log = console.error } = {}) {
  let key = null;
  try {
    if (keyFile) key = JSON.parse(fs.readFileSync(keyFile, 'utf8'));
  } catch (e) { log('play key unreadable', e.message); }
  const token = key && tokenSource(key, { fetchFn, now });
  let used = {};
  try { if (file && fs.existsSync(file)) used = JSON.parse(fs.readFileSync(file, 'utf8')); } catch (e) { log('purchases file unreadable', e.message); }
  const persist = () => {
    if (!file) return;
    fs.mkdirSync(path.dirname(file), { recursive: true });
    fs.writeFileSync(`${file}.tmp`, JSON.stringify(used), { mode: 0o600 });
    fs.renameSync(`${file}.tmp`, file);
  };
  const hash = (t) => crypto.createHash('sha256').update(t).digest('hex');

  /// يتأكد من شراء. owner: الحساب (أو null للضيف). يرجّع { ok, grant } أو { ok:false, error }
  async function verify(product, purchaseToken, owner) {
    if (!Object.hasOwn(PRODUCTS, product)) return { ok: false, error: 'product' };
    if (typeof purchaseToken !== 'string' || purchaseToken.length < 10 || purchaseToken.length > 4096) return { ok: false, error: 'bad' };
    if (!token) return { ok: false, error: 'off' };
    const h = hash(purchaseToken);
    const prev = used[h];
    if (prev && (CONSUMABLE.has(product) || (prev.owner && owner && prev.owner !== owner))) return { ok: false, error: 'used' };
    const base = `https://androidpublisher.googleapis.com/androidpublisher/v3/applications/${PACKAGE}/purchases/products/${encodeURIComponent(product)}/tokens/${encodeURIComponent(purchaseToken)}`;
    const auth = { authorization: `Bearer ${await token()}` };
    const r = await fetchFn(base, { headers: auth });
    if (r.status === 404 || r.status === 400 || r.status === 410) return { ok: false, error: 'invalid' };
    if (!r.ok) throw new Error(`play verify ${r.status}`);
    const p = await r.json();
    // 0 = مدفوع (1 ملغي، 2 معلّق)
    if (p.purchaseState !== 0) return { ok: false, error: p.purchaseState === 2 ? 'pending' : 'invalid' };
    if (CONSUMABLE.has(product) && p.consumptionState === 1 && !prev) return { ok: false, error: 'used' };
    used[h] = { product, owner: prev?.owner ?? owner ?? null, at: prev?.at ?? now(), order: p.orderId };
    persist();
    // نأكد الشراء عند Google (وإلا يرجع الفلوس بعد 3 أيام). التطبيق بعد يأكده، فلو فشل هنا ما يضر
    if (p.acknowledgementState !== 1) {
      fetchFn(`${base}:acknowledge`, { method: 'POST', headers: { ...auth, 'content-type': 'application/json' }, body: '{}' })
        .catch((e) => log('play acknowledge failed', e.message));
    }
    return { ok: true, grant: PRODUCTS[product] };
  }

  return { verify, get enabled() { return !!token; } };
}

module.exports = { createPlay, tokenSource, PRODUCTS, CONSUMABLE };
