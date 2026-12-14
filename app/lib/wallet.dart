import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'i18n.dart';
import 'menus.dart' show Bob, Shine;
import 'progress.dart';

/// غرض بالمتجر: شخصية أو لون طاولة أو خلفية
class ShopItem {
  final String id;
  final String kind; // char / table / bg
  final String nameAr;
  String get name => tr(nameAr);
  final int price; // بالغوازي (0 = مجاني)
  final String usd; // سعره بالدولار (يطلع إذا متجر Google Play مو جاهز؛ وإلا السعر من المتجر بعملة اللاعب)
  const ShopItem(this.id, this.kind, this.nameAr, this.price, this.usd);
}

/// ألوان وسط الطاولة: الأول هو الحالي ومجاني
class TableTheme {
  final String id, nameAr;
  String get name => tr(nameAr);
  final List<Color> felt; // تدرج من الوسط للأطراف
  final Color edge; // لمعة حافة الخشب من جوا
  const TableTheme(this.id, this.nameAr, this.felt, this.edge);
}

const tableThemes = [
  TableTheme('grey', 'رمادي', [Color(0xFFF7F8F9), Color(0xFFB9BCC0), Color(0xFF7A7F85)], Color(0xFFC08A55)),
  TableTheme('blue', 'أزرق ملكي', [Color(0xFF9CC4FF), Color(0xFF2F64C8), Color(0xFF14306E)], Color(0xFFC08A55)),
  TableTheme('maroon', 'عنابي', [Color(0xFFE79A9A), Color(0xFF8E2232), Color(0xFF4A0E18)], Color(0xFFC08A55)),
  TableTheme('black', 'أسود فاخر', [Color(0xFF6A6D72), Color(0xFF26282C), Color(0xFF0B0C0D)], Color(0xFFD4AF37)),
];

/// خلفية الطاولة: نفس الحصير بلون ثاني (null = الحصير الأصلي)
class BgTheme {
  final String id, nameAr;
  String get name => tr(nameAr);
  final Color? tint;
  const BgTheme(this.id, this.nameAr, this.tint);
}

const bgThemes = [
  BgTheme('mat', 'حصير', null),
  BgTheme('sand', 'رملي', Color(0xFFE8C98E)),
  BgTheme('navy', 'كحلي', Color(0xFF3A4E7A)),
  BgTheme('wood', 'خشب غامق', Color(0xFF7A4E2E)),
];

/// الشخصيات المقفلة وسعرها (الباقي مجاني)
// الشخصيات اللي تنباع (فاضية الحين: كلها بدون أصوات ومخفية)
const Map<String, int> lockedChars = {};
// تنباع لما نسجّل لها أصوات (ترجع لـ lockedChars). تبقى مقفلة إلا لو اشتراها اللاعب من قبل
const _voicelessCharPrices = {'khalfan': 3000, 'marhoon': 2000, 'mundaghit': 1500, 'buhamdan': 1000};
const _charUsd = {'khalfan': '2.99\$','marhoon': '1.99\$', 'mundaghit': '1.49\$', 'buhamdan': '0.99\$'};
const _tablePrices = {'blue': 300, 'maroon': 600, 'black': 1000};
const _bgPrices = {'sand': 300, 'navy': 600, 'wood': 1000};
const _colorUsd = {300: '0.49\$', 600: '0.99\$', 1000: '1.49\$'};

List<ShopItem> shopItems(Map<String, String> charNames) => [
      for (final e in lockedChars.entries) ShopItem(e.key, 'char', charNames[e.key] ?? e.key, e.value, _charUsd[e.key]!),
      for (final t in tableThemes.skip(1)) ShopItem(t.id, 'table', t.name, _tablePrices[t.id]!, _colorUsd[_tablePrices[t.id]]!),
      for (final b in bgThemes.skip(1)) ShopItem(b.id, 'bg', b.name, _bgPrices[b.id]!, _colorUsd[_bgPrices[b.id]]!),
    ];

/// مبالغ الدخول لكل نوع دور (من كم نقطة)
const stakeLevels = {54: [160, 400], 34: [100, 250]};

/// أقل دخول للغرفة المخصصة (70% من الأونلاين، نفس CUSTOM_STAKES بالسيرفر)
const customMinStake = 112;

/// الغوازي والمشتريات: تنحفظ بالجهاز لين يصير فيه تسجيل دخول
class Wallet extends ChangeNotifier {
  Wallet._();
  static final instance = Wallet._();

  static const startBalance = 1000, dailyGift = 200;
  static const giftEvery = Duration(hours: 24); // الهدية تفتح بعد 24 ساعة من آخر ما استلمها اللاعب (كل لاعب بوقته)
  static const adReward = 75, adsPerDay = 5; // جايزة مشاهدة إعلان، وكم إعلان بكل 24 ساعة
  static const winBonus = 0.7; // الفايز يرجع له اللي حطه وفوقه 70%

  int balance = startBalance;
  int nameCredits = 0; // تغييرات اسم انشرت بالدولار وما انستخدمت
  final Set<String> owned = {}; // 'char:khalfan' / 'table:blue' / 'bg:sand'
  String table = 'grey', bg = 'mat';
  int stake = 0; // المبلغ المختار للبحث الجاي
  bool giftReady = false; // هدية اليوم موجودة وما استلمها
  DateTime? _giftAt; // آخر مرة استلم فيها الهدية (أو أول مرة فتح اللعبة)
  final List<DateTime> _adsAt = []; // أوقات الإعلانات اللي شافها آخر 24 ساعة
  // آخر مباراة بغوازي خلصت: فاز (رجع له المبلغ وفوقه) أو خسر (راح اللي حطه). شاشة النتيجة تسوي عليها أنيميشن العملات
  ({bool won, int amount})? matchResult;

  // الجيم اللي حط فيه غوازي: كود الغرفة والمبلغ
  String? _stakeRoom;
  int? _stakeAmount;
  String? stakedRoom; // غرفة بحث أونلاين (كل مباراة فيها بغوازي)
  int? roomStake;

  TableTheme get tableTheme => tableThemes.firstWhere((t) => t.id == table, orElse: () => tableThemes.first);
  BgTheme get bgTheme => bgThemes.firstWhere((b) => b.id == bg, orElse: () => bgThemes.first);

  bool owns(String kind, String id) => switch (kind) {
        'char' => !(lockedChars.containsKey(id) || _voicelessCharPrices.containsKey(id)) || owned.contains('char:$id'),
        'table' => id == tableThemes.first.id || owned.contains('table:$id'),
        _ => id == bgThemes.first.id || owned.contains('bg:$id'),
      };

  static String _day(DateTime d) => '${d.year}-${d.month}-${d.day}';

  Future<void> load({DateTime? now}) async {
    final p = await SharedPreferences.getInstance();
    balance = p.getInt('ghawazi') ?? startBalance;
    owned
      ..clear()
      ..addAll(p.getStringList('owned') ?? const []);
    nameCredits = p.getInt('nameCredits') ?? 0;
    table = p.getString('tableTheme') ?? 'grey';
    bg = p.getString('bgTheme') ?? 'mat';
    _stakeRoom = p.getString('stakeRoom');
    _stakeAmount = p.getInt('stakeAmount');
    // هدية اليوم تنتظر اللاعب يضغط عليها، وتفتح بعد 24 ساعة من آخر استلام (أول مرة باللعبة ياخذ رصيد البداية بس)
    final t = now ?? DateTime.now();
    final at = p.getInt('giftAt');
    if (at != null) {
      _giftAt = DateTime.fromMillisecondsSinceEpoch(at);
    } else {
      // من النسخ القديمة (كانت باليوم): إذا ما استلمها اليوم تكون جاهزة على طول
      final last = p.getString('giftDay');
      _giftAt = last == null || last == _day(t) ? t : t.subtract(giftEvery);
      await p.setInt('giftAt', _giftAt!.millisecondsSinceEpoch);
    }
    _adsAt
      ..clear()
      ..addAll((p.getStringList('adsAt') ?? const []).map((e) => DateTime.fromMillisecondsSinceEpoch(int.parse(e))));
    _refreshGift(t);
    // دور كان شغال وانقفلت اللعبة: المبلغ يبقى لين يقرر يرجع (وإذا ما رجع يعتبر خسارة)
    if (_stakeRoom != null && p.getString('activeGame') == null) await _clearStake(p);
    await _save(p);
    notifyListeners();
  }

  Future<void> _save([SharedPreferences? p]) async {
    p ??= await SharedPreferences.getInstance();
    await p.setInt('ghawazi', balance);
    await p.setStringList('owned', owned.toList());
    await p.setString('tableTheme', table);
    await p.setString('bgTheme', bg);
    await p.setInt('nameCredits', nameCredits);
  }

  Future<void> _clearStake(SharedPreferences p) async {
    _stakeRoom = null;
    _stakeAmount = null;
    await p.remove('stakeRoom');
    await p.remove('stakeAmount');
  }

  void setStake(int v) => stake = v;

  /// شراء بالغوازي: يرجع false إذا الرصيد ما يكفي
  bool buy(ShopItem item) {
    if (owns(item.kind, item.id) || balance < item.price) return false;
    balance -= item.price;
    owned.add('${item.kind}:${item.id}');
    notifyListeners();
    _save();
    return true;
  }

  /// غرض انشرى بالدولار (السيرفر تأكد منه): يصير له ويستخدمه، أو تغيير اسم ينضاف
  Future<void> grantPaid(String item) async {
    if (item == 'name') {
      nameCredits++;
    } else {
      owned.add(item);
      final i = item.indexOf(':');
      final kind = item.substring(0, i), id = item.substring(i + 1);
      if (kind == 'table') table = id;
      if (kind == 'bg') bg = id;
    }
    notifyListeners();
    await _save();
  }

  /// استخدم تغيير اسم مشترى
  Future<bool> useNameCredit() async {
    if (nameCredits <= 0) return false;
    nameCredits--;
    notifyListeners();
    await _save();
    return true;
  }

  void equip(String kind, String id) {
    if (!owns(kind, id)) return;
    if (kind == 'table') table = id;
    if (kind == 'bg') bg = id;
    notifyListeners();
    _save();
  }

  void _refreshGift(DateTime now) => giftReady = untilNextGift(now) <= Duration.zero;

  /// خانة الهدية تسأل كل شوي وهي ظاهرة: إذا خلصت الـ 24 ساعة تفتح (لو اللعبة مفتوحة من قبل)
  void checkGift() {
    if (!giftReady && untilNextGift() <= Duration.zero) {
      giftReady = true;
      notifyListeners();
    }
  }

  /// استلام هدية اليوم (بضغطة من اللاعب)
  Future<bool> claimGift({DateTime? now}) async {
    if (!giftReady) return false;
    final t = now ?? DateTime.now();
    _giftAt = t;
    _refreshGift(t);
    balance += dailyGift;
    notifyListeners();
    final p = await SharedPreferences.getInstance();
    await p.setInt('giftAt', t.millisecondsSinceEpoch);
    await _save(p);
    return true;
  }

  /// كم باقي على الهدية الجاية (24 ساعة من آخر استلام)
  Duration untilNextGift([DateTime? now]) => _giftAt == null ? Duration.zero : _giftAt!.add(giftEvery).difference(now ?? DateTime.now());

  /// الإعلانات: كم باقي له بآخر 24 ساعة
  int adsLeft([DateTime? now]) {
    final t = now ?? DateTime.now();
    return adsPerDay - _adsAt.where((a) => t.difference(a) < giftEvery).length;
  }

  /// متى يقدر يشوف إعلان ثاني (لو خلصت الإعلانات)
  Duration untilNextAd([DateTime? now]) {
    final t = now ?? DateTime.now();
    final recent = _adsAt.where((a) => t.difference(a) < giftEvery).toList()..sort();
    return recent.length < adsPerDay ? Duration.zero : recent.first.add(giftEvery).difference(t);
  }

  /// جايزة مشاهدة إعلان كامل
  Future<bool> claimAd({DateTime? now}) async {
    final t = now ?? DateTime.now();
    if (adsLeft(t) <= 0) return false;
    _adsAt
      ..removeWhere((a) => t.difference(a) >= giftEvery)
      ..add(t);
    balance += adReward;
    notifyListeners();
    final p = await SharedPreferences.getInstance();
    await p.setStringList('adsAt', [for (final a in _adsAt) '${a.millisecondsSinceEpoch}']);
    await _save(p);
    return true;
  }

  /// جايزة (تحدي)
  void addGhawazi(int amount) {
    balance += amount;
    notifyListeners();
    _save();
  }

  /// قبل البحث عن لاعبين: يكفي الرصيد؟
  bool canEnter() => balance >= stake;

  /// بدأ البحث: كل مباراة بهالغرفة بنفس المبلغ
  void enterSearch() => roomStake = stake;

  /// تحديث من حالة اللعبة: يخصم أول ما تبدأ المباراة، ويعطي الفايز إذا خلصت
  Future<void> onState({required String? code, required String? phase, required int? winner, required int myTeam}) async {
    if (code == null || roomStake == null) return;
    stakedRoom ??= code;
    if (stakedRoom != code) return;
    final p = await SharedPreferences.getInstance();
    if (phase == 'matchEnd') {
      if (_stakeRoom != code || winner == null) return;
      if (winner == myTeam) {
        final payout = (_stakeAmount! * (1 + winBonus)).round();
        balance += payout;
        Progress.instance.addWinnings(payout - _stakeAmount!);
        matchResult = (won: true, amount: payout);
      } else {
        matchResult = (won: false, amount: _stakeAmount!);
      }
      await _clearStake(p);
      await _save(p);
      notifyListeners();
      return;
    }
    if (_stakeRoom == code) return; // مخصوم من قبل
    if (balance < roomStake!) return; // ما يكفي لمباراة ثانية بنفس الغرفة: تنلعب بدون غوازي
    balance -= roomStake!;
    _stakeRoom = code;
    _stakeAmount = roomStake;
    await p.setString('stakeRoom', code);
    await p.setInt('stakeAmount', roomStake!);
    await _save(p);
    notifyListeners();
  }

  /// رجع للدور اللي فصل عليه: نفس المبلغ اللي انخصم
  void resume(String code, int? stake) {
    roomStake = stake;
    stakedRoom = stake == null ? null : code;
  }

  /// طلع من الغرفة: إذا المباراة ما خلصت راح اللي حطه
  /// keepStake: طلع من دور شغّال ويقدر يرجع له، فالمبلغ يبقى لين يقرر
  Future<void> onLeave({bool keepStake = false}) async {
    matchResult = null;
    roomStake = null;
    stakedRoom = null;
    if (_stakeRoom == null || keepStake) return;
    await _clearStake(await SharedPreferences.getInstance());
    notifyListeners();
  }
}

/// رمز الغوازي: عملة ذهبية
class GhawaziIcon extends StatelessWidget {
  final double size;
  const GhawaziIcon({super.key, this.size = 20});

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: const RadialGradient(colors: [Color(0xFFFFF1B0), Color(0xFFE2B33C), Color(0xFFA77A12)], stops: [0, 0.6, 1], center: Alignment(-0.3, -0.3)),
          border: Border.all(color: const Color(0xFF7A5608), width: size * 0.07),
          boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 3, offset: Offset(0, 1))],
        ),
        alignment: Alignment.center,
        child: Text('غ', style: TextStyle(fontFamily: 'ElMessiri', fontSize: size * 0.52, height: 1, fontWeight: FontWeight.w800, color: const Color(0xFF6B4A05))),
      );
}

/// الرصيد: عملة ورقمها
class GhawaziAmount extends StatelessWidget {
  final int amount;
  final double size;
  final Color color;
  final bool label; // يكتب «غوازيك» قبل الرقم
  const GhawaziAmount(this.amount, {super.key, this.size = 18, this.color = Colors.white, this.label = false});

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        if (label) ...[
          Text(tr('غوازيك'), style: TextStyle(fontFamily: 'ElMessiri', fontSize: size * 0.8, fontWeight: FontWeight.w700, color: color)),
          SizedBox(width: size * 0.4),
        ],
        // خانة «غوازيك»: العملة تتحرك وتلمع مثل أيقونات القوائم
        if (label) Bob(phase: 0.3, lift: 2, child: Shine(child: GhawaziIcon(size: size * 1.15))) else GhawaziIcon(size: size * 1.15),
        SizedBox(width: size * 0.3),
        // الرقم يعدّ لين يوصل للجديد (لما تنضاف أو تنسحب غوازي)
        TweenAnimationBuilder<double>(
          tween: Tween(end: amount.toDouble()),
          duration: const Duration(milliseconds: 700),
          curve: Curves.easeOut,
          builder: (_, v, _) => Text('${v.round()}', style: TextStyle(fontFamily: 'ElMessiri', fontSize: size, fontWeight: FontWeight.w800, color: color)),
        ),
      ]);
}
