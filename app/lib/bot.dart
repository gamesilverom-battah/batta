// البوت داخل التطبيق (للتدريب بدون نت): نفس server/src/bot.js بالضبط، وأي تعديل لازم يصير بالاثنين.
// البوت ما يشوف إلا أوراقه والأوراق اللي نزلت على الطاولة. (شرح كل قاعدة بملف السيرفر)
import 'dart:math';

import 'engine.dart';

typedef BotAction = ({String type, Object value});

List<String> _of(List<String> hand, String s) => [for (final c in hand) if (!isJoker(c) && c[0] == s) c];

String _bestSuit(List<String> hand) {
  var best = suits[0], bestScore = -1;
  for (final s in suits) {
    final cards = _of(hand, s);
    final score = cards.length * 2 + cards.where((c) => rankOf(c) >= 12).length;
    if (score > bestScore) {
      bestScore = score;
      best = s;
    }
  }
  return best;
}

int _strength(String card, String? trump) => isJoker(card) ? 1000 + power(card) : (card[0] == trump ? 100 : 0) + rankOf(card);
String _lowest(List<String> cards, String? trump) => cards.reduce((a, b) => _strength(b, trump) < _strength(a, trump) ? b : a);
String _highest(List<String> cards, String? trump) => cards.reduce((a, b) => _strength(b, trump) > _strength(a, trump) ? b : a);

Object _decideBid(Match state, int seat) {
  final hand = state.hands[seat];
  final longest = suits.map((s) => _of(hand, s).length).reduce(max);
  final legal = state.legalBids(seat);
  if (longest >= 7 && state.buyer != null && state.buyer != seat) {
    if (teamOf(state.buyer!) == teamOf(seat)) return legal.contains('pass') ? 'pass' : legal[0];
    if (state.currentBid == 6 && legal.contains(7)) return 7;
  }
  if (legal.contains(majburBid)) return majburBid;
  return longest >= 6 && legal.contains(6) ? 6 : 'pass';
}

String _decidePlay(Match state, int seat) {
  final trump = state.trump!;
  final hand = state.hands[seat];
  final myTeam = teamOf(seat);
  final trick = state.trick;
  var legal = state.legalCards(seat);
  if (state.blueLosesMatch(seat) && legal.length > 1) legal = [for (final c in legal) if (c != blue) c];
  // الخصم شاري 8 وأول لمّة انفتحت بحكم: خصوم الشاري ما يرمون خال الحكم ولا الجوكر الصغير، يرمون أصغر حكم
  if (trick.isNotEmpty && !isJoker(trick[0].card) && trick[0].card[0] == trump && state.trickNo == 0 && state.currentBid == 8 && teamOf(state.buyer!) != myTeam) {
    final ace = '$trump-14';
    if (hand.contains(grey) && legal.contains(ace)) return ace; // معه الجوكر الصغير والخال: الخال
    final low = [for (final c in legal) if (!isJoker(c) && c[0] == trump && c != ace) c];
    if (low.isNotEmpty) return _lowest(low, trump);
    final rest = [for (final c in legal) if (!isJoker(c) && c != ace) c];
    if (rest.isNotEmpty) return _lowest(rest, trump);
    if (legal.contains(ace)) return ace;
  }

  int winnerNow() => trickWinner(trick, trump);
  String winningCard() {
    final w = winnerNow();
    return trick.firstWhere((t) => t.seat == w).card;
  }

  final mateWinning = trick.isNotEmpty && winnerNow() != seat && teamOf(winnerNow()) == myTeam;
  bool wins(String card) => trickWinner([...trick, (seat: seat, card: card)], trump) == seat;

  final deadlineOpen = !state.greyPlayed && !(state.madmoon && state.bluePlayed);
  final lastChance = state.trickNo == greyDeadline - 1;

  if (deadlineOpen && state.trickNo == 1 && trick.isNotEmpty && hand.contains(grey) && legal.contains(grey)) {
    final plainNow = [for (final c in legal) if (!isJoker(c)) c];
    if (plainNow.isNotEmpty && plainNow.every(wins)) return grey;
    legal = [for (final c in legal) if (isJoker(c) || !wins(c)) c];
  }
  final seenNow = {...state.played, ...trick.map((t) => t.card)};
  bool isTopLeft(String card) {
    for (var r = rankOf(card) + 1; r <= 14; r++) {
      if (!seenNow.contains('${card[0]}-$r') && !hand.contains('${card[0]}-$r')) return false;
    }
    return true;
  }

  final others = [for (final c in hand) if (!isJoker(c)) c];
  if (deadlineOpen && !state.madmoon && state.trickNo == 0 && trick.isNotEmpty && hand.contains(grey) && legal.contains(grey)) {
    if (others.isNotEmpty && others.every((c) => c[0] == trump || isTopLeft(c) || rankOf(c) >= 11)) return grey;
  }

  final first = trick.isEmpty ? null : trick[0];
  final ledTrump = first != null && !isJoker(first.card) && first.card[0] == trump;
  if (first != null && seat != state.buyer && teamOf(state.buyer!) == myTeam && state.currentBid == 8 &&
      teamOf(first.seat) != myTeam && ledTrump && !(deadlineOpen && lastChance) && legal.length > 1) {
    if (!seenNow.contains('$trump-14')) legal = [for (final c in legal) if (c != grey) c];
  }

  final bigSide = others.where((c) => c[0] != trump).every((c) => isTopLeft(c) || rankOf(c) >= 11);
  final blueRisk = hand.contains(blue) &&
      ((others.isNotEmpty && others.every(isTopLeft)) ||
          (others.isNotEmpty && bigSide) ||
          (hand.length == 2 && trick.isNotEmpty && others.length == 1 && wins(others[0])));
  final greyRisk = hand.contains(grey) && deadlineOpen && state.trickNo >= 1;
  if (trick.any((t) => t.card == grey && t.seat != seat && teamOf(t.seat) == myTeam) && legal.any((c) => c != blue)) {
    legal = [for (final c in legal) if (c != blue) c];
  }
  List<String> keepJokers() => [
        for (final c in legal)
          if ((c != blue || blueRisk) && (c != grey || (deadlineOpen && lastChance))) c,
      ];

  // زميله ماسك اللمّة بحكم والخصوم خلص حكمهم: ما يرمي الجوكر
  if (mateWinning && hand.any(isJoker)) {
    final mateCard = winningCard();
    bool trumpDone(int s) => [...state.tricks.map((t) => t.cards), trick].any((cards) =>
        cards.isNotEmpty && !isJoker(cards[0].card) && cards[0].card[0] == trump && cards.any((x) => x.seat == s && suitOf(x.card, trump) != trump));
    final opps = [for (var s = 0; s < state.players; s++) if (teamOf(s) != myTeam) s];
    if (!isJoker(mateCard) && mateCard[0] == trump && opps.every(trumpDone)) {
      final keep = keepJokers();
      if (keep.isNotEmpty) legal = keep;
      if (!legal.any(isJoker)) {
        final led = suitOf(trick[0].card, trump);
        final same = [for (final c in legal) if (suitOf(c, trump) == led) c];
        return _lowest(same.isNotEmpty ? same : legal, trump);
      }
    }
  }
  if (ledTrump && !blueRisk && !greyRisk) {
    final mine = [for (final c in legal) if (!isJoker(c) && c[0] == trump) c]..sort((a, b) => rankOf(b) - rankOf(a));
    if (mine.isNotEmpty && hand.any(isJoker) && isTopLeft(mine[0]) && wins(mine[0])) return mine[0];
  }
  if (ledTrump && mateWinning) {
    final winCard = winningCard();
    if (!isJoker(winCard) && winCard[0] == trump && isTopLeft(winCard)) {
      final keep = keepJokers();
      if (keep.isNotEmpty) legal = keep;
    }
  }

  final blueCritical = hand.length <= (state.players == 4 ? 5 : 3) || (others.isNotEmpty && others.every(isTopLeft));
  if (blueRisk && (!mateWinning || blueCritical) && legal.contains(blue) && trick.isNotEmpty && !state.blueLosesMatch(seat)) return blue;
  if (deadlineOpen && state.trickNo >= 1 && trick.isNotEmpty && (!mateWinning || lastChance)) {
    if (state.madmoon && seat == state.buyer && legal.contains(blue)) return blue;
    if (legal.contains(grey)) return grey;
  }

  final plain = [for (final c in legal) if (!isJoker(c)) c];
  if (plain.isEmpty) return legal[0];
  final trumps = [for (final c in plain) if (c[0] == trump) c];
  final nonTrumps = [for (final c in plain) if (c[0] != trump) c];
  final oppBought = teamOf(state.buyer!) != myTeam;
  final sidePlain = nonTrumps.isNotEmpty ? nonTrumps : plain;

  if (trick.isEmpty) {
    if (hand.contains(blue) && hand.length <= 5) return _lowest(sidePlain, trump);
    if (state.trickNo == 1 && deadlineOpen && hand.contains(grey)) {
      final smallSide = [for (final c in nonTrumps) if (rankOf(c) <= 10) c];
      if (smallSide.isNotEmpty) return _lowest(smallSide, trump);
      if (trumps.isNotEmpty) return _lowest(trumps, trump);
      return _lowest(plain, trump);
    }
    for (final sig in state.suitSignals.where((x) => x.seat != seat && teamOf(x.seat) == myTeam && x.trick == state.trickNo - 1)) {
      final ofSuit = [for (final c in plain) if (c[0] == sig.suit) c];
      if (ofSuit.isEmpty) continue;
      final top = _highest(ofSuit, trump);
      var topLeft = true;
      for (var r = rankOf(top) + 1; r <= 14; r++) {
        if (!state.played.contains('${sig.suit}-$r')) topLeft = false;
      }
      return topLeft ? top : _lowest(ofSuit, trump);
    }
    final thirdBeforeGrey = state.trickNo == 2 && !state.greyPlayed;
    if (thirdBeforeGrey && !oppBought && seat != state.buyer) {
      final low = trumps.isNotEmpty ? _lowest(trumps, trump) : null;
      if (low != null && rankOf(low) <= 7) return low;
      return _lowest(sidePlain, trump);
    }
    if (state.trickNo == 0 && state.currentBid == 8 && oppBought && trumps.isNotEmpty) return hand.contains(grey) && trumps.contains('$trump-14') ? '$trump-14' : _lowest(trumps, trump);
    if (oppBought) return thirdBeforeGrey ? _lowest(sidePlain, trump) : _highest(sidePlain, trump);
    final trumpDry = seat != state.buyer &&
        nonTrumps.isNotEmpty &&
        state.tricks.any((t) => t.cards[0].seat == seat && t.cards[0].card[0] == trump && t.cards.every((x) => x.seat == seat || x.seat == state.buyer || x.card[0] != trump));
    if (trumpDry) return thirdBeforeGrey ? _lowest(nonTrumps, trump) : _highest(nonTrumps, trump);
    final pool = trumps.isNotEmpty ? trumps : plain;
    return thirdBeforeGrey ? _lowest(pool, trump) : _highest(pool, trump);
  }

  final lead = trick[0];
  final ledByGrey = lead.card == grey;
  final led = suitOf(lead.card, trump);
  final same = ledByGrey ? <String>[] : [for (final c in plain) if (c[0] == led) c];
  if (ledByGrey) return _lowest(sidePlain, trump);
  if (deadlineOpen && lastChance && !hand.contains(grey)) return _lowest(same.isNotEmpty ? same : plain, trump);

  bool isTop(String card, [List<String> known = const []]) {
    for (var r = rankOf(card) + 1; r <= 14; r++) {
      final c = '${card[0]}-$r';
      if (!seenNow.contains(c) && !known.contains(c)) return false;
    }
    return true;
  }

  String? winningJoker() {
    for (final j in [grey, blue]) {
      if (legal.contains(j) && wins(j)) return j;
    }
    return null;
  }

  final laterCount = state.players - 1 - trick.length;
  final later = [for (var i = 0; i < laterCount; i++) (seat + 1 + i) % state.players];
  final laterOpp = later.any((s) => teamOf(s) != myTeam);

  if (lead.seat == state.buyer && lead.seat != seat && teamOf(lead.seat) == myTeam && !isJoker(lead.card) && lead.card[0] == trump) {
    if (mateWinning) {
      final mateCard = winningCard();
      // زميله الشاري افتتح بحكم مو مضمون (مو أكبر حكم باقي، وباقي خصم يلعب بعده) ومعه جوكر:
      // يرمي أكبر حكم باقي إذا عنده، وإلا الجوكر. (إذا الخصوم كلهم بان إنهم خلص حكمهم، فوق يأجّل الجوكر ويرمي أصغر ورقة)
      if (laterOpp && !isJoker(mateCard) && !isTopLeft(mateCard) && hand.any(isJoker)) {
        final myTop = trumps.isNotEmpty ? _highest(trumps, trump) : null;
        if (myTop != null && isTopLeft(myTop) && wins(myTop)) return myTop;
        final joker = winningJoker();
        if (joker != null) return joker;
      }
      if (trumps.isNotEmpty) {
        final up = trumps.where(wins).toList();
        if (laterOpp && !isJoker(mateCard) && !isTopLeft(mateCard) && up.isNotEmpty) return _highest(up, trump);
        return _lowest(trumps, trump);
      }
      return _lowest(sidePlain, trump);
    }
    final joker = winningJoker();
    if (joker != null) return joker;
    if (trumps.isNotEmpty) return _highest(trumps, trump);
  }

  if (seat == state.buyer && !isJoker(lead.card) && lead.card[0] == trump) {
    final winCard = winningCard();
    final mateHasTop = mateWinning && !isJoker(winCard) && winCard[0] == trump && isTop(winCard, hand);
    if (!mateHasTop) {
      final top = trumps.isNotEmpty ? _highest(trumps, trump) : null;
      if (top != null && isTop(top) && wins(top)) return top;
      final joker = winningJoker();
      if (joker != null) return joker;
    }
  }

  // ملاصقة: كل اللي بين الورقتين نزل أو عنده
  bool adjacent(String a, String b) {
    final lo = min(rankOf(a), rankOf(b)), hi = max(rankOf(a), rankOf(b));
    for (var r = lo + 1; r < hi; r++) {
      if (!seenNow.contains('${a[0]}-$r') && !hand.contains('${a[0]}-$r')) return false;
    }
    return true;
  }

  if (same.isNotEmpty) {
    final top = _highest(same, trump);
    final mateNext = trick.any((t) => t.seat != seat && teamOf(t.seat) == myTeam && !isJoker(t.card) && t.card[0] == top[0] && adjacent(t.card, top));
    if (isTopLeft(top) && wins(top) && !mateNext && !greyRisk) return top;
  }

  String sure(String card) => (!isTopLeft(card) && laterOpp && legal.contains(blue) && !state.blueLosesMatch(seat) && wins(blue)) ? blue : card;
  if (!mateWinning && !later.any((s) => teamOf(s) == myTeam)) {
    final canWin = plain.where(wins).toList();
    if (canWin.isNotEmpty) return sure(_lowest(canWin, trump));
    final joker = winningJoker();
    if (joker != null) return joker;
  }

  if (mateWinning) {
    final mateCard = winningCard();
    final mateRuffed = !isJoker(mateCard) && mateCard[0] == trump && led != trump && same.isEmpty;
    final safe = later.isEmpty || isJoker(mateCard) || isTopLeft(mateCard) || mateRuffed || (hand.contains(grey) && deadlineOpen);
    bool nextTo(String c) => !isJoker(c) && !isJoker(mateCard) && c[0] == mateCard[0] && adjacent(c, mateCard);
    if (!safe) {
      final sameWin = [for (final c in same) if (wins(c) && !nextTo(c)) c];
      if (sameWin.isNotEmpty) return sure(_highest(sameWin, trump));
      if (same.isEmpty) {
        final trumpWin = trumps.where(wins).toList();
        if (trumpWin.isNotEmpty) return _lowest(trumpWin, trump);
      }
    }
    final pool = same.isNotEmpty ? same : sidePlain;
    final notNext = [for (final c in pool) if (!nextTo(c)) c];
    return _lowest(notNext.isNotEmpty ? notNext : pool, trump);
  }

  if (!plain.any(wins)) {
    final joker = winningJoker();
    if (joker != null) return joker;
  }
  if (same.isNotEmpty) {
    if (trick.length == state.players - 1) {
      final winners = same.where(wins).toList();
      return _lowest(winners.isNotEmpty ? winners : same, trump);
    }
    final top = _highest(same, trump);
    return wins(top) && isTop(top) ? top : _lowest(same, trump);
  }
  final winningTrumps = trumps.where(wins).toList();
  if (winningTrumps.isNotEmpty) return _lowest(winningTrumps, trump);
  return _lowest(sidePlain, trump);
}

/// قرار البوت لمقعده، أو null إذا مو دوره
BotAction? decide(Match state, int seat) {
  if (state.phase == 'bidding' && state.turn == seat) return (type: 'bid', value: _decideBid(state, seat));
  if (state.phase == 'trump' && state.buyer == seat) return (type: 'trump', value: _bestSuit(state.hands[seat]));
  if (state.phase == 'bawanOffer' && state.buyer == seat) return (type: 'bawan', value: false);
  if (state.phase == 'playing' && state.turn == seat) return (type: 'play', value: _decidePlay(state, seat));
  return null;
}

void applyAction(Match state, int seat, BotAction a) {
  switch (a.type) {
    case 'bid':
      state.bid(seat, a.value);
    case 'trump':
      state.chooseTrump(seat, a.value as String);
    case 'bawan':
      state.answerBawan(seat, a.value as bool);
    case 'play':
      state.playCard(seat, a.value as String);
  }
}
