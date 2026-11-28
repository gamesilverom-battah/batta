// محرك القوانين داخل التطبيق (للتدريب بدون نت): نفس server/src/engine.js بالضبط.
// أي تعديل بالقوانين لازم يصير بالاثنين. test/engine_parity_test.dart يتأكد إنهم نفس الشي.
import 'dart:math';

const suits = ['S', 'H', 'D', 'C'];
const blue = 'JB', grey = 'JG', jokerSignal = 'J', majburBid = 'majbur';
const tricksPerRound = 9, greyPenaltyPoints = 15, greyDeadline = 3, bawanBid = 9, maxSignalsPerTurn = 5;
const _suitBias = 0.4;

typedef Rng = double Function();
typedef Played = ({int seat, String card});

class IllegalMove implements Exception {
  final String msg;
  const IllegalMove(this.msg);
}

int teamOf(int seat) => seat % 2;
bool isJoker(String card) => card == blue || card == grey;
int rankOf(String card) => int.parse(card.split('-')[1]);
String suitOf(String card, String? trump) => isJoker(card) ? trump! : card.split('-')[0];
int power(String card) => card == blue ? 100 : card == grey ? 99 : rankOf(card);

int _lowestRank(String suit, int players) => players != 4 ? 2 : (suit == 'C' || suit == 'H' ? 7 : 6);

List<String> newDeck(int players) => [
      blue,
      grey,
      for (final s in suits)
        for (var r = _lowestRank(s, players); r <= 14; r++) '$s-$r',
    ];

List<List<String>> deal(Rng rng, int players) {
  final pool = newDeck(players);
  for (var i = pool.length - 1; i > 0; i--) {
    final j = (rng() * (i + 1)).floor();
    final t = pool[i];
    pool[i] = pool[j];
    pool[j] = t;
  }
  final hands = List.generate(players, (_) => <String>[]);
  for (var r = 0; r < tricksPerRound; r++) {
    for (final hand in hands) {
      var idx = pool.length - 1;
      if (hand.isNotEmpty && rng() < _suitBias) {
        final counts = <String, int>{};
        for (final c in hand) {
          if (!isJoker(c)) counts[c[0]] = (counts[c[0]] ?? 0) + 1;
        }
        String? top;
        for (final e in counts.entries) {
          if (top == null || e.value > counts[top]!) top = e.key;
        }
        final found = top == null ? -1 : pool.indexWhere((c) => c[0] == top && !isJoker(c));
        if (found >= 0) idx = found;
      }
      hand.add(pool.removeAt(idx));
    }
  }
  return hands;
}

Map<String, Object?> _cardJson(Played t) => {'seat': t.seat, 'card': t.card};

class Trick {
  final List<Played> cards;
  final int winner;
  const Trick(this.cards, this.winner);
  Map<String, Object?> toJson() => {'cards': [for (final t in cards) _cardJson(t)], 'winner': winner};
}

int trickWinner(List<Played> trick, String trump) {
  final led = suitOf(trick[0].card, trump);
  var best = trick[0];
  for (final t in trick.skip(1)) {
    final ts = suitOf(t.card, trump), bs = suitOf(best.card, trump);
    final tTrump = ts == trump, bTrump = bs == trump;
    if (tTrump && !bTrump) {
      best = t;
    } else if (tTrump == bTrump && ts == bs && power(t.card) > power(best.card)) {
      best = t;
    } else if (!tTrump && !bTrump && ts == led && bs != led) {
      best = t;
    }
  }
  return best.seat;
}

class Match {
  final int players, winScore;
  final bool signals;
  final Rng rng;
  String phase = 'bidding';
  final List<int> scores = [0, 0];
  late int khabis;
  int round = 0;
  int? winner;
  String? winReason;
  Map<String, Object?>? lastRound;
  final List<Map<String, Object?>> history = [];

  late List<List<String>> hands;
  List<({int seat, Object bid})> bids = [];
  int currentBid = 0;
  int? buyer;
  bool majbur = false;
  String? trump;
  bool madmoon = false;
  late int turn;
  List<Played> trick = [];
  int trickNo = 0;
  List<int> tricksWon = [0, 0];
  bool greyPlayed = false, bluePlayed = false;
  late int greyHolder;
  bool bawan = false;
  Trick? lastTrick;
  List<String> played = [];
  List<Trick> tricks = [];
  int signalsThisTurn = 0;
  int? bothJokerSignal;
  Map<String, Object?>? resolvedSignal;
  List<({int seat, String suit, int trick})> suitSignals = [];

  Match({this.players = 6, this.winScore = 54, this.signals = true, Rng? rng}) : rng = rng ?? Random().nextDouble {
    khabis = (this.rng() * players).floor();
    _startRound();
  }

  int get minBid => signals ? 6 : 5;
  int _next(int seat) => (seat + 1) % players;

  void _startRound() {
    round += 1;
    phase = 'bidding';
    hands = deal(rng, players);
    bids = [];
    currentBid = 0;
    buyer = null;
    majbur = false;
    trump = null;
    madmoon = false;
    turn = _next(khabis);
    trick = [];
    trickNo = 0;
    tricksWon = [0, 0];
    greyPlayed = false;
    bluePlayed = false;
    greyHolder = hands.indexWhere((h) => h.contains(grey));
    bawan = false;
    lastTrick = null;
    played = [];
    tricks = [];
    signalsThisTurn = 0;
    bothJokerSignal = null;
    resolvedSignal = null;
    suitSignals = [];
  }

  List<Object> legalBids(int seat) {
    if (phase != 'bidding' || turn != seat) return const [];
    return [
      seat == khabis && buyer == null ? majburBid : 'pass',
      for (var b = max(minBid, currentBid + 1); b <= bawanBid; b++) b,
    ];
  }

  void bid(int seat, Object value) {
    if (!legalBids(seat).contains(value)) throw const IllegalMove('مزايدة غير مسموحة');
    bids.add((seat: seat, bid: value));
    if (value == majburBid) {
      currentBid = minBid;
      buyer = seat;
      majbur = true;
    } else if (value != 'pass') {
      currentBid = value as int;
      buyer = seat;
    }
    if (!(value == bawanBid || seat == khabis)) {
      turn = _next(seat);
      return;
    }
    bawan = currentBid == bawanBid;
    phase = 'trump';
    turn = buyer!;
  }

  void chooseTrump(int seat, String? suit) {
    if (phase != 'trump' || seat != buyer) throw const IllegalMove('مو دورك تختار الحكم');
    if (!suits.contains(suit)) throw const IllegalMove('نوع غير معروف');
    trump = suit;
    final hand = hands[buyer!];
    madmoon = hand.contains(blue) && hand.contains(grey);
    phase = 'playing';
    turn = _next(buyer!);
    signalsThisTurn = 0;
  }

  bool blueLosesMatch(int seat) => !greyPlayed && !(madmoon && seat == buyer);

  List<String> legalCards(int seat) {
    if (phase != 'playing' || turn != seat) return const [];
    final hand = hands[seat];
    if (trick.isEmpty) {
      final canLeadGrey = madmoon && seat == buyer && bluePlayed;
      var options = [for (final c in hand) if (!isJoker(c) || (c == grey && canLeadGrey)) c];
      if (currentBid == 8 && trickNo == 0) {
        final trumps = [for (final c in options) if (suitOf(c, trump) == trump) c];
        if (trumps.isNotEmpty) options = trumps;
      }
      return options.isNotEmpty ? options : [...hand];
    }
    if (trick[0].card == grey) return [...hand];
    final led = suitOf(trick[0].card, trump);
    final follow = [for (final c in hand) if (!isJoker(c) && suitOf(c, trump) == led) c];
    if (follow.isEmpty) return [...hand];
    for (final j in [grey, blue]) {
      if (hand.contains(j)) follow.add(j);
    }
    return follow;
  }

  void playCard(int seat, String? card) {
    if (card == null || !legalCards(seat).contains(card)) throw const IllegalMove('ما تقدر تلعب هالورقة');
    hands[seat].remove(card);
    trick.add((seat: seat, card: card));
    signalsThisTurn = 0;
    if (bothJokerSignal == seat) {
      bothJokerSignal = null;
      resolvedSignal = {'seat': seat, 'suits': [jokerSignal], 'big': card == grey};
    }
    if (card == blue && trick.length == 1) {
      bluePlayed = true;
      return _endRound({'type': 'blueStuck', 'team': 1 - teamOf(seat), 'matchWin': true, 'offender': seat});
    }
    if (card == blue) {
      final loses = blueLosesMatch(seat);
      bluePlayed = true;
      if (loses) return _endRound({'type': 'blueEarly', 'team': 1 - teamOf(seat), 'matchWin': true, 'offender': seat});
    }
    if (card == grey) greyPlayed = true;
    if (trick.length < players) {
      turn = _next(seat);
      return;
    }
    final w = trickWinner(trick, trump!);
    tricksWon[teamOf(w)] += 1;
    trickNo += 1;
    lastTrick = Trick(trick, w);
    tricks.add(lastTrick!);
    played.addAll(trick.map((t) => t.card));
    trick = [];
    turn = w;
    _resolveAfterTrick();
  }

  void _resolveAfterTrick() {
    final bidTeam = teamOf(buyer!), opp = 1 - bidTeam;
    if (trickNo == greyDeadline && !greyPlayed && !(madmoon && bluePlayed)) {
      return _endRound({'type': 'greyPenalty', 'team': 1 - teamOf(greyHolder), 'points': greyPenaltyPoints, 'offender': greyHolder});
    }
    if (bawan) {
      if (tricksWon[opp] > 0) return _endRound({'type': 'bawanFail', 'team': opp, 'matchWin': true, 'breaker': lastTrick!.winner});
      if (tricksWon[bidTeam] == tricksPerRound) return _endRound({'type': 'bawanWin', 'team': bidTeam, 'matchWin': true});
      return;
    }
    final need = currentBid;
    if (tricksWon[bidTeam] >= need) return _endRound({'type': 'made', 'team': bidTeam, 'points': majbur ? minBid : need});
    if (tricksWon[opp] > tricksPerRound - need) return _endRound({'type': 'failed', 'team': opp, 'points': majbur ? minBid : need * 2});
    if (!majbur && tricksWon[opp] == 0 && tricksWon[bidTeam] == need - 1) phase = 'bawanOffer';
  }

  void answerBawan(int seat, bool accept) {
    if (phase != 'bawanOffer' || seat != buyer) throw const IllegalMove('مو وقت الباون');
    bawan = accept;
    phase = 'playing';
  }

  void _endRound(Map<String, Object?> result) {
    final team = result['team'] as int;
    if (result['matchWin'] == true) {
      winner = team;
      winReason = result['type'] as String;
    } else {
      scores[team] += result['points'] as int;
      if (scores[team] >= winScore) {
        winner = team;
        winReason = 'score';
      }
    }
    lastRound = {...result, 'buyer': buyer, 'bid': currentBid, 'majbur': majbur, 'tricksWon': [...tricksWon]};
    history.add({...lastRound!, 'round': round, 'scores': [...scores]});
    final k = teamOf(khabis);
    if (scores[k] > scores[1 - k]) khabis = _next(khabis);
    phase = winner == null ? 'roundEnd' : 'matchEnd';
  }

  void nextRound() {
    if (phase != 'roundEnd') throw const IllegalMove('الجولة ما خلصت');
    _startRound();
  }

  bool _isBuyerMate(int seat) => buyer != null && seat != buyer && teamOf(seat) == teamOf(buyer!);

  bool canSignalJoker(int seat) {
    if (!signals || !_isBuyerMate(seat)) return false;
    final hand = hands[seat];
    if (!hand.any(isJoker)) return false;
    if (hand.contains(blue) && hand.contains(grey)) return true;
    return !(hand.contains(blue) && !greyPlayed);
  }

  bool canSignal(int seat) => signals && phase == 'playing' && turn == seat && signalsThisTurn < maxSignalsPerTurn;

  Map<String, Object?> signal(int seat, List<String> list0) {
    if (!canSignal(seat)) throw const IllegalMove('الإشارة قبل لعب ورقتك بس');
    final list = {...list0}.toList();
    if (list.isEmpty || list.any((s) => !suits.contains(s) && s != jokerSignal)) throw const IllegalMove('إشارة غير معروفة');
    if (list.contains(jokerSignal) && !canSignalJoker(seat)) throw const IllegalMove('ما تقدر تستخدم إشارة الجوكر');
    signalsThisTurn += 1;
    for (final s in list) {
      if (suits.contains(s)) suitSignals.add((seat: seat, suit: s, trick: trickNo));
    }
    final hand = hands[seat];
    if (list.contains(jokerSignal) && hand.contains(blue) && hand.contains(grey)) {
      bothJokerSignal = seat;
      return {'seat': seat, 'suits': [for (final s in list) if (s != jokerSignal) s], 'big': false};
    }
    return {'seat': seat, 'suits': list, 'big': list.contains(jokerSignal) && hand.contains(blue)};
  }

  /// نفس viewFor بالسيرفر (ونفس ترتيب المفاتيح)
  Map<String, Object?> viewFor(int seat) => {
        'seat': seat,
        'players': players,
        'winScore': winScore,
        'team': teamOf(seat),
        'phase': phase,
        'round': round,
        'scores': scores,
        'khabis': khabis,
        'turn': turn,
        'hand': sortHand(hands[seat]),
        'handCounts': [for (final h in hands) h.length],
        'bids': [for (final b in bids) {'seat': b.seat, 'bid': b.bid}],
        'currentBid': currentBid,
        'buyer': buyer,
        'majbur': majbur,
        'trump': trump,
        'madmoon': madmoon && bluePlayed,
        'bluePlayed': bluePlayed,
        'bawan': bawan,
        'trick': [for (final t in trick) _cardJson(t)],
        'trickNo': trickNo,
        'tricksWon': tricksWon,
        'greyPlayed': greyPlayed,
        'lastTrick': lastTrick?.toJson(),
        'lastRound': lastRound,
        'history': history,
        'winner': winner,
        'winReason': winReason,
        'legalBids': legalBids(seat),
        'legalCards': legalCards(seat),
        'blueLoses': phase == 'playing' && blueLosesMatch(seat),
        'signals': signals,
        'minBid': minBid,
        'canSignal': canSignal(seat),
        'canSignalJoker': canSignalJoker(seat),
        'hasJoker': _isBuyerMate(seat) && hands[seat].any(isJoker),
        'bawanOffer': phase == 'bawanOffer' && seat == buyer,
      };
}

List<String> sortHand(List<String> hand) {
  bool has(String s) => hand.any((c) => !isJoker(c) && c[0] == s);
  final reds = ['H', 'D'].where(has).toList(), blacks = ['C', 'S'].where(has).toList();
  final (first, second) = reds.length >= blacks.length ? (reds, blacks) : (blacks, reds);
  final seq = [
    for (var i = 0; i < first.length; i++) ...[first[i], if (i < second.length) second[i]],
  ];
  int order(String c) => isJoker(c) ? 1000 + (c == blue ? 0 : 1) : seq.indexOf(c[0]) * 100 - rankOf(c);
  return [...hand]..sort((a, b) => order(a) - order(b));
}
