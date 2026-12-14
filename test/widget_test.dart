import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumacast/main.dart';
import 'package:media_kit/media_kit.dart' hide Player;
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    try {
      MediaKit.ensureInitialized();
    } catch (_) {}
  });
  testWidgets('smoke', (t) async {
    await t.pumpWidget(const App());
    await t.pump();
    expect(find.textContaining('LumaCast'), findsWidgets);
    expect(find.byIcon(Icons.cast), findsOneWidget);
    expect(find.byIcon(Icons.more_vert), findsOneWidget);
  });
  testWidgets('Laufende Episode zeigt animierten Wiedergabe-Chip mit Restzeit', (t) async {
    final player = Player();
    final ep = Episode('Test-Episode', 'Test-Podcast', 'https://example.com/ep.mp3', '', '', '', '', 'g-chip');
    player.cur = ep;
    player.dur = const Duration(minutes: 32, seconds: 27);
    player.pos = const Duration(minutes: 19);
    player.playing = true;
    await t.pumpWidget(MaterialApp(home: Builder(builder: (ctx) => Scaffold(body: episodeCard(ctx, ep, player)))));
    await t.pump();
    expect(find.textContaining('Wiedergabe läuft'), findsOneWidget);
    expect(find.textContaining('13m 27s verbleibend'), findsOneWidget);
    expect(find.byType(EqualizerIcon), findsOneWidget);
    // kein dispose(): das hängt in der Testumgebung (media_kit-nativ)
  });
  testWidgets('MiniPlayer rendert Skip-Buttons ohne Overflow', (t) async {
    final player = Player();
    final ep = Episode('Test-Episode', 'Test-Podcast', 'https://example.com/ep.mp3', '', '', '', '', 'g-mini');
    player.cur = ep;
    player.dur = const Duration(minutes: 30);
    player.pos = const Duration(minutes: 5);
    player.skipBackSec = 15;
    player.skipFwdSec = 45;
    await t.pumpWidget(MaterialApp(home: Scaffold(body: MiniPlayer(player, onOpen: () {}))));
    await t.pump();
    expect(find.text('15s'), findsOneWidget);
    expect(find.text('45s'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
