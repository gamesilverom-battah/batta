// أسماء طويلة (13 حرف) على الطاولة، طولي وعرضي: flutter test test/capture_long_names_test.dart -> build/preview_names_*.png
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kout/cards.dart';
import 'package:kout/main.dart';
import 'package:kout/net.dart';
import 'package:kout/sounds.dart';
import 'package:kout/table.dart';

class _Client extends GameClient {}

Map<String, dynamic> _view() => {
      'seat': 0, 'players': 6, 'team': 0, 'phase': 'playing', 'round': 2, 'scores': [24, 19], 'khabis': 3, 'turn': 0,
      'hand': ['H-14', 'H-7', 'C-13', 'C-3', 'D-11', 'D-10', 'D-8', 'S-9', 'JB'],
      'handCounts': [9, 8, 8, 8, 9, 9], 'bids': [], 'currentBid': 7, 'buyer': 0, 'majbur': true, 'trump': 'D',
      'madmoon': false, 'bluePlayed': false, 'bawan': false, 'signals': true,
      'trick': [{'seat': 1, 'card': 'C-14'}, {'seat': 2, 'card': 'C-9'}],
      'trickNo': 3, 'tricksWon': [2, 1], 'greyPlayed': true, 'lastTrick': null, 'lastRound': null, 'winner': null, 'winReason': null,
      'legalBids': [], 'legalCards': ['C-13', 'C-3'], 'blueLoses': false, 'canSignal': true, 'canSignalJoker': true, 'hasJoker': true,
      'bawanOffer': false, 'turnMsLeft': 8000, 'history': [],
    };

void main() {
  setUpAll(() async {
    Sfx.muted = true;
    await (FontLoader('ElMessiri')..addFont(rootBundle.load('assets/fonts/ElMessiri-Bold.ttf'))).load();
    final sdk = Platform.environment['FLUTTER_ROOT'] ?? File(Platform.resolvedExecutable).parent.parent.parent.parent.parent.parent.path;
    final icons = File('$sdk/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
    if (icons.existsSync()) await (FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(icons.readAsBytesSync())))).load();
  });

  testWidgets('long names fit beside the table', (tester) async {
    addTearDown(tester.view.reset);
    for (final (size, name) in const [(Size(390, 844), 'portrait'), (Size(844, 390), 'landscape')]) {
      tester.view.physicalSize = size * 2;
      tester.view.devicePixelRatio = 2;
      final c = _Client()
        ..connected = true
        ..room = {
          't': 'room', 'code': '4821', 'mode': 6, 'started': true, 'you': 0, 'isHost': true,
          'seats': [
            for (final (n, ch, lv) in [('مهند', 'musabbah', 23), ('عبدالرحمن علي', 'khusaib', 14), ('بخيت', 'bakheet', null), ('خليفة الرواحي', 'aslam', 57), ('ود عمتيه', 'wadamtih', null), ('طلال المقبالي', 'bodhirs', 41)])
              {'name': n, 'bot': lv == null, 'connected': true, 'char': ch, 'level': lv},
          ],
        }
        ..view = _view();
      await tester.pumpWidget(RepaintBoundary(key: const ValueKey('shot'), child: KoutApp(key: ValueKey(name), client: c)));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.runAsync(() async {
        final ctx = tester.element(find.byType(KoutApp));
        for (final card in [..._view()['hand'] as List, 'C-14', 'C-9', 'back']) {
          await precacheImage(cardImage(card), ctx);
        }
        await precacheImage(matImage, ctx);
      });
      await tester.pump(const Duration(milliseconds: 600));
      expect(tester.takeException(), isNull);
      await tester.runAsync(() async {
        final img = await tester.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('shot'))).toImage(pixelRatio: 2);
        File('build/preview_names_$name.png').writeAsBytesSync((await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List());
      });
    }
  });
}
