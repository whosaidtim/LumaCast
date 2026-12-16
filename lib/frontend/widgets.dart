// Wiederverwendbare UI-Bausteine: Cover, Episode-Karten, Seekbar, MiniPlayer, Skeletons.
import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';

import '../backend/models.dart';
import '../backend/podcast_service.dart';
import '../backend/player.dart';
import '../backend/store.dart';
import '../backend/import_export.dart';
import 'episode_detail.dart';
import 'player_page.dart';

class SkeletonBox extends StatefulWidget {
  final double w, h;
  const SkeletonBox(this.w, this.h, {super.key});
  @override
  State<SkeletonBox> createState() => _SkeletonBoxState();
}

class _SkeletonBoxState extends State<SkeletonBox>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  )..repeat(reverse: true);
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) => AnimatedBuilder(
    animation: _c,
    builder: (c, _) => Opacity(
      opacity: 0.45 + 0.35 * _c.value,
      child: Container(
        width: widget.w,
        height: widget.h,
        decoration: BoxDecoration(
          color: Theme.of(c).colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(12),
        ),
      ),
    ),
  );
}

Widget trendingSkeleton() => SizedBox(
  height: 196,
  child: ListView.separated(
    scrollDirection: Axis.horizontal,
    padding: const EdgeInsets.symmetric(horizontal: 16),
    itemCount: 6,
    separatorBuilder: (_, __) => const SizedBox(width: 14),
    itemBuilder: (_, __) => SizedBox(
      width: 112,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: const [
          SkeletonBox(112, 112),
          SizedBox(height: 8),
          SkeletonBox(100, 14),
          SizedBox(height: 6),
          SkeletonBox(72, 12),
        ],
      ),
    ),
  ),
);

Widget episodeSkeletonList() => Column(
  children: [
    for (var i = 0; i < 3; i++)
      const Padding(
        padding: EdgeInsets.only(bottom: 16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SkeletonBox(48, 48),
            SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SkeletonBox(160, 14),
                  SizedBox(height: 8),
                  SkeletonBox(240, 13),
                  SizedBox(height: 8),
                  SkeletonBox(110, 12),
                ],
              ),
            ),
          ],
        ),
      ),
  ],
);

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
      : CachedNetworkImage(
          imageUrl: url,
          memCacheWidth: (s * 3).clamp(32, 600).round(),
          width: s,
          height: s,
          fit: BoxFit.cover,
          placeholder: (_, __) => Center(
            child: Text(
              label.isEmpty ? '🎙' : label[0].toUpperCase(),
              style: TextStyle(
                fontSize: s * .38,
                fontWeight: FontWeight.bold,
                color: const Color(0xFF0B57D0),
              ),
            ),
          ),
          errorWidget: (_, __, ___) => Center(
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
                      formatPubDate(e.date),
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
                Flexible(
                  child: AnimatedBuilder(
                    animation: player,
                    builder: (c, _) => ActionChip(
                      avatar: EqualizerIcon(playing: player.playing),
                      label: Text(
                        player.playing
                            ? 'Wiedergabe läuft – ${remainingLabel(player.dur - player.pos < Duration.zero ? Duration.zero : player.dur - player.pos)}'
                            : 'Pausiert – ${remainingLabel(player.dur - player.pos < Duration.zero ? Duration.zero : player.dur - player.pos)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onPressed: () => showPlayer(c, player),
                    ),
                  ),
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
              AnimatedBuilder(
                animation: player.downloads ?? player,
                builder: (c, _) {
                  final dl = player.downloads;
                  final downloading = dl?.isDownloading(e.id) ?? false;
                  final downloaded = dl?.isDownloaded(e.id) ?? false;
                  return IconButton(
                    icon: downloading
                        ? SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              value: (dl!.progress[e.id] ?? 0) > 0
                                  ? dl.progress[e.id]
                                  : null,
                              strokeWidth: 2,
                            ),
                          )
                        : Icon(
                            downloaded
                                ? Icons.check_circle
                                : Icons.download_outlined,
                            color: downloaded
                                ? Theme.of(c).colorScheme.primary
                                : null,
                          ),
                    tooltip: downloading
                        ? 'Wird heruntergeladen…'
                        : (downloaded
                              ? 'Heruntergeladen – tippen zum Löschen'
                              : 'Herunterladen'),
                    onPressed: () async {
                      final dl = player.downloads;
                      if (dl == null) return;
                      if (dl.isDownloading(e.id)) return;
                      if (dl.isDownloaded(e.id)) {
                        await dl.delete(e.id);
                        if (c.mounted)
                          ScaffoldMessenger.of(c).showSnackBar(
                            const SnackBar(content: Text('Download gelöscht')),
                          );
                        return;
                      }
                      final ok = await dl.download(e);
                      if (c.mounted)
                        ScaffoldMessenger.of(c).showSnackBar(
                          SnackBar(
                            content: Text(
                              ok
                                  ? 'Episode heruntergeladen'
                                  : 'Download fehlgeschlagen',
                            ),
                          ),
                        );
                    },
                  );
                },
              ),
            ],
          ),
        ],
      ),
    ),
  ),
);

// Google Cast: Symbol wie im Original. Echtes Casten braucht die Cast-SDK (Android/ChromeCast);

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
  // Material-3-Komponente: filled tonaler IconButton (Kreis), Icon + Dauer als Inhalt
  return IconButton.filledTonal(
    tooltip: forward ? '$sec Sekunden vor' : '$sec Sekunden zurück',
    style: IconButton.styleFrom(
      fixedSize: const Size(48, 48),
      padding: EdgeInsets.zero,
    ),
    onPressed: () =>
        player.seek(player.pos + Duration(seconds: forward ? sec : -sec)),
    icon: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: [
        Transform(
          alignment: Alignment.center,
          transform: Matrix4.identity()..scale(forward ? -1.0 : 1.0, 1.0, 1.0),
          child: const Icon(Icons.replay, size: 20),
        ),
        Text(
          '${sec}s',
          style: const TextStyle(
            fontSize: 8.5,
            height: 0.9,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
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
          ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 4,
            ),
            leading: art(player.cur!.image, 56),
            title: Text(
              player.cur!.title,
              maxLines: 1,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
            subtitle: Text(
              player.currentChapter != null
                  ? 'Kapitel: ${player.currentChapter!.title}'
                  : player.cur!.podcast,
              maxLines: 1,
            ),
            onTap: onOpen,
            // Material You: laufend = abgerundetes Rechteck mit Pause, pausiert = runder Play-Knopf
            trailing: InkWell(
              borderRadius: BorderRadius.circular(player.playing ? 14 : 26),
              onTap: player.toggle,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeInOut,
                width: 60,
                height: 56,
                decoration: BoxDecoration(
                  color: player.playing
                      ? Theme.of(c).colorScheme.secondaryContainer
                      : Theme.of(c).colorScheme.primary,
                  borderRadius: BorderRadius.circular(player.playing ? 14 : 26),
                ),
                child: Icon(
                  player.playing ? Icons.pause : Icons.play_arrow,
                  size: 28,
                  color: player.playing
                      ? Theme.of(c).colorScheme.onSecondaryContainer
                      : Theme.of(c).colorScheme.onPrimary,
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

// Wiedergabeeinstellungen als Bottom-Sheet (wie die Episoden-Details):
// Geschwindigkeit wählen + „Stille überspringen“ als Chip umschalten.
