// Datenmodelle (Podcast, Episode, Kapitel) + Format-Hilfen.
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

String fmt(Duration d) {
  String p(int n) => n.toString().padLeft(2, '0');
  return '${d.inHours}:${p(d.inMinutes % 60)}:${p(d.inSeconds % 60)}';
}

