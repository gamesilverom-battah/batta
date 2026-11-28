// فلتر الأسماء، نفس server/src/names.js (اختبار بالسيرفر يتأكد إن القائمتين نفس الشي).
// الفلتر الحقيقي بالسيرفر، وهذا بس عشان نقول للاعب قبل ما يحفظ
const _words = ['كس', 'طيز', 'زب', 'خرا', 'خره', 'نيك', 'نيج', 'لوطي', 'عرص', 'شاذ', 'ass', 'cum', 'fag', 'sex', 'dick', 'cock', 'hoe', 'rape', 'nazi', 'anal', 'tit', 'tits', 'zeb'];
const _parts = ['شرموط', 'قحبه', 'قحاب', 'كسمك', 'كسامك', 'كساختك', 'منيوك', 'منيوج', 'متناك', 'عاهره', 'ديوث', 'طيزك', 'نياك', 'يلعن', 'ابنالكلب', 'داعش', 'fuck', 'shit', 'bitch', 'nigg', 'whore', 'porn', 'pussy', 'cunt', 'slut', 'hitler', 'sharmot', 'sharmout', 'kosomak', 'kahba'];

String _normalize(String name) => name
    .toLowerCase()
    .replaceAll(RegExp('[ً-ٰٟـ]'), '')
    .replaceAll(RegExp('[أإآٱ]'), 'ا')
    .replaceAll('ة', 'ه')
    .replaceAll('ى', 'ي')
    .replaceAll('گ', 'ك')
    .replaceAll(RegExp('[@4]'), 'a')
    .replaceAll(RegExp(r'[$5]'), 's')
    .replaceAll('0', 'o')
    .replaceAll(RegExp('[1!]'), 'i')
    .replaceAll('3', 'e');

String _squeeze(String s) => s.replaceAllMapped(RegExp(r'(.)\1+'), (m) => m[1]!);

bool badName(String name) {
  final tokens = _normalize(name).split(RegExp('[^a-zء-ي]+')).where((t) => t.isNotEmpty).toList();
  final joined = tokens.join();
  if ([...tokens, joined].any((t) => _words.contains(t) || _words.contains(_squeeze(t)))) return true;
  final squeezed = _squeeze(joined);
  return _parts.any((p) => joined.contains(p) || squeezed.contains(_squeeze(p)));
}
