// محرك التطبيق والبوت نفس السيرفر بالضبط: نعيد مباريات ولّدها السيرفر (server/tools/make-traces.js)
// وبكل خطوة نقارن قرار البوت، واللي يشوفه كل لاعب. لملف ثاني: TRACES=path flutter test test/engine_parity_test.dart
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kout/bot.dart' as bot;
import 'package:kout/engine.dart';

int _imul(int a, int b) => (a * b) & 0xFFFFFFFF;

Rng _mulberry32(int seed) {
  var a = seed & 0xFFFFFFFF;
  return () {
    a = (a + 0x6D2B79F5) & 0xFFFFFFFF;
    var t = _imul(a ^ (a >> 15), 1 | a);
    t = ((t + _imul(t ^ (t >> 7), 61 | t)) & 0xFFFFFFFF) ^ t;
    return (t ^ (t >> 14)) / 4294967296;
  };
}

String _hash(String s) {
  var h = 0x811c9dc5;
  for (final u in s.codeUnits) {
    h = _imul(h ^ u, 0x01000193);
  }
  return h.toRadixString(36);
}

void main() {
  test('the app engine and bot match the server step by step', () {
    final lines = File(Platform.environment['TRACES'] ?? 'test/fixtures/engine_traces.txt').readAsLinesSync();
    late Match g;
    late String name;
    var steps = 0;
    String snap() => _hash(jsonEncode([for (var s = 0; s < g.players; s++) g.viewFor(s)]) + jsonEncode(g.resolvedSignal));
    for (final (i, line) in lines.indexed) {
      final p = line.split(' ');
      switch (p[0]) {
        case 'M':
          g = Match(players: int.parse(p[2]), winScore: int.parse(p[3]), signals: p[4] == '1', rng: _mulberry32(int.parse(p[1])));
          name = 'match ${p[1]}';
        case 'N':
          g.nextRound();
          expect(snap(), p[1], reason: '$name line ${i + 1}: new round');
        case 'S':
          String r;
          try {
            r = jsonEncode(g.signal(int.parse(p[1]), p[2] == '-' ? [] : p[2].split('')));
          } on IllegalMove catch (e) {
            r = e.msg;
          }
          expect(_hash(r), p[3], reason: '$name line ${i + 1}: signal $r');
          expect(snap(), p[4], reason: '$name line ${i + 1}: after signal');
        case 'A':
          steps++;
          final seat = int.parse(p[1]);
          expect('${bot.decide(g, seat)?.value}', p[3], reason: '$name line ${i + 1}: bot decision, trick ${g.trick}, hand ${g.hands[seat]}, trump ${g.trump}');
          final Object value = switch (p[2]) { 'bid' => int.tryParse(p[4]) ?? p[4], 'bawan' => p[4] == 'true', _ => p[4] };
          bot.applyAction(g, seat, (type: p[2], value: value));
          expect(snap(), p[5], reason: '$name line ${i + 1}: after ${p[2]} ${p[4]}');
      }
    }
    // ignore: avoid_print
    print('checked $steps moves');
    expect(steps, greaterThan(1000));
  });
}
