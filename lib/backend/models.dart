// Datenmodelle (Podcast, Episode, Kapitel) + Format-Hilfen.
String _s(dynamic v) => v?.toString() ?? '';

class Podcast {
  final String title, artist, feedUrl, image, genre, released;
  Podcast(this.title, this.artist, this.feedUrl, this.image, this.genre, [this.released = '']);
  Map<String, Object?> toJson() => {
    'title': title,
    'artist': artist,
    'feedUrl': feedUrl,
    'image': image,
    'genre': genre,
    'released': released,
  };
  factory Podcast.fromJson(Map<String, dynamic> j) => Podcast(
    _s(j['title']),
    _s(j['artist']),
    _s(j['feedUrl']),
    _s(j['image']),
    _s(j['genre']),
    _s(j['released']),
  );}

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
    _s(j['title']),
    _s(j['podcast']),
    _s(j['url']),
    _s(j['image']),
    _s(j['date']),
    _s(j['desc']),
    _s(j['duration']),
    _s(j['guid']),
    _s(j['chaptersUrl']),
  );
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


const _deMonths = ['Jan', 'Feb', 'Mär', 'Apr', 'Mai', 'Jun', 'Jul', 'Aug', 'Sep', 'Okt', 'Nov', 'Dez'];
const _deWeekdays = ['Mo', 'Di', 'Mi', 'Do', 'Fr', 'Sa', 'So'];
const _enMonths = {'Jan': 1, 'Feb': 2, 'Mar': 3, 'Apr': 4, 'May': 5, 'Jun': 6, 'Jul': 7, 'Aug': 8, 'Sep': 9, 'Oct': 10, 'Nov': 11, 'Dec': 12};
const _namedZones = {'UT': 0, 'GMT': 0, 'UTC': 0, 'CET': 1, 'CEST': 2, 'EST': -5, 'EDT': -4, 'CST': -6, 'CDT': -5, 'MST': -7, 'MDT': -6, 'PST': -8, 'PDT': -7};

/// RSS-pubDate (z. B. "Tue, 17 Nov 2026 22:55:00 -0000" oder ISO-8601) in ein DateTime umwandeln (lokale Zeit).
DateTime? parsePubDate(String raw) {
  final s = raw.trim();
  if (s.isEmpty) return null;
  // ISO-8601 direkt
  final iso = DateTime.tryParse(s);
  if (iso != null) return iso.toLocal();
  // RFC2822: [Wochentag,] Tag Monat Jahr HH:mm[:ss] Zone
  final m = RegExp(r'^(?:[A-Za-z]{3,9},\s*)?(\d{1,2})\s+([A-Za-z]{3})[A-Za-z]*\s+(\d{4})\s+(\d{1,2}):(\d{2})(?::(\d{2}))?\s+([+-]\d{4}|[A-Za-z]{2,5})$').firstMatch(s);
  if (m == null) return null;
  final month = _enMonths[m.group(2)!];
  if (month == null) return null;
  final zone = m.group(7)!;
  int offsetMin;
  if (zone.startsWith('+') || zone.startsWith('-')) {
    final sign = zone.startsWith('-') ? -1 : 1;
    offsetMin = sign * (int.parse(zone.substring(1, 3)) * 60 + int.parse(zone.substring(3, 5)));
  } else {
    offsetMin = (_namedZones[zone.toUpperCase()] ?? 0) * 60;
  }
  final utc = DateTime.utc(int.parse(m.group(3)!), month, int.parse(m.group(1)!), int.parse(m.group(4)!), int.parse(m.group(5)!), int.parse(m.group(6) ?? '0'));
  return utc.subtract(Duration(minutes: offsetMin)).toLocal();
}

/// Deutsches Datum in lokaler Zeit, z. B. "Di, 17. Nov. 2026 · 22:55" (ohne Zeitzonen-Offset).
String formatPubDate(String raw) {
  final d = parsePubDate(raw);
  if (d == null) return raw.replaceAll(RegExp(r'\s*[+-]\d{4}\s*$'), '').trim();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${_deWeekdays[d.weekday - 1]}, ${d.day}. ${_deMonths[d.month - 1]} ${d.year} · ${two(d.hour)}:${two(d.minute)}';
}

String fmt(Duration d) {
  String p(int n) => n.toString().padLeft(2, '0');
  return '${d.inHours}:${p(d.inMinutes % 60)}:${p(d.inSeconds % 60)}';
}

