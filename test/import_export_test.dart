import 'package:flutter_test/flutter_test.dart';
import 'package:lumacast/main.dart';

void main() {
  final subs = [
    Podcast('A & B <Test>', 'Autor "X"', 'https://example.com/feed.xml?a=1&b=2', 'https://example.com/cover.png', 'Nachrichten'),
    Podcast('Zweiter Podcast', '', 'https://example.org/rss', '', ''),
  ];

  test('JSON-Roundtrip erhält Abos', () {
    final back = subsFromJson(subsToJson(subs));
    expect(back.length, 2);
    expect(back.first.title, 'A & B <Test>');
    expect(back.first.feedUrl, subs.first.feedUrl);
    expect(back.last.title, 'Zweiter Podcast');
  });

  test('OPML-Roundtrip erhält Abos inkl. XML-Escaping', () {
    final opml = subsToOpml(subs);
    expect(opml, contains('xmlUrl="https://example.com/feed.xml?a=1&amp;b=2"'));
    final back = subsFromOpml(opml);
    expect(back.length, 2);
    expect(back.first.title, 'A & B <Test>');
    expect(back.first.feedUrl, subs.first.feedUrl);
  });

  test('Fertig gehörte Episode wird als gespielt markiert, nicht gelöscht', () {
    final e = Episode('T', 'Pod', 'https://x/ep.mp3', '', '', '', '', 'g1');
    final fin = PlayProgress(600, 600, '2026-01-01', e, true);
    expect(fin.isFinished, isTrue);
    final almost = PlayProgress(570, 600, '2026-01-01', e); // 95 %
    expect(almost.isFinished, isTrue);
    final mid = PlayProgress(300, 600, '2026-01-01', e);
    expect(mid.isFinished, isFalse);
  });

  test('Sprungmarken werden aus der Beschreibung erkannt', () {
    const desc = 'Intro und News\n00:00 Intro\n12:34 Hauptteil\n1:02:03 Fazit und Ausblick';
    final chs = chaptersFromDescription(desc);
    expect(chs.length, 3);
    expect(chs[0].start, Duration.zero);
    expect(chs[1].start.inSeconds, 12 * 60 + 34);
    expect(chs[1].title, 'Hauptteil');
    expect(chs[2].start.inSeconds, 3600 + 123);
  });

  test('Episoden-ID ist stabil (GUID bevorzugt, sonst URL)', () {
    final withGuid = Episode('T', 'Pod', 'https://x/ep1.mp3', '', '', '', '', 'guid-123');
    final without = Episode('T', 'Pod', 'https://x/ep1.mp3', '', '', '', '');
    expect(withGuid.id, 'Pod|guid-123');
    expect(without.id, 'Pod|https://x/ep1.mp3');
    expect(withGuid.id, Episode('T', 'Pod', 'https://andererhost/ep.mp3', '', '', '', '', 'guid-123').id);
  });
}
