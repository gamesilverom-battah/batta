'use strict';
// فلتر الأسماء: الاسم اللي فيه كلمة مسيئة ما ينقبل (نفس القائمة بالتطبيق: app/lib/bad_names.dart، وفيه اختبار يتأكد إنهم نفس الشي).
// WORDS: لازم تكون كلمة كاملة (عشان ما تمنع أسماء عادية فيها نفس الحروف)، وPARTS: بأي مكان بالاسم
const WORDS = ['كس', 'طيز', 'زب', 'خرا', 'خره', 'نيك', 'نيج', 'لوطي', 'عرص', 'شاذ', 'ass', 'cum', 'fag', 'sex', 'dick', 'cock', 'hoe', 'rape', 'nazi', 'anal', 'tit', 'tits', 'zeb'];
const PARTS = ['شرموط', 'قحبه', 'قحاب', 'كسمك', 'كسامك', 'كساختك', 'منيوك', 'منيوج', 'متناك', 'عاهره', 'ديوث', 'طيزك', 'نياك', 'يلعن', 'ابنالكلب', 'داعش', 'fuck', 'shit', 'bitch', 'nigg', 'whore', 'porn', 'pussy', 'cunt', 'slut', 'hitler', 'sharmot', 'sharmout', 'kosomak', 'kahba'];

function normalize(name) {
  return String(name || '').toLowerCase()
    .replace(/[ً-ٰٟـ]/g, '')
    .replace(/[أإآٱ]/g, 'ا').replace(/ة/g, 'ه').replace(/ى/g, 'ي').replace(/گ/g, 'ك')
    .replace(/[@4]/g, 'a').replace(/[$5]/g, 's').replace(/0/g, 'o').replace(/[1!]/g, 'i').replace(/3/g, 'e');
}
const squeeze = (s) => s.replace(/(.)\1+/gu, '$1');

function badName(name) {
  const tokens = normalize(name).split(/[^a-zء-ي]+/).filter(Boolean);
  const joined = tokens.join('');
  const words = [...tokens, joined];
  if (words.some((t) => WORDS.includes(t) || WORDS.includes(squeeze(t)))) return true;
  return PARTS.some((p) => joined.includes(p) || squeeze(joined).includes(squeeze(p)));
}

module.exports = { badName, WORDS, PARTS };
