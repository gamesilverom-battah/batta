// قبل كل ملف اختبار: لاعب نعرف سنة ميلاده (عشان رسالة «سنة ميلادك» ما تغطي الشاشات).
// الاختبارات اللي تبي غير كذا تحمّل Age بنفسها
import 'dart:async';

import 'package:kout/age.dart';

Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  Age.instance.year = 1990;
  await testMain();
}
