'use strict';
// التحديث الإجباري للأونلاين. أقل نسخة مسموحة لكل جهاز:
// كلها مقفولة لين ينزل التطبيق بالمتاجر، وتتفعّل من server/min-version.json (بدون إعادة تشغيل):
// - الموقع: web.min = "auto" يعني نفس نسخة الموقع اللي على السيرفر (يكفي يحدّث الصفحة)
// - أندرويد وآيفون: وتتغير بس بعد ما تنزل النسخة بالمتجر فعلاً
//   (لو زدناها قبل، ينقفل الأونلاين على الكل لين المتجر يوافق). فاضية = ما فيه إجبار
const fs = require('fs');
const path = require('path');

const DEFAULT_FILE = path.join(__dirname, '..', 'min-version.json');

function compare(a, b) {
  const p = (v) => String(v || '0').split('.').map((n) => parseInt(n, 10) || 0);
  const x = p(a), y = p(b);
  for (let i = 0; i < 3; i++) if ((x[i] || 0) !== (y[i] || 0)) return (x[i] || 0) - (y[i] || 0);
  return 0;
}

function createVersions({ file = process.env.MIN_VERSION_FILE || DEFAULT_FILE, webDir = process.env.STATIC_DIR } = {}) {
  const read = (f) => { try { return JSON.parse(fs.readFileSync(f, 'utf8')); } catch { return {}; } };
  let cache = null, at = 0;
  // نقرأ الملفات كل 10 ثواني بالكثير، فتغييرها ما يحتاج إعادة تشغيل
  function mins() {
    if (!cache || Date.now() - at > 10000) {
      cache = read(file);
      if (cache.web?.min === 'auto') cache.web = { min: (webDir && read(path.join(webDir, 'version.json')).version) || '' };
      at = Date.now();
    }
    return cache;
  }

  /// null إذا نسخته مسموحة، وإلا { os, min, url }
  function outdated({ v, os } = {}) {
    const m = mins();
    const ver = typeof v === 'string' && /^\d+\.\d+\.\d+$/.test(v) ? v : null;
    const known = ['web', 'android', 'ios'].includes(os);
    // نسخة قديمة (لين 1.0.24) ما ترسل رقمها: تنمنع أول ما يصير فيه إجبار لأي تطبيق
    const rule = known ? m[os] : [m.android, m.ios].find((r) => r?.min);
    if (!rule?.min || (ver && known && compare(ver, rule.min) >= 0)) return null;
    return { os: known ? os : null, min: rule.min, url: rule.url || '' };
  }
  return { outdated };
}

module.exports = { createVersions, compare };
