// Blatt für Podcast- und Episoden-Details (Beschreibung + Sprungmarken oben).
import 'package:flutter/material.dart';
import '../backend/models.dart';
import '../backend/podcast_service.dart';
import '../backend/player.dart';
import '../backend/store.dart';
import '../backend/import_export.dart';
import 'widgets.dart';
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
                      formatPubDate(e.date),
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
                  subtitle: Text(formatPubDate(e.date)),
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

