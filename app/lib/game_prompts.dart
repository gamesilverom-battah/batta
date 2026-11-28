import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'account.dart';
import 'ads.dart';
import 'age.dart';
import 'cards.dart';
import 'i18n.dart';
import 'menus.dart';
import 'net.dart';
import 'progress.dart';
import 'sounds.dart';
import 'wallet.dart';

/// الرسائل اللي تطلع فوق كل شي:
/// «ترجع للدور؟» (فصل عليه النت أو انقفلت اللعبة)، «فيه دور شغّال ناقصه لاعب، تدخل؟» (وهو يدوّر)،
/// «اسمك طويل» (لازم يغيّره)، ورسايل مثل «دخل لاعب مكانك»
class GamePrompts extends StatelessWidget {
  final GameClient client;
  const GamePrompts({super.key, required this.client});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([client, Account.instance, Age.instance]),
        builder: (context, _) {
          final c = client;
          final a = Account.instance;
          final Widget? card = c.rejoinOffer != null
              ? _rejoin(c, c.rejoinOffer!)
              : c.subOffer != null
                  ? _sub(c, c.subOffer!)
                  : c.notice != null
                      ? _notice(c)
                      : c.askUpdate
                      ? _update(c)
                      : c.room == null && a.conflict != null
                      ? _AccountChoice(save: (a.conflict!['save'] as Map).cast<String, dynamic>())
                      : c.room == null && a.deleteAt != null
                      ? _deleting(a)
                      : c.room == null && a.state == AccountState.busy
                      ? _busy(a)
                      : c.room == null && c.name.trim().isNotEmpty && !Age.instance.known
                      ? const _BirthYear()
                      : c.room == null && c.name.trim().isNotEmpty && c.nameTooLong
                          ? _LongName(client: c)
                          : null;
          if (card == null) return const SizedBox.shrink();
          // طبقة خاصة فيها (فوق الصفحات)، عشان خانة الكتابة تشتغل
          // (المفتاح يتغير مع الرسالة، عشان الطبقة تنبني من جديد)
          final id = c.rejoinOffer != null ? 'rejoin${c.rejoinOffer}' : c.subOffer != null ? 'sub${c.subOffer}' : c.notice != null ? 'notice${c.notice}' : 'name${c.askUpdate}${Age.instance.known}${a.conflict}${a.deleteAt}${a.state}';
          return Overlay(key: ValueKey(id), initialEntries: [
            OverlayEntry(
              builder: (_) => Material(
                color: Colors.black54,
                child: Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(20),
                    child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 420), child: card),
                  ),
                ),
              ),
            ),
          ]);
        },
      );

  // النتيجة من عنده: فريقك كذا والخصم كذا
  static Widget _score(Map m) {
    final scores = (m['scores'] as List?) ?? const [0, 0];
    final team = (m['team'] as int?) ?? 0;
    Widget side(String label, Object score, Color color) => Column(mainAxisSize: MainAxisSize.min, children: [
          Text(label, style: TextStyle(fontSize: 15, color: color, fontWeight: FontWeight.w700)),
          Text('$score', style: TextStyle(fontSize: 34, height: 1.1, color: color, fontWeight: FontWeight.w800)),
        ]);
    return Row(mainAxisAlignment: MainAxisAlignment.center, children: [
      side(tr('فريقك'), scores[team], KoutColors.team(team)),
      const SizedBox(width: 28),
      Text(trf('من {0}', [m['winScore'] ?? 54]), style: const TextStyle(fontSize: 15, color: Color(0xFFBBBBBB))),
      const SizedBox(width: 28),
      side(tr('الخصم'), scores[1 - team], KoutColors.team(1 - team)),
    ]);
  }

  Widget _rejoin(GameClient c, Map m) => _Card(
        title: tr('ترجع للدور؟'),
        body: tr('فصل عليك الدور وللحين شغّال، والبوت يلعب مكانك.'),
        middle: _score(m),
        warn: tr('إذا ما رجعت تخسر رسوم الدخول'),
        yes: tr('ارجع'),
        no: tr('لا'),
        onYes: c.acceptRejoin,
        onNo: c.declineRejoin,
      );

  Widget _sub(GameClient c, Map m) => _Card(
        title: tr('فيه دور شغّال ناقصه لاعب'),
        body: trf('دور {0} لاعبين، والنتيجة الحين:', [m['mode'] ?? 6]),
        middle: _score(m),
        yes: tr('ادخل'),
        no: tr('لا، كمّل بحث'),
        onYes: c.acceptSub,
        onNo: c.declineSub,
      );

  Widget _update(GameClient c) {
    final url = c.oldVersion?['url'] as String? ?? '';
    final can = kIsWeb || url.isNotEmpty;
    return _Card(
      title: tr('لازم تحدّث اللعبة'),
      body: kIsWeb ? tr('نزلت نسخة جديدة. حدّث الصفحة عشان تلعب أونلاين.') : tr('نزلت نسخة جديدة. حدّث اللعبة من المتجر عشان تلعب أونلاين. التدريب يشتغل عادي.'),
      yes: can ? tr('حدّث') : tr('تمام'),
      no: can ? tr('بعدين') : null,
      onYes: () {
        c.clearUpdate();
        if (kIsWeb) {
          launchUrl(Uri.base, webOnlyWindowName: '_self'); // يفتح الصفحة من جديد
        } else if (url.isNotEmpty) {
          launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
        }
      },
      onNo: can ? c.clearUpdate : null,
    );
  }

  Widget _deleting(Account a) {
    final d = DateTime.fromMillisecondsSinceEpoch(a.deleteAt!);
    return _Card(
      title: tr('حسابك بينحذف'),
      body: trf('طلبت حذف حسابك، وبينمسح نهائي بتاريخ {0}.', ['${d.year}/${d.month}/${d.day}']),
      yes: tr('رجّع حسابي'),
      no: tr('اطلع'),
      onYes: a.undoDelete,
      onNo: a.cancelSignIn,
    );
  }

  Widget _busy(Account a) => _Card(
        title: tr('حسابك مفتوح على جهاز ثاني'),
        body: tr('اطلع من اللعبة بالجهاز الثاني وحاول مرة ثانية.'),
        yes: tr('حاول مرة ثانية'),
        no: tr('تسجيل الخروج'),
        onYes: a.retry,
        onNo: a.signOut,
      );

  Widget _notice(GameClient c) => _Card(body: c.notice!, yes: tr('تمام'), onYes: c.clearNotice);
}

class _Card extends StatelessWidget {
  final String? title, warn, no;
  final String body, yes;
  final Widget? middle;
  final VoidCallback onYes;
  final VoidCallback? onNo;
  const _Card({this.title, required this.body, this.middle, this.warn, required this.yes, this.no, required this.onYes, this.onNo});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
        decoration: BoxDecoration(
          color: const Color(0xFF111111),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.white, width: 2),
          boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 16, offset: Offset(0, 6))],
        ),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (title != null) Text(title!, textAlign: TextAlign.center, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: Colors.white)),
          if (title != null) const SizedBox(height: 8),
          Text(body, textAlign: TextAlign.center, style: const TextStyle(fontSize: 18, color: Colors.white)),
          if (middle != null) ...[const SizedBox(height: 12), middle!],
          if (warn != null) ...[
            const SizedBox(height: 12),
            Text(warn!, textAlign: TextAlign.center, style: const TextStyle(fontSize: 15, color: Color(0xFFFFC46B))),
          ],
          const SizedBox(height: 16),
          Row(children: [
            if (no != null) ...[
              Expanded(child: Pressable(child: OutlinedButton(onPressed: withTap(onNo!), style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)), child: Text(no!)))),
              const SizedBox(width: 12),
            ],
            Expanded(child: Pressable(child: FilledButton(onPressed: withTap(onYes), style: FilledButton.styleFrom(minimumSize: const Size(0, 48)), child: Text(yes)))),
          ]),
        ]),
      );
}

/// الاسم أطول من 10: يكتب اسم جديد (ما ينحسب من مرات التغيير المجانية)
class _LongName extends StatefulWidget {
  final GameClient client;
  const _LongName({required this.client});

  @override
  State<_LongName> createState() => _LongNameState();
}

class _LongNameState extends State<_LongName> {
  late final _ctl = TextEditingController(text: widget.client.name.characters.take(GameClient.nameMax).toString());

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
        decoration: BoxDecoration(
          color: const Color(0xFF111111),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.white, width: 2),
        ),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(tr('اسمك طويل'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          Text(trf('الاسم صار {0} حروف بالكثير (مع المسافات والأرقام والرموز). اكتب اسم جديد، وهالتغيير مجاني.', [GameClient.nameMax]),
              textAlign: TextAlign.center, style: const TextStyle(fontSize: 17)),
          const SizedBox(height: 14),
          TextField(
            controller: _ctl,
            maxLength: GameClient.nameMax,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 20),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 8),
          Pressable(child: FilledButton(
            onPressed: _ctl.text.trim().isEmpty ? null : withTap(() {
              if (widget.client.nameOk(_ctl.text)) widget.client.saveName(_ctl.text);
            }),
            style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
            child: Text(tr('احفظ')),
          )),
        ]),
      );
}

/// تقدم على الجهاز وتقدم بالحساب: يختار واحد، والثاني ينمسح
class _AccountChoice extends StatefulWidget {
  final Map<String, dynamic> save;
  const _AccountChoice({required this.save});

  @override
  State<_AccountChoice> createState() => _AccountChoiceState();
}

class _AccountChoiceState extends State<_AccountChoice> {
  bool? _account;

  static int _level(Map s) {
    final xp = Progress.xpOf((s['onlineStats'] as Map? ?? const {}).cast<String, int>());
    var l = 1;
    while (xp >= Progress.xpFor(l + 1)) {
      l++;
    }
    return l;
  }

  Widget _side(String title, int level, int ghawazi, int items, bool account) {
    final on = _account == account;
    return Expanded(
      child: Pressable(child: GestureDetector(
        onTap: withTap(() => setState(() => _account = account)),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
          decoration: BoxDecoration(
            color: on ? const Color(0xFF3A3212) : const Color(0xFF2A2C31),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: on ? const Color(0xFFFFE08A) : const Color(0xFF55585E), width: 2),
          ),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: Colors.white)),
            const SizedBox(height: 6),
            Text(trf('المستوى {0}', [level]), style: const TextStyle(fontSize: 15, color: Color(0xFFFFE08A))),
            const SizedBox(height: 4),
            GhawaziAmount(ghawazi, size: 18),
            const SizedBox(height: 4),
            Text(trf('{0} أغراض', [items]), style: const TextStyle(fontSize: 14, color: Color(0xFFCCCCCC))),
          ]),
        ),
      )),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.save;
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
      decoration: BoxDecoration(color: const Color(0xFF111111), borderRadius: BorderRadius.circular(16), border: Border.all(color: Colors.white, width: 2)),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(tr('أي تقدم تبي؟'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: Colors.white)),
        const SizedBox(height: 4),
        Text(tr('حسابك فيه تقدم، وهالجهاز فيه تقدم ثاني. الثاني بينمسح وما يرجع.'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 15, color: Color(0xFFFFC46B))),
        const SizedBox(height: 12),
        Row(children: [
          _side(tr('تقدم الحساب'), _level(s), (s['ghawazi'] as num? ?? 0).toInt(), (s['owned'] as List? ?? const []).length, true),
          const SizedBox(width: 10),
          _side(tr('تقدم هالجهاز'), Progress.instance.level, Wallet.instance.balance, Wallet.instance.owned.length, false),
        ]),
        const SizedBox(height: 14),
        Row(children: [
          Expanded(child: Pressable(child: OutlinedButton(onPressed: withTap(Account.instance.cancelSignIn), style: OutlinedButton.styleFrom(minimumSize: const Size(0, 46)), child: Text(tr('إلغاء'))))),
          const SizedBox(width: 12),
          Expanded(child: Pressable(child: FilledButton(
            onPressed: _account == null ? null : withTap(() => Account.instance.choose(account: _account!)),
            style: FilledButton.styleFrom(minimumSize: const Size(0, 46)),
            child: Text(tr('اختر')),
          ))),
        ]),
      ]),
    );
  }
}

/// اللي عنده اسم من قبل وما سألناه: سنة ميلاده (مرة وحدة)
class _BirthYear extends StatefulWidget {
  const _BirthYear();

  @override
  State<_BirthYear> createState() => _BirthYearState();
}

class _BirthYearState extends State<_BirthYear> {
  int? _year;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
        decoration: BoxDecoration(color: const Color(0xFF111111), borderRadius: BorderRadius.circular(16), border: Border.all(color: Colors.white, width: 2)),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(tr('سنة ميلادك'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: Colors.white)),
          const SizedBox(height: 14),
          BirthYearList(value: _year, onChanged: (y) => setState(() => _year = y)),
          const SizedBox(height: 14),
          Pressable(child: FilledButton(
            onPressed: _year == null ? null : withTap(() async {
              await Age.instance.set(_year!);
              Ads.instance.start();
            }),
            style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
            child: Text(tr('تمام')),
          )),
        ]),
      );
}
