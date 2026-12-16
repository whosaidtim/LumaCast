import 'dart:io';

// Aktivität: Warteschlange, Verlauf und Abos als Tabs.
import 'package:flutter/material.dart';

import '../backend/models.dart';
import '../backend/podcast_service.dart';
import '../backend/player.dart';
import '../backend/store.dart';
import '../backend/import_export.dart';
import 'widgets.dart';
import 'episode_detail.dart';

class ActivityPage extends StatelessWidget {
  final Store store;
  final Player player;
  const ActivityPage(this.store, this.player, {super.key});
  @override
  Widget build(BuildContext c) => DefaultTabController(
    length: 4,
    child: Column(
      children: [
        TabBar(
          labelColor: Theme.of(c).colorScheme.primary,
          unselectedLabelColor: Theme.of(c).colorScheme.onSurfaceVariant,
          indicatorColor: Theme.of(c).colorScheme.primary,
          tabs: const [
            Tab(text: 'Warteschlange'),
            Tab(text: 'Verlauf'),
            Tab(text: 'Abos'),
            Tab(text: 'Downloads'),
          ],
        ),
        Expanded(
          child: TabBarView(
            children: [
              QueueList(player),
              store.history.isEmpty
                  ? const Center(
                      child: Text(
                        'Noch keine Wiedergaben\nGespielte Episoden erscheinen hier.',
                      ),
                    )
                  : ListView(
                      padding: const EdgeInsets.all(16),
                      children: store.history
                          .map((e) => episodeCard(c, e, player, played: true))
                          .toList(),
                    ),
              Subs(store, player, () {}),
              DownloadsList(player),
            ],
          ),
        ),
      ],
    ),
  );
}

// ---------- Import / Export (JSON + OPML) ----------

class Subs extends StatelessWidget {
  final Store store;
  final Player player;
  final VoidCallback toExplore;
  const Subs(this.store, this.player, this.toExplore, {super.key});

  @override
  Widget build(BuildContext c) => Column(
    children: [
      Expanded(
        child: store.subs.isEmpty
            ? Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.subscriptions,
                      size: 80,
                      color: Colors.white24,
                    ),
                    const Text('Noch keine Abos'),
                    const SizedBox(height: 8),
                    ElevatedButton(
                      onPressed: toExplore,
                      child: const Text('Podcasts entdecken'),
                    ),
                  ],
                ),
              )
            : ListView.builder(
                itemCount: store.subs.length,
                itemBuilder: (c, i) {
                  final pp = store.subs[i];
                  return ListTile(
                    leading: art(pp.image, 56, pp.title),
                    title: Text(pp.title),
                    subtitle: Text(pp.artist),
                    trailing: IconButton(
                      icon: const Icon(Icons.remove_circle_outline),
                      onPressed: () => store.toggle(pp),
                    ),
                    onTap: () => openPodcast(c, pp, player, store),
                  );
                },
              ),
      ),
    ],
  );
}

class QueueList extends StatelessWidget {
  final Player player;
  const QueueList(this.player, {super.key});
  @override
  Widget build(BuildContext c) => AnimatedBuilder(
    animation: player,
    builder: (c, _) => player.queue.isEmpty
        ? const Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Warteschlange ist leer',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                  ),
                  SizedBox(height: 8),
                  Text(
                    'Tippe auf die Playlist-Schaltfläche bei einer Episode, um sie hinzuzufügen.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.grey),
                  ),
                ],
              ),
            ),
          )
        : ReorderableListView.builder(
            itemCount: player.queue.length,
            onReorder: (a, b) {
              final e = player.queue.removeAt(a);
              player.queue.insert(b > a ? b - 1 : b, e);
              player.touch();
            },
            itemBuilder: (c, i) {
              final e = player.queue[i];
              return ListTile(
                key: ValueKey(e.url + e.title),
                leading: art(e.image, 48),
                title: Text(e.title, maxLines: 1),
                subtitle: Text(e.podcast),
                trailing: IconButton(
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () {
                    player.queue.removeAt(i);
                    player.touch();
                  },
                ),
                onTap: () {
                  final next = player.queue.removeAt(i);
                  player.play(next);
                },
              );
            },
          ),
  );
}

class DownloadsList extends StatelessWidget {
  final Player player;
  const DownloadsList(this.player, {super.key});
  @override
  Widget build(BuildContext c) {
    final dl = player.downloads;
    if (dl == null) return const Center(child: Text('Noch keine Downloads'));
    return AnimatedBuilder(
      animation: dl,
      builder: (c, _) => dl.items.isEmpty
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Noch keine Downloads\nTippe auf das Download-Symbol bei einer Episode, um sie offline verfügbar zu machen.',
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : ListView.builder(
              itemCount: dl.items.length,
              itemBuilder: (c, i) {
                final d = dl.items[i];
                String size = '';
                try {
                  final len = (d.path.isEmpty ? null : __fileSize(d.path));
                  if (len != null)
                    size = ' · ${(len / 1024 / 1024).toStringAsFixed(1)} MB';
                } catch (_) {}
                return ListTile(
                  leading: art(d.image, 48, d.podcast),
                  title: Text(
                    d.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text('${d.podcast}$size'),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.play_arrow),
                        tooltip: 'Offline abspielen',
                        onPressed: () => player.play(d.toEpisode()),
                      ),
                      IconButton(
                        icon: const Icon(Icons.delete_outline),
                        tooltip: 'Download löschen',
                        onPressed: () => dl.delete(d.episodeId),
                      ),
                    ],
                  ),
                  onTap: () => player.play(d.toEpisode()),
                );
              },
            ),
    );
  }
}

int? __fileSize(String path) {
  try {
    final f = File(path);
    return f.existsSync() ? f.lengthSync() : null;
  } catch (_) {
    return null;
  }
}
