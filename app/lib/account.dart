import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';

import 'age.dart';
import 'friends.dart';
import 'i18n.dart';
import 'net.dart';
import 'progress.dart';
import 'wallet.dart';

enum AccountState { guest, waiting, on, busy }

/// اللي يجي من Google أو Apple
typedef Credential = ({String idToken, String? authCode, String? redirectUri});

/// الحساب (اختياري): الضيف يلعب عادي، واللي يسجل دخول ينحفظ تقدمه بالسيرفر.
/// الجوال يحسب ويحفظ عنده مثل قبل، وكل تغيير ينرسل للسيرفر. كل الكلام على اتصال الحضور (Friends).
class Account extends ChangeNotifier {
  Account._();
  static final instance = Account._();

  // معرّفات تسجيل الدخول (وقت البناء): --dart-define
  static const _googleServerId = String.fromEnvironment('GOOGLE_SERVER_CLIENT_ID');
  static const _googleIosId = String.fromEnvironment('GOOGLE_IOS_CLIENT_ID');
  static const _appleServiceId = String.fromEnvironment('APPLE_SERVICE_ID');

  GameClient? _client;
  AccountState state = AccountState.guest;
  List<String> providers = const [];
  bool working = false; // تسجيل دخول أو خروج شغّال
  bool saved = true; // آخر تقدم وصل السيرفر
  Map<String, dynamic>? conflict; // تقدم الحساب، وعلى الجهاز تقدم ثاني: اللاعب يختار
  int? deleteAt; // الحساب بينحذف: يتراجع؟
  Map<String, dynamic> _server = const {}; // أنواع الدخول المفعّلة بالسيرفر

  String? _session, _last; // _last: بصمة آخر تقدم انحفظ
  int _rev = 0;
  bool _inFlight = false, _connected = false;
  String? _sentHash;
  VoidCallback? _afterSave;
  Completer<String>? _nonce;
  Timer? _soon, _watch;

  bool get signedIn => state != AccountState.guest;

  @visibleForTesting
  int get rev => _rev;

  // ---------- أي أزرار تطلع ----------
  bool get _ios => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;
  bool get _android => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  bool get canGoogle => _server['google'] == true && _googleServerId.isNotEmpty && (_android || (_ios && _googleIosId.isNotEmpty));
  bool get canApple => _server['apple'] == true && (_ios || (_android && _appleServiceId.isNotEmpty));
  bool get canTest => _server['test'] == true; // سيرفر التطوير بس
  bool get available => canGoogle || canApple || canTest;

  // ---------- التقدم ----------
  static const _ints = ['nameChanges', 'ghawazi', 'giftAt', 'birthYear'];
  static const _strings = ['name', 'char', 'tableTheme', 'bgTheme', 'dailyDay', 'weeklyWeek', 'friendCode'];
  static const _lists = ['owned', 'claimed', 'blocked'];
  static const _maps = {'stats': 'stats', 'daily': 'daily', 'weekly': 'weekly', 'onlineStats': 'onlineStats'};
  static const _gameKeys = ['activeGame', 'stakeRoom', 'stakeAmount', 'room', 'token', 'giftDay'];

  /// تقدم الجهاز مثل ما ينرسل للسيرفر
  static Future<Map<String, dynamic>> snapshot() async {
    final p = await SharedPreferences.getInstance();
    return {
      for (final k in _ints) k: p.getInt(k) ?? 0,
      for (final k in _strings) k: ?p.getString(k),
      for (final k in _lists) k: p.getStringList(k) ?? const <String>[],
      for (final k in _maps.keys) k: jsonDecode(p.getString(k) ?? '{}'),
      'adsAt': [for (final a in p.getStringList('adsAt') ?? const <String>[]) int.parse(a)],
      'friends': jsonDecode(p.getString('friends') ?? '[]'),
    };
  }

  static String _hash(Map<String, dynamic> s) => sha256.convert(utf8.encode(jsonEncode(s))).toString();

  /// ضيف جديد ما سوى شي: ما يحتاج نسأله أي تقدم يبي
  static bool untouched(Map<String, dynamic> s) =>
      (s['stats'] as Map).isEmpty && (s['onlineStats'] as Map).isEmpty && (s['owned'] as List).isEmpty && (s['ghawazi'] as int) <= Wallet.startBalance;

  /// تقدم من السيرفر ينحط بالجهاز
  Future<void> _restore(Map<String, dynamic> s, {bool clearGame = true}) async {
    final p = await SharedPreferences.getInstance();
    Future<void> put(String k, Object? v) async {
      switch (v) {
        case null:
          await p.remove(k);
        case int():
          await p.setInt(k, v);
        case String():
          await p.setString(k, v);
        case List():
          await p.setStringList(k, [for (final x in v) '$x']);
      }
    }

    for (final k in _ints) {
      // ما استلم هدية من قبل: يتصرف مثل الجديد
      await put(k, (k == 'giftAt' || k == 'birthYear') && (s[k] ?? 0) == 0 ? null : s[k]);
    }
    for (final k in _strings) {
      await put(k, s[k]);
    }
    for (final k in [..._lists, 'adsAt']) {
      await put(k, s[k] ?? const []);
    }
    for (final k in [..._maps.keys, 'friends']) {
      await put(k, jsonEncode(s[k] ?? (k == 'friends' ? [] : {})));
    }
    if (clearGame) {
      for (final k in _gameKeys) {
        await p.remove(k);
      }
    }
    await _reload();
    _last = _hash(await snapshot());
    await p.setString('accLast', _last!);
  }

  Future<void> _reload() async {
    await Wallet.instance.load();
    await Progress.instance.load();
    await Friends.instance.load();
    await Age.instance.load();
    final c = _client;
    if (c == null) return;
    await c.loadPrefs();
    c.startFriends(); // السيرفر يعرف الاسم والكود الجديد
  }

  /// طلع من الحساب: الجهاز يرجع ضيف جديد (التقدم محفوظ بالحساب)
  Future<void> _wipe({required bool keepName}) async {
    final p = await SharedPreferences.getInstance();
    for (final k in [..._ints, ..._strings, ..._lists, ..._maps.keys, 'adsAt', 'friends', ..._gameKeys]) {
      if (keepName && k == 'name') continue;
      await p.remove(k);
    }
    await _forget();
    await _reload();
  }

  /// ننسى الجلسة بس (التقدم يبقى بالجهاز)
  Future<void> _forget() async {
    final p = await SharedPreferences.getInstance();
    for (final k in ['accSession', 'accRev', 'accLast', 'accProviders']) {
      await p.remove(k);
    }
    _session = null;
    _last = null;
    _rev = 0;
    _inFlight = false;
    providers = const [];
    conflict = null;
    deleteAt = null;
    working = false;
    saved = true;
    state = AccountState.guest;
    notifyListeners();
  }

  Future<void> _store() async {
    final p = await SharedPreferences.getInstance();
    if (_session != null) await p.setString('accSession', _session!);
    await p.setInt('accRev', _rev);
    await p.setStringList('accProviders', providers);
    if (_last != null) await p.setString('accLast', _last!);
  }

  // ---------- البداية والاتصال ----------
  Future<void> load(GameClient client) async {
    _client = client;
    final p = await SharedPreferences.getInstance();
    _session = p.getString('accSession');
    _rev = p.getInt('accRev') ?? 0;
    _last = p.getString('accLast');
    providers = p.getStringList('accProviders') ?? const [];
    state = _session == null ? AccountState.guest : AccountState.waiting;
    Friends.instance
      ..onAccount = onMessage
      ..onLink = _onLink;
    Wallet.instance.addListener(_changed);
    Progress.instance.addListener(_changed);
    Friends.instance.addListener(_changed);
    client.addListener(_changed);
    _watch?.cancel();
    _watch = Timer.periodic(const Duration(seconds: 20), (_) => _changed());
  }

  void _send(Map<String, dynamic> m) => Friends.instance.send(m);

  void _onLink(bool up) {
    _connected = up;
    if (!up) {
      _inFlight = false;
      if (working) _fail(tr('انقطع النت، حاول مرة ثانية'));
      if (state == AccountState.on) state = AccountState.waiting;
    } else if (_session != null) {
      _send({'t': 'resume', 'session': _session});
    }
    notifyListeners();
  }

  void retry() {
    if (_session == null) return;
    _connected ? _send({'t': 'resume', 'session': _session}) : notifyListeners();
  }

  // تغيّر شي: نحفظه بعد ما يهدا
  void _changed() {
    if (!signedIn) return;
    _soon?.cancel();
    _soon = Timer(const Duration(seconds: 2), push);
  }

  /// نرسل التقدم إذا تغيّر
  Future<void> push() async {
    if (state != AccountState.on || conflict != null || deleteAt != null || _inFlight) return;
    final s = await snapshot();
    final h = _hash(s);
    if (h == _last) return _savedNow();
    if (state != AccountState.on || _inFlight) return;
    _inFlight = true;
    _sentHash = h;
    saved = false;
    notifyListeners();
    _send({'t': 'accountSave', 'rev': _rev, 'save': s});
  }

  void _savedNow() {
    if (!saved) {
      saved = true;
      notifyListeners();
    }
    final f = _afterSave;
    _afterSave = null;
    f?.call();
  }

  Future<void> onMessage(Map<String, dynamic> m) async {
    switch (m['t']) {
      case 'hello':
        _server = (m['login'] as Map?)?.cast<String, dynamic>() ?? const {};
        _client?.oldVersion = (m['update'] as Map?)?.cast<String, dynamic>(); // نسختي قديمة؟ (تنشال لو السيرفر خفّف)
        notifyListeners();
      case 'loginNonce':
        _nonce?.complete(m['nonce'] as String);
        _nonce = null;
      case 'account':
        if (m['ok'] != true) return _refused(m['error'] as String?);
        final fresh = m['fresh'] == true;
        if (m['session'] is String) _session = m['session'] as String;
        providers = (m['providers'] as List).cast<String>();
        working = false;
        state = AccountState.on;
        final rev = m['rev'] as int, save = (m['save'] as Map?)?.cast<String, dynamic>();
        if (m['deleteAt'] != null) {
          _rev = rev;
          deleteAt = m['deleteAt'] as int;
          await _store();
          return notifyListeners();
        }
        deleteAt = null;
        final local = await snapshot();
        final dirty = _hash(local) != _last;
        if (save == null) {
          // حساب جديد: تقدم الضيف يصير تقدمه
          _rev = rev;
          _last = null;
        } else if (!fresh && rev < _rev) {
          // السيرفر طاح قبل ما يحفظ آخر شي: اللي عندنا أحدث، نرسله من جديد
          _rev = rev;
          _last = null;
        } else if (fresh ? untouched(local) : rev != _rev && !dirty) {
          _rev = rev;
          await _restore(save);
        } else if (fresh || rev != _rev) {
          conflict = {'rev': rev, 'save': save};
        }
        await _store();
        notifyListeners();
        await push();
      case 'accountSaved':
        _inFlight = false;
        if (m['error'] == 'conflict') {
          conflict = {'rev': m['rev'], 'save': m['save']};
          return notifyListeners();
        }
        if (m['error'] != null) return notifyListeners();
        _rev = m['rev'] as int;
        _last = _sentHash;
        if (m['adjusted'] == true) await _restore((m['save'] as Map).cast<String, dynamic>(), clearGame: false);
        await _store();
        await push(); // لو تغيّر شي وقت الحفظ
      case 'loggedOut':
        if (_ignoreLogout) {
          _ignoreLogout = false;
          return;
        }
        await _wipe(keepName: true);
      case 'accountDeleting':
        await _wipe(keepName: false);
        final d = DateTime.fromMillisecondsSinceEpoch(m['at'] as int);
        _client?.say(trf('حسابك توقف، وبينحذف نهائي بتاريخ {0}. لو غيّرت رايك سجّل دخول قبلها.', ['${d.year}/${d.month}/${d.day}']));
    }
  }

  Future<void> _refused(String? error) async {
    working = false;
    switch (error) {
      case 'busy' when _session != null:
        state = AccountState.busy;
      case 'busy':
        _client?.say(tr('حسابك مفتوح على جهاز ثاني، اطلع منه أول وحاول مرة ثانية'));
      case 'session':
        // الجلسة انتهت: التقدم يبقى بالجهاز، وإذا سجل دخول نسأله أي تقدم يبي
        final had = _session != null;
        await _forget();
        if (had) _client?.say(tr('طلعت من حسابك، سجّل دخول مرة ثانية'));
      default:
        _client?.say(tr('ما نجح تسجيل الدخول، حاول مرة ثانية'));
    }
    notifyListeners();
  }

  void _fail(String text) {
    working = false;
    _nonce = null;
    _client?.say(text);
    notifyListeners();
  }

  // ---------- اللاعب يختار ----------
  /// عنده تقدمين: ياخذ تقدم الحساب، أو تقدم هالجهاز (والثاني ينمسح)
  Future<void> choose({required bool account}) async {
    final c = conflict;
    if (c == null) return;
    conflict = null;
    _rev = c['rev'] as int;
    if (account) {
      await _restore((c['save'] as Map).cast<String, dynamic>());
    } else {
      _last = null;
    }
    await _store();
    notifyListeners();
    await push();
  }

  /// تراجع عن الاختيار: يطلع من الحساب ويبقى ضيف بتقدمه
  Future<void> cancelSignIn() async {
    _send({'t': 'logout'});
    _ignoreLogout = true;
    await _forget();
  }

  bool _ignoreLogout = false;

  void undoDelete() => _send({'t': 'cancelDelete'});

  // ---------- تسجيل الدخول والخروج والحذف ----------
  /// يجيب التوكن من Google أو Apple (الاختبارات تبدّله)
  @visibleForTesting
  Future<Credential?> Function(String provider)? debugCredential;

  bool _googleReady = false;

  Future<Credential?> _credential(String provider) async {
    if (debugCredential != null) return debugCredential!(provider);
    switch (provider) {
      case 'google':
        if (!_googleReady) {
          await GoogleSignIn.instance.initialize(clientId: _ios ? _googleIosId : null, serverClientId: _googleServerId);
          _googleReady = true;
        }
        final a = await GoogleSignIn.instance.authenticate();
        final t = a.authentication.idToken;
        return t == null ? null : (idToken: t, authCode: null, redirectUri: null);
      case 'apple':
        // السيرفر يعطينا رقم لمرة وحدة، وأبل تختمه داخل التوكن
        final wait = _nonce = Completer<String>();
        _send({'t': 'loginStart'});
        final nonce = await wait.future.timeout(const Duration(seconds: 10));
        final base = _client!.privacyUrl;
        final redirect = base.replace(path: '/apple-callback');
        final c = await SignInWithApple.getAppleIDCredential(
          scopes: const [], // ما نطلب الاسم ولا البريد
          nonce: sha256.convert(utf8.encode(nonce)).toString(),
          webAuthenticationOptions: _android ? WebAuthenticationOptions(clientId: _appleServiceId, redirectUri: redirect) : null,
        );
        final t = c.identityToken;
        return t == null ? null : (idToken: t, authCode: c.authorizationCode, redirectUri: _android ? redirect.toString() : null);
      default:
        return (idToken: 'tester', authCode: null, redirectUri: null);
    }
  }

  Future<void> signIn(String provider) async {
    if (working || signedIn || _client?.room != null || Age.instance.child) return;
    if (!_connected) return _client?.say(tr('تسجيل الدخول يحتاج نت'));
    working = true;
    notifyListeners();
    try {
      final c = await _credential(provider);
      if (!working) return; // انقطع النت بالنص
      if (c == null) return _fail(tr('ما نجح تسجيل الدخول، حاول مرة ثانية'));
      _send({'t': 'login', 'provider': provider, 'idToken': c.idToken, 'authCode': ?c.authCode, 'redirectUri': ?c.redirectUri});
      Timer(const Duration(seconds: 20), () {
        if (working && state == AccountState.guest) _fail(tr('ما نجح تسجيل الدخول، حاول مرة ثانية'));
      });
    } on GoogleSignInException catch (e) {
      e.code == GoogleSignInExceptionCode.canceled ? _quiet() : _fail(tr('ما نجح تسجيل الدخول، حاول مرة ثانية'));
    } on SignInWithAppleAuthorizationException catch (e) {
      e.code == AuthorizationErrorCode.canceled ? _quiet() : _fail(tr('ما نجح تسجيل الدخول، حاول مرة ثانية'));
    } catch (_) {
      _fail(tr('ما نجح تسجيل الدخول، حاول مرة ثانية'));
    }
  }

  void _quiet() {
    working = false;
    notifyListeners();
  }

  /// الخروج: نتأكد إن كل شي انحفظ أول
  Future<void> signOut() async {
    if (working || _client?.room != null) return;
    if (state == AccountState.busy) {
      if (_hash(await snapshot()) != _last) return _client?.say(tr('فيه تقدم ما انحفظ، اطلع من الجهاز الثاني أول'));
      return _wipe(keepName: true);
    }
    if (state != AccountState.on) return _client?.say(tr('تسجيل الخروج يحتاج نت، عشان ينحفظ تقدمك'));
    working = true;
    notifyListeners();
    _afterSave = () => _send({'t': 'logout'});
    await push();
  }

  Future<void> deleteAccount() async {
    if (working || _client?.room != null) return;
    if (state != AccountState.on) return _client?.say(tr('حذف الحساب يحتاج نت'));
    working = true;
    notifyListeners();
    _send({'t': 'deleteAccount', 'confirm': true});
  }
}
