'use strict';
const test = require('node:test');
const assert = require('node:assert');
const E = require('../src/engine');
const Bot = require('../src/bot');

// يبني حالة لعب جاهزة بأوراق محددة
function setup({ hands, buyer = 0, bidValue = 6, trump = 'S', khabis = 5 }) {
  const s = E.createMatch({ khabis });
  s.hands = hands.map((h) => h.slice());
  s.greyHolder = s.hands.findIndex((h) => h.includes(E.GREY));
  s.bids = [];
  s.currentBid = bidValue;
  s.buyer = buyer;
  s.bawan = bidValue === 9;
  s.phase = 'trump';
  s.turn = buyer;
  E.chooseTrump(s, buyer, trump);
  return s;
}

function filler(n, suit, start = 2) {
  return Array.from({ length: n }, (_, i) => `${suit}-${start + i}`);
}

test('deck has 54 unique cards and each player gets 9', () => {
  const s = E.createMatch();
  const all = s.hands.flat();
  assert.strictEqual(all.length, 54);
  assert.strictEqual(new Set(all).size, 54);
  s.hands.forEach((h) => assert.strictEqual(h.length, 9));
});

test('bidding: single round, khabis last, must go higher, khabis gets «6 مجبور» instead of pass when nobody bid', () => {
  const s = E.createMatch({ khabis: 2 });
  assert.strictEqual(s.turn, 3);
  for (const seat of [3, 4, 5, 0, 1]) E.bid(s, seat, 'pass');
  assert.deepStrictEqual(E.legalBids(s, 2), [E.MAJBUR, 6, 7, 8, 9]);
  assert.throws(() => E.bid(s, 2, 'pass'));
  E.bid(s, 2, E.MAJBUR);
  assert.strictEqual(s.majbur, true);
  assert.strictEqual(s.buyer, 2);
  assert.strictEqual(s.currentBid, 6);
  assert.strictEqual(s.phase, 'trump');

  const t = E.createMatch({ khabis: 2 });
  E.bid(t, 3, 7);
  assert.deepStrictEqual(E.legalBids(t, 4), ['pass', 8, 9]);
  assert.throws(() => E.bid(t, 4, 7));
  E.bid(t, 4, 9); // باون ينهي المزايدة
  assert.strictEqual(t.phase, 'trump');
  assert.strictEqual(t.buyer, 4);
  assert.strictEqual(t.bawan, true);
});

test('first leader is right of buyer; jokers never lead (non-madmoon)', () => {
  const hands = [
    filler(9, 'H', 2),
    [E.GREY, ...filler(8, 'C', 2)],
    filler(9, 'D', 2),
    [E.BLUE, ...filler(8, 'S', 2)],
    [], [],
  ];
  const s = setup({ hands, buyer: 0 });
  assert.strictEqual(s.turn, 1);
  assert.ok(!E.legalCards(s, 1).includes(E.GREY));
  s.turn = 3;
  assert.ok(!E.legalCards(s, 3).includes(E.BLUE));
  s.hands[3] = [E.BLUE]; // ما عنده غير الجوكر: يُسمح له عشان ما ينحبس
  assert.deepStrictEqual(E.legalCards(s, 3), [E.BLUE]);
});

test('blue blocked until grey played; grey playable over follow-suit in first 3 tricks', () => {
  const hands = [
    filler(9, 'H', 2),
    ['D-2', ...filler(8, 'C', 2)],
    [E.GREY, 'H-11', ...filler(7, 'C', 9).slice(0, 7)],
    [E.BLUE, 'H-12', 'S-2', 'S-3', 'S-4', 'S-5', 'S-6', 'S-7', 'S-8'],
    ['H-13', 'S-9', 'S-10', 'S-11', 'S-12', 'S-13', 'S-14', 'D-3', 'D-4'],
    ['H-14', 'D-5', 'D-6', 'D-7', 'D-8', 'D-9', 'D-10', 'D-11', 'D-12'],
  ];
  const s = setup({ hands, buyer: 0 });
  E.playCard(s, 1, 'D-2');
  // مقعد 2 ما عنده ديمن: أي ورقة
  assert.ok(E.legalCards(s, 2).includes(E.GREY));
  E.playCard(s, 2, 'H-11');
  // مقعد 3 ما عنده ديمن: يقدر يرمي الكبير، بس بيخسّر فريقه المباراة
  assert.ok(E.legalCards(s, 3).includes(E.BLUE));
  assert.ok(E.blueLosesMatch(s, 3));
  E.playCard(s, 3, 'S-2');
  // مقعد 4 عنده ديمن: لازم يتبع
  assert.deepStrictEqual(E.legalCards(s, 4).sort(), ['D-3', 'D-4']);
});

test('grey exemption: may be played even when holding the led suit', () => {
  const s = E.createMatch({ khabis: 5 });
  s.hands = [[], ['D-2'], [E.GREY, 'D-9'], [], [], []];
  s.phase = 'playing'; s.trump = 'S'; s.buyer = 0; s.currentBid = 6; s.turn = 2;
  s.trick = [{ seat: 1, card: 'D-2' }];
  assert.deepStrictEqual(E.legalCards(s, 2).sort(), ['D-9', E.GREY].sort());
  s.trickNo = 3;
  assert.deepStrictEqual(E.legalCards(s, 2).sort(), ['D-9', E.GREY].sort());
});

test('grey is not an ordinary trump: no obligation to play it when trump is led', () => {
  const s = E.createMatch({ khabis: 5 });
  s.hands = [[], [], [E.GREY, 'H-4', 'D-5'], [], [], []];
  s.phase = 'playing'; s.trump = 'S'; s.buyer = 0; s.currentBid = 6; s.turn = 2; s.trickNo = 1;
  s.trick = [{ seat: 1, card: 'S-9' }];
  assert.deepStrictEqual(E.legalCards(s, 2).sort(), ['D-5', 'H-4', E.GREY].sort());
});

test('madmoon: grey deadline is waived only once blue is out; label shows after blue', () => {
  // بدون نزول الأزرق: العقوبة تنطبق حتى في مضمون
  const a = E.createMatch({ khabis: 4 });
  Object.assign(a, { phase: 'playing', trump: 'S', buyer: 0, currentBid: 6, madmoon: true, greyHolder: 0,
    greyPlayed: false, bluePlayed: false, tricksWon: [1, 1], trickNo: 2, hands: [[], [], [], [], [], ['H-2']], turn: 5 });
  a.trick = [0, 1, 2, 3, 4].map((seat) => ({ seat, card: `H-${seat + 3}` }));
  assert.strictEqual(E.viewFor(a, 3).madmoon, false);
  E.playCard(a, 5, 'H-2');
  assert.strictEqual(a.lastRound.type, 'greyPenalty');
  // بعد نزول الأزرق: ما فيه موعد للرمادي، ومضمون يظهر للكل
  const b = E.createMatch({ khabis: 4 });
  Object.assign(b, { phase: 'playing', trump: 'S', buyer: 0, currentBid: 6, madmoon: true, greyHolder: 0,
    greyPlayed: false, bluePlayed: true, tricksWon: [1, 1], trickNo: 2, hands: [[], [], [], [], [], ['H-2']], turn: 5 });
  b.trick = [0, 1, 2, 3, 4].map((seat) => ({ seat, card: `H-${seat + 3}` }));
  assert.strictEqual(E.viewFor(b, 3).madmoon, true);
  E.playCard(b, 5, 'H-2');
  assert.strictEqual(b.phase, 'playing');
});

test('trick winner: blue > grey > trump ace > led suit', () => {
  const T = 'S';
  assert.strictEqual(E.trickWinner([{ seat: 0, card: 'H-14' }, { seat: 1, card: 'S-2' }], T), 1);
  assert.strictEqual(E.trickWinner([{ seat: 0, card: 'H-14' }, { seat: 1, card: E.GREY }, { seat: 2, card: 'S-14' }], T), 1);
  assert.strictEqual(E.trickWinner([{ seat: 0, card: 'H-3' }, { seat: 1, card: E.GREY }, { seat: 2, card: E.BLUE }], T), 2);
  assert.strictEqual(E.trickWinner([{ seat: 0, card: 'H-3' }, { seat: 1, card: 'D-14' }, { seat: 2, card: 'H-4' }], T), 2);
});

test('bid 8: first leader must lead a (non-joker) trump if available', () => {
  const s = E.createMatch({ khabis: 5 });
  s.hands = [[], ['S-3', 'H-14', E.GREY], [], [], [], []];
  s.phase = 'playing'; s.trump = 'S'; s.buyer = 0; s.currentBid = 8; s.turn = 1;
  assert.deepStrictEqual(E.legalCards(s, 1), ['S-3']);
  s.currentBid = 7;
  assert.deepStrictEqual(E.legalCards(s, 1).sort(), ['H-14', 'S-3']);
});

test('madmoon: blue never leads; grey leads only after blue is out', () => {
  const s = E.createMatch({ khabis: 5 });
  s.hands = [[E.BLUE, E.GREY, 'H-2'], [], [], [], [], []];
  s.phase = 'playing'; s.trump = 'S'; s.buyer = 0; s.currentBid = 6; s.madmoon = true; s.turn = 0;
  s.trickNo = 1;
  assert.deepStrictEqual(E.legalCards(s, 0), ['H-2']);
  s.hands[0] = [E.GREY, 'H-2'];
  s.bluePlayed = true;
  assert.deepStrictEqual(E.legalCards(s, 0).sort(), [E.GREY, 'H-2'].sort());
});

test('madmoon: buyer may play blue before grey when following', () => {
  const s = E.createMatch({ khabis: 5 });
  s.hands = [[E.BLUE, E.GREY, 'H-2'], [], [], [], [], []];
  s.phase = 'playing'; s.trump = 'S'; s.buyer = 0; s.currentBid = 6; s.madmoon = true; s.turn = 0;
  s.trick = [{ seat: 1, card: 'H-9' }];
  assert.ok(E.legalCards(s, 0).includes(E.BLUE));
});

test('grey lead in madmoon does not force others to play trump', () => {
  const s = E.createMatch({ khabis: 5 });
  s.hands = [[], ['S-3', 'H-4', 'D-5'], [], [], [], []];
  s.phase = 'playing'; s.trump = 'S'; s.buyer = 0; s.currentBid = 6; s.madmoon = true; s.bluePlayed = true; s.greyPlayed = true;
  s.trickNo = 2; s.turn = 1;
  s.trick = [{ seat: 0, card: E.GREY }];
  assert.deepStrictEqual(E.legalCards(s, 1).sort(), ['D-5', 'H-4', 'S-3']);
});

test('blue (once allowed) may be played instead of any suit, even trump', () => {
  const s = E.createMatch({ khabis: 5 });
  s.hands = [[], [], ['S-3', 'H-4', E.BLUE], [], [], []];
  s.phase = 'playing'; s.trump = 'S'; s.buyer = 0; s.currentBid = 6; s.trickNo = 4; s.turn = 2;
  s.greyPlayed = true;
  s.trick = [{ seat: 1, card: 'S-9' }];
  assert.deepStrictEqual(E.legalCards(s, 2).sort(), ['S-3', E.BLUE].sort());
  s.trick = [{ seat: 1, card: 'H-9' }];
  assert.deepStrictEqual(E.legalCards(s, 2).sort(), ['H-4', E.BLUE].sort());
  // ما يلزم يلعب الأزرق إذا ما عنده من الحكم غيره
  s.hands[2] = ['H-4', 'D-2', E.BLUE];
  s.trick = [{ seat: 1, card: 'S-9' }];
  assert.deepStrictEqual(E.legalCards(s, 2).sort(), ['D-2', 'H-4', E.BLUE].sort());
  // قبل نزول الصغير: الكبير مسموح بس رميه يخسّر المباراة
  s.greyPlayed = false;
  assert.deepStrictEqual(E.legalCards(s, 2).sort(), ['D-2', 'H-4', E.BLUE].sort());
  E.playCard(s, 2, E.BLUE);
  assert.deepStrictEqual([s.phase, s.winner, s.winReason], ['matchEnd', 1, 'blueEarly']);
});

test('madmoon buyer playing blue before grey does not lose', () => {
  const s = E.createMatch({ khabis: 5 });
  s.hands = [[E.BLUE, E.GREY, 'H-2'], ['H-9'], [], [], [], []];
  s.phase = 'playing'; s.trump = 'S'; s.buyer = 0; s.currentBid = 6; s.madmoon = true; s.turn = 0;
  s.trick = [{ seat: 5, card: 'D-9' }];
  E.playCard(s, 0, E.BLUE);
  assert.strictEqual(s.phase, 'playing');
  assert.strictEqual(E.viewFor(s, 3).madmoon, true);
});

// يجهّز آخر ورقة في لمّة: 5 أوراق نازلة ومقعد 5 يلعب الأخيرة
function finishTrick({ bidValue, majbur = false, tricksWon, winnerSeat, bawan = false }) {
  const s = E.createMatch({ khabis: 4 });
  s.phase = 'playing'; s.trump = 'S'; s.buyer = 0; s.currentBid = bidValue; s.majbur = majbur;
  s.bawan = bawan; s.greyPlayed = true; s.tricksWon = tricksWon.slice();
  s.trickNo = tricksWon[0] + tricksWon[1];
  s.hands = [[], [], [], [], [], ['H-2']];
  s.trick = [0, 1, 2, 3, 4].map((seat) => ({ seat, card: seat === winnerSeat ? 'H-14' : `H-${seat + 3}` }));
  s.turn = 5;
  E.playCard(s, 5, 'H-2');
  return s;
}

test('scoring: made gives bid, failed gives double, majbur gives 6', () => {
  let s = finishTrick({ bidValue: 7, tricksWon: [6, 1], winnerSeat: 0 });
  assert.deepStrictEqual([s.lastRound.type, s.scores], ['made', [7, 0]]);
  s = finishTrick({ bidValue: 7, tricksWon: [5, 2], winnerSeat: 1 });
  assert.deepStrictEqual([s.lastRound.type, s.scores], ['failed', [0, 14]]);
  s = finishTrick({ bidValue: 6, majbur: true, tricksWon: [4, 3], winnerSeat: 1 });
  assert.deepStrictEqual([s.lastRound.type, s.scores], ['failed', [0, 6]]);
  s = finishTrick({ bidValue: 8, tricksWon: [7, 0], winnerSeat: 2 });
  assert.deepStrictEqual([s.lastRound.type, s.scores], ['made', [8, 0]]);
});

test('bawan offer appears one trick before the bid while sweeping', () => {
  const s = finishTrick({ bidValue: 6, tricksWon: [4, 0], winnerSeat: 0 });
  assert.strictEqual(s.phase, 'bawanOffer');
  assert.ok(E.viewFor(s, 0).bawanOffer);
  assert.ok(!E.viewFor(s, 2).bawanOffer);
  E.answerBawan(s, 0, true);
  assert.strictEqual(s.bawan, true);
  assert.strictEqual(s.phase, 'playing');

  const lose = finishTrick({ bidValue: 6, bawan: true, tricksWon: [5, 0], winnerSeat: 1 });
  assert.deepStrictEqual([lose.phase, lose.winner, lose.winReason], ['matchEnd', 1, 'bawanFail']);
  assert.strictEqual(lose.lastRound.breaker, 1); // اللي قلب الباون (حديدة الدور)
  const win = finishTrick({ bidValue: 6, bawan: true, tricksWon: [8, 0], winnerSeat: 2 });
  assert.deepStrictEqual([win.phase, win.winner, win.winReason], ['matchEnd', 0, 'bawanWin']);
});

test('khabis moves only when his team takes the lead', () => {
  let s = finishTrick({ bidValue: 7, tricksWon: [6, 1], winnerSeat: 0 }); // khabis 4 = فريق 0، فاز فريق 0
  assert.strictEqual(s.khabis, 5);
  s = finishTrick({ bidValue: 7, tricksWon: [5, 2], winnerSeat: 1 }); // فاز الخصم
  assert.strictEqual(s.khabis, 4);
});

for (const players of [6, 4]) {
  test(`full random ${players}-player matches with bots never break the rules`, () => {
    let seed = players;
    const rng = () => { seed = (seed * 16807) % 2147483647; return seed / 2147483647; };
    const outcomes = {};
    let stuck = 0;
    for (let g = 0; g < 200; g++) {
      const s = E.createMatch({ rng, players });
      assert.strictEqual(s.hands.flat().length, players === 6 ? 54 : 36);
      let steps = 0;
      while (s.phase !== 'matchEnd') {
        if (s.phase === 'roundEnd') {
          outcomes[s.lastRound.type] = (outcomes[s.lastRound.type] || 0) + 1;
          E.nextRound(s, rng);
          continue;
        }
        const seat = s.phase === 'bawanOffer' ? s.buyer : s.turn;
        const action = Bot.decide(s, seat);
        // حد مزايدة البوت
        if (action.type === 'bid') assert.ok(['pass', 6, 7, E.MAJBUR].includes(action.value)); // البوت ما يزايد فوق 7 (7 بس مع 7 أوراق من نوع)
        Bot.apply(s, seat, action);
        assert.ok(++steps < 100000, 'match did not terminate');
      }
      assert.ok(s.winner === 0 || s.winner === 1);
      assert.notStrictEqual(s.winReason, 'blueEarly', 'bot threw the big joker too early');
      // الكبير ينلعب طبيعي، فأحياناً يخيس (قليل)
      if (s.winReason === 'blueStuck') stuck++;
      assert.ok(s.winReason === 'score' ? Math.max(...s.scores) >= 54 : ['bawanWin', 'bawanFail', 'blueStuck'].includes(s.winReason));
    }
    assert.ok(stuck < 10, `bots got stuck with the big joker in ${stuck} of 200 matches`);
    for (const k of ['made', 'failed']) assert.ok(outcomes[k] > 0, `no ${k} outcome`);
  });
}

test('4-player deck drops clubs/hearts 2-6 and spades/diamonds 2-5', () => {
  const deck = E.newDeck(4);
  assert.strictEqual(deck.length, 36);
  for (const c of ['C-6', 'H-2', 'S-5', 'D-3']) assert.ok(!deck.includes(c));
  for (const c of ['C-7', 'H-7', 'S-6', 'D-6', E.BLUE, E.GREY]) assert.ok(deck.includes(c));
});

test('hand order: hearts, clubs, diamonds, spades, then jokers; colors alternate when a suit is missing', () => {
  assert.deepStrictEqual(E.sortHand(['S-14', 'D-2', 'C-9', 'H-3', E.GREY, 'H-12', E.BLUE]),
    ['H-12', 'H-3', 'C-9', 'D-2', 'S-14', E.BLUE, E.GREY]);
  // ما في كلفس: هاس، سبيت، ديمن
  assert.deepStrictEqual(E.sortHand(['D-5', 'S-2', 'H-9']), ['H-9', 'S-2', 'D-5']);
  // ما في هاس: كلفس، ديمن، سبيت
  assert.deepStrictEqual(E.sortHand(['S-2', 'D-5', 'C-9']), ['C-9', 'D-5', 'S-2']);
  // ما في ديمن: هاس، كلفس، سبيت ما تنفع (أسودين ورا بعض) → كلفس، هاس، سبيت
  assert.deepStrictEqual(E.sortHand(['S-2', 'C-9', 'H-4']), ['C-9', 'H-4', 'S-2']);
  // ما في سبيت: هاس، كلفس، ديمن
  assert.deepStrictEqual(E.sortHand(['D-2', 'C-9', 'H-4']), ['H-4', 'C-9', 'D-2']);
});

test('bot: leads strongest, but not trump when opponents bought; follows to win or under a winning mate', () => {
  const s = E.createMatch({ khabis: 5 });
  Object.assign(s, { phase: 'playing', trump: 'S', currentBid: 6, buyer: 1, greyPlayed: true, trickNo: 3, turn: 0 });
  s.hands[0] = ['S-14', 'H-13', 'H-4', 'D-9'];
  assert.strictEqual(Bot.decide(s, 0).card, 'H-13'); // الخصم مزايد: ما يفتتح بحكم
  s.buyer = 2;
  assert.strictEqual(Bot.decide(s, 0).card, 'S-14');
  // يتبع: الخصم ماسك اللمّة والخال نازل من قبل → أعلى ورقة من النوع
  s.turn = 0; s.played = ['H-14']; s.trick = [{ seat: 5, card: 'H-10' }];
  assert.strictEqual(Bot.decide(s, 0).card, 'H-13');
  // الزميل ماسك اللمّة → أصغر ورقة من النوع
  s.trick = [{ seat: 4, card: 'H-14' }, { seat: 5, card: 'H-10' }];
  assert.strictEqual(Bot.decide(s, 0).card, 'H-4');
  // ما عنده النوع: أصغر حكم
  s.hands[0] = ['S-14', 'S-3', 'D-9'];
  s.trick = [{ seat: 5, card: 'H-10' }];
  assert.strictEqual(Bot.decide(s, 0).card, 'S-3');
  // ما عنده النوع ولا حكم: أصغر ورقة
  s.hands[0] = ['D-14', 'D-9', 'C-2'];
  assert.strictEqual(Bot.decide(s, 0).card, 'C-2');
});

test('bot bidding with 7 of one suit: 6 when nobody bid, 7 over an opponent 6, pass under its mate', () => {
  const s = E.createMatch({ khabis: 5 });
  Object.assign(s, { phase: 'bidding', turn: 2, bids: [], currentBid: 0, buyer: null });
  s.hands[2] = ['H-2', 'H-3', 'H-4', 'H-5', 'H-6', 'H-7', 'H-8', 'C-2', 'D-3'];
  assert.strictEqual(Bot.decide(s, 2).value, 6); // محد زايد: 6
  Object.assign(s, { currentBid: 6, buyer: 1 });
  assert.strictEqual(Bot.decide(s, 2).value, 7); // الخصم زايد 6: 7
  Object.assign(s, { currentBid: 7, buyer: 1 });
  assert.strictEqual(Bot.decide(s, 2).value, 'pass'); // الخصم زايد 7: ما يزيد
  Object.assign(s, { currentBid: 6, buyer: 0 });
  assert.strictEqual(Bot.decide(s, 2).value, 'pass'); // زميله زايد
  s.hands[2] = ['H-2', 'H-3', 'H-4', 'H-5', 'H-6', 'H-7', 'C-2', 'D-3', 'S-4'];
  Object.assign(s, { currentBid: 0, buyer: null });
  assert.strictEqual(Bot.decide(s, 2).value, 6); // 6 أوراق: مثل قبل
});

test('bot leads, in the next trick, the first suit its teammate signalled: top card if it holds the highest left, else lowest', () => {
  const s = E.createMatch({ khabis: 5 });
  Object.assign(s, { phase: 'playing', trump: 'S', currentBid: 6, buyer: 1, greyPlayed: true, trickNo: 3, turn: 0, trick: [], played: [] });
  s.hands[0] = ['H-13', 'H-4', 'D-9', 'D-3', 'C-12'];
  assert.strictEqual(Bot.decide(s, 0).card, 'H-13'); // بدون إشارة: مثل قبل
  E.signal(Object.assign(s, { turn: 2, trickNo: 2 }), 2, ['D']); // زميله (مقعد 2) أشّر ديمن باللمّة اللي قبل
  Object.assign(s, { turn: 0, trickNo: 3 });
  assert.strictEqual(Bot.decide(s, 0).card, 'D-3');
  s.suitSignals.push({ seat: 1, suit: 'C', trick: 2 }); // إشارة الخصم ما تأثر
  assert.strictEqual(Bot.decide(s, 0).card, 'D-3');
  // معه أكبر ورقة باقية من النوع (الآص والشايب نزلوا): يرميها
  s.played = ['D-14', 'D-13', 'D-12', 'D-11', 'D-10'];
  assert.strictEqual(Bot.decide(s, 0).card, 'D-9');
  // أول إشارة لها الأولوية: زميله أشّر هاس بعد الديمن
  s.played = []; s.suitSignals.push({ seat: 4, suit: 'H', trick: 2 });
  assert.strictEqual(Bot.decide(s, 0).card, 'D-3');
  s.hands[0] = ['H-13', 'H-4', 'C-12'];
  assert.strictEqual(Bot.decide(s, 0).card, 'H-4'); // ما عنده ديمن: النوع الثاني اللي أشّر عليه
  s.trickNo = 4;
  assert.strictEqual(Bot.decide(s, 0).card, 'H-13'); // الإشارة كانت قبل لمّتين: مثل قبل
});

test('bot: mate bought 8 and opponents lead trump: holds the small joker until the trump ace is out', () => {
  const s = E.createMatch({ khabis: 5 });
  Object.assign(s, { phase: 'playing', trump: 'S', currentBid: 8, buyer: 2, greyPlayed: false, trickNo: 0, turn: 0, played: [] });
  s.hands[0] = ['S-3', E.GREY, 'H-4'];
  s.trick = [{ seat: 5, card: 'S-9' }];
  assert.strictEqual(Bot.decide(s, 0).card, 'S-3'); // الآص ما نزل: يمسك الصغير
  s.trick = [{ seat: 5, card: 'S-14' }];
  assert.strictEqual(Bot.decide(s, 0).card, E.GREY); // نزل آص الحكم: يرمي الصغير
  s.trick = [{ seat: 5, card: 'S-9' }]; s.currentBid = 7;
  assert.strictEqual(Bot.decide(s, 0).card, E.GREY); // زميله شاري 7: مثل قبل
});

test('bot: third-trick lead is lowest card while small joker is out; never bawan', () => {
  const s = E.createMatch({ khabis: 5 });
  Object.assign(s, { phase: 'playing', trump: 'S', currentBid: 6, buyer: 2, greyPlayed: false, trickNo: 2, turn: 0, trick: [] });
  s.hands[0] = ['S-14', 'H-13', 'H-4', 'D-9'];
  // الشاري من فريقه: أصغر حكم بس إذا 2 لين 7 (هنا حكمه الوحيد خال، فيرمي أصغر ورقة غير الحكم)
  assert.strictEqual(Bot.decide(s, 0).card, 'H-4');
  // الشاري من الخصم: أصغر ورقة غير الحكم
  s.buyer = 1;
  assert.strictEqual(Bot.decide(s, 0).card, 'H-4');
  s.phase = 'bawanOffer'; s.buyer = 0;
  assert.deepStrictEqual(Bot.decide(s, 0), { type: 'bawan', accept: false });
});

test('grey penalty: 15 points to opponents of holder when grey not played in 3 tricks', () => {
  const hands = [
    ['H-2', 'H-3', 'H-4', 'H-5', 'H-6', 'H-7', 'H-8', 'H-9', 'H-10'],
    ['D-2', 'D-3', 'D-4', 'D-5', 'D-6', 'D-7', 'D-8', 'D-9', 'D-10'],
    ['C-2', 'C-3', 'C-4', 'C-5', 'C-6', 'C-7', 'C-8', 'C-9', 'C-10'],
    [E.GREY, 'D-11', 'D-12', 'D-13', 'S-2', 'S-3', 'S-4', 'S-5', 'S-6'],
    [E.BLUE, 'S-7', 'S-8', 'S-9', 'S-10', 'S-11', 'S-12', 'S-13', 'S-14'],
    ['H-11', 'H-12', 'H-13', 'H-14', 'C-11', 'C-12', 'C-13', 'C-14', 'D-14'],
  ];
  const s = setup({ hands, buyer: 0, trump: 'S' });
  // 3 لمّات بدون رمادي: مقعد 3 دايماً يتبع ديمن
  for (let t = 0; t < 3; t++) {
    while (s.trick.length < 6 && s.phase === 'playing') {
      const seat = s.turn;
      const legal = E.legalCards(s, seat).filter((c) => !E.isJoker(c));
      E.playCard(s, seat, legal[0]);
    }
  }
  assert.strictEqual(s.lastRound.type, 'greyPenalty');
  assert.strictEqual(s.lastRound.team, 0); // الرمادي عند مقعد 3 (فريق 1)
  assert.strictEqual(s.scores[0], 15);
});

test('signals: only on your turn, several at once, joker signal rules', () => {
  const s = E.createMatch({ khabis: 5 });
  s.phase = 'playing'; s.trump = 'S'; s.turn = 2; s.signalsThisTurn = 0; s.greyPlayed = false; s.buyer = 0;
  s.hands[2] = ['H-2', 'D-4'];
  assert.throws(() => E.signal(s, 1, ['H']));
  assert.deepStrictEqual(E.signal(s, 2, ['H', 'D']), { seat: 2, suits: ['H', 'D'], big: false });
  assert.deepStrictEqual(E.signal(s, 2, ['C']), { seat: 2, suits: ['C'], big: false });
  // بدون جوكر: ما فيه إشارة جوكر
  assert.throws(() => E.signal(s, 2, ['J']));
  // حامل الكبير ما يقدر لين ينزل الصغير
  s.hands[2] = [E.BLUE, 'H-2'];
  assert.throws(() => E.signal(s, 2, ['J']));
  s.greyPlayed = true;
  assert.deepStrictEqual(E.signal(s, 2, ['J']), { seat: 2, suits: ['J'], big: true }); // كف الجوكر الكبير
  // حامل الصغير يقدر
  s.signalsThisTurn = 0; s.greyPlayed = false; s.hands[2] = [E.GREY, 'H-2'];
  assert.deepStrictEqual(E.signal(s, 2, ['J', 'H']), { seat: 2, suits: ['J', 'H'], big: false });
  // إشارة الجوكر لزملاء الشاري بس: الشاري نفسه والخصم ما يقدرون (وزرها ما يطلع لهم)
  s.signalsThisTurn = 0; s.buyer = 2;
  assert.throws(() => E.signal(s, 2, ['J']));
  assert.strictEqual(E.viewFor(s, 2).hasJoker, false);
  s.buyer = 1;
  assert.throws(() => E.signal(s, 2, ['J']));
  assert.strictEqual(E.viewFor(s, 2).canSignalJoker, false);
  s.buyer = 4;
  assert.strictEqual(E.viewFor(s, 2).hasJoker, true);
  assert.deepStrictEqual(E.signal(s, 2, ['J']).suits, ['J']);
});

test('both jokers: the joker signal waits for the card — small joker = big signal, other card = small signal', () => {
  const setup = () => {
    const s = E.createMatch({ khabis: 5 });
    s.phase = 'playing'; s.trump = 'S'; s.turn = 2; s.signalsThisTurn = 0; s.greyPlayed = false; s.buyer = 0;
    s.trick = [{ seat: 1, card: 'H-3' }];
    s.hands[2] = [E.BLUE, E.GREY, 'H-2', 'C-5'];
    return s;
  };
  let s = setup();
  // يقدر يستخدم إشارة الجوكر حتى والصغير ما نزل، بس ما تبين الحين
  assert.deepStrictEqual(E.signal(s, 2, ['J', 'H']), { seat: 2, suits: ['H'], big: false });
  assert.strictEqual(s.resolvedSignal, null);
  E.playCard(s, 2, E.GREY);
  assert.deepStrictEqual(s.resolvedSignal, { seat: 2, suits: ['J'], big: true }); // كف الكبير
  s = setup();
  assert.deepStrictEqual(E.signal(s, 2, ['J']).suits, []);
  E.playCard(s, 2, 'H-2');
  assert.deepStrictEqual(s.resolvedSignal, { seat: 2, suits: ['J'], big: false }); // إشارة الصغير
});

test('trump timeout picks the longest suit, ties go to the stronger cards', () => {
  const Bot = require('../src/bot');
  assert.strictEqual(Bot.mostSuit(['H-2', 'H-3', 'H-4', 'S-14', 'S-13', E.BLUE]), 'H');
  assert.strictEqual(Bot.mostSuit(['H-2', 'H-13', 'D-14', 'D-3', 'C-9']), 'D');
  assert.strictEqual(Bot.mostSuit(['C-10', 'C-9', 'S-10', 'S-8']), 'C');
  const s = E.createMatch({ khabis: 0 });
  s.phase = 'trump'; s.buyer = 2; s.hands[2] = ['S-2', 'S-3', 'H-14', 'S-4'];
  assert.deepStrictEqual(Bot.decide(s, 2, { timeout: true }), { type: 'trump', suit: 'S' });
});

test('biased deal gives longer suits than a plain deal, still 54 unique cards', () => {
  const longest = (bias) => {
    let total = 0;
    for (let i = 0; i < 2000; i++) {
      const hands = E.deal(Math.random, bias);
      const all = hands.flat();
      assert.strictEqual(new Set(all).size, 54);
      for (const h of hands) {
        assert.strictEqual(h.length, 9);
        const c = {};
        for (const x of h) if (!E.isJoker(x)) c[x[0]] = (c[x[0]] || 0) + 1;
        total += Math.max(...Object.values(c));
      }
    }
    return total / 12000;
  };
  assert.ok(longest(0.4) > longest(0) + 0.5);
});

test('bot: does not take the trick from a winning teammate with the small joker (unless last chance)', () => {
  const s = E.createMatch({ khabis: 5 });
  Object.assign(s, { phase: 'playing', trump: 'S', currentBid: 6, buyer: 1, greyPlayed: false, trickNo: 1, turn: 0 });
  s.hands[0] = [E.GREY, 'H-9', 'H-3', 'D-2'];
  s.trick = [{ seat: 4, card: 'H-14' }, { seat: 5, card: 'H-10' }];
  assert.strictEqual(Bot.decide(s, 0).card, 'H-3');
  // الخصم ماسك اللمّة: ينزّل الصغير
  s.trick = [{ seat: 4, card: 'H-4' }, { seat: 5, card: 'H-10' }];
  assert.strictEqual(Bot.decide(s, 0).card, E.GREY);
  // آخر فرصة للصغير: ينزّله حتى لو زميله ماسك
  s.trickNo = 2; s.trick = [{ seat: 4, card: 'H-14' }, { seat: 5, card: 'H-10' }];
  assert.strictEqual(Bot.decide(s, 0).card, E.GREY);
});

test('big joker left as the last card with the lead: that team loses the match (blueStuck)', () => {
  const s = E.createMatch({ khabis: 5 });
  Object.assign(s, { phase: 'playing', trump: 'S', currentBid: 6, buyer: 1, greyPlayed: true, trickNo: 8, turn: 2, trick: [] });
  s.hands[2] = [E.BLUE];
  assert.deepStrictEqual(E.legalCards(s, 2), [E.BLUE]);
  E.playCard(s, 2, E.BLUE);
  assert.strictEqual(s.phase, 'matchEnd');
  assert.strictEqual(s.winReason, 'blueStuck');
  assert.strictEqual(s.winner, 1);
  assert.strictEqual(s.lastRound.offender, 2);
});

test('bot leading trick 2 with the small joker: a card that loses the lead (lowest trump if the side card is big)', () => {
  const s = E.createMatch({ khabis: 5 });
  Object.assign(s, { phase: 'playing', trump: 'S', currentBid: 6, buyer: 0, greyPlayed: false, trickNo: 1, turn: 0, trick: [], played: [] });
  s.hands[0] = [E.GREY, 'S-12', 'S-4', 'S-9', 'H-14'];
  assert.strictEqual(Bot.decide(s, 0).card, 'S-4'); // كل ورقه حكم وعنده خال هاس: أصغر حكم
  s.hands[0] = [E.GREY, 'S-12', 'S-4', 'H-14', 'D-6'];
  assert.strictEqual(Bot.decide(s, 0).card, 'D-6'); // عنده ورقة صغيرة من نوع ثاني: يرميها
});

test('second trick with the small joker: if every normal card would take the trick, the bot throws the small joker', () => {
  const s = E.createMatch({ khabis: 5 });
  Object.assign(s, { phase: 'playing', trump: 'S', currentBid: 6, buyer: 1, greyPlayed: false, trickNo: 1, turn: 0, played: [] });
  // زميله ماسك اللمّة بالتسعة، والبوت عنده بس أوراق أكبر من النوع: أي ورقة تاخذها، فيرمي الصغير
  s.hands[0] = [E.GREY, 'H-13', 'H-14', 'C-5', 'D-6', 'D-7', 'D-8', 'D-9'];
  s.trick = [{ seat: 4, card: 'H-9' }, { seat: 5, card: 'H-3' }];
  assert.strictEqual(Bot.decide(s, 0).card, E.GREY);
  // عنده ورقة أصغر من ورقة زميله: يقدر يخليها، فيرميها ويمسك الصغير
  s.hands[0] = [E.GREY, 'H-13', 'H-4', 'C-5', 'D-6', 'D-7', 'D-8', 'D-9'];
  assert.strictEqual(Bot.decide(s, 0).card, 'H-4');
});

test('small joker: the bot never takes trick 2 with a normal card, and throws it in trick 1 when the rest of its hand is all strong', () => {
  const s = E.createMatch({ khabis: 5 });
  // الشاري معه الصغير وخال الحكم، وانفتحت اللمّة الثانية بحكم: ما ياخذها بالخال، يرمي حكم ما يفوز
  Object.assign(s, { phase: 'playing', trump: 'S', currentBid: 6, buyer: 0, greyPlayed: false, trickNo: 1, turn: 0, played: [] });
  s.hands[0] = [E.GREY, 'S-14', 'S-6', 'S-2', 'S-7', 'S-3', 'D-4', 'D-9'];
  s.trick = [{ seat: 4, card: 'S-12' }, { seat: 5, card: 'S-4' }];
  const card = Bot.decide(s, 0).card;
  assert.notStrictEqual(card, 'S-14');
  assert.ok(card === E.GREY || E.trickWinner([...s.trick, { seat: 0, card }], 'S') !== 0);
  // اللمّة الأولى، ما عنده النوع وباقي ورقه كله حكم: يرمي الصغير بدل ما يقطع
  Object.assign(s, { trickNo: 0 });
  s.hands[0] = [E.GREY, 'D-13', 'D-8', 'D-14', 'D-12', 'D-11', 'D-6', 'D-9', 'D-10'];
  s.trump = 'D';
  s.trick = [{ seat: 3, card: 'C-14' }, { seat: 4, card: 'C-7' }, { seat: 5, card: 'C-8' }];
  assert.strictEqual(Bot.decide(s, 0).card, E.GREY);
  // اللمّة الأولى وعنده ورق صغير من نوع ثاني: ما يضطر يرمي الصغير
  s.hands[0] = [E.GREY, 'D-13', 'D-8', 'D-14', 'H-3', 'H-4', 'S-5', 'S-6', 'S-7'];
  assert.notStrictEqual(Bot.decide(s, 0).card, E.GREY);
});

test('bot leaves the trick to its mate only when every higher card is in its own hand (or already out)', () => {
  const s = E.createMatch({ khabis: 5 });
  Object.assign(s, { phase: 'playing', trump: 'S', currentBid: 6, buyer: 1, greyPlayed: true, trickNo: 3, turn: 0, played: [] });
  // زميله (4) نزّل الشايب، والخال عند البوت: كل الأكبر عنده، يخليها لزميله
  s.hands[0] = ['H-14', 'H-4', 'C-5', 'D-6', 'D-7'];
  s.trick = [{ seat: 4, card: 'H-13' }, { seat: 5, card: 'H-3' }];
  assert.strictEqual(Bot.decide(s, 0).card, 'H-4');
  // زميله نزّل الولد والبنت برا (والشايب نزل)، والبوت معه الخال: بينهم ورقة برا، فياخذها بالخال
  s.hands[0] = ['H-14', 'H-4', 'C-5', 'D-6', 'D-7'];
  s.trick = [{ seat: 4, card: 'H-11' }, { seat: 5, card: 'H-3' }];
  s.played = ['H-13'];
  assert.strictEqual(Bot.decide(s, 0).card, 'H-14');
  s.trick = [{ seat: 4, card: 'H-12' }, { seat: 5, card: 'H-3' }];
  // الخال نزل من قبل: البنت صارت أكبر باقية بعد الشايب اللي عنده، يخليها
  s.hands[0] = ['H-13', 'H-4', 'C-5', 'D-6', 'D-7'];
  s.played = ['H-14'];
  assert.strictEqual(Bot.decide(s, 0).card, 'H-4');
  // ورقته أقرب أكبر من ورقة زميله (زميله البنت والبوت الشايب، والخال برا): ما تفرق، يخليها له وما يرمي الشايب
  s.played = [];
  s.hands[0] = ['H-13', 'H-11', 'H-4', 'C-5', 'D-6'];
  s.trick = [{ seat: 4, card: 'H-12' }, { seat: 5, card: 'H-3' }];
  assert.strictEqual(Bot.decide(s, 0).card, 'H-4');
  // معه أقرب أصغر (الولد) وغيره: ما يرمي الولد
  s.hands[0] = ['H-11', 'H-9', 'C-5', 'D-6'];
  s.trick = [{ seat: 4, card: 'H-12' }, { seat: 5, card: 'H-3' }];
  assert.strictEqual(Bot.decide(s, 0).card, 'H-9');
  // زميله الولد والبوت معه الشايب (البنت برا): فيها فرق، ياخذها بالشايب
  s.hands[0] = ['H-13', 'H-4', 'C-5', 'D-6'];
  s.trick = [{ seat: 4, card: 'H-11' }, { seat: 5, card: 'H-3' }];
  assert.strictEqual(Bot.decide(s, 0).card, 'H-13');
  s.trick = [{ seat: 4, card: 'H-12' }, { seat: 5, card: 'H-3' }];
  // ما عنده النوع والخال برا: يقطع بأصغر حكم
  s.played = [];
  s.hands[0] = ['S-3', 'S-9', 'C-5', 'D-6', 'D-7'];
  assert.strictEqual(Bot.decide(s, 0).card, 'S-3');
});

test('bot plays the top card of the led suit, unless its mate already played the card right below it', () => {
  const s = E.createMatch({ khabis: 5 });
  Object.assign(s, { phase: 'playing', trump: 'S', currentBid: 6, buyer: 1, greyPlayed: true, trickNo: 3, turn: 0, played: [] });
  // الخصم افتتح بالعشرة، والبوت عنده الخال: يرميه
  s.hands[0] = ['H-14', 'H-4', 'C-5', 'D-6', 'D-7'];
  s.trick = [{ seat: 3, card: 'H-10' }, { seat: 4, card: 'H-5' }, { seat: 5, card: 'H-3' }];
  assert.strictEqual(Bot.decide(s, 0).card, 'H-14');
  // زميله (4) رمى الشايب (ملاصق للخال): ما تفرق، يخليها له
  s.trick = [{ seat: 3, card: 'H-10' }, { seat: 4, card: 'H-13' }, { seat: 5, card: 'H-3' }];
  assert.strictEqual(Bot.decide(s, 0).card, 'H-4');
});

test('trump led: bot plays its top trump instead of a joker, and never jokers over a mate holding the top trump', () => {
  const s = E.createMatch({ khabis: 5 });
  Object.assign(s, { phase: 'playing', trump: 'S', currentBid: 6, buyer: 1, greyPlayed: true, trickNo: 3, turn: 0, played: [] });
  // الخصم افتتح بحكم، والبوت عنده خال الحكم والكبير: يرمي الخال
  s.hands[0] = [E.BLUE, 'S-14', 'H-4', 'C-5', 'D-6', 'D-7'];
  s.trick = [{ seat: 5, card: 'S-9' }];
  assert.strictEqual(Bot.decide(s, 0).card, 'S-14');
  // خطر يخيس الكبير (باقي ورقه كلها أكبر أوراق موجودة): يرمي الكبير
  s.hands[0] = [E.BLUE, 'S-14', 'H-14', 'C-14'];
  assert.strictEqual(Bot.decide(s, 0).card, E.BLUE);
  // الصغير ما نزل واللمّة الثانية: لو أخذها بالخال بيفتتح الثالثة ويخيس الصغير، فيرمي الصغير
  Object.assign(s, { greyPlayed: false, trickNo: 1 });
  s.hands[0] = [E.GREY, 'S-14', 'H-4', 'C-5', 'D-6', 'D-7', 'D-8', 'D-9'];
  assert.strictEqual(Bot.decide(s, 0).card, E.GREY);
  // اللمّة الأولى: ما فيه خطر، يرمي الخال
  s.trickNo = 0;
  assert.strictEqual(Bot.decide(s, 0).card, 'S-14');
  // زميله رمى أكبر حكم باقي (الخال): ما يرمي جوكر
  Object.assign(s, { greyPlayed: true, trickNo: 3 });
  s.hands[0] = [E.BLUE, 'S-3', 'H-4', 'C-5', 'D-6', 'D-7'];
  s.trick = [{ seat: 3, card: 'S-9' }, { seat: 4, card: 'S-14' }, { seat: 5, card: 'S-10' }];
  assert.strictEqual(Bot.decide(s, 0).card, 'S-3');
});

test('bot only has to throw the big joker when all its other cards are top cards (or two cards left and the other takes this trick)', () => {
  const s = E.createMatch({ khabis: 5 });
  Object.assign(s, { phase: 'playing', trump: 'S', currentBid: 6, buyer: 1, greyPlayed: true, trickNo: 6, turn: 0, played: [] });
  // زميله ماسك اللمّة وورقه مو كلها أكبر أوراق: يلعب طبيعي (أصغر ورقة)
  s.hands[0] = [E.BLUE, 'H-9', 'C-3'];
  s.trick = [{ seat: 4, card: 'H-14' }, { seat: 5, card: 'H-10' }];
  assert.strictEqual(Bot.decide(s, 0).card, 'H-9');
  // ورقه الباقية كلها أكبر أوراق (خال الكلفس والديمن): مجبور يرمي الكبير
  s.hands[0] = [E.BLUE, 'C-14', 'D-14'];
  assert.strictEqual(Bot.decide(s, 0).card, E.BLUE);
  // باقي ورقه كله حكم (حتى لو فيه حكم صغير): يقطع بالكبير بدل أصغر حكم، وإلا كل الافتتاحيات تصير عنده
  s.hands[0] = [E.BLUE, 'S-7', 'S-14', 'S-12'];
  s.trick = [{ seat: 5, card: 'H-13' }];
  assert.strictEqual(Bot.decide(s, 0).card, E.BLUE);
  // حكم مع ورقة كبيرة من نوع ثاني: نفس الشي
  s.hands[0] = [E.BLUE, 'S-10', 'S-14', 'H-14'];
  s.trick = [{ seat: 5, card: 'D-13' }];
  assert.strictEqual(Bot.decide(s, 0).card, E.BLUE);
  // حكم مع ورقة صغيرة من نوع ثاني: يقدر يطلّع الافتتاح فيها، فما يضطر
  s.hands[0] = [E.BLUE, 'S-10', 'S-14', 'H-4'];
  s.trick = [{ seat: 5, card: 'D-13' }];
  assert.notStrictEqual(Bot.decide(s, 0).card, E.BLUE);
  // الكبير ما ينرمى فوق صغير زميله
  s.hands[0] = [E.BLUE, 'C-14', 'D-14'];
  s.trick = [{ seat: 4, card: E.GREY }, { seat: 5, card: 'H-10' }];
  assert.notStrictEqual(Bot.decide(s, 0).card, E.BLUE);
  // باقي ورقتين والثانية تفوز باللمّة قبل الأخيرة: يرمي الكبير الحين
  s.hands[0] = [E.BLUE, 'S-14'];
  s.trick = [{ seat: 5, card: 'H-10' }];
  assert.strictEqual(Bot.decide(s, 0).card, E.BLUE);
  // يفتتح ومعه الكبير وقربت النهاية: أضعف ورقة
  s.trick = [];
  s.hands[0] = [E.BLUE, 'S-14', 'C-3'];
  assert.strictEqual(Bot.decide(s, 0).card, 'C-3');
});

test('bot: throws a joker when an opponent holds the trick and no normal card can beat it', () => {
  const s = E.createMatch({ khabis: 5 });
  Object.assign(s, { phase: 'playing', trump: 'S', currentBid: 6, buyer: 1, greyPlayed: true, trickNo: 4, turn: 0 });
  // الخصم نزّل الخال، والبوت عنده أصغر من النوع وعنده الكبير
  s.hands[0] = [E.BLUE, 'H-9', 'H-3'];
  s.trick = [{ seat: 5, card: 'H-14' }];
  assert.strictEqual(Bot.decide(s, 0).card, E.BLUE);
  // يقدر يغلبه بأكبر ورقة باقية من النوع: يرميها ويخلي الكبير (يلعب طبيعي)
  s.hands[0] = [E.BLUE, 'H-13', 'H-3', 'C-4', 'D-5'];
  s.played = ['H-14'];
  s.trick = [{ seat: 5, card: 'H-10' }];
  assert.strictEqual(Bot.decide(s, 0).card, 'H-13');
  s.played = [];
  // الكبير قبل نزول الصغير يخسّر المباراة: ما يرميه
  s.greyPlayed = false;
  s.hands[0] = [E.BLUE, 'H-9', 'H-3'];
  s.trick = [{ seat: 5, card: 'H-14' }];
  assert.notStrictEqual(Bot.decide(s, 0).card, E.BLUE);
  // الصغير يغلب الخال
  s.hands[0] = [E.GREY, 'H-9', 'H-3'];
  assert.strictEqual(Bot.decide(s, 0).card, E.GREY);
});

test('bot leads: highest trump when own team bought, lowest trump on 3rd trick before small joker', () => {
  const s = E.createMatch({ khabis: 5 });
  Object.assign(s, { phase: 'playing', trump: 'S', currentBid: 6, buyer: 2, greyPlayed: true, trickNo: 4, turn: 0, trick: [] });
  s.hands[0] = ['S-13', 'S-4', 'H-14', 'D-9'];
  assert.strictEqual(Bot.decide(s, 0).card, 'S-13');
  s.trickNo = 2; s.greyPlayed = false;
  assert.strictEqual(Bot.decide(s, 0).card, 'S-4');
  // الشاري من الخصم: ما يفتتح بحكم
  s.buyer = 1; s.trickNo = 4; s.greyPlayed = true;
  assert.strictEqual(Bot.decide(s, 0).card, 'H-14');
});

test('bot stops leading trump once only the teammate buyer followed its trump lead', () => {
  const s = E.createMatch({ khabis: 5 });
  Object.assign(s, { phase: 'playing', trump: 'S', currentBid: 6, buyer: 2, greyPlayed: true, trickNo: 4, turn: 0, trick: [] });
  s.hands[0] = ['S-13', 'S-4', 'H-14', 'D-9'];
  // افتتح بحكم وكلهم رموا حكم: يكمل بالحكم
  s.tricks = [{ winner: 0, cards: [{ seat: 0, card: 'S-14' }, { seat: 1, card: 'S-2' }, { seat: 2, card: 'S-3' }, { seat: 3, card: 'S-5' }, { seat: 4, card: 'S-6' }, { seat: 5, card: 'S-7' }] }];
  assert.strictEqual(Bot.decide(s, 0).card, 'S-13');
  // افتتح بحكم ومحد رمى حكم غير الشاري (مقعد 2): يفتتح من غير الحكم
  s.tricks.push({ winner: 0, cards: [{ seat: 0, card: 'S-12' }, { seat: 1, card: 'H-2' }, { seat: 2, card: 'S-8' }, { seat: 3, card: 'D-2' }, { seat: 4, card: 'C-2' }, { seat: 5, card: 'H-3' }] });
  assert.strictEqual(Bot.decide(s, 0).card, 'H-14');
  // الشاري نفسه ما تنطبق عليه القاعدة
  s.buyer = 0;
  assert.strictEqual(Bot.decide(s, 0).card, 'S-13');
});

test('bot: never misses a winnable trick (void suit: lowest winning trump over the opponent)', () => {
  const s = E.createMatch({ khabis: 5 });
  Object.assign(s, { phase: 'playing', trump: 'S', currentBid: 6, buyer: 1, greyPlayed: true, trickNo: 4, turn: 0 });
  s.hands[0] = ['S-3', 'S-12', 'D-2'];
  s.trick = [{ seat: 4, card: 'H-9' }, { seat: 5, card: 'S-10' }]; // الخصم قطع بحكم
  assert.strictEqual(Bot.decide(s, 0).card, 'S-12');
});

test('bot buys (6) only with 6+ cards of one suit, otherwise passes', () => {
  const s = E.createMatch({ khabis: 5 });
  assert.strictEqual(s.phase, 'bidding');
  const seat = s.turn;
  // خمس سبيت قوية + جوكرين + خالين: ما يكفي
  s.hands[seat] = [E.BLUE, E.GREY, 'S-14', 'S-13', 'S-12', 'S-11', 'S-10', 'H-14', 'D-14'];
  assert.strictEqual(Bot.decide(s, seat).value, 'pass');
  s.hands[seat] = ['H-2', 'H-3', 'H-4', 'H-5', 'H-6', 'H-7', 'C-2', 'D-3', 'S-4'];
  assert.strictEqual(Bot.decide(s, seat).value, 6);
});

test('bot: madmoon buyer leads the small joker -> lowest non-trump card of any suit', () => {
  const s = E.createMatch({ khabis: 5 });
  Object.assign(s, { phase: 'playing', trump: 'S', currentBid: 6, buyer: 0, madmoon: true, bluePlayed: true, greyPlayed: true, trickNo: 4, turn: 1 });
  s.trick = [{ seat: 0, card: E.GREY }];
  s.hands[1] = ['S-2', 'H-9', 'D-4', 'C-13'];
  assert.strictEqual(Bot.decide(s, 1).card, 'D-4'); // خصم: ما يرمي حكم
  s.hands[1] = ['S-2', 'S-9'];
  assert.strictEqual(Bot.decide(s, 1).card, 'S-2'); // ما عنده إلا حكم
  s.turn = 3; s.trick.push({ seat: 1, card: 'D-4' }, { seat: 2, card: 'H-3' });
  s.hands[3] = ['S-3', 'C-10', 'H-5'];
  assert.strictEqual(Bot.decide(s, 3).card, 'H-5'); // زميل الشاري بعد
});

test('bot follows with its top card only if it is the highest left, otherwise its lowest', () => {
  const s = E.createMatch({ khabis: 5 });
  Object.assign(s, { phase: 'playing', trump: 'S', currentBid: 6, buyer: 1, greyPlayed: true, trickNo: 4, turn: 2 });
  s.trick = [{ seat: 1, card: 'H-7' }];
  s.hands[2] = ['H-13', 'H-3', 'D-2'];
  s.played = [];
  assert.strictEqual(Bot.decide(s, 2).card, 'H-3'); // الخال ما نزل: يرمي الأصغر
  s.played = ['H-14', 'C-2', 'C-3', 'C-4', 'C-5', 'C-6'];
  assert.strictEqual(Bot.decide(s, 2).card, 'H-13'); // الخال نزل: الشايب هو الأكبر
  s.hands[2] = ['H-12', 'H-3'];
  s.played = ['H-14'];
  assert.strictEqual(Bot.decide(s, 2).card, 'H-3'); // الشايب ما نزل: البنت ما تنرمي
  s.played = ['H-14', 'H-13'];
  assert.strictEqual(Bot.decide(s, 2).card, 'H-12');
});

test('bot: teammate buyer leads a low trump -> joker if held, else highest trump', () => {
  const s = E.createMatch({ khabis: 5 });
  Object.assign(s, { phase: 'playing', trump: 'S', currentBid: 6, buyer: 0, greyPlayed: false, trickNo: 2, turn: 1 });
  s.played = [];
  s.trick = [{ seat: 0, card: 'S-3' }, { seat: 1, card: 'S-5' }];
  s.turn = 2;
  s.hands[2] = [E.GREY, 'S-4', 'S-11', 'H-2'];
  assert.strictEqual(Bot.decide(s, 2).card, E.GREY);
  s.hands[2] = ['S-4', 'S-11', 'H-2'];
  s.greyPlayed = true;
  assert.strictEqual(Bot.decide(s, 2).card, 'S-11');
});

test('bot void in led suit, opponent trumped: over-trump, else joker, else no wasted trump', () => {
  const s = E.createMatch({ khabis: 5 });
  Object.assign(s, { phase: 'playing', trump: 'S', currentBid: 6, buyer: 1, greyPlayed: true, trickNo: 4, turn: 0, played: [] });
  s.trick = [{ seat: 4, card: 'H-9' }, { seat: 5, card: 'S-8' }];
  s.hands[0] = ['S-3', 'S-10', 'S-13', 'D-2', E.GREY];
  assert.strictEqual(Bot.decide(s, 0).card, 'S-10'); // أصغر حكم يغلب، والجوكر يتخلّى
  s.hands[0] = ['S-3', E.GREY, 'D-2'];
  assert.strictEqual(Bot.decide(s, 0).card, E.GREY);
  s.hands[0] = ['S-3', E.BLUE, 'D-2'];
  assert.strictEqual(Bot.decide(s, 0).card, E.BLUE);
  s.hands[0] = ['S-3', 'D-2', 'C-9'];
  assert.strictEqual(Bot.decide(s, 0).card, 'D-2'); // ما يضيّع حكمه الصغير
});

test('bot buyer on a trump lead: top trump left or a joker, unless a mate holds the top after the buyer', () => {
  const s = E.createMatch({ khabis: 5 });
  Object.assign(s, { phase: 'playing', trump: 'S', currentBid: 6, buyer: 0, greyPlayed: true, trickNo: 4, turn: 0, played: [] });
  s.trick = [{ seat: 5, card: 'S-5' }];
  s.hands[0] = ['S-14', 'S-3', 'H-2'];
  assert.strictEqual(Bot.decide(s, 0).card, 'S-14');
  s.hands[0] = ['S-12', 'S-3', E.BLUE];
  assert.strictEqual(Bot.decide(s, 0).card, E.BLUE); // البنت مو الأكبر: الجوكر
  // زميله نزّل الشايب والخال عند الشاري: يرمي أصغر حكم
  s.trick = [{ seat: 3, card: 'S-5' }, { seat: 4, card: 'S-13' }, { seat: 5, card: 'S-6' }];
  s.hands[0] = ['S-14', 'S-3'];
  assert.strictEqual(Bot.decide(s, 0).card, 'S-3');
  // زميله نزّل البنت والشايب ما نزل: الشاري يرمي الخال
  s.trick = [{ seat: 3, card: 'S-5' }, { seat: 4, card: 'S-12' }, { seat: 5, card: 'S-6' }];
  assert.strictEqual(Bot.decide(s, 0).card, 'S-14');
});

test('majbur: failing costs only 6 to the opponents, and no bawan offer while sweeping', () => {
  let s = finishTrick({ bidValue: 6, majbur: true, tricksWon: [4, 3], winnerSeat: 1 });
  assert.deepStrictEqual([s.lastRound.type, s.scores], ['failed', [0, 6]]);
  s = finishTrick({ bidValue: 6, majbur: true, tricksWon: [4, 0], winnerSeat: 0 });
  assert.strictEqual(s.phase, 'playing'); // يكمل عادي بدون نافذة الباون
  assert.strictEqual(E.viewFor(s, 0).bawanOffer, false);
});

test('bot khabis picks «6 مجبور» when nobody bid; timeout does the same', () => {
  const s = E.createMatch({ khabis: 2 });
  for (const seat of [3, 4, 5, 0, 1]) E.bid(s, seat, 'pass');
  assert.strictEqual(Bot.decide(s, 2).value, E.MAJBUR);
  assert.strictEqual(Bot.decide(s, 2, { timeout: true }).value, E.MAJBUR);
});

test('bot holding the small joker leads trick 2 with its lowest card', () => {
  const s = E.createMatch({ khabis: 5 });
  Object.assign(s, { phase: 'playing', trump: 'S', currentBid: 6, buyer: 1, greyPlayed: false, trickNo: 1, turn: 0, trick: [], played: [] });
  s.hands[0] = [E.GREY, 'H-14', 'D-9', 'C-3', 'S-12'];
  assert.strictEqual(Bot.decide(s, 0).card, 'C-3');
  s.buyer = 2; // حتى لو فريقه هو الشاري
  assert.strictEqual(Bot.decide(s, 0).card, 'C-3');
});

test('trick 3, small joker still out: the others throw their lowest card and never trump', () => {
  const s = E.createMatch({ khabis: 5 });
  Object.assign(s, { phase: 'playing', trump: 'S', currentBid: 6, buyer: 1, greyPlayed: false, trickNo: 2, turn: 0, played: [] });
  s.trick = [{ seat: 5, card: 'H-9' }];
  s.hands[0] = ['H-14', 'H-3', 'S-12'];
  assert.strictEqual(Bot.decide(s, 0).card, 'H-3'); // عنده النوع: أصغره
  s.hands[0] = ['S-3', 'S-12', 'D-10', 'C-5'];
  assert.strictEqual(Bot.decide(s, 0).card, 'C-5'); // ما عنده: أصغر ورقة وما يقطع
  s.hands[0] = [E.GREY, 'H-3'];
  assert.strictEqual(Bot.decide(s, 0).card, E.GREY); // اللي معه الصغير يرميه
});

test('bot leading trick 3 with a teammate buyer: lowest trump only if it is 2..7', () => {
  const s = E.createMatch({ khabis: 5 });
  Object.assign(s, { phase: 'playing', trump: 'S', currentBid: 6, buyer: 2, greyPlayed: false, trickNo: 2, turn: 0, trick: [], played: [] });
  s.hands[0] = ['S-6', 'S-13', 'H-14', 'D-4'];
  assert.strictEqual(Bot.decide(s, 0).card, 'S-6');
  s.hands[0] = ['S-9', 'S-13', 'H-14', 'D-4'];
  assert.strictEqual(Bot.decide(s, 0).card, 'D-4');
});

test('bot plays its lowest non-trump under a teammate holding the top card of the led suit', () => {
  const s = E.createMatch({ khabis: 5 });
  Object.assign(s, { phase: 'playing', trump: 'S', currentBid: 6, buyer: 1, greyPlayed: true, trickNo: 4, turn: 0, played: ['H-14'] });
  s.trick = [{ seat: 3, card: 'H-5' }, { seat: 4, card: 'H-13' }, { seat: 5, card: 'H-7' }];
  s.hands[0] = ['S-2', 'D-12', 'C-4'];
  assert.strictEqual(Bot.decide(s, 0).card, 'C-4');
});

test('the last bot of its team plays to win the trick when its team is losing it', () => {
  const play = (seat, trick, hand) => {
    const s = setup({ hands: [[], [], [], [], [], []], buyer: 2 });
    s.phase = 'playing';
    s.trump = 'S';
    s.greyPlayed = true;
    s.turn = seat;
    s.trick = trick;
    s.hands[seat] = hand;
    return Bot.decide(s, seat).card;
  };
  const losing = [{ seat: 1, card: 'H-3' }, { seat: 2, card: 'H-4' }, { seat: 3, card: 'H-5' }, { seat: 4, card: 'H-10' }];
  // بعده خصم بس: يرمي ورقة تغلب حتى لو مو الأكبر الباقية
  assert.strictEqual(play(5, losing, ['H-12', 'H-6', 'D-2']), 'H-12');
  // أصغر ورقة تغلب تكفي
  assert.strictEqual(play(5, losing, ['H-13', 'H-11', 'H-6']), 'H-11');
  // ما عنده ورقة تغلب: يرمي الجوكر
  assert.strictEqual(play(5, losing, ['H-6', 'JG', 'D-2']), 'JG');
  // زميله فايز باللمّة بالولد والبوت معه البنت (ملاصقة، ما تفرق): يخليها له ويرمي الأصغر
  assert.strictEqual(play(5, [{ seat: 1, card: 'H-3' }, { seat: 2, card: 'H-4' }, { seat: 3, card: 'H-11' }, { seat: 4, card: 'H-5' }], ['H-12', 'H-6']), 'H-6');
  // باقي زميل بعده: ما يتغير لعبه
  assert.strictEqual(play(3, [{ seat: 1, card: 'H-3' }, { seat: 2, card: 'H-10' }], ['H-12', 'H-6']), 'H-6');
});

test('finished rounds go into the match history with the running score', () => {
  const g = E.createMatch({ winScore: 54 });
  g.phase = 'playing';
  g.buyer = 1; g.currentBid = 6; g.majbur = false; g.tricksWon = [2, 7];
  E.endRound(g, { type: 'made', team: 1, points: 6 });
  const h = E.viewFor(g, 0).history;
  assert.strictEqual(h.length, 1);
  assert.strictEqual(h[0].round, 1);
  assert.deepStrictEqual(h[0].scores, [0, 6]);
});

test('bot never looks at other players\' hands: reshuffling them does not change its decision', () => {
  for (const players of [6, 4]) {
    let seed = players * 31;
    const rng = () => { seed = (seed * 16807) % 2147483647; return seed / 2147483647; };
    let checked = 0;
    for (let g = 0; g < 30; g++) {
      const s = E.createMatch({ rng, players });
      while (s.phase !== 'matchEnd') {
        if (s.phase === 'roundEnd') { E.nextRound(s, rng); continue; }
        const seat = s.phase === 'bawanOffer' ? s.buyer : s.turn;
        const action = Bot.decide(s, seat);
        // نسخة ثانية من نفس اللحظة، بس أوراق الباقين متخربطة بينهم (نفس العدد لكل واحد)
        const copy = structuredClone(s);
        const pool = [];
        for (let p = 0; p < players; p++) if (p !== seat) pool.push(...copy.hands[p]);
        for (let i = pool.length - 1; i > 0; i--) { const j = Math.floor(rng() * (i + 1)); [pool[i], pool[j]] = [pool[j], pool[i]]; }
        for (let p = 0; p < players; p++) if (p !== seat) copy.hands[p] = pool.splice(0, copy.hands[p].length);
        assert.deepStrictEqual(Bot.decide(copy, seat), action);
        checked++;
        Bot.apply(s, seat, action);
      }
    }
    assert.ok(checked > 1000);
  }
});

test('bot with the big joker does not gamble on a king when the ace is unknown: it plays the joker', () => {
  const s = E.createMatch({ khabis: 5, players: 4 });
  Object.assign(s, { phase: 'playing', trump: 'H', currentBid: 6, buyer: 0, greyPlayed: true, trickNo: 3, turn: 2, played: [] });
  // زميله (0) افتتح بسبيت صغيرة، الخصم (1) رمى أصغر، والبوت (2) معه الباشة والكبير، وباقي خصم (3) بعده
  s.hands[2] = ['S-13', E.BLUE, 'D-4', 'C-5', 'C-6', 'D-7'];
  s.trick = [{ seat: 0, card: 'S-6' }, { seat: 1, card: 'S-3' }];
  assert.strictEqual(Bot.decide(s, 2).card, E.BLUE);
  // الخال نزل من قبل: الباشة صارت أكبر ورقة باقية، يرميها ويخلي الكبير
  s.played = ['S-14'];
  assert.strictEqual(Bot.decide(s, 2).card, 'S-13');
  // ما معه الكبير: ياخذها بالباشة مثل قبل
  s.played = [];
  s.hands[2] = ['S-13', 'D-4', 'C-5', 'C-6', 'D-7'];
  assert.strictEqual(Bot.decide(s, 2).card, 'S-13');
});

test('mate ruffed a side suit and the bot is void too: it leaves the trick to its mate and does not overtrump', () => {
  const s = E.createMatch({ khabis: 5 });
  Object.assign(s, { phase: 'playing', trump: 'S', currentBid: 6, buyer: 1, greyPlayed: true, trickNo: 3, turn: 0, played: [] });
  // الخصم (3) افتتح هاس، زميله (4) قطع بسبعة الحكم، والبوت ما عنده هاس وعنده حكم أكبر: ما يقطع فوقه
  s.hands[0] = ['S-12', 'S-3', 'C-5', 'D-6', 'D-9'];
  s.trick = [{ seat: 3, card: 'H-10' }, { seat: 4, card: 'S-7' }, { seat: 5, card: 'H-4' }];
  assert.strictEqual(Bot.decide(s, 0).card, 'C-5');
  // كل ورقه حكم: يرمي أصغر حكم (ما يغلب زميله)
  s.hands[0] = ['S-12', 'S-3', 'S-9'];
  assert.strictEqual(Bot.decide(s, 0).card, 'S-3');
});

test('mate (buyer) leads a trump that is not sure to win: the bot throws the joker, unless it holds the highest trump left', () => {
  const s = E.createMatch({ khabis: 5 });
  Object.assign(s, { phase: 'playing', trump: 'S', currentBid: 6, buyer: 4, greyPlayed: true, trickNo: 3, turn: 0, played: [] });
  // الشاري (4) زميل البوت (0) افتتح بالبنت (والخال ما نزل)، والخصم (5) رمى حكم أصغر، وباقي خصوم بعد البوت
  s.hands[0] = ['S-13', E.BLUE, 'H-5', 'D-6', 'C-9', 'C-4', 'D-11'];
  // البنت مو مضمونة (الخال برا) والشايب مو أكبر حكم باقي: يرمي الجوكر
  s.trick = [{ seat: 4, card: 'S-12' }, { seat: 5, card: 'S-4' }];
  assert.strictEqual(Bot.decide(s, 0).card, E.BLUE);
  // الخال نزل قبل: الشايب صار أكبر حكم باقي، يرميه ويخلي الجوكر
  s.played = ['S-14'];
  assert.strictEqual(Bot.decide(s, 0).card, 'S-13');
  s.played = [];
  // الخصم غلب البنت بالخال: الحين يرمي الجوكر
  s.trick = [{ seat: 4, card: 'S-12' }, { seat: 5, card: 'S-14' }];
  assert.strictEqual(Bot.decide(s, 0).card, E.BLUE);
  // ما عنده حكم والبنت تفوز بس مو مضمونة: يرمي الجوكر
  s.hands[0] = [E.BLUE, 'H-5', 'D-6', 'C-9', 'C-4', 'D-11', 'H-12'];
  s.trick = [{ seat: 4, card: 'S-12' }, { seat: 5, card: 'S-4' }];
  assert.strictEqual(Bot.decide(s, 0).card, E.BLUE);
  // الخصوم كلهم بان إنهم خلص حكمهم (رموا غير حكم على افتتاح بحكم بلمّة قبل): يأجّل الجوكر ويرمي أصغر ورقة
  s.tricks = [{ cards: [{ seat: 4, card: 'S-5' }, { seat: 5, card: 'H-6' }, { seat: 0, card: 'S-6' }, { seat: 1, card: 'D-7' }, { seat: 2, card: 'S-7' }, { seat: 3, card: 'C-8' }], winner: 2 }];
  s.played = ['S-5', 'H-6', 'S-6', 'D-7', 'S-7', 'C-8'];
  assert.strictEqual(Bot.decide(s, 0).card, 'C-4', 'الخصوم كلهم خلص حكمهم: يأجّل الجوكر');
  s.tricks = [];
  s.played = [];
});

test('mate ruffed and is winning: the bot does not throw the big joker over it (unless it could get stuck with it soon)', () => {
  const s = E.createMatch({ khabis: 5 });
  Object.assign(s, { phase: 'playing', trump: 'D', currentBid: 6, buyer: 2, greyPlayed: true, trickNo: 3, turn: 0, played: [] });
  // الخصم (3) افتتح هاس، زميله (4) قطع بحكم، والبوت ما عنده هاس، ورقه كبير (خطر الكبير) بس باقي معه 6 أوراق
  s.hands[0] = ['D-14', E.BLUE, 'D-13', 'S-13', 'D-12', 'C-14'];
  s.trick = [{ seat: 3, card: 'H-10' }, { seat: 4, card: 'D-8' }, { seat: 5, card: 'H-4' }];
  assert.strictEqual(Bot.decide(s, 0).card, 'S-13');
  // باقي معه 3 أوراق كلها كبار: الحين يرميه عشان ما يخيسه
  s.hands[0] = ['D-14', E.BLUE, 'C-14'];
  assert.strictEqual(Bot.decide(s, 0).card, E.BLUE);
});

test('no signals: bids start at 5, forced is «5 مجبور» (5 points win or lose), a failed 5 gives 10', () => {
  const s = E.createMatch({ khabis: 2, signals: false });
  assert.deepStrictEqual(E.legalBids(s, 3), ['pass', 5, 6, 7, 8, 9]);
  assert.strictEqual(E.viewFor(s, 3).minBid, 5);
  for (const seat of [3, 4, 5, 0, 1]) E.bid(s, seat, 'pass');
  E.bid(s, 2, E.MAJBUR);
  assert.strictEqual(s.currentBid, 5);
  assert.strictEqual(s.majbur, true);
  // مع إشارة: مثل قبل (من 6)
  const t = E.createMatch({ khabis: 2 });
  assert.deepStrictEqual(E.legalBids(t, 3), ['pass', 6, 7, 8, 9]);
  assert.strictEqual(E.viewFor(t, 3).minBid, 6);
  // 5 ما جابها: الخصم ياخذ 10، والمجبور 5 بس
  const u = E.createMatch({ khabis: 2, signals: false });
  E.bid(u, 3, 5);
  for (const seat of [4, 5, 0, 1, 2]) E.bid(u, seat, 'pass');
  const opp = 1 - E.teamOf(3);
  u.phase = 'playing'; u.greyPlayed = true; u.trickNo = 5; u.tricksWon = [0, 0]; u.tricksWon[opp] = 5;
  E.resolveAfterTrick(u);
  assert.deepStrictEqual([u.lastRound.type, u.lastRound.team, u.lastRound.points], ['failed', opp, 10]);
});

test('bot keeps its joker under a small mate trump when all opponents are out of trump', () => {
  const s = E.createMatch({ khabis: 5 });
  Object.assign(s, { phase: 'playing', trump: 'S', currentBid: 6, buyer: 2, greyPlayed: true, bluePlayed: false, trickNo: 3, turn: 0 });
  s.hands[0] = [E.BLUE, 'S-4', 'H-9', 'H-2'];
  s.played = ['S-14', 'H-6', 'S-6', 'D-7', 'S-7', 'C-9', E.GREY];
  // الزميل (الشاري) افتتح بأصغر حكم
  s.trick = [{ seat: 2, card: 'S-3' }, { seat: 3, card: 'H-5' }, { seat: 4, card: 'D-2' }, { seat: 5, card: 'C-4' }];
  // لمّة قبل افتتحت بحكم والخصوم (1، 3، 5) رموا غير الحكم: خلص حكمهم
  s.tricks = [{ cards: [{ seat: 2, card: 'S-14' }, { seat: 3, card: 'H-6' }, { seat: 4, card: 'S-6' }, { seat: 5, card: 'D-7' }, { seat: 0, card: 'S-7' }, { seat: 1, card: 'C-9' }], winner: 2 }];
  assert.strictEqual(Bot.decide(s, 0).card, 'S-4');
  // وإذا واحد من الخصوم ممكن عنده حكم: ممكن يرمي الجوكر مثل قبل
  s.tricks[0].cards[5].card = 'S-9';
  assert.notStrictEqual(Bot.decide(s, 0).card, 'H-9');
});

test('bot: discarding on a small-joker lead does not prove a player is out of trump', () => {
  const s = E.createMatch({ khabis: 5 });
  Object.assign(s, { phase: 'playing', trump: 'S', currentBid: 6, buyer: 2, greyPlayed: true, bluePlayed: false, trickNo: 3, turn: 0 });
  s.hands[0] = [E.BLUE, 'S-4', 'S-10', 'H-2'];
  s.played = [E.GREY, 'H-6', 'S-6', 'D-7', 'S-7', 'C-9'];
  s.trick = [{ seat: 2, card: 'S-3' }, { seat: 3, card: 'H-5' }, { seat: 4, card: 'D-2' }, { seat: 5, card: 'C-4' }];
  // 1 رمى غير الحكم بس على افتتاح الصغير (أي ورقة مسموحة): يمكن عنده حكم ويغلب زميله
  s.tricks = [{ cards: [{ seat: 2, card: E.GREY }, { seat: 3, card: 'H-6' }, { seat: 4, card: 'S-6' }, { seat: 5, card: 'D-7' }, { seat: 0, card: 'S-7' }, { seat: 1, card: 'C-9' }], winner: 2 }];
  // 1 يلعب بعده وحكم زميله مو مضمون: يرمي الجوكر (القاعدة الجديدة)، مو يعتبر 1 خلص حكمه
  assert.strictEqual(Bot.decide(s, 0).card, E.BLUE);
});

test('bot: against a bid of 8, on a trump opening the buyer\'s opponents keep the trump ace and the small joker', () => {
  const s = E.createMatch({ khabis: 5 });
  Object.assign(s, { phase: 'playing', trump: 'S', currentBid: 8, buyer: 1, greyPlayed: false, bluePlayed: false, trickNo: 0, played: [], tricks: [] });
  const play = (seat, hand, trick) => { s.hands[seat] = hand; s.trick = trick; s.turn = seat; return Bot.decide(s, seat).card; };
  // المفتتح (على يمين الشاري): أصغر حكم، مو الخال
  assert.strictEqual(play(2, ['S-14', 'S-9', 'S-4', 'H-13'], []), 'S-4');
  // اللي بعده: أصغر حكم، حتى لو الخال يغلب
  assert.strictEqual(play(4, ['S-14', 'S-11', 'S-6', 'D-2'], [{ seat: 2, card: 'S-9' }, { seat: 3, card: 'S-10' }]), 'S-6');
  // معه الجوكر الصغير والخال: الخال (مو الصغير)
  assert.strictEqual(play(4, ['S-14', 'S-11', 'S-6', E.GREY, 'D-2'], [{ seat: 2, card: 'S-9' }, { seat: 3, card: 'S-10' }]), 'S-14');
  assert.strictEqual(play(0, [E.GREY, 'S-14', 'S-7', 'C-3'], [{ seat: 2, card: 'S-9' }, { seat: 3, card: 'S-12' }, { seat: 4, card: 'S-2' }, { seat: 5, card: 'S-3' }]), 'S-14');
  assert.strictEqual(play(2, [E.GREY, 'S-14', 'S-4', 'H-9'], []), 'S-14', 'المفتتح بعد');
  // معه الصغير بدون الخال: أصغر حكم
  assert.strictEqual(play(4, [E.GREY, 'S-12', 'S-6', 'D-2'], [{ seat: 2, card: 'S-9' }, { seat: 3, card: 'S-10' }]), 'S-6');
  // ما عنده حكم: أصغر ورقة، بدون الجوكر الصغير
  assert.strictEqual(play(4, [E.GREY, 'H-12', 'H-3', 'C-9'], [{ seat: 2, card: 'S-9' }, { seat: 3, card: 'S-10' }]), 'H-3');
  // ما عنده إلا الخال والجوكرين: الخال (الكبير قبل الصغير يخسّر المباراة)
  assert.strictEqual(play(4, ['S-14', E.GREY, E.BLUE], [{ seat: 2, card: 'S-9' }, { seat: 3, card: 'S-10' }]), 'S-14');
  // زملاء الشاري ما تتغير عليهم: الشاري يقدر يرمي الخال
  assert.strictEqual(play(3, ['S-14', 'S-5', 'H-2'], [{ seat: 2, card: 'S-9' }]), 'S-14');
  // مو أول لمّة، أو مزايدة مو 8، أو افتتاح بغير الحكم: مثل قبل
  s.currentBid = 7;
  assert.strictEqual(play(4, ['S-14', 'S-6', 'D-2'], [{ seat: 2, card: 'S-9' }, { seat: 3, card: 'S-10' }]), 'S-14');
});
