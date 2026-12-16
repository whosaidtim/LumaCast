// Wiedergabe-Engine (media_kit): Playlist, Fortschritt, Kapitel, Sleep-Timer, Stille überspringen.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart' as mk;

import 'models.dart';
import 'podcast_service.dart';
import 'cast_service.dart';
import 'downloads.dart';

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
      if (d > Duration.zero)
        dur = d; // 0 beim (Neu-)Laden ignorieren, sonst geht die Dauer verloren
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
  CastService? cast;
  DownloadService? downloads;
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
    if (cast != null && cast!.isConnected) {
      cast!.load(e, startAt: targetSec.toDouble());
      playing = true;
      notifyListeners();
      return;
    }
    await ap.setRate(speed);
    final local = downloads?.localPathFor(e.id);
    await ap.open(
      mk.Media(
        local ?? e.url,
        start: targetSec > 0 ? Duration(seconds: targetSec) : null,
      ),
      play: true,
    );
    if (targetSec > 10) await ap.seek(Duration(seconds: targetSec));
    notifyListeners();
  }

  Future<void> toggle() async {
    if (cast != null && cast!.isConnected) {
      if (playing) {
        cast!.pause();
      } else {
        cast!.play();
      }
      playing = !playing;
      notifyListeners();
      return;
    }
    if (playing) {
      await ap.pause();
    } else if (cur != null) {
      await ap.play();
    }
  }

  Future<void> seek(Duration d) async {
    if (cast != null && cast!.isConnected) {
      cast!.seek(d);
      pos = d;
      notifyListeners();
      return;
    }
    await ap.seek(d);
  }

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
