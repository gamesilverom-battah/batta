import 'package:flutter/material.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';

import 'account.dart';
import 'age.dart';
import 'i18n.dart';
import 'menus.dart';
import 'net.dart';
import 'sounds.dart';

/// الحساب بالإعدادات: الضيف يسجل دخول، واللي مسجل يطلع أو يحذف حسابه. ما يطلع شي إذا تسجيل الدخول مو مفعّل
class AccountPanel extends StatelessWidget {
  final GameClient client;
  const AccountPanel({super.key, required this.client});

  @override
  Widget build(BuildContext context) {
    final a = Account.instance;
    if (!a.signedIn && (!a.available || Age.instance.child)) return const SizedBox.shrink(); // أقل من 13: بدون حساب
    final inGame = client.room != null; // من داخل اللعب: ما يتغيّر الحساب
    final off = a.working || inGame;
    Widget box(List<Widget> children) => Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: const Color(0xFF2A2C31), borderRadius: BorderRadius.circular(12)),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
          ),
        );
    if (!a.signedIn) {
      void go(String p) {
        Navigator.pop(context);
        a.signIn(p);
      }

      return box([
        Text(tr('سجّل دخول عشان ينحفظ تقدمك'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 15, color: Colors.white)),
        if (inGame) Text(tr('من القائمة الرئيسية بس'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 13, color: Color(0xFFAAAAAA))),
        if (a.canApple) ...[
          const SizedBox(height: 8),
          SignInWithAppleButton(text: tr('الدخول بـ Apple'), style: SignInWithAppleButtonStyle.white, height: 44, onPressed: off ? null : () => go('apple')),
        ],
        if (a.canGoogle) ...[
          const SizedBox(height: 8),
          Pressable(child: FilledButton(onPressed: off ? null : withTap(() => go('google')), style: FilledButton.styleFrom(minimumSize: const Size(0, 44)), child: Text(tr('الدخول بـ Google')))),
        ],
        if (a.canTest) ...[
          const SizedBox(height: 8),
          Pressable(child: FilledButton(onPressed: off ? null : withTap(() => go('test')), style: FilledButton.styleFrom(minimumSize: const Size(0, 44)), child: Text(tr('دخول تجريبي (للتطوير)')))),
        ],
      ]);
    }
    final ok = a.state == AccountState.on;
    final via = {'google': 'Google', 'apple': 'Apple'}[a.providers.firstOrNull] ?? tr('تجريبي');
    return box([
      Row(children: [
        Icon(ok && a.saved ? Icons.cloud_done : Icons.cloud_off, color: ok && a.saved ? const Color(0xFF6FD68A) : const Color(0xFFFFC46B), size: 22),
        const SizedBox(width: 8),
        Expanded(child: Text(ok ? (a.saved ? trf('حسابك {0}، وتقدمك محفوظ', [via]) : tr('جاري حفظ تقدمك...')) : tr('بدون اتصال، ينحفظ لما يرجع النت'), style: const TextStyle(fontSize: 14, color: Colors.white))),
      ]),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(child: Pressable(child: OutlinedButton(onPressed: off ? null : withTap(() { Navigator.pop(context); a.signOut(); }), style: OutlinedButton.styleFrom(minimumSize: const Size(0, 38)), child: Text(tr('تسجيل الخروج'), style: const TextStyle(fontSize: 14))))),
        const SizedBox(width: 10),
        Expanded(child: Pressable(child: OutlinedButton(
          onPressed: off ? null : withTap(() => showDialog(context: context, builder: (_) => const _DeleteDialog())),
          style: OutlinedButton.styleFrom(minimumSize: const Size(0, 38), foregroundColor: const Color(0xFFFF8A8A), side: const BorderSide(color: Color(0xFFFF8A8A), width: 2)),
          child: Text(tr('حذف الحساب'), style: const TextStyle(fontSize: 14)),
        ))),
      ]),
    ]);
  }
}

/// حذف الحساب: يكتب «حذف» عشان ما ينضغط بالغلط
class _DeleteDialog extends StatefulWidget {
  const _DeleteDialog();

  @override
  State<_DeleteDialog> createState() => _DeleteDialogState();
}

class _DeleteDialogState extends State<_DeleteDialog> {
  final _ctl = TextEditingController();

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final word = tr('حذف');
    final ok = _ctl.text.trim().toLowerCase() == word.toLowerCase();
    return Dialog(
      backgroundColor: const Color(0xFF1B1C1F),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: Colors.white, width: 2)),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(18),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(tr('حذف الحساب'), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: Color(0xFFFF8A8A))),
          const SizedBox(height: 8),
          Text(tr('حسابك يتوقف على طول، وبعد 14 يوم ينمسح نهائي: مستواك وغوازيك وأغراضك وأصدقائك. تقدر تتراجع قبلها إذا سجلت دخول.'),
              textAlign: TextAlign.center, style: const TextStyle(fontSize: 16, color: Colors.white)),
          const SizedBox(height: 12),
          Text(trf('اكتب «{0}» عشان تأكد', [word]), style: const TextStyle(fontSize: 14, color: Color(0xFFFFC46B))),
          const SizedBox(height: 6),
          TextField(controller: _ctl, textAlign: TextAlign.center, style: const TextStyle(fontSize: 20, color: Colors.white), onChanged: (_) => setState(() {})),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: Pressable(child: OutlinedButton(onPressed: withTap(() => Navigator.pop(context)), child: Text(tr('رجوع'))))),
            const SizedBox(width: 10),
            Expanded(child: Pressable(child: FilledButton(
              onPressed: !ok ? null : withTap(() {
                Navigator.of(context)..pop()..pop();
                Account.instance.deleteAccount();
              }),
              style: FilledButton.styleFrom(backgroundColor: const Color(0xFFB3261E), foregroundColor: Colors.white),
              child: FittedBox(fit: BoxFit.scaleDown, child: Text(tr('احذف حسابي'))),
            ))),
          ]),
        ]),
      ),
    );
  }
}
