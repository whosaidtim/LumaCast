import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart' as mk;
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xml/xml.dart';
import 'package:file_picker/file_picker.dart';

import 'dart:io';

import 'package:google_fonts/google_fonts.dart';
import 'package:window_manager/legacy.dart'; // 0.7-Legacy-API: windowManager + WindowOptions

// UI nach dem Wayback-Snapshot von podcasts.google.com (2024-01-02):
// Drawer links, große Suche oben, "Popular & trending"-Sektionen, Queue.

class Podcast {
  final String title, artist, feedUrl, image, genre;
  Podcast(this.title, this.artist, this.feedUrl, this.image, this.genre);
  Map<String, Object?> toJson() => {
    'title': title,
    'artist': artist,
    'feedUrl': feedUrl,
    'image': image,
    'genre': genre,
  };
  factory Podcast.fromJson(Map<String, dynamic> j) => Podcast(
    j['title'] ?? '',
    j['artist'] ?? '',
    j['feedUrl'] ?? '',
    j['image'] ?? '',
    j['genre'] ?? '',
  );
}

class Episode {
  final String title, podcast, url, image, date, desc, duration, guid;
  final String chaptersUrl;
  // Stabile, eindeutig zuordbare Episoden-ID: RSS-<guid> (falls vorhanden), sonst die Enclosure-URL.
  // Präfix mit der Podcast-Feed-URL verhindert Kollisionen zwischen verschiedenen Podcasts.
  String get id => '$podcast|${guid.isNotEmpty ? guid : url}';
  Episode(
    this.title,
    this.podcast,
    this.url,
    this.image,
    this.date,
    this.desc, [
    this.duration = '',
    this.guid = '',
    this.chaptersUrl = '',
  ]);
  Map<String, Object?> toJson() => {
    'title': title,
    'podcast': podcast,
    'url': url,
    'image': image,
    'date': date,
    'desc': desc,
    'duration': duration,
    'guid': guid,
    'chaptersUrl': chaptersUrl,
  };
  factory Episode.fromJson(Map<String, dynamic> j) => Episode(
    j['title'] ?? '',
    j['podcast'] ?? '',
    j['url'] ?? '',
    j['image'] ?? '',
    j['date'] ?? '',
    j['desc'] ?? '',
    j['duration'] ?? '',
    j['guid'] ?? '',
    j['chaptersUrl'] ?? '',
  );
}

Future<List<Podcast>> searchPodcasts(String q) async {
  final u = Uri.parse(
    'https://itunes.apple.com/search?term=${Uri.encodeQueryComponent(q)}&media=podcast&limit=30&country=DE',
  );
  final r = await http.get(u, headers: {'User-Agent': 'PodcastsClone/1.0'}).timeout(const Duration(seconds: 8));
  if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
  final j = jsonDecode(r.body);
  return ((j['results'] as List)
      .map(
        (e) => Podcast(
          e['collectionName'] ?? '',
          e['artistName'] ?? '',
          e['feedUrl'] ?? '',
          e['artworkUrl600'] ?? e['artworkUrl100'] ?? '',
          e['primaryGenreName'] ?? '',
        ),
      )
      .where((p) => p.feedUrl.isNotEmpty)
      .toList());
}

// --- Öffentliche Quellen (kein API-Key nötig) ---
// 1) Apple Top-Podcasts-Charts (rss.applemarketingtools.com) + iTunes-Lookup für Feed-URLs
// 2) GPodder.net Directory-Toplist + Tag-Verzeichnisse (gpodder.net/api/2)
// Suche: iTunes Search API (katalogweit) + GPodder-Toplist lokal gefiltert + direkte Feed-URL

Future<List<Podcast>> fetchTrendingFresh() async {
  try {
    final r = await http
        .get(Uri.parse('https://rss.applemarketingtools.com/api/v2/de/podcasts/top/50/podcasts.json'), headers: {'User-Agent': 'PodcastsClone/1.0'})
        .timeout(const Duration(seconds: 8));
    if (r.statusCode == 200) {
      final j = jsonDecode(r.body);
      final results = (j['feed']['results'] as List).cast<Map<String, dynamic>>();
      final ids = results.map((e) => e['id'].toString()).toList();
      final feeds = <String, String>{};
      // Lookup in 5 parallelen Paketen zu je 10 IDs (statt einer langen Liste)
      final chunks = [for (var i = 0; i < ids.length; i += 10) ids.sublist(i, i + 10 > ids.length ? ids.length : i + 10)];
      final replies = await Future.wait(chunks.map((chunk) async {
        try {
          final lk = await http.get(Uri.parse('https://itunes.apple.com/lookup?id=${chunk.join(',')}&entity=podcast'), headers: {'User-Agent': 'PodcastsClone/1.0'}).timeout(const Duration(seconds: 8));
          if (lk.statusCode == 200) {
            for (final e in (jsonDecode(lk.body)['results'] as List)) {
              if (e['feedUrl'] != null) feeds[e['collectionId'].toString()] = e['feedUrl'];
            }
          }
        } catch (_) {}
      }));
      final out = results.where((e) => feeds[e['id'].toString()] != null).map((e) => Podcast(e['name'] ?? '', e['artistName'] ?? '', feeds[e['id'].toString()]!, (e['artworkUrl100'] ?? '').toString().replaceAll('/100x100bb.png', '/600x600bb.png'), ((e['genres'] as List?)?.isNotEmpty == true ? (e['genres'][0]['name'] ?? '') : ''))).toList();
      if (out.isNotEmpty) return out;
    }
  } catch (_) {}
  // Fallback: GPodder-Toplist
  final r = await http.get(Uri.parse('https://gpodder.net/toplist/50.json'), headers: {'User-Agent': 'PodcastsClone/1.0'}).timeout(const Duration(seconds: 8));
  if (r.statusCode != 200) throw Exception('Trending HTTP ${r.statusCode}');
  return (jsonDecode(r.body) as List).map((e) => Podcast(e['title'] ?? '', e['author'] ?? '', e['url'] ?? '', e['scaled_logo_url'] ?? e['logo_url'] ?? '', '')).where((x) => x.feedUrl.isNotEmpty).toList();
}

// Trending mit Cache: sofort aus SharedPreferences anzeigen, Netz im Hintergrund
Future<List<Podcast>> fetchTrending() async {
  try {
    final sp = await SharedPreferences.getInstance();
    final cachedJson = sp.getString('trendingCache');
    // Netz im Hintergrund anstoßen und Cache aktualisieren
    () async {
      try {
        final fresh = await fetchTrendingFresh();
        await sp.setString('trendingCache', jsonEncode(fresh.map((e) => e.toJson()).toList()));
        await sp.setInt('trendingCacheTs', DateTime.now().millisecondsSinceEpoch);
      } catch (_) {}
    }();
    if (cachedJson != null) {
      final items = (jsonDecode(cachedJson) as List).map((e) => Podcast.fromJson(Map<String, dynamic>.from(e))).where((x) => x.feedUrl.isNotEmpty).toList();
      if (items.isNotEmpty) return items;
    }
  } catch (_) {}
  return fetchTrendingFresh();
}

List<Podcast>? _gpodderTopCache;
DateTime? _gpodderTopCacheAt;
Future<List<Podcast>> _gpodderTop() async {
  if (_gpodderTopCache != null && _gpodderTopCacheAt != null && DateTime.now().difference(_gpodderTopCacheAt!) < const Duration(minutes: 10)) {
    return _gpodderTopCache!;
  }
  final r = await http.get(Uri.parse('https://gpodder.net/toplist/500.json'), headers: {'User-Agent': 'PodcastsClone/1.0'}).timeout(const Duration(seconds: 8));
  if (r.statusCode != 200) return _gpodderTopCache ?? [];
  _gpodderTopCache = (jsonDecode(r.body) as List).map((e) => Podcast(e['title'] ?? '', e['author'] ?? '', e['url'] ?? '', e['scaled_logo_url'] ?? e['logo_url'] ?? '', '')).where((x) => x.feedUrl.isNotEmpty).toList();
  _gpodderTopCacheAt = DateTime.now();
  return _gpodderTopCache!;
}

Future<List<Podcast>> searchGPodder(String q) async {
  final all = await _gpodderTop();
  final ql = q.toLowerCase();
  return all.where((x) => x.title.toLowerCase().contains(ql) || x.artist.toLowerCase().contains(ql)).toList();
}

Future<List<Podcast>> searchAll(String q) async {
  final query = q.trim();
  // Direkte Feed-URL
  if (query.startsWith('http')) {
    try {
      final eps = await fetchFeed(Podcast(query, '', query, '', ''));
      if (eps.isNotEmpty)
        return [Podcast(eps.first.podcast, '', query, eps.first.image, '')];
    } catch (_) {}
  }
  final results = await Future.wait([
    searchPodcasts(query).catchError((_) => <Podcast>[]),
    searchGPodder(query).catchError((_) => <Podcast>[]),
  ]);
  final seen = <String>{};
  final out = <Podcast>[];
  for (final list in results) {
    for (final p in list) {
      final key = p.feedUrl.toLowerCase().trim();
      if (seen.add(key)) out.add(p);
    }
  }
  return out;
}

Future<List<Episode>> fetchFeed(Podcast p) async {
  final r = await http.get(Uri.parse(p.feedUrl), headers: {'User-Agent': 'PodcastsClone/1.0'}).timeout(const Duration(seconds: 10));;
  if (r.statusCode != 200) throw Exception('Feed HTTP ${r.statusCode}');
  final doc = XmlDocument.parse(r.body);
  final img = p.image.isNotEmpty
      ? p.image
      : (doc
                .findAllElements('image')
                .firstOrNull
                ?.findElements('url')
                .firstOrNull
                ?.innerText ??
            '');
  return doc
      .findAllElements('item')
      .map((it) {
        String t(String n) =>
            it.findElements(n).firstOrNull?.innerText.trim() ?? '';
        final enc = it.findElements('enclosure').firstOrNull;
        final url = enc?.getAttribute('url') ?? t('link');
        return Episode(
          t('title'),
          p.title,
          url,
          img,
          t('pubDate'),
          t('description').replaceAll(RegExp('<[^>]*>'), ''),
          t('duration'),
          t('guid'),
          it.findElements('chapters').firstOrNull?.getAttribute('url') ?? '',
        );
      })
      .where((e) => e.url.isNotEmpty)
      .toList();
}

class Chapter {
  final Duration start;
  final String title;
  Chapter(this.start, this.title);
}

Duration? _parseTs(String s) {
  final parts = s.split(':').map(int.tryParse).toList();
  if (parts.any((x) => x == null) || parts.isEmpty || parts.length > 3)
    return null;
  var sec = 0;
  for (final v in parts) {
    sec = sec * 60 + v!;
  }
  return Duration(seconds: sec);
}

// Sprungmarken aus der Episoden-Beschreibung erkennen: "12:34 Titel" / "1:02:03 - Titel" zeilenweise
List<Chapter> chaptersFromDescription(String desc) {
  final out = <Chapter>[];
  final re = RegExp(
    r'^\s*(?:\[(\d{1,2}:\d{2}(?::\d{2})?)\]\(([^)]+)\)|(\d{1,2}:\d{2}(?::\d{2})?)\s*[-–—.:]*\s*(.*))\s*$',
  );
  for (final line in desc.split('\n')) {
    final m = re.firstMatch(line.trim());
    if (m == null) continue;
    final ts = m.group(1) ?? m.group(3);
    final start = ts == null ? null : _parseTs(ts);
    if (start == null) continue;
    var title = (m.group(4) ?? '').trim();
    if (title.isEmpty && m.group(2) != null) {
      final uri = Uri.tryParse(m.group(2)!);
      title = uri?.queryParameters['t'] ?? '';
    }
    if (title.isEmpty) title = 'Kapitel ${out.length + 1}';
    out.add(Chapter(start, title));
  }
  out.sort((a, b) => a.start.compareTo(b.start));
  return out;
}

// Podcast-Chapters (podcastindex.org Standard): JSON unter chaptersUrl, sonst Beschreibung parsen
Future<List<Chapter>> loadChapters(Episode e) async {
  if (e.chaptersUrl.isNotEmpty) {
    try {
      final r = await http.get(
        Uri.parse(e.chaptersUrl),
        headers: {'User-Agent': 'PodcastsClone/1.0'},
      );
      if (r.statusCode == 200) {
        final j = jsonDecode(r.body);
        final list = (j['chapters'] as List?) ?? [];
        final out = list
            .map(
              (c) => Chapter(
                Duration(seconds: (c['startTime'] as num?)?.toInt() ?? 0),
                c['title']?.toString() ?? '',
              ),
            )
            .toList();
        if (out.isNotEmpty) return out;
      }
    } catch (_) {}
  }
  final chs = chaptersFromDescription(e.desc);
  return chs.length >= 2
      ? chs
      : []; // erst ab 2 Sprungmarken als Kapitel werten
}

class Player extends ChangeNotifier {
  final mk.Player ap = mk.Player();
  Episode? cur;
  Duration pos = Duration.zero, dur = Duration.zero;
  bool playing = false;
  double speed = 1;
  List<Episode> queue = [];
  void Function(Episode)? onPlay;
  void Function(Episode, Duration, Duration)? onProgress;
  int? Function(Episode)? resumeAtSec;
  List<Chapter> chapters = [];
  Chapter? get currentChapter {
    Chapter? c;
    for (final ch in chapters) {
      if (pos >= ch.start) c = ch;
    }
    return c;
  }

  int get currentChapterIndex {
    var idx = -1;
    for (var i = 0; i < chapters.length; i++) {
      if (pos >= chapters[i].start) idx = i;
    }
    return idx;
  }

  Future<void> seekChapter(Chapter ch) async {
    await ap.seek(ch.start);
    await Future.delayed(const Duration(milliseconds: 300));
    if ((pos - ch.start).abs() > const Duration(seconds: 3))
      await ap.seek(ch.start);
  }

  Player() {
    ap.stream.log.listen((log) {
      if (!skipSilence) return;
      final msg = log.text;
      final ms = RegExp(r'silence_start:\s*([0-9.]+)').firstMatch(msg);
      if (ms != null) _silenceStart = double.tryParse(ms.group(1)!);
      final me = RegExp(r'silence_end:\s*([0-9.]+)').firstMatch(msg);
      if (me != null && _silenceStart != null) {
        final end = double.tryParse(me.group(1)!);
        final start = _silenceStart!;
        _silenceStart = null;
        if (end != null && end - start >= 0.8)
          seek(Duration(milliseconds: ((end + 0.2) * 1000).round()));
      }
    });
    ap.stream.position.listen((d) {
      pos = d;
      notifyListeners();
      if (cur != null && d.inSeconds % 5 == 0 && d.inSeconds > 0)
        onProgress?.call(cur!, d, dur);
    });
    ap.stream.duration.listen((d) {
      dur = d;
      notifyListeners();
    });
    ap.stream.playing.listen((s) {
      playing = s;
      notifyListeners();
      if (!s && cur != null) onProgress?.call(cur!, pos, dur);
    });
    ap.stream.completed.listen((done) async {
      if (done && cur != null) onProgress?.call(cur!, Duration.zero, dur);
      if (done && queue.isNotEmpty) play(queue.removeAt(0));
    });
  }
  bool skipSilence = false;
  void Function(bool)? onSkipSilenceChanged;
  int skipBackSec = 10;
  int skipFwdSec = 30;
  double? _silenceStart;
  Future<void> setSkipSilence(bool v) async {
    skipSilence = v;
    onSkipSilenceChanged?.call(v);
    // media_kit exponiert setProperty nur auf dem NativePlayer -> dynamisch aufrufen
    try {
      await (ap.platform as dynamic).setProperty(
        'af',
        v ? 'lavfi=[silencedetect=noise=-45dB:d=0.8]' : '',
      );
    } catch (_) {}
    notifyListeners();
  }

  Timer? _sleepTimer;
  DateTime? sleepEnd;
  void setSleepTimer(Duration? d) {
    _sleepTimer?.cancel();
    sleepEnd = d == null ? null : DateTime.now().add(d);
    if (d != null)
      _sleepTimer = Timer(d, () async {
        await ap.pause();
        sleepEnd = null;
        notifyListeners();
      });
    notifyListeners();
  }

  Future<void> play(Episode e, {Duration? startAt}) async {
    cur = e;
    chapters = [];
    loadChapters(e).then((chs) {
      if (cur == e) {
        chapters = chs;
        notifyListeners();
      }
    });
    onPlay?.call(e);
    final targetSec = startAt?.inSeconds ?? resumeAtSec?.call(e) ?? 0;
    await ap.setRate(speed);
    await ap.open(
      mk.Media(
        e.url,
        start: targetSec > 0 ? Duration(seconds: targetSec) : null,
      ),
      play: true,
    );
    if (targetSec > 10) await ap.seek(Duration(seconds: targetSec));
    notifyListeners();
  }

  Future<void> toggle() async {
    if (playing) {
      await ap.pause();
    } else if (cur != null) {
      await ap.play();
    }
  }

  Future<void> seek(Duration d) => ap.seek(d);
  Future<void> setSpeed(double s) async {
    speed = s;
    await ap.setRate(s);
    notifyListeners();
  }

  void enqueue(Episode e) {
    queue.add(e);
    notifyListeners();
  }

  void touch() => notifyListeners();
}

class PlayProgress {
  final int posSec, durSec;
  final String updatedAt;
  final Episode episode;
  final bool finished;
  PlayProgress(
    this.posSec,
    this.durSec,
    this.updatedAt,
    this.episode, [
    this.finished = false,
  ]);
  bool get isFinished =>
      finished || (durSec > 0 && posSec >= (durSec * 0.95).round());
}

class Store extends ChangeNotifier {
  List<Podcast> subs = [];
  List<Episode> history = [];
  Map<String, PlayProgress> progress = {};
  int skipBackSec = 10;
  int skipFwdSec = 30;
  SharedPreferences? sp;
  Future<void> init() async {
    sp = await SharedPreferences.getInstance();
    final s = sp!.getString('subs');
    if (s != null) {
      subs = (jsonDecode(s) as List).map((e) => Podcast.fromJson(e)).toList();
    } else {
      // Erster Start: Top-3 der echten Apple-Charts als Start-Abos (ohne Hartcodierung)
      try {
        subs = (await fetchTrending()).take(3).toList();
        await sp!.setString(
          'subs',
          jsonEncode(subs.map((e) => e.toJson()).toList()),
        );
      } catch (_) {}
    }
    final pr = sp!.getString('progress');
    if (pr != null) {
      try {
        final m = jsonDecode(pr) as Map<String, dynamic>;
        m.forEach((k, v) {
          final e = Episode.fromJson(v['episode']);
          progress[k] = PlayProgress(
            v['pos'] ?? 0,
            v['dur'] ?? 0,
            v['updatedAt'] ?? '',
            e,
          );
        });
      } catch (_) {}
    }
    skipBackSec = sp!.getInt('skipBackSec') ?? 10;
    skipFwdSec = sp!.getInt('skipFwdSec') ?? 30;
    final h = sp!.getString('history');
    if (h != null) {
      try {
        history = (jsonDecode(h) as List)
            .map((e) => Episode.fromJson(e))
            .toList();
      } catch (_) {}
    }
    notifyListeners();
  }

  Future<void> saveProgress(Episode e, Duration pos, Duration dur) async {
    final key = e.id;
    if (pos.inSeconds <= 0 && dur.inSeconds > 0) {
      // Episode zu Ende gehoert: als abgespielt markieren (Haken), nicht loeschen
      progress[key] = PlayProgress(
        dur.inSeconds,
        dur.inSeconds,
        DateTime.now().toIso8601String(),
        e,
        true,
      );
    } else if (pos.inSeconds <= 0) {
      progress.remove(key);
    } else {
      final fin =
          dur.inSeconds > 0 && pos.inSeconds >= (dur.inSeconds * 0.95).round();
      progress[key] = PlayProgress(
        pos.inSeconds,
        dur.inSeconds,
        DateTime.now().toIso8601String(),
        e,
        fin,
      );
    }
    await sp?.setString(
      'progress',
      jsonEncode(
        progress.map(
          (k, v) => MapEntry(k, {
            'pos': v.posSec,
            'dur': v.durSec,
            'updatedAt': v.updatedAt,
            'finished': v.finished,
            'episode': v.episode.toJson(),
          }),
        ),
      ),
    );
    notifyListeners();
  }

  bool isFinished(Episode e) => progress[e.id]?.isFinished ?? false;

  int resumeSecFor(Episode e) {
    final pr = progress[e.id];
    if (pr == null || pr.isFinished) return 0;
    return pr.posSec;
  }

  // Zuletzt gehört: angefangene, nicht beendete Episoden, neueste zuerst
  List<PlayProgress> get continueListening {
    final list = progress.values
        .where((x) => x.posSec > 10 && !x.isFinished)
        .toList();
    list.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return list.take(10).toList();
  }

  Future<void> mergeSubs(List<Podcast> incoming) async {
    var added = 0;
    for (final p in incoming) {
      if (!isSub(p)) {
        subs.add(p);
        added++;
      }
    }
    await sp?.setString(
      'subs',
      jsonEncode(subs.map((e) => e.toJson()).toList()),
    );
    notifyListeners();
    return;
  }

  Future<void> setSkipDurations(int back, int fwd) async {
    skipBackSec = back;
    skipFwdSec = fwd;
    await sp?.setInt('skipBackSec', back);
    await sp?.setInt('skipFwdSec', fwd);
    notifyListeners();
  }

  Future<void> addHistory(Episode e) async {
    history.removeWhere((x) => x.url == e.url);
    history.insert(0, e);
    if (history.length > 50) history = history.sublist(0, 50);
    await sp?.setString(
      'history',
      jsonEncode(history.map((e) => e.toJson()).toList()),
    );
    notifyListeners();
  }

  bool isSub(Podcast p) => subs.any((s) => s.feedUrl == p.feedUrl);
  Future<void> toggle(Podcast p) async {
    if (isSub(p)) {
      subs.removeWhere((s) => s.feedUrl == p.feedUrl);
    } else {
      subs.add(p);
    }
    await sp?.setString(
      'subs',
      jsonEncode(subs.map((e) => e.toJson()).toList()),
    );
    notifyListeners();
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final sp = await SharedPreferences.getInstance();
  final tm = sp.getInt('themeMode') ?? 0;
  themeModeNotifier.value = tm == 1
      ? ThemeMode.light
      : (tm == 2 ? ThemeMode.dark : ThemeMode.system);
  mk.MediaKit.ensureInitialized(); // media_kit: keine System-GStreamer-Abhängigkeit nötig
  // Mindestfenstergröße auf Linux/Windows (sonst läuft das Layout über)
  if (Platform.isLinux || Platform.isWindows) {
    try {
      await windowManager.ensureInitialized();
      const options = WindowOptions(
        size: Size(1100, 780),
        minimumSize: Size(400, 620),
        center: true,
        title: 'LumaCast',
      );
      await windowManager.waitUntilReadyToShow(options, () async {
        await windowManager.show();
        await windowManager.focus();
      });
    } catch (_) {}
  }
  runApp(const App());
}

class App extends StatelessWidget {
  const App({super.key});
  @override
  Widget build(BuildContext c) => ValueListenableBuilder<ThemeMode>(
    valueListenable: themeModeNotifier,
    builder: (c, mode, _) => MaterialApp(
      themeMode: mode,
      title: 'LumaCast',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF0B57D0),
          brightness: Brightness.light,
        ),
        useMaterial3: true,
        scaffoldBackgroundColor: Colors.white,
        appBarTheme: const AppBarTheme(
          backgroundColor: Colors.white,
          foregroundColor: Color(0xFF1F1F1F),
          elevation: 0,
        ),
        cardTheme: const CardThemeData(elevation: 0),
        chipTheme: const ChipThemeData(shape: StadiumBorder()),
      ),
      darkTheme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF0B57D0),
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      home: const Shell(),
    ),
  );
}

String fmt(Duration d) {
  String p(int n) => n.toString().padLeft(2, '0');
  return '${d.inHours}:${p(d.inMinutes % 60)}:${p(d.inSeconds % 60)}';
}

Row lumaWordmark(BuildContext c) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Image.asset('assets/icons/ic_launcher_foreground.png', height: 30, fit: BoxFit.contain, errorBuilder: (_, __, ___) => const Icon(Icons.headphones, size: 28)),
        const SizedBox(width: 9),
        Flexible(
          child: Text(
            'LumaCast',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.poppins(fontSize: 20, fontWeight: FontWeight.w600, color: Theme.of(c).colorScheme.onSurface),
          ),
        ),
      ],
    );


// Skeleton-Ladezustand statt Spinner (pulsierende Platzhalter)
class SkeletonBox extends StatefulWidget {
  final double w, h;
  const SkeletonBox(this.w, this.h, {super.key});
  @override
  State<SkeletonBox> createState() => _SkeletonBoxState();
}

class _SkeletonBoxState extends State<SkeletonBox> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))..repeat(reverse: true);
  @override
  void dispose() { _c.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext c) => AnimatedBuilder(
        animation: _c,
        builder: (c, _) => Opacity(opacity: 0.45 + 0.35 * _c.value, child: Container(width: widget.w, height: widget.h, decoration: BoxDecoration(color: Theme.of(c).colorScheme.surfaceContainerHighest, borderRadius: BorderRadius.circular(12)))),
      );
}

Widget trendingSkeleton() => ListView.separated(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      itemCount: 6,
      separatorBuilder: (_, __) => const SizedBox(width: 14),
      itemBuilder: (_, __) => SizedBox(width: 112, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: const [SkeletonBox(112, 112), SizedBox(height: 8), SkeletonBox(100, 14), SizedBox(height: 6), SkeletonBox(72, 12)])),
    );

Widget episodeSkeletonList() => Column(children: [
      for (var i = 0; i < 3; i++)
        const Padding(padding: EdgeInsets.only(bottom: 16), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [SkeletonBox(48, 48), SizedBox(width: 12), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [SkeletonBox(160, 14), SizedBox(height: 8), SkeletonBox(240, 13), SizedBox(height: 8), SkeletonBox(110, 12)]))])),
    ]);

Widget art(String url, double s, [String label = '']) => Container(
  width: s,
  height: s,
  decoration: BoxDecoration(
    color: const Color(0xFFD3E3FD),
    borderRadius: BorderRadius.circular(s * .18),
  ),
  clipBehavior: Clip.antiAlias,
  child: url.isEmpty
      ? Center(
          child: Text(
            label.isEmpty
                ? '🎙'
                : label
                      .split(' ')
                      .take(2)
                      .map((w) => w.isEmpty ? '' : w[0])
                      .join()
                      .toUpperCase(),
            style: TextStyle(
              fontSize: s * .38,
              fontWeight: FontWeight.bold,
              color: const Color(0xFF0B57D0),
            ),
          ),
        )
      : Image.network(
          url,
          width: s,
          height: s,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => Center(
            child: Text(
              label.isEmpty ? '🎙' : label[0].toUpperCase(),
              style: TextStyle(
                fontSize: s * .38,
                fontWeight: FontWeight.bold,
                color: const Color(0xFF0B57D0),
              ),
            ),
          ),
        ),
);

String relDate(String d) =>
    d; // RSS pubDate wird wie im Original als Datumszeile gezeigt

// Episode-Karte wie im Screenshot: Podcast-Zeile, Titel, Beschreibung, Aktionszeile

// Episoden-Detailseite: Klick auf eine Episode landet hier statt direkt im Player
void openEpisodeDetail(BuildContext c, Episode e, Player player) {
  final resume = player.resumeAtSec?.call(e) ?? 0;
  showModalBottomSheet(
    context: c,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (c) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: .9,
      builder: (c, sc) => ListView(
        controller: sc,
        padding: const EdgeInsets.all(20),
        children: [
          Row(
            children: [
              art(e.image, 84, e.podcast),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      e.podcast,
                      style: TextStyle(
                        color: Theme.of(c).colorScheme.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      e.title,
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      e.date,
                      style: TextStyle(
                        color: Theme.of(c).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              FilledButton.icon(
                onPressed: () {
                  Navigator.pop(c);
                  player.play(e);
                },
                icon: const Icon(Icons.play_arrow),
                label: Text(
                  resume > 10
                      ? 'Fortsetzen bei ${fmt(Duration(seconds: resume))}'
                      : 'Abspielen',
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: () {
                  player.enqueue(e);
                  ScaffoldMessenger.of(c).showSnackBar(
                    const SnackBar(
                      content: Text('Zur Warteschlange hinzugefügt'),
                    ),
                  );
                },
                icon: const Icon(Icons.playlist_add),
                label: const Text('Warteschlange'),
              ),
            ],
          ),
          const SizedBox(height: 20),
          FutureBuilder<List<Chapter>>(
            future: loadChapters(e),
            builder: (c, snap) {
              final chs = snap.data ?? [];
              if (chs.isEmpty) return const SizedBox.shrink();
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Sprungmarken',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  ...chs.map(
                    (ch) => ListTile(
                      dense: true,
                      leading: Chip(label: Text(fmt(ch.start))),
                      title: Text(ch.title),
                      onTap: () async {
                        final sameEp = player.cur?.id == e.id;
                        Navigator.pop(c);
                        if (sameEp) {
                          await player.seekChapter(ch);
                        } else {
                          await player.play(e, startAt: ch.start);
                        }
                      },
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
              );
            },
          ),
          const Text(
            'Beschreibung',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          Text(e.desc.isEmpty ? 'Keine Beschreibung vorhanden.' : e.desc),
          const SizedBox(height: 24),
        ],
      ),
    ),
  );
}

// Animierte Balken wie im Original-Chip (Wiedergabe läuft)
class EqualizerIcon extends StatefulWidget {
  final bool playing;
  const EqualizerIcon({super.key, this.playing = true});
  @override
  State<EqualizerIcon> createState() => _EqualizerIconState();
}

class _EqualizerIconState extends State<EqualizerIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
  );
  @override
  void initState() {
    super.initState();
    if (widget.playing) _ctrl.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(EqualizerIcon old) {
    super.didUpdateWidget(old);
    if (widget.playing && !_ctrl.isAnimating) _ctrl.repeat(reverse: true);
    if (!widget.playing && _ctrl.isAnimating) _ctrl.stop();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) {
    final col = Theme.of(c).colorScheme.primary;
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (c, _) {
        double h(int i) => widget.playing
            ? 6 +
                  8 *
                      (0.5 + 0.5 * _ctrl.value + i * 0.18).clamp(0, 1) *
                      (i == 1 ? 1 : 0.75)
            : 7;
        return Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (var i = 0; i < 3; i++)
              Container(
                width: 3.5,
                height: h(i),
                margin: const EdgeInsets.only(right: 2.5),
                decoration: BoxDecoration(
                  color: col,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
          ],
        );
      },
    );
  }
}

String remainingLabel(Duration d) {
  if (d.inHours >= 1)
    return '${d.inHours} Std. ${d.inMinutes % 60} Min. verbleibend';
  return '${d.inMinutes}m ${d.inSeconds % 60}s verbleibend';
}

Widget episodeCard(
  BuildContext c,
  Episode e,
  Player player, {
  bool played = false,
}) => Card(
  margin: const EdgeInsets.only(bottom: 12),
  elevation: 0,
  color: Theme.of(c).colorScheme.surfaceContainerLow,
  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
  child: InkWell(
    borderRadius: BorderRadius.circular(20),
    onTap: () => openEpisodeDetail(c, e, player),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              art(e.image, 28, e.podcast),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      e.podcast,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      e.date,
                      style: TextStyle(
                        color: Theme.of(c).colorScheme.onSurfaceVariant,
                        fontSize: 12,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              if (played)
                const Icon(
                  Icons.check_circle,
                  size: 20,
                  color: Color(0xFF0B57D0),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            e.title,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          if (e.desc.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              e.desc,
              style: TextStyle(color: Theme.of(c).colorScheme.onSurfaceVariant),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              if (player.cur?.id == e.id)
                ActionChip(
                  avatar: EqualizerIcon(playing: player.playing),
                  label: Text(
                    player.playing
                        ? 'Wiedergabe läuft – ${remainingLabel(player.dur - player.pos < Duration.zero ? Duration.zero : player.dur - player.pos)}'
                        : 'Pausiert – ${remainingLabel(player.dur - player.pos < Duration.zero ? Duration.zero : player.dur - player.pos)}',
                  ),
                  onPressed: () => showPlayer(c, player),
                )
              else
                Chip(
                  avatar: Icon(
                    played ? Icons.check_circle : Icons.play_circle_outline,
                    size: 18,
                  ),
                  label: Text(
                    played
                        ? 'Gespielt'
                        : (e.duration.isNotEmpty ? e.duration : 'Abspielen'),
                  ),
                  visualDensity: VisualDensity.compact,
                ),
              IconButton(
                icon: const Icon(Icons.playlist_add),
                tooltip: 'Zur Warteschlange',
                onPressed: () {
                  player.enqueue(e);
                  ScaffoldMessenger.of(c).showSnackBar(
                    const SnackBar(
                      content: Text('Zur Warteschlange hinzugefügt'),
                    ),
                  );
                },
              ),
              IconButton(
                icon: const Icon(Icons.download_outlined),
                tooltip: 'Herunterladen',
                onPressed: () => ScaffoldMessenger.of(c).showSnackBar(
                  const SnackBar(
                    content: Text(
                      'Downloads sind in dieser Version noch nicht verfügbar',
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    ),
  ),
);

// Google Cast: Symbol wie im Original. Echtes Casten braucht die Cast-SDK (Android/ChromeCast);
void showCastSheet(BuildContext c) {
  showModalBottomSheet(
    context: c,
    builder: (c) => Padding(
      padding: const EdgeInsets.all(24),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.cast),
                SizedBox(width: 12),
                Text(
                  'Google Cast',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                ),
              ],
            ),
            const SizedBox(height: 12),
            const Text(
              'Es wurden keine Cast-Geräte gefunden.\n\nDas Cast-Symbol ist wie im Original vorhanden; die eigentliche Cast-Übertragung (Chromecast/Android-TV) wird auf dieser Plattform noch nicht unterstützt und folgt als separates Update.',
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('Schließen'),
            ),
          ],
        ),
      ),
    ),
  );
}

final ValueNotifier<ThemeMode> themeModeNotifier = ValueNotifier(
  ThemeMode.system,
);

Future<void> saveThemeMode(ThemeMode m) async {
  themeModeNotifier.value = m;
  final sp = await SharedPreferences.getInstance();
  await sp.setInt(
    'themeMode',
    m == ThemeMode.light ? 1 : (m == ThemeMode.dark ? 2 : 0),
  );
}

// Skalierung der Skip-Slider: bis 60s in 5s-Schritten, danach in Minuten-Schritten (max. 5 Min.)
// Indizes 0..15 -> 5,10,...,60,120,180,240,300 Sekunden
int skipIndexToSeconds(int idx) => idx <= 11 ? 5 + idx * 5 : 60 + (idx - 11) * 60;
int secondsToSkipIndex(int sec) {
  if (sec <= 60) return ((sec - 5) / 5).round().clamp(0, 11);
  return (11 + ((sec - 60) / 60).round()).clamp(0, 15);
}
String skipLabel(int sec) => sec < 60 ? '${sec}s' : '${sec ~/ 60} Min.';

class SettingsPage extends StatelessWidget {
  final Store store;
  final Player player;
  const SettingsPage(this.store, this.player, {super.key});
  @override
  Widget build(BuildContext c) => Scaffold(
    appBar: AppBar(centerTitle: true, title: const Text('Einstellungen')),
    body: AnimatedBuilder(
      animation: Listenable.merge([store, themeModeNotifier, player]),
      builder: (c, _) => ListView(
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 20, 16, 8),
            child: Text(
              'Darstellung',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: Color(0xFF0B57D0),
              ),
            ),
          ),
          RadioListTile<ThemeMode>(
            title: const Text('System'),
            value: ThemeMode.system,
            groupValue: themeModeNotifier.value,
            onChanged: (m) {
              if (m != null) saveThemeMode(m);
            },
          ),
          RadioListTile<ThemeMode>(
            title: const Text('Hell'),
            value: ThemeMode.light,
            groupValue: themeModeNotifier.value,
            onChanged: (m) {
              if (m != null) saveThemeMode(m);
            },
          ),
          RadioListTile<ThemeMode>(
            title: const Text('Dunkel'),
            value: ThemeMode.dark,
            groupValue: themeModeNotifier.value,
            onChanged: (m) {
              if (m != null) saveThemeMode(m);
            },
          ),
          const Divider(),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Text(
              'Wiedergabe',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: Color(0xFF0B57D0),
              ),
            ),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.volume_off),
            title: const Text('Stille überspringen'),
            subtitle: const Text(
              'Pausen ohne Ton werden automatisch übergangen',
            ),
            value: player.skipSilence,
            onChanged: (v) async {
              await player.setSkipSilence(v);
              await store.sp?.setBool('skipSilence', v);
            },
          ),
          ListTile(
            leading: const Icon(Icons.replay_10),
            title: const Text('Zurück springen'),
            trailing: Text(
              skipLabel(store.skipBackSec),
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Slider(
              value: secondsToSkipIndex(store.skipBackSec).toDouble(),
              min: 0,
              max: 15,
              divisions: 15,
              label: skipLabel(store.skipBackSec),
              onChanged: (v) {
                final sec = skipIndexToSeconds(v.round());
                store.skipBackSec = sec;
                player.skipBackSec = sec;
                store.notifyListeners();
              },
              onChangeEnd: (v) => store.setSkipDurations(skipIndexToSeconds(v.round()), store.skipFwdSec),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.forward_30),
            title: const Text('Vorwärts springen'),
            trailing: Text(
              skipLabel(store.skipFwdSec),
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Slider(
              value: secondsToSkipIndex(store.skipFwdSec).toDouble(),
              min: 0,
              max: 15,
              divisions: 15,
              label: skipLabel(store.skipFwdSec),
              onChanged: (v) {
                final sec = skipIndexToSeconds(v.round());
                store.skipFwdSec = sec;
                player.skipFwdSec = sec;
                store.notifyListeners();
              },
              onChangeEnd: (v) => store.setSkipDurations(store.skipBackSec, skipIndexToSeconds(v.round())),
            ),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              'Bis 1 Minute in 5-Sekunden-Schritten, danach in Minuten-Schritten (max. 5 Min.)',
              style: TextStyle(fontSize: 12, color: Colors.grey),
            ),
          ),
          const Divider(),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Text(
              'Daten & Abos',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: Color(0xFF0B57D0),
              ),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.file_download),
            title: const Text('Abos importieren'),
            subtitle: const Text('JSON oder OPML'),
            onTap: () async {
              final fmt = await _pickFormat(c, import: true);
              if (fmt != null && c.mounted) importSubs(c, store, fmt);
            },
          ),
          ListTile(
            leading: const Icon(Icons.file_upload),
            title: const Text('Abos exportieren'),
            subtitle: Text(
              '${store.subs.length} Abos als JSON oder OPML sichern',
            ),
            onTap: () async {
              final fmt = await _pickFormat(c, import: false);
              if (fmt != null && c.mounted) exportSubs(c, store, fmt);
            },
          ),
          ListTile(
            leading: const Icon(Icons.history),
            title: const Text('Verlauf löschen'),
            subtitle: Text('${store.history.length} Einträge'),
            onTap: () async {
              store.history.clear();
              await store.sp?.remove('history');
              store.notifyListeners();
              if (c.mounted)
                ScaffoldMessenger.of(c).showSnackBar(
                  const SnackBar(content: Text('Verlauf gelöscht')),
                );
            },
          ),
          ListTile(
            leading: const Icon(Icons.play_circle_outline),
            title: const Text('Fortschritt zurücksetzen'),
            subtitle: const Text(
              'Positionen und Gespielt-Markierungen löschen',
            ),
            onTap: () async {
              store.progress.clear();
              await store.sp?.remove('progress');
              store.notifyListeners();
              if (c.mounted)
                ScaffoldMessenger.of(c).showSnackBar(
                  const SnackBar(content: Text('Fortschritt gelöscht')),
                );
            },
          ),
          const Divider(),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Text(
              'Über',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: Color(0xFF0B57D0),
              ),
            ),
          ),
          const ListTile(
            leading: Icon(Icons.headphones),
            title: Text('LumaCast'),
            subtitle: Text(
              'Material-You-Rebuild für Linux, Windows & Android\nInspiriert vom Original (2019) und dem Web-Snapshot vom 02.01.2024',
            ),
          ),
        ],
      ),
    ),
  );
}

Future<String?> _pickFormat(BuildContext c, {required bool import}) =>
    showDialog<String>(
      context: c,
      builder: (c) => SimpleDialog(
        title: Text(
          import
              ? 'Aus welchem Format importieren?'
              : 'In welchem Format exportieren?',
        ),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(c, 'json'),
            child: const Text('JSON (.json)'),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(c, 'opml'),
            child: const Text('OPML (.opml)'),
          ),
        ],
      ),
    );

class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _Shell();
}

class _Shell extends State<Shell> {
  int i = 0;
  final store = Store();
  final player = Player();
  static const titles = ['LumaCast', 'Entdecken', 'Aktivität'];
  @override
  void initState() {
    super.initState();
    player.onPlay = (e) => store.addHistory(e);
    player.onProgress = (e, pos, dur) => store.saveProgress(e, pos, dur);
    player.resumeAtSec = (e) => store.resumeSecFor(e);
    store.init().then((_) {
      player.skipBackSec = store.skipBackSec;
      player.skipFwdSec = store.skipFwdSec;
      final sv = store.sp?.getBool('skipSilence');
      player.onSkipSilenceChanged = (v) => store.sp?.setBool('skipSilence', v);
      if (sv == true) player.setSkipSilence(true);
    });
  }

  void go(int idx) => setState(() => i = idx);

  @override
  Widget build(BuildContext c) => AnimatedBuilder(
    animation: Listenable.merge([store, player]),
    builder: (c, _) => LayoutBuilder(
      builder: (c, cons) {
        final wide =
            cons.maxWidth >=
            720; // Material You adaptiv: Rail auf Desktop/Tablet
        final pages = [
          Home(store, player, onExplore: () => go(1)),
          Explore(store, player),
          ActivityPage(store, player),
        ];
        final body = Column(
          children: [
            Expanded(
              child: IndexedStack(index: i, children: pages),
            ),
            if (player.cur != null)
              MiniPlayer(player, onOpen: () => showPlayer(c, player)),
          ],
        );
        final dests = const [
          NavigationRailDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home),
            label: Text('Start'),
          ),
          NavigationRailDestination(
            icon: Icon(Icons.explore_outlined),
            selectedIcon: Icon(Icons.explore),
            label: Text('Entdecken'),
          ),
          NavigationRailDestination(
            icon: Icon(Icons.history_outlined),
            selectedIcon: Icon(Icons.history),
            label: Text('Aktivität'),
          ),
        ];
        return Scaffold(
          appBar: AppBar(
            centerTitle: true,
            leading: IconButton(
              icon: const Icon(Icons.cast),
              tooltip: 'Google Cast',
              onPressed: () => showCastSheet(c),
            ),
            title: lumaWordmark(c),
            actions: [
              IconButton(
                icon: const Icon(Icons.more_vert),
                tooltip: 'Einstellungen',
                onPressed: () => Navigator.of(c).push(
                  MaterialPageRoute(
                    builder: (_) => SettingsPage(store, player),
                  ),
                ),
              ),
            ],
          ),
          body: wide
              ? Row(
                  children: [
                    NavigationRail(
                      selectedIndex: i,
                      onDestinationSelected: go,
                      labelType: NavigationRailLabelType.all,
                      destinations: dests,
                      leading: const Padding(
                        padding: EdgeInsets.all(12),
                        child: Icon(
                          Icons.headphones,
                          size: 32,
                          color: Color(0xFF0B57D0),
                        ),
                      ),
                    ),
                    const VerticalDivider(width: 1),
                    Expanded(child: body),
                  ],
                )
              : body,
          bottomNavigationBar: wide
              ? null
              : NavigationBar(
                  selectedIndex: i,
                  onDestinationSelected: go,
                  destinations: const [
                    NavigationDestination(
                      icon: Icon(Icons.home_outlined),
                      selectedIcon: Icon(Icons.home),
                      label: 'Start',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.search),
                      label: 'Entdecken',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.history_outlined),
                      selectedIcon: Icon(Icons.history),
                      label: 'Aktivität',
                    ),
                  ],
                ),
        );
      },
    ),
  );
}

class Home extends StatefulWidget {
  final Store store;
  final Player player;
  final VoidCallback onExplore;
  const Home(this.store, this.player, {super.key, required this.onExplore});
  @override
  State<Home> createState() => _Home();
}

class _Home extends State<Home> {
  List<Episode>? eps;
  String? err;
  String sig = '';
  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(Home old) {
    super.didUpdateWidget(old);
    final s = widget.store.subs.map((p) => p.feedUrl).join('|');
    if (s != sig) _load();
  }

  Future<void> _load() async {
    sig = widget.store.subs.map((p) => p.feedUrl).join('|');
    if (widget.store.subs.isEmpty) {
      if (mounted)
        setState(() {
          eps = [];
          err = null;
        });
      return;
    }
    try {
      final all = <Episode>[];
      for (final p in widget.store.subs) {
        try {
          all.addAll((await fetchFeed(p)).take(5));
        } catch (_) {}
      }
      if (mounted)
        setState(() {
          eps = all;
          err = null;
        });
    } catch (e) {
      if (mounted) setState(() => err = '$e');
    }
  }

  @override
  Widget build(BuildContext c) {
    if (err != null)
      return Center(
        child: TextButton(
          onPressed: _load,
          child: Text('Fehler: $err\nErneut versuchen'),
        ),
      );
    if (widget.store.subs.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.subscriptions, size: 80, color: Colors.white24),
            const SizedBox(height: 12),
            const Text(
              'Noch keine Abos',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 32),
              child: Text(
                'Abonniere Podcasts unter „Entdecken“ – ihre neuesten Episoden erscheinen dann hier auf der Startseite.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white54),
              ),
            ),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: widget.onExplore,
              child: const Text('Podcasts entdecken'),
            ),
          ],
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (widget.store.continueListening.isNotEmpty) ...[
            const Text(
              'Weiter hören',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 4),
            const Text(
              'Zuletzt gehörte Episoden werden an der gespeicherten Stelle fortgesetzt',
              style: TextStyle(color: Colors.white54),
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 150,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: widget.store.continueListening.length,
                separatorBuilder: (_, __) => const SizedBox(width: 12),
                itemBuilder: (c, idx) {
                  final pr = widget.store.continueListening[idx];
                  final left = pr.durSec - pr.posSec;
                  return InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () =>
                        openEpisodeDetail(c, pr.episode, widget.player),
                    child: SizedBox(
                      width: 260,
                      child: Card(
                        elevation: 0,
                        color: Theme.of(c).colorScheme.surfaceContainerLow,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  art(pr.episode.image, 44, pr.episode.podcast),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          pr.episode.title,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                        Text(
                                          pr.episode.podcast,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: Theme.of(c)
                                                .colorScheme
                                                .onSurfaceVariant,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                              const Spacer(),
                              LinearProgressIndicator(
                                value: pr.durSec > 0
                                    ? pr.posSec / pr.durSec
                                    : 0,
                              ),
                              const SizedBox(height: 6),
                              Text(
                                'Noch ca. ${left <= 0 ? "0" : (left / 60).ceil().toString()} Min. · weiter bei ${fmt(Duration(seconds: pr.posSec))}',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Theme.of(c)
                                      .colorScheme
                                      .onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 20),
          ],
          // Cover-Karussell der abonnierten Podcasts (wie im Screenshot)
          SizedBox(
            height: 104,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: widget.store.subs.length,
              separatorBuilder: (_, __) => const SizedBox(width: 12),
              itemBuilder: (c, idx) {
                final pp = widget.store.subs[idx];
                return InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => openPodcast(c, pp, widget.player, widget.store),
                  child: art(pp.image, 96, pp.title),
                );
              },
            ),
          ),
          const SizedBox(height: 20),
          const Text(
            'Neueste Episoden deiner Abos',
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 4),
          Text(
            'Von ${widget.store.subs.length} abonnierten Podcasts',
            style: const TextStyle(color: Colors.white54),
          ),
          const SizedBox(height: 12),
          if (eps == null) episodeSkeletonList(),
          if (eps != null && eps!.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Text('Keine Episoden gefunden.'),
            ),
          if (eps != null)
            ...eps!.map(
              (e) => episodeCard(
                c,
                e,
                widget.player,
                played: widget.store.isFinished(e),
              ),
            ),
        ],
      ),
    );
  }
}

class Explore extends StatefulWidget {
  final Store store;
  final Player player;
  const Explore(this.store, this.player, {super.key});
  @override
  State<Explore> createState() => _Explore();
}

class _Explore extends State<Explore> {
  late Future<List<Podcast>> trendingFuture;
  final ctl = TextEditingController();
  List<Podcast> res = [];
  bool busy = false;
  String? err;
  Future<void> go() async {
    setState(() => busy = true);
    try {
      res = await searchPodcasts(
        ctl.text.trim().isEmpty ? 'Tagesschau' : ctl.text,
      );
      err = null;
    } catch (e) {
      err = '$e';
    }
    setState(() => busy = false);
  }

  @override
  void initState() {
    super.initState();
    trendingFuture = fetchTrending();
    go();
  }

  @override
  Widget build(BuildContext c) => Column(
    children: [
      Padding(
        padding: const EdgeInsets.all(16),
        child: TextField(
          controller: ctl,
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.search),
            hintText: 'Podcasts suchen …',
            filled: true,
            fillColor: const Color(0xFF303134),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(28),
              borderSide: BorderSide.none,
            ),
            suffixIcon: IconButton(
              icon: const Icon(Icons.arrow_forward),
              onPressed: go,
            ),
          ),
          onSubmitted: (_) => go(),
        ),
      ),
      SizedBox(
        height: 44,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          children: [
            for (final cat in [
              'Für dich',
              'Nachrichten',
              'Wirtschaft',
              'Kunst',
              'Comedy',
              'Wissenschaft',
            ])
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ActionChip(
                  label: Text(cat),
                  onPressed: () {
                    ctl.text = cat == 'Für dich' ? 'Tagesschau' : cat;
                    go();
                  },
                ),
              ),
          ],
        ),
      ),
      const Padding(
        padding: EdgeInsets.fromLTRB(16, 12, 16, 8),
        child: Align(
          alignment: Alignment.centerLeft,
          child: Text(
            'Beliebt & Trend',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
        ),
      ),
      SizedBox(
        height: 196,
        child: FutureBuilder<List<Podcast>>(
          future: trendingFuture,
          builder: (c, snap) {
            if (snap.connectionState == ConnectionState.waiting) return trendingSkeleton();
            if (snap.hasError || !snap.hasData || snap.data!.isEmpty) {
              return Center(
                child: TextButton.icon(
                  icon: const Icon(Icons.refresh),
                  label: const Text(
                    'Trending konnte nicht geladen werden – erneut versuchen',
                  ),
                  onPressed: () =>
                      setState(() => trendingFuture = fetchTrending()),
                ),
              );
            }
            final list = snap.data!;
            return ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: list.length,
              separatorBuilder: (_, __) => const SizedBox(width: 14),
              itemBuilder: (c, idx) {
                final pp = list[idx];
                return InkWell(
                  onTap: () => openPodcast(c, pp, widget.player, widget.store),
                  child: SizedBox(
                    width: 112,
                    child: Stack(
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            art(pp.image, 112, pp.title),
                            const SizedBox(height: 8),
                            Text(
                              pp.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              pp.artist,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                color: Theme.of(c).colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                        Positioned(
                          right: 4,
                          bottom: 84,
                          child: FloatingActionButton.small(
                            heroTag: 'sub-${pp.feedUrl}',
                            backgroundColor: Theme.of(c)
                                .colorScheme
                                .secondaryContainer,
                            onPressed: () => widget.store.toggle(pp),
                            child: Icon(
                              widget.store.isSub(pp) ? Icons.check : Icons.add,
                              size: 18,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            );
          },
        ),
      ),
      const SizedBox(height: 8),
      const SizedBox(height: 8),
      if (busy) const LinearProgressIndicator(),
      Expanded(
        child: res.isEmpty
            ? Center(child: Text(err ?? 'Keine Ergebnisse'))
            : ListView.builder(
                itemCount: res.length,
                itemBuilder: (c, i) {
                  final p = res[i];
                  return ListTile(
                    leading: art(p.image, 56),
                    title: Text(p.title),
                    subtitle: Text('${p.artist} · ${p.genre}'),
                    trailing: IconButton(
                      icon: Icon(
                        widget.store.isSub(p)
                            ? Icons.check_circle
                            : Icons.add_circle_outline,
                      ),
                      tooltip: 'Abonnieren',
                      onPressed: () => widget.store.toggle(p),
                    ),
                    onTap: () => openPodcast(c, p, widget.player, widget.store),
                  );
                },
              ),
      ),
    ],
  );
}

void openPodcast(BuildContext c, Podcast p, Player player, Store store) {
  showModalBottomSheet(
    context: c,
    isScrollControlled: true,
    builder: (c) => FutureBuilder<List<Episode>>(
      future: fetchFeed(p),
      builder: (c, s) {
        if (s.connectionState == ConnectionState.waiting)
          return SizedBox(height: 300, child: Padding(padding: const EdgeInsets.all(20), child: episodeSkeletonList()));
        if (s.hasError)
          return SizedBox(
            height: 200,
            child: Center(child: Text('Fehler: ${s.error}')),
          );
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: .85,
          builder: (c, sc) => ListView(
            controller: sc,
            padding: const EdgeInsets.all(16),
            children: [
              Row(
                children: [
                  art(p.image, 72),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          p.title,
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          p.artist,
                          style: const TextStyle(color: Colors.white54),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: Icon(
                      store.isSub(p)
                          ? Icons.check_circle
                          : Icons.add_circle_outline,
                      size: 32,
                    ),
                    tooltip: 'Abonnieren',
                    onPressed: () => store.toggle(p),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              ...s.data!.map(
                (e) => ListTile(
                  title: Text(e.title),
                  subtitle: Text(e.date),
                  trailing: const Icon(Icons.play_circle_fill),
                  onTap: () {
                    player.play(e);
                    Navigator.pop(c);
                  },
                ),
              ),
            ],
          ),
        );
      },
    ),
  );
}

class ActivityPage extends StatelessWidget {
  final Store store;
  final Player player;
  const ActivityPage(this.store, this.player, {super.key});
  @override
  Widget build(BuildContext c) => DefaultTabController(
    length: 3,
    child: Column(
      children: [
        TabBar(
          labelColor: Theme.of(c).colorScheme.primary,
          unselectedLabelColor: Theme.of(c).colorScheme.onSurfaceVariant,
          indicatorColor: Theme.of(c).colorScheme.primary,
          tabs: const [
            Tab(text: 'Warteschlange'),
            Tab(text: 'Verlauf'),
            Tab(text: 'Abos'),
          ],
        ),
        Expanded(
          child: TabBarView(
            children: [
              QueueList(player),
              store.history.isEmpty
                  ? const Center(
                      child: Text(
                        'Noch keine Wiedergaben\nGespielte Episoden erscheinen hier.',
                      ),
                    )
                  : ListView(
                      padding: const EdgeInsets.all(16),
                      children: store.history
                          .map((e) => episodeCard(c, e, player, played: true))
                          .toList(),
                    ),
              Subs(store, player, () {}),
            ],
          ),
        ),
      ],
    ),
  );
}

// ---------- Import / Export (JSON + OPML) ----------
String _xmlEscape(String s) => s
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

String subsToJson(List<Podcast> subs) =>
    const JsonEncoder.withIndent('  ').convert({
      'app': 'LumaCast',
      'format': 'podcast-subscriptions',
      'version': 1,
      'exportedAt': DateTime.now().toIso8601String(),
      'subscriptions': subs.map((e) => e.toJson()).toList(),
    });

List<Podcast> subsFromJson(String content) {
  final j = jsonDecode(content);
  final List list = j is Map && j['subscriptions'] is List
      ? j['subscriptions']
      : (j is List ? j : []);
  return list
      .map((e) {
        final m = Map<String, dynamic>.from(e);
        return Podcast(
          m['title'] ?? '',
          m['artist'] ?? '',
          m['feedUrl'] ?? m['url'] ?? '',
          m['image'] ?? '',
          m['genre'] ?? '',
        );
      })
      .where((x) => x.feedUrl.isNotEmpty)
      .toList();
}

String subsToOpml(List<Podcast> subs) {
  final b = StringBuffer(
    '<?xml version="1.0" encoding="UTF-8"?>\n<opml version="2.0">\n  <head><title>LumaCast Abos</title></head>\n  <body>\n',
  );
  for (final s in subs) {
    b.writeln(
      '    <outline type="rss" text="${_xmlEscape(s.title)}" title="${_xmlEscape(s.title)}" xmlUrl="${_xmlEscape(s.feedUrl)}" htmlUrl=""/>',
    );
  }
  b.write('  </body>\n</opml>\n');
  return b.toString();
}

List<Podcast> subsFromOpml(String content) {
  final doc = XmlDocument.parse(content);
  return doc
      .findAllElements('outline')
      .where((o) => (o.getAttribute('xmlUrl') ?? '').isNotEmpty)
      .map(
        (o) => Podcast(
          o.getAttribute('title') ?? o.getAttribute('text') ?? '',
          '',
          o.getAttribute('xmlUrl')!,
          '',
          'OPML-Import',
        ),
      )
      .toList();
}

Future<void> exportSubs(BuildContext c, Store store, String format) async {
  final isJson = format == 'json';
  final content = isJson ? subsToJson(store.subs) : subsToOpml(store.subs);
  final uri = await FilePicker.saveFile(
    dialogTitle: isJson
        ? 'Abos als JSON exportieren'
        : 'Abos als OPML exportieren',
    fileName: isJson ? 'podcast_abos.json' : 'abos.opml',
    bytes: utf8.encode(content),
    mimeType: isJson ? 'application/json' : 'text/x-opml',
  );
  if (uri == null) return;
  if (c.mounted)
    ScaffoldMessenger.of(c).showSnackBar(
      SnackBar(content: Text('${store.subs.length} Abos exportiert')),
    );
}

Future<void> importSubs(BuildContext c, Store store, String format) async {
  final isJson = format == 'json';
  final picked = await FilePicker.pickFiles(
    type: FileType.custom,
    allowedExtensions: isJson ? ['json'] : ['opml', 'xml'],
    dialogTitle: isJson
        ? 'Abos aus JSON importieren'
        : 'Abos aus OPML importieren',
  );
  final file = picked.isEmpty ? null : picked.single;
  if (file == null) return;
  final content = utf8.decode(await file.readAsBytes());
  if (content.isEmpty) return;
  final incoming = isJson ? subsFromJson(content) : subsFromOpml(content);
  final before = store.subs.length;
  await store.mergeSubs(incoming);
  if (c.mounted)
    ScaffoldMessenger.of(c).showSnackBar(
      SnackBar(
        content: Text(
          '${store.subs.length - before} neue Abos importiert (${incoming.length} in der Datei)',
        ),
      ),
    );
}

class Subs extends StatelessWidget {
  final Store store;
  final Player player;
  final VoidCallback toExplore;
  const Subs(this.store, this.player, this.toExplore, {super.key});

  @override
  Widget build(BuildContext c) => Column(
    children: [
      Expanded(
        child: store.subs.isEmpty
            ? Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.subscriptions,
                      size: 80,
                      color: Colors.white24,
                    ),
                    const Text('Noch keine Abos'),
                    const SizedBox(height: 8),
                    ElevatedButton(
                      onPressed: toExplore,
                      child: const Text('Podcasts entdecken'),
                    ),
                  ],
                ),
              )
            : ListView.builder(
                itemCount: store.subs.length,
                itemBuilder: (c, i) {
                  final pp = store.subs[i];
                  return ListTile(
                    leading: art(pp.image, 56, pp.title),
                    title: Text(pp.title),
                    subtitle: Text(pp.artist),
                    trailing: IconButton(
                      icon: const Icon(Icons.remove_circle_outline),
                      onPressed: () => store.toggle(pp),
                    ),
                    onTap: () => openPodcast(c, pp, player, store),
                  );
                },
              ),
      ),
    ],
  );
}

class QueueList extends StatelessWidget {
  final Player player;
  const QueueList(this.player, {super.key});
  @override
  Widget build(BuildContext c) => AnimatedBuilder(
    animation: player,
    builder: (c, _) => player.queue.isEmpty
        ? const Center(
            child: Text(
              'Warteschlange ist leer\nTippe auf die Playlist-Schaltfläche bei einer Episode, um sie hinzuzufügen.',
            ),
          )
        : ReorderableListView.builder(
            itemCount: player.queue.length,
            onReorder: (a, b) {
              final e = player.queue.removeAt(a);
              player.queue.insert(b > a ? b - 1 : b, e);
              player.touch();
            },
            itemBuilder: (c, i) {
              final e = player.queue[i];
              return ListTile(
                key: ValueKey(e.url + e.title),
                leading: art(e.image, 48),
                title: Text(e.title, maxLines: 1),
                subtitle: Text(e.podcast),
                trailing: IconButton(
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () {
                    player.queue.removeAt(i);
                    player.touch();
                  },
                ),
                onTap: () {
                  final next = player.queue.removeAt(i);
                  player.play(next);
                },
              );
            },
          ),
  );
}

int _chapterFlex(Player p, int i) {
  final total = p.dur.inSeconds <= 0 ? 1 : p.dur.inSeconds;
  final start = p.chapters[i].start.inSeconds;
  final end = i + 1 < p.chapters.length
      ? p.chapters[i + 1].start.inSeconds
      : total;
  return (end - start).clamp(1, total);
}

/// Eine Seekbar für alles: Kapitelsegmente (antippbar), freies Scrubben per Drag,
/// Beschriftung des aktuellen (bzw. gerade anvisierten) Kapitels darüber.
class ChapterSeekBar extends StatefulWidget {
  final Player player;
  final bool compact;
  const ChapterSeekBar(this.player, {super.key, this.compact = false});
  @override
  State<ChapterSeekBar> createState() => _ChapterSeekBarState();
}

class _ChapterSeekBarState extends State<ChapterSeekBar> {
  double? _preview;
  Player get p => widget.player;

  Chapter? _chapterAt(Duration pos) {
    Chapter? c;
    for (final ch in p.chapters) {
      if (pos >= ch.start) c = ch;
    }
    return c;
  }

  List<Chapter> get _segs =>
      p.chapters.length > 1 ? p.chapters : [Chapter(Duration.zero, '')];

  int _segFlex(int i, int total) {
    final segs = _segs;
    final start = segs[i].start.inSeconds;
    final end = i + 1 < segs.length ? segs[i + 1].start.inSeconds : total;
    return (end - start).clamp(1, total);
  }

  double _segFill(int i, int total) {
    final segs = _segs;
    final start = segs[i].start.inSeconds;
    final end = i + 1 < segs.length ? segs[i + 1].start.inSeconds : total;
    if (end <= start) return 0;
    return ((p.pos.inSeconds - start) / (end - start)).clamp(0.0, 1.0);
  }

  @override
  Widget build(BuildContext c) => AnimatedBuilder(
    animation: p,
    builder: (c, _) {
      final total = p.dur.inSeconds <= 0 ? 1 : p.dur.inSeconds;
      final posSec = _preview != null
          ? _preview! * total
          : p.pos.inSeconds.toDouble();
      final frac = (posSec / total).clamp(0.0, 1.0);
      final shownPos = Duration(seconds: posSec.round());
      final labelChapter = _chapterAt(shownPos);
      final primary = Theme.of(c).colorScheme.primary;
      final trackCol = Theme.of(c).colorScheme.surfaceContainerHighest;
      final segs = _segs;
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!widget.compact)
            SizedBox(
              height: 22,
              child: labelChapter == null || labelChapter.title.isEmpty
                  ? const SizedBox.shrink()
                  : Text(
                      '${fmt(shownPos)} · ${labelChapter.title}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: Theme.of(c).colorScheme.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
            ),
          LayoutBuilder(
            builder: (c, cons) {
              final w = cons.maxWidth;
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (d) => p.seek(
                  Duration(seconds: (d.localPosition.dx / w * total).round()),
                ),
                onHorizontalDragStart: (d) => setState(
                  () => _preview = (d.localPosition.dx / w).clamp(0.0, 1.0),
                ),
                onHorizontalDragUpdate: (d) => setState(
                  () => _preview = (d.localPosition.dx / w).clamp(0.0, 1.0),
                ),
                onHorizontalDragEnd: (_) {
                  final target = Duration(
                    seconds: ((_preview ?? frac) * total).round(),
                  );
                  setState(() => _preview = null);
                  p.seek(target);
                },
                child: SizedBox(
                  height: widget.compact ? 16 : 26,
                  child: Stack(
                    alignment: Alignment.centerLeft,
                    clipBehavior: Clip.none,
                    children: [
                      Row(
                        children: [
                          for (var i = 0; i < segs.length; i++)
                            Expanded(
                              flex: _segFlex(i, total),
                              child: Container(
                                height: widget.compact ? 4 : 5,
                                margin: const EdgeInsets.symmetric(
                                  horizontal: 1.5,
                                ),
                                decoration: BoxDecoration(
                                  color: trackCol,
                                  borderRadius: BorderRadius.circular(3),
                                ),
                                child: FractionallySizedBox(
                                  alignment: Alignment.centerLeft,
                                  widthFactor: _segFill(i, total),
                                  child: Container(
                                    decoration: BoxDecoration(
                                      color: primary,
                                      borderRadius: BorderRadius.circular(3),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                      Positioned(
                        left: (frac * w - 7).clamp(0.0, w - 14),
                        child: Container(
                          width: 14,
                          height: 14,
                          decoration: BoxDecoration(
                            color: primary,
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 2),
                            boxShadow: const [
                              BoxShadow(color: Colors.black26, blurRadius: 4),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ],
      );
    },
  );
}

Widget skipButton(Player player, {required bool forward}) {
  final sec = forward ? player.skipFwdSec : player.skipBackSec;
  // Eigenständiger Button (kein IconButton): Icon + Dauerlabel passen in 48px
  return Tooltip(
    message: forward ? '$sec Sekunden vor' : '$sec Sekunden zurück',
    child: InkWell(
      borderRadius: BorderRadius.circular(24),
      onTap: () =>
          player.seek(player.pos + Duration(seconds: forward ? sec : -sec)),
      child: SizedBox(
        width: 52,
        height: 48,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(forward ? Icons.forward_30 : Icons.replay_10, size: 24),
            Text('${sec}s', style: const TextStyle(fontSize: 9, height: 0.9)),
          ],
        ),
      ),
    ),
  );
}

class MiniPlayer extends StatelessWidget {
  final Player player;
  final VoidCallback onOpen;
  const MiniPlayer(this.player, {required this.onOpen, super.key});
  @override
  Widget build(BuildContext c) => AnimatedBuilder(
    animation: player,
    builder: (c, _) => Material(
      color: Theme.of(c).colorScheme.surfaceContainerHigh,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 2, 12, 0),
            child: ChapterSeekBar(player, compact: true),
          ),
          ListTile(
            dense: true,
            visualDensity: VisualDensity.compact,
            contentPadding: const EdgeInsets.symmetric(horizontal: 12),
            leading: art(player.cur!.image, 48),
            title: Text(player.cur!.title, maxLines: 1),
            subtitle: Text(
              player.currentChapter != null
                  ? 'Kapitel: ${player.currentChapter!.title}'
                  : player.cur!.podcast,
              maxLines: 1,
            ),
            onTap: onOpen,
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                skipButton(player, forward: false),
                IconButton(
                  icon: Icon(
                    player.playing ? Icons.pause : Icons.play_arrow,
                    size: 32,
                  ),
                  onPressed: player.toggle,
                ),
                skipButton(player, forward: true),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

// Wiedergabeeinstellungen als Bottom-Sheet (wie die Episoden-Details):
// Geschwindigkeit wählen + „Stille überspringen“ als Chip umschalten.
void showPlaybackSettingsSheet(BuildContext c, Player p) {
  showModalBottomSheet(
    context: c,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (c) => AnimatedBuilder(
      animation: p,
      builder: (c, _) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Wiedergabeeinstellungen',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                const Icon(Icons.speed),
                const SizedBox(width: 10),
                const Text(
                  'Geschwindigkeit',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                ),
                const Spacer(),
                Text(
                  '${p.speed}x',
                  style: TextStyle(
                    color: Theme.of(c).colorScheme.primary,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              children: [
                for (final s in [0.75, 1.0, 1.25, 1.5, 1.75, 2.0])
                  ChoiceChip(
                    label: Text('${s}x'),
                    selected: p.speed == s,
                    onSelected: (_) => p.setSpeed(s),
                  ),
              ],
            ),
            Slider(
              value: p.speed.clamp(0.5, 2.5),
              min: 0.5,
              max: 2.5,
              divisions: 20,
              label: '${p.speed}x',
              onChanged: (v) => p.setSpeed((v * 20).round() / 20),
            ),
            const SizedBox(height: 12),
            const Text(
              'Audio',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              children: [
                FilterChip(
                  showCheckmark: false,
                  avatar: const Icon(Icons.volume_off, size: 18),
                  label: const Text('Stille überspringen'),
                  selected: p.skipSilence,
                  onSelected: (v) => p.setSkipSilence(v),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Pausen ohne Ton in der Episode werden automatisch übergangen.',
              style: TextStyle(
                fontSize: 12.5,
                color: Theme.of(c).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

void showPlayer(BuildContext c, Player p) {
  // Kapitel beim Öffnen nachladen, falls noch leer
  if (p.chapters.isEmpty && p.cur != null) {
    loadChapters(p.cur!).then((chs) {
      if (chs.length > 1 && p.cur != null) {
        p.chapters = chs;
        p.notifyListeners();
      }
    });
  }
  showModalBottomSheet(
    context: c,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (c) => AnimatedBuilder(
      animation: p,
      builder: (c, _) => SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Großes Cover wie im Original
              Center(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: art(p.cur!.image, 230, p.cur!.podcast),
                ),
              ),
              const SizedBox(height: 20),
              Text(
                p.cur!.title,
                textAlign: TextAlign.left,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                p.cur!.podcast,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Theme.of(c).colorScheme.onSurfaceVariant,
                  fontSize: 14,
                ),
              ),
              const SizedBox(height: 18),
              // EINE Seekbar: Kapitelsegmente + Beschriftung darüber, frei scrubben/seeken
              ChapterSeekBar(p),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    fmt(p.pos),
                    style: TextStyle(
                      color: Theme.of(c).colorScheme.onSurfaceVariant,
                      fontSize: 12,
                    ),
                  ),
                  Text(
                    '-${fmt(p.dur - p.pos < Duration.zero ? Duration.zero : p.dur - p.pos)}',
                    style: TextStyle(
                      color: Theme.of(c).colorScheme.onSurfaceVariant,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              // Transport wie im Original: -10s, großer blauer Button, +30s
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  skipButton(p, forward: false),
                  const SizedBox(width: 18),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      shape: const CircleBorder(),
                      minimumSize: const Size(68, 68),
                      padding: EdgeInsets.zero,
                    ),
                    onPressed: p.toggle,
                    child: Icon(
                      p.playing ? Icons.pause : Icons.play_arrow,
                      size: 34,
                    ),
                  ),
                  const SizedBox(width: 18),
                  skipButton(p, forward: true),
                ],
              ),
              const SizedBox(height: 14),
              // Untere Aktionsleiste wie im Original: Warteschlange, Sleep-Timer, Tempo, Info, Mehr
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  IconButton(
                    icon: const Icon(Icons.playlist_add),
                    tooltip: 'Warteschlange',
                    onPressed: () => showModalBottomSheet(
                      context: c,
                      isScrollControlled: true,
                      builder: (_) =>
                          SizedBox(height: 420, child: QueueList(p)),
                    ),
                  ),
                  IconButton(
                    icon: Icon(
                      p.sleepEnd != null
                          ? Icons.bedtime
                          : Icons.bedtime_outlined,
                      color: p.sleepEnd != null
                          ? Theme.of(c).colorScheme.primary
                          : null,
                    ),
                    tooltip: p.sleepEnd != null
                        ? 'Sleep-Timer läuft – tippen zum Abbrechen'
                        : 'Sleep-Timer',
                    onPressed: () async {
                      if (p.sleepEnd != null) {
                        p.setSleepTimer(null);
                        return;
                      }
                      final mins = await showDialog<int>(
                        context: c,
                        builder: (c) => SimpleDialog(
                          title: const Text('Sleep-Timer'),
                          children: [
                            for (final m in [5, 10, 15, 30, 45, 60])
                              SimpleDialogOption(
                                onPressed: () => Navigator.pop(c, m),
                                child: Text('Nach $m Minuten pausieren'),
                              ),
                          ],
                        ),
                      );
                      if (mins != null)
                        p.setSleepTimer(Duration(minutes: mins));
                    },
                  ),
                  // Geschwindigkeitsknopf = Wiedergabeeinstellungen (ein kombiniertes Bedienelement)
                  TextButton(
                    onPressed: () => showPlaybackSettingsSheet(c, p),
                    child: Text(
                      '${p.speed}x',
                      style: const TextStyle(fontSize: 15),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.info_outline),
                    tooltip: 'Episoden-Details',
                    onPressed: () => openEpisodeDetail(c, p.cur!, p),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
