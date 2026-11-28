import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'i18n.dart';

enum AgeGroup { unknown, child, minor, adult }

/// سنة الميلاد: تنسأل مرة وحدة (مع شاشة الاسم) وما تتغير. منها نوع الإعلانات:
/// 18 وفوق مخصصة بإذنه، 13-17 غير مخصصة، وأقل من 13 إعلانات آمنة للأطفال وبدون تسجيل دخول
class Age extends ChangeNotifier {
  Age._();
  static final instance = Age._();

  int? year;

  Future<void> load() async {
    year = (await SharedPreferences.getInstance()).getInt('birthYear');
    notifyListeners();
  }

  Future<void> set(int y) async {
    if (year != null) return; // ما تتغير
    year = y;
    await (await SharedPreferences.getInstance()).setInt('birthYear', y);
    notifyListeners();
  }

  /// أقل عمر ممكن (ما نعرف تاريخ ميلاده بالضبط، فنفترض إن يوم ميلاده ما جا للحين)
  AgeGroup group([DateTime? now]) {
    final y = year;
    if (y == null) return AgeGroup.unknown;
    final age = (now ?? DateTime.now()).year - y - 1;
    return age < 13 ? AgeGroup.child : age < 18 ? AgeGroup.minor : AgeGroup.adult;
  }

  bool get known => year != null;
  bool get child => group() == AgeGroup.child;

  /// السنين اللي تطلع بالقائمة (من 5 سنين لين 100)
  static List<int> years([DateTime? now]) {
    final y = (now ?? DateTime.now()).year;
    return [for (var i = y - 5; i >= y - 100; i--) i];
  }
}

/// اختيار سنة الميلاد (بدون ما نقول ليش، عشان ما يختار سنة غلط)
class BirthYearField extends StatelessWidget {
  final int? value;
  final ValueChanged<int> onChanged;
  const BirthYearField({super.key, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) => DropdownButtonFormField<int>(
        initialValue: value,
        isExpanded: true,
        menuMaxHeight: 320,
        dropdownColor: const Color(0xFF2A2C31),
        decoration: InputDecoration(labelText: tr('سنة ميلادك'), isDense: true),
        style: const TextStyle(fontSize: 18, color: Colors.white),
        items: [for (final y in Age.years()) DropdownMenuItem(value: y, child: Center(child: Text('$y')))],
        onChanged: (y) {
          if (y != null) onChanged(y);
        },
      );
}

/// نفس الاختيار بقائمة داخل الصفحة (للرسائل اللي فوق كل شي، ما تقدر تفتح قائمة منسدلة)
class BirthYearList extends StatelessWidget {
  final int? value;
  final ValueChanged<int> onChanged;
  const BirthYearList({super.key, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) => Container(
        height: 190,
        decoration: BoxDecoration(color: const Color(0xFF2A2C31), borderRadius: BorderRadius.circular(10), border: Border.all(color: Colors.white, width: 2)),
        child: ListView(padding: const EdgeInsets.symmetric(vertical: 4), children: [
          for (final y in Age.years())
            InkWell(
              onTap: () => onChanged(y),
              child: Container(
                height: 40,
                alignment: Alignment.center,
                color: y == value ? const Color(0xFFFFE08A) : null,
                child: Text('$y', style: TextStyle(fontSize: 19, color: y == value ? Colors.black : Colors.white, fontWeight: y == value ? FontWeight.w800 : FontWeight.w400)),
              ),
            ),
        ]),
      );
}
