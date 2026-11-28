import 'dart:async';
import 'dart:convert';

import 'avatars.dart';
import 'bot.dart' as bot;
import 'engine.dart';

/// التدريب داخل الجهاز (بدون نت): لاعب مع البوتات بدون وقت.
/// يستقبل نفس أوامر السيرفر ويرسل نفس رسائله (room / state / signal / error)، فباقي اللعبة ما تفرّق
class LocalPractice {
  // نفس أوقات السيرفر
  static const botDelay = Duration(milliseconds: 900), trickPause = Duration(milliseconds: 2400), dealPause = Duration(milliseconds: 2800);
  static const nextRoundDelay = Duration(milliseconds: 7200), lastCard = Duration(milliseconds: 300), majburTalk = Duration(milliseconds: 1200);

  final int mode;
  final bool signals;
  final String code;
  final void Function(String raw) send;
  late Match game;
  late final List<Map<String, Object?>> _seats;
  Timer? _timer;

  LocalPractice({required this.mode, required this.signals, required this.code, required String name, String? char, required this.send, Rng? rng}) {
    final ids = characterNames.keys.toList();
    final mine = ids.contains(char) ? char! : (ids..shuffle()).first;
    final free = ids.where((id) => id != mine).toList()..shuffle();
    _seats = [
      {'name': name, 'bot': false, 'connected': true, 'char': mine},
      for (final id in free.take(mode - 1)) {'name': characterNames[id], 'bot': true, 'connected': true, 'char': id},
    ];
    _newMatch(rng);
  }

  void _newMatch([Rng? rng]) => game = Match(players: mode, winScore: 34, signals: signals, rng: rng);

  void start() {
    _schedule();
    _broadcast();
  }

  void dispose() => _timer?.cancel();

  void _emit(Map<String, Object?> m) => send(jsonEncode(m));

  void _broadcast() {
    // إشارة جوكر تحددت مع الورقة: توصل قبل الحالة
    final resolved = game.resolvedSignal;
    if (resolved != null) {
      game.resolvedSignal = null;
      _emit({'t': 'signal', ...resolved});
    }
    _emit({
      't': 'room', 'code': code, 'mode': mode, 'started': true, 'winScore': 34, 'search': false, 'searchMsLeft': null,
      'practice': true, 'signals': signals, 'stake': null, 'stakes': null, 'seats': _seats, 'you': 0, 'isHost': true,
    });
    _emit({'t': 'state', 'view': {...game.viewFor(0), 'turnMsLeft': null}});
  }

  void _after(Duration d, void Function() run) => _timer = Timer(d, () {
        run();
        _schedule();
        _broadcast();
      });

  void _schedule() {
    _timer?.cancel();
    final g = game;
    if (g.phase == 'roundEnd') return _after(nextRoundDelay, g.nextRound);
    final int seat;
    switch (g.phase) {
      case 'bawanOffer' || 'trump':
        seat = g.buyer!;
      case 'bidding' || 'playing':
        seat = g.turn;
      default:
        return;
    }
    var pause = Duration.zero;
    if (g.phase == 'playing' && g.trick.isEmpty && g.lastTrick != null && g.trickNo > 0) pause += trickPause;
    if (g.phase == 'bidding' && g.bids.isEmpty) pause += dealPause;
    if (g.phase == 'trump' && g.majbur) pause += majburTalk;
    void act() {
      final a = bot.decide(g, seat);
      if (a != null) bot.applyAction(g, seat, a);
    }

    if (seat != 0) return _after(botDelay + pause, act);
    // آخر ورقة باليد ما فيها خيار، فتنرمى لحالها
    if (g.phase == 'playing' && g.hands[0].length == 1) return _after(lastCard + pause, act);
  }

  /// أمر من اللاعب (نفس أوامر السيرفر)
  void handle(Map<String, dynamic> m) {
    try {
      switch (m['t']) {
        case 'bid':
          game.bid(0, m['value'] as Object);
        case 'trump':
          game.chooseTrump(0, m['suit'] as String?);
        case 'play':
          game.playCard(0, m['card'] as String?);
        case 'bawan':
          game.answerBawan(0, m['accept'] == true);
        case 'signal':
          final sig = game.signal(0, (m['suits'] as List).cast<String>());
          if ((sig['suits'] as List).isNotEmpty) _emit({'t': 'signal', ...sig});
          return _broadcast();
        case 'rematch':
          if (game.phase != 'matchEnd') throw const IllegalMove('للمضيف بعد نهاية المباراة');
          _newMatch();
        default:
          return; // الباقي ما له معنى بالتدريب
      }
    } on IllegalMove catch (e) {
      return _emit({'t': 'error', 'msg': e.msg});
    }
    _schedule();
    _broadcast();
  }
}
