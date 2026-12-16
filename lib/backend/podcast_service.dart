// Quellen: Apple-Charts/-Suche, GPodder.net, RSS-Feeds. Alle öffentlichen APIs ohne Key.
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xml/xml.dart';

import 'models.dart';

Future<List<Podcast>> searchPodcasts(String q) async {
  // Mehrwort-Suchen als UND würde kaum Treffer liefern: zusätzlich jeden
  // (längeren) Begriff einzeln suchen und die Ergebnisse zusammenführen.
  final terms = q
      .trim()
      .split(RegExp(r'\s+'))
      .where((w) => w.length > 2)
      .toList();
  final queries = <String>{
    q.trim(),
    ...terms.take(3),
  }.where((x) => x.isNotEmpty).toList();
  final perQuery = await Future.wait(
    queries.map((term) async {
      try {
        final u = Uri.parse(
          'https://itunes.apple.com/search?term=${Uri.encodeQueryComponent(term)}&media=podcast&limit=60&country=DE',
        );
        final r = await http
            .get(u, headers: {'User-Agent': 'PodcastsClone/1.0'})
            .timeout(const Duration(seconds: 8));
        if (r.statusCode != 200) return <Podcast>[];
        final j = jsonDecode(r.body);
        return ((j['results'] as List)
            .map(
              (e) => Podcast(
                e['collectionName'] ?? '',
                e['artistName'] ?? '',
                e['feedUrl'] ?? '',
                e['artworkUrl600'] ?? e['artworkUrl100'] ?? '',
                e['primaryGenreName'] ?? '',
                e['releaseDate'] ?? '',
              ),
            )
            .where((p) => p.feedUrl.isNotEmpty)
            .toList());
      } catch (_) {
        return <Podcast>[];
      }
    }),
  );
  final seen = <String>{};
  final out = <Podcast>[];
  for (final list in perQuery) {
    for (final p in list) {
      if (seen.add(p.feedUrl.toLowerCase())) out.add(p);
    }
  }
  if (out.isEmpty) throw Exception('Keine Treffer');
  return out.take(60).toList();
}

// --- Öffentliche Quellen (kein API-Key nötig) ---
// 1) Apple Top-Podcasts-Charts (rss.applemarketingtools.com) + iTunes-Lookup für Feed-URLs
// 2) GPodder.net Directory-Toplist + Tag-Verzeichnisse (gpodder.net/api/2)
// Suche: iTunes Search API (katalogweit) + GPodder-Toplist lokal gefiltert + direkte Feed-URL

Future<List<Podcast>> fetchTrendingFresh() async {
  try {
    final r = await http
        .get(
          Uri.parse(
            'https://rss.applemarketingtools.com/api/v2/de/podcasts/top/50/podcasts.json',
          ),
          headers: {'User-Agent': 'PodcastsClone/1.0'},
        )
        .timeout(const Duration(seconds: 8));
    if (r.statusCode == 200) {
      final j = jsonDecode(r.body);
      final results = (j['feed']['results'] as List)
          .cast<Map<String, dynamic>>();
      final ids = results.map((e) => e['id'].toString()).toList();
      final feeds = <String, String>{};
      // Lookup in 5 parallelen Paketen zu je 10 IDs (statt einer langen Liste)
      final chunks = [
        for (var i = 0; i < ids.length; i += 10)
          ids.sublist(i, i + 10 > ids.length ? ids.length : i + 10),
      ];
      final replies = await Future.wait(
        chunks.map((chunk) async {
          try {
            final lk = await http
                .get(
                  Uri.parse(
                    'https://itunes.apple.com/lookup?id=${chunk.join(',')}&entity=podcast',
                  ),
                  headers: {'User-Agent': 'PodcastsClone/1.0'},
                )
                .timeout(const Duration(seconds: 8));
            if (lk.statusCode == 200) {
              for (final e in (jsonDecode(lk.body)['results'] as List)) {
                if (e['feedUrl'] != null)
                  feeds[e['collectionId'].toString()] = e['feedUrl'];
              }
            }
          } catch (_) {}
        }),
      );
      final out = results
          .where((e) => feeds[e['id'].toString()] != null)
          .map(
            (e) => Podcast(
              e['name'] ?? '',
              e['artistName'] ?? '',
              feeds[e['id'].toString()]!,
              (e['artworkUrl100'] ?? '').toString().replaceAll(
                '/100x100bb.png',
                '/600x600bb.png',
              ),
              ((e['genres'] as List?)?.isNotEmpty == true
                  ? (e['genres'][0]['name'] ?? '')
                  : ''),
            ),
          )
          .toList();
      if (out.isNotEmpty) return out;
    }
  } catch (_) {}
  // Fallback: GPodder-Toplist
  final r = await http
      .get(
        Uri.parse('https://gpodder.net/toplist/50.json'),
        headers: {'User-Agent': 'PodcastsClone/1.0'},
      )
      .timeout(const Duration(seconds: 8));
  if (r.statusCode != 200) throw Exception('Trending HTTP ${r.statusCode}');
  return (jsonDecode(r.body) as List)
      .map(
        (e) => Podcast(
          e['title'] ?? '',
          e['author'] ?? '',
          e['url'] ?? '',
          e['logo_url'] ?? e['scaled_logo_url'] ?? '',
          '',
        ),
      )
      .where((x) => x.feedUrl.isNotEmpty)
      .toList();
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
        await sp.setString(
          'trendingCache',
          jsonEncode(fresh.map((e) => e.toJson()).toList()),
        );
        await sp.setInt(
          'trendingCacheTs',
          DateTime.now().millisecondsSinceEpoch,
        );
      } catch (_) {}
    }();
    if (cachedJson != null) {
      final items = (jsonDecode(cachedJson) as List)
          .map((e) => Podcast.fromJson(Map<String, dynamic>.from(e)))
          .where((x) => x.feedUrl.isNotEmpty)
          .toList();
      if (items.isNotEmpty) return items;
    }
  } catch (_) {}
  return fetchTrendingFresh();
}

List<Podcast>? _gpodderTopCache;
DateTime? _gpodderTopCacheAt;
Future<List<Podcast>> _gpodderTop() async {
  if (_gpodderTopCache != null &&
      _gpodderTopCacheAt != null &&
      DateTime.now().difference(_gpodderTopCacheAt!) <
          const Duration(minutes: 10)) {
    return _gpodderTopCache!;
  }
  final r = await http
      .get(
        Uri.parse('https://gpodder.net/toplist/500.json'),
        headers: {'User-Agent': 'PodcastsClone/1.0'},
      )
      .timeout(const Duration(seconds: 8));
  if (r.statusCode != 200) return _gpodderTopCache ?? [];
  _gpodderTopCache = (jsonDecode(r.body) as List)
      .map(
        (e) => Podcast(
          e['title'] ?? '',
          e['author'] ?? '',
          e['url'] ?? '',
          e['logo_url'] ?? e['scaled_logo_url'] ?? '',
          '',
        ),
      )
      .where((x) => x.feedUrl.isNotEmpty)
      .toList();
  _gpodderTopCacheAt = DateTime.now();
  return _gpodderTopCache!;
}

Future<List<Podcast>> searchGPodder(String q) async {
  final all = await _gpodderTop();
  final ql = q.toLowerCase();
  return all
      .where(
        (x) =>
            x.title.toLowerCase().contains(ql) ||
            x.artist.toLowerCase().contains(ql),
      )
      .toList();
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
  // Feed-Cache (30 Min.): Start und Podcast-Ansichten sofort aus dem Cache, Netz nur bei Ablauf
  try {
    final sp = await SharedPreferences.getInstance();
    final key = 'feedCache|${p.feedUrl}';
    final raw = sp.getString(key);
    if (raw != null) {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      final ts = (j['ts'] as num?)?.toInt() ?? 0;
      if (DateTime.now().millisecondsSinceEpoch - ts < 30 * 60 * 1000) {
        return (j['eps'] as List).map((e) => Episode.fromJson(Map<String, dynamic>.from(e))).toList();
      }
    }
    final fresh = await _fetchFeedFromNet(p);
    await sp.setString(key, jsonEncode({'ts': DateTime.now().millisecondsSinceEpoch, 'eps': fresh.map((e) => e.toJson()).toList()}));
    return fresh;
  } catch (_) {
    return _fetchFeedFromNet(p);
  }
}

Future<List<Episode>> _fetchFeedFromNet(Podcast p) async {
  final r = await http
      .get(Uri.parse(p.feedUrl), headers: {'User-Agent': 'PodcastsClone/1.0'})
      .timeout(const Duration(seconds: 10));
  ;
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
