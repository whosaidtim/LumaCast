// Vollbild-Player im Original-Layout (Cover, eine Seekbar, Transport, Aktionsleiste).
import 'package:flutter/material.dart';

import '../backend/models.dart';
import '../backend/podcast_service.dart';
import '../backend/player.dart';
import '../backend/store.dart';
import '../backend/import_export.dart';
import 'widgets.dart';
import 'episode_detail.dart';
import 'activity_page.dart';
import 'playback_settings.dart';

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
                textAlign: TextAlign.center,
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
                  // Wie im Mini-Player: laufend = breites abgerundetes Rechteck, pausiert = runder Knopf
                  InkWell(
                    borderRadius: BorderRadius.circular(p.playing ? 18 : 32),
                    onTap: p.toggle,
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 220),
                      curve: Curves.easeInOut,
                      width: p.playing ? 88 : 64,
                      height: 64,
                      decoration: BoxDecoration(
                        color: p.playing
                            ? Theme.of(c).colorScheme.secondaryContainer
                            : Theme.of(c).colorScheme.primary,
                        borderRadius: BorderRadius.circular(
                          p.playing ? 18 : 32,
                        ),
                      ),
                      child: Icon(
                        p.playing ? Icons.pause : Icons.play_arrow,
                        size: 34,
                        color: p.playing
                            ? Theme.of(c).colorScheme.onSecondaryContainer
                            : Theme.of(c).colorScheme.onPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 18),
                  skipButton(p, forward: true),
                ],
              ),
              const SizedBox(height: 14),
              // Untere Aktionsleiste: Sleep-Timer links, Tempo mittig, Info/Details rechts (Warteschlange hier entfernt)
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  SizedBox(
                    width: 52,
                    child: Center(
                      child: IconButton(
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
                    ),
                  ),
                  // Geschwindigkeitsknopf = Wiedergabeeinstellungen (ein kombiniertes Bedienelement)
                  const SizedBox(width: 18),
                  SizedBox(
                    width: 68,
                    child: Center(
                      child: TextButton(
                        onPressed: () => showPlaybackSettingsSheet(c, p),
                        child: Text(
                          '${p.speed}x',
                          style: const TextStyle(fontSize: 15),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 18),
                  SizedBox(
                    width: 52,
                    child: Center(
                      child: IconButton(
                        icon: const Icon(Icons.info_outline),
                        tooltip: 'Episoden-Details',
                        onPressed: () => openEpisodeDetail(c, p.cur!, p),
                      ),
                    ),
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
