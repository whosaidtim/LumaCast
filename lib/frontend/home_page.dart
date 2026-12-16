// Startseite: Weiter hören + neueste Episoden der Abos.
import 'package:flutter/material.dart';

import '../backend/models.dart';
import '../backend/podcast_service.dart';
import '../backend/player.dart';
import '../backend/store.dart';
import '../backend/import_export.dart';
import 'widgets.dart';
import 'episode_detail.dart';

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
      final perPodcast = await Future.wait(
        widget.store.subs.map((p) async {
          try {
            return (await fetchFeed(p)).take(5).toList();
          } catch (_) {
            return <Episode>[];
          }
        }),
      );
      final all = <Episode>[for (final l in perPodcast) ...l];
      // Über alle Abos hinweg chronologisch sortieren (neueste zuerst)
      all.sort((a, b) {
        final da = parsePubDate(a.date);
        final db = parsePubDate(b.date);
        if (da == null && db == null) return 0;
        if (da == null) return 1;
        if (db == null) return -1;
        return db.compareTo(da);
      });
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
                  final rssDur = pr.episode.duration.isNotEmpty
                      ? pr.episode.duration
                            .split(':')
                            .map(int.tryParse)
                            .fold<int>(0, (a, v) => a * 60 + (v ?? 0))
                      : 0;
                  final totalSec = pr.durSec > 0 ? pr.durSec : rssDur;
                  final left = totalSec - pr.posSec;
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
                              // Live-Fortschritt, wenn diese Episode gerade läuft
                              AnimatedBuilder(
                                animation: widget.player,
                                builder: (c, _) {
                                  final isCurrent =
                                      widget.player.cur?.id == pr.episode.id;
                                  final livePos = isCurrent
                                      ? widget.player.pos.inSeconds
                                      : pr.posSec;
                                  final liveDur =
                                      isCurrent &&
                                          widget.player.dur.inSeconds > 0
                                      ? widget.player.dur.inSeconds
                                      : totalSec;
                                  final liveLeft = liveDur - livePos;
                                  return Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      LinearProgressIndicator(
                                        value: liveDur > 0
                                            ? (livePos / liveDur).clamp(
                                                0.0,
                                                1.0,
                                              )
                                            : 0,
                                      ),
                                      const SizedBox(height: 6),
                                      Text(
                                        isCurrent
                                            ? '${widget.player.playing ? 'Wird wiedergegeben' : 'Pausiert'} – noch ${remainingLabel(Duration(seconds: liveLeft > 0 ? liveLeft : 0)).replaceAll(' verbleibend', '')}'
                                            : (left > 0
                                                  ? 'Noch ca. ${(left / 60).ceil()} Min. · weiter bei ${fmt(Duration(seconds: pr.posSec))}'
                                                  : 'Weiter bei ${fmt(Duration(seconds: pr.posSec))}'),
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: Theme.of(c)
                                              .colorScheme
                                              .onSurfaceVariant,
                                        ),
                                      ),
                                    ],
                                  );
                                },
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
