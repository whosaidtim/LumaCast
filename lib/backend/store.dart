// Zustand: Abos, Verlauf, Fortschritt (Weiter hören), Einstellungen (Thema/Skip-Dauern).
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';
import 'podcast_service.dart';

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
    final noSubsYet = s == null;
    if (s != null) {
      subs = (jsonDecode(s) as List).map((e) => Podcast.fromJson(e)).toList();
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
    if (noSubsYet) {
      // Erster Start: Top-3 der echten Apple-Charts als Start-Abos - NACH dem ersten
      // UI-Update laden, damit die App sofort startet statt auf Netz zu warten.
      () async {
        try {
          subs = (await fetchTrending()).take(3).toList();
          await sp!.setString('subs', jsonEncode(subs.map((e) => e.toJson()).toList()));
          notifyListeners();
        } catch (_) {}
      }();
    }
  }

  Future<void> saveProgress(Episode e, Duration pos, Duration dur) async {
    final key = e.id;
    final _wasNew = !progress.containsKey(key);
    final _wasFinished = progress[key]?.finished;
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
      final effDur = dur.inSeconds > 0 ? dur.inSeconds : (progress[key]?.durSec ?? 0);
      final fin = effDur > 0 && pos.inSeconds >= (effDur * 0.95).round();
      progress[key] = PlayProgress(
        pos.inSeconds,
        effDur,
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
    // UI nur bei neuem Eintrag oder geaendertem Fertig-Status aktualisieren (spart Rebuilds alle 5s)
    if (_wasNew || _wasFinished != progress[key]?.finished) notifyListeners();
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

int skipIndexToSeconds(int idx) =>
    idx <= 11 ? 5 + idx * 5 : 60 + (idx - 11) * 60;
int secondsToSkipIndex(int sec) {
  if (sec <= 60) return ((sec - 5) / 5).round().clamp(0, 11);
  return (11 + ((sec - 60) / 60).round()).clamp(0, 15);
}

String skipLabel(int sec) => sec < 60 ? '${sec}s' : '${sec ~/ 60} Min.';
