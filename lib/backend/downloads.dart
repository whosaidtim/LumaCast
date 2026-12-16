import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'models.dart';

// Downloads von Episoden: Datei wird im Originalformat des Feeds gespeichert
// (MP3/AAC/OGG/FLAC …), keine Transkodierung – verlustfrei und ohne Qualitätsverlust.
// Empfehlung: FLAC lohnt nur, wenn der Feed selbst FLAC liefert; Podcast-Feeds
// sind praktisch immer bereits komprimiert (MP3/AAC), Umwandlung würde nur aufblähen.
class DownloadItem {
  final String episodeId, title, podcast, url, path, image, date, desc, duration;
  final int downloadedAt;
  DownloadItem(this.episodeId, this.title, this.podcast, this.url, this.path, this.image, this.date, this.desc, this.duration, this.downloadedAt);
  Episode toEpisode() => Episode(title, podcast, url, image, date, desc, duration);
  Map<String, Object?> toJson() => {'episodeId': episodeId, 'title': title, 'podcast': podcast, 'url': url, 'path': path, 'image': image, 'date': date, 'desc': desc, 'duration': duration, 'downloadedAt': downloadedAt};
  factory DownloadItem.fromJson(Map<String, dynamic> j) => DownloadItem(
        j['episodeId']?.toString() ?? '',
        j['title']?.toString() ?? '',
        j['podcast']?.toString() ?? '',
        j['url']?.toString() ?? '',
        j['path']?.toString() ?? '',
        j['image']?.toString() ?? '',
        j['date']?.toString() ?? '',
        j['desc']?.toString() ?? '',
        j['duration']?.toString() ?? '',
        (j['downloadedAt'] as num?)?.toInt() ?? 0,
      );
}

String _sanitize(String s) => s.replaceAll(RegExp(r'[\\/:*?"<>|]'), '').replaceAll(RegExp(r'\s+'), ' ').trim();

String _extFor(String url) {
  final path = Uri.tryParse(url)?.path.toLowerCase() ?? '';
  for (final ext in ['.mp3', '.m4a', '.aac', '.ogg', '.opus', '.flac', '.wav']) {
    if (path.endsWith(ext)) return ext;
  }
  return '.mp3';
}

class DownloadService extends ChangeNotifier {
  List<DownloadItem> items = [];
  final Map<String, double> progress = {}; // episodeId -> 0..1 (bei Download)
  SharedPreferences? sp;
  Directory? _dir;

  Future<void> init() async {
    sp = await SharedPreferences.getInstance();
    try {
      _dir = Directory('${(await getApplicationDocumentsDirectory()).path}/LumaCastDownloads');
      await _dir!.create(recursive: true);
    } catch (_) {
      _dir = null;
    }
    final raw = sp!.getString('downloads');
    if (raw != null) {
      try {
        items = (jsonDecode(raw) as List).map((e) => DownloadItem.fromJson(Map<String, dynamic>.from(e))).where((d) => d.path.isNotEmpty && File(d.path).existsSync()).toList();
      } catch (_) {
        items = [];
      }
    }
    notifyListeners();
  }

  bool isDownloaded(String episodeId) => items.any((d) => d.episodeId == episodeId);
  bool isDownloading(String episodeId) => progress.containsKey(episodeId);
  String? localPathFor(String episodeId) {
    for (final d in items) {
      if (d.episodeId == episodeId && File(d.path).existsSync()) return d.path;
    }
    return null;
  }

  Future<void> _save() async {
    await sp?.setString('downloads', jsonEncode(items.map((e) => e.toJson()).toList()));
  }

  Future<bool> download(Episode ep) async {
    if (_dir == null || isDownloading(ep.id)) return false;
    progress[ep.id] = 0;
    notifyListeners();
    final ext = _extFor(ep.url);
    final name = '${_sanitize(ep.podcast)} - ${_sanitize(ep.title)}$ext';
    final file = File('${_dir!.path}/$name');
    final part = File('${file.path}.part');
    try {
      final req = http.Request('GET', Uri.parse(ep.url));
      final res = await req.send().timeout(const Duration(seconds: 30));
      if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode}');
      final total = res.contentLength ?? 0;
      var received = 0;
      final sink = part.openWrite();
      await for (final chunk in res.stream) {
        sink.add(chunk);
        received += chunk.length;
        if (total > 0) {
          progress[ep.id] = received / total;
          notifyListeners();
        }
      }
      await sink.close();
      if (file.existsSync()) await file.delete();
      await part.rename(file.path);
      items.removeWhere((d) => d.episodeId == ep.id);
      items.insert(0, DownloadItem(ep.id, ep.title, ep.podcast, ep.url, file.path, ep.image, ep.date, ep.desc, ep.duration, DateTime.now().millisecondsSinceEpoch));
      await _save();
      progress.remove(ep.id);
      notifyListeners();
      return true;
    } catch (e) {
      try {
        if (part.existsSync()) await part.delete();
      } catch (_) {}
      progress.remove(ep.id);
      notifyListeners();
      return false;
    }
  }

  Future<void> delete(String episodeId) async {
    final item = items.where((d) => d.episodeId == episodeId).firstOrNull;
    items.removeWhere((d) => d.episodeId == episodeId);
    if (item != null) {
      try {
        final f = File(item.path);
        if (f.existsSync()) await f.delete();
      } catch (_) {}
    }
    await _save();
    notifyListeners();
  }
}
