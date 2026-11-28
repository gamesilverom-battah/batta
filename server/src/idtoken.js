'use strict';
// التحقق من تسجيل الدخول: Google و Apple يعطون التطبيق «توكن هوية» موقّع، والسيرفر يتأكد من التوقيع بمفاتيحهم العامة.
const crypto = require('crypto');

const PROVIDERS = {
  google: { jwks: 'https://www.googleapis.com/oauth2/v3/certs', iss: ['https://accounts.google.com', 'accounts.google.com'] },
  apple: { jwks: 'https://appleid.apple.com/auth/keys', iss: ['https://appleid.apple.com'] },
};
const MAX_AGE = 10 * 60; // التوكن لازم يكون طازج (10 دقايق)
const sha256 = (s) => crypto.createHash('sha256').update(s).digest('hex');
const b64 = (s) => Buffer.from(s, 'base64url');

function createVerifier({ audiences, fetchJson = async (u) => (await fetch(u, { signal: AbortSignal.timeout(8000) })).json(), now = () => Date.now() } = {}) {
  const cache = {}; // provider -> {keys, at}
  const used = new Map(); // التوكن ينفع مرة وحدة بس: hash -> متى ينتهي

  async function keyFor(provider, kid) {
    const c = cache[provider];
    const find = () => cache[provider]?.keys.find((k) => k.kid === kid);
    // مفتاح ما نعرفه: نجيب القائمة من جديد (بالكثير مرة بالدقيقة)
    if (!c || now() - c.at > 3600e3 || (!find() && now() - c.at > 60e3)) {
      const { keys } = await fetchJson(PROVIDERS[provider].jwks);
      if (!Array.isArray(keys)) throw new Error('bad jwks');
      cache[provider] = { keys, at: now() };
    }
    return find();
  }

  /// يرجّع { sub, aud } أو يرمي خطأ. nonce: اللي أرسله السيرفر لهذا الاتصال (إجباري مع Apple)
  return async function verify(provider, token, nonce) {
    const p = PROVIDERS[provider], auds = audiences?.[provider] ?? [];
    if (!p || !auds.length) throw new Error('provider off');
    const parts = String(token || '').split('.');
    if (parts.length !== 3) throw new Error('malformed');
    const header = JSON.parse(b64(parts[0])), claims = JSON.parse(b64(parts[1]));
    if (header.alg !== 'RS256') throw new Error('bad alg');
    const jwk = await keyFor(provider, header.kid);
    if (!jwk || jwk.kty !== 'RSA') throw new Error('unknown key');
    const key = crypto.createPublicKey({ key: jwk, format: 'jwk' });
    if (!crypto.verify('RSA-SHA256', Buffer.from(`${parts[0]}.${parts[1]}`), key, b64(parts[2]))) throw new Error('bad signature');
    const t = now() / 1000;
    if (!p.iss.includes(claims.iss)) throw new Error('bad issuer');
    if (typeof claims.aud !== 'string' || !auds.includes(claims.aud)) throw new Error('bad audience');
    if (!(claims.exp > t) || !(claims.iat <= t + 60) || t - claims.iat > MAX_AGE) throw new Error('expired');
    if (provider === 'apple' && (!nonce || claims.nonce !== sha256(nonce))) throw new Error('bad nonce');
    if (typeof claims.sub !== 'string' || !claims.sub || claims.sub.length > 255) throw new Error('no subject');
    for (const [h, exp] of used) if (exp < t) used.delete(h);
    const h = sha256(`${parts[0]}.${parts[1]}`);
    if (used.has(h)) throw new Error('already used');
    used.set(h, claims.exp);
    return { sub: claims.sub, aud: claims.aud };
  };
}

/// إلغاء ربط Apple لما ينحذف الحساب (شرط أبل): نبدّل كود الدخول بتوكن تحديث، وعند الحذف نلغيه
function createApple({ teamId, keyId, privateKey, fetchFn = fetch, now = () => Date.now() } = {}) {
  if (!teamId || !keyId || !privateKey) return null;
  function secret(clientId) {
    const t = Math.floor(now() / 1000);
    const enc = (o) => Buffer.from(JSON.stringify(o)).toString('base64url');
    const data = `${enc({ alg: 'ES256', kid: keyId })}.${enc({ iss: teamId, iat: t, exp: t + 300, aud: 'https://appleid.apple.com', sub: clientId })}`;
    return `${data}.${crypto.sign('sha256', Buffer.from(data), { key: privateKey, dsaEncoding: 'ieee-p1363' }).toString('base64url')}`;
  }
  const post = (path, body) => fetchFn(`https://appleid.apple.com/auth/${path}`, {
    method: 'POST', headers: { 'content-type': 'application/x-www-form-urlencoded' }, body: new URLSearchParams(body), signal: AbortSignal.timeout(8000),
  });
  return {
    async exchange(code, clientId, redirectUri) {
      const r = await post('token', { client_id: clientId, client_secret: secret(clientId), code, grant_type: 'authorization_code', ...(redirectUri ? { redirect_uri: redirectUri } : {}) });
      const j = await r.json();
      if (!r.ok || !j.refresh_token) throw new Error(`apple token: ${j.error || r.status}`);
      return j.refresh_token;
    },
    async revoke(refreshToken, clientId) {
      const r = await post('revoke', { client_id: clientId, client_secret: secret(clientId), token: refreshToken, token_type_hint: 'refresh_token' });
      if (!r.ok) throw new Error(`apple revoke: ${r.status}`);
    },
  };
}

module.exports = { createVerifier, createApple, sha256 };
