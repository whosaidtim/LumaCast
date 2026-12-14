// Entdecken: Suche (iTunes + GPodder), Kategorien und Trending-Reihe.
import 'package:flutter/material.dart';

import '../backend/models.dart';
import '../backend/podcast_service.dart';
import '../backend/player.dart';
import '../backend/store.dart';
import '../backend/import_export.dart';
import 'widgets.dart';
import 'episode_detail.dart';

class Explore extends StatefulWidget {
  final Store store;
  final Player player;
  const Explore(this.store, this.player, {super.key});
  @override
  State<Explore> createState() => _Explore();
}

class _Explore extends State<Explore> {
  late Future<List<Podcast>> trendingFuture;
  final ctl = TextEditingController();
  List<Podcast> res = [];
  bool busy = false;
  String? err;
  String? selectedCategory;
  String sortMode = 'Beliebtheit';
  List<Podcast> get sortedRes {
    final list = List<Podcast>.from(res);
    switch (sortMode) {
      case 'A-Z':
        list.sort(
          (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
        );
      case 'Z-A':
        list.sort(
          (a, b) => b.title.toLowerCase().compareTo(a.title.toLowerCase()),
        );
      case 'Neu \u2192 Alt':
        list.sort((a, b) {
          final da = parsePubDate(a.released), db = parsePubDate(b.released);
          if (da == null && db == null) return 0;
          if (da == null) return 1;
          if (db == null) return -1;
          return db.compareTo(da);
        });
      case 'Alt \u2192 Neu':
        list.sort((a, b) {
          final da = parsePubDate(a.released), db = parsePubDate(b.released);
          if (da == null && db == null) return 0;
          if (da == null) return 1;
          if (db == null) return -1;
          return da.compareTo(db);
        });
    }
    return list; // 'Beliebtheit' = unveraenderte Reihenfolge der Quellen
  }

  Future<void> go() async {
    setState(() => busy = true);
    try {
      res = await searchAll(
        categoryQueries[ctl.text.trim()] ??
            (ctl.text.trim().isEmpty ? 'Tagesschau' : ctl.text.trim()),
      );
      err = null;
    } catch (e) {
      err = '$e';
    }
    setState(() => busy = false);
  }

  @override
  void initState() {
    super.initState();
    trendingFuture = fetchTrending();
  }

  @override
  static const categories = [
    'Nachrichten',
    'Technik',
    'Wirtschaft',
    'Wissenschaft',
    'Auto & Mobilität',
    'Comedy',
    'Kunst',
  ];

  // Anzeige-Begriff -> Suchbegriff (manche Kategorien finden unter ihrem Label kaum etwas)
  static const categoryQueries = {
    'Nachrichten': 'Nachrichten',
    'Technik': 'Technologie',
    'Wirtschaft': 'Wirtschaft',
    'Wissenschaft': 'Wissenschaft',
    'Auto & Mobilität': 'Automobil Mobilität',
    'Comedy': 'Comedy',
    'Kunst': 'Kultur',
  };

  @override
  Widget build(BuildContext c) => Column(
    children: [
      Padding(
        padding: const EdgeInsets.all(16),
        child: TextField(
          controller: ctl,
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.search),
            hintText: 'Podcasts suchen …',
            filled: true,
            fillColor: const Color(0xFF303134),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(28),
              borderSide: BorderSide.none,
            ),
            suffixIcon: IconButton(
              icon: const Icon(Icons.arrow_forward),
              onPressed: go,
            ),
          ),
          onChanged: (_) {
            if (selectedCategory != null)
              setState(() => selectedCategory = null);
          },
          onSubmitted: (_) => go(),
        ),
      ),
      SizedBox(
        height: 44,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          children: [
            for (final cat in categories)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: FilterChip(
                  label: Text(cat),
                  selected: selectedCategory == cat,
                  onSelected: (sel) {
                    if (sel) {
                      setState(() => selectedCategory = cat);
                      ctl.text = cat; // Suchfeld zeigt exakt das Label, Übersetzung erst in go()
                      go();
                    } else {
                      // Erneuter Klick: Filter aufheben (Suche leeren, nur Trending zeigen)
                      setState(() {
                        selectedCategory = null;
                        ctl.clear();
                        res = [];
                        err = null;
                        busy = false;
                      });
                    }
                  },
                ),
              ),
          ],
        ),
      ),
      Expanded(
        child: ListView(
          children: [
            if (busy) const LinearProgressIndicator(),
            // Keine Treffer: Empfehlungen oben. Mit Treffern rückt die Liste
            // direkt unter die Chips nach oben (Karussell wird ausgeblendet).
            if (res.isEmpty) ...[
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Beliebt & Trend',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                ),
              ),
              FutureBuilder<List<Podcast>>(
                future: trendingFuture,
                builder: (c, snap) {
                  if (snap.connectionState == ConnectionState.waiting)
                    return trendingSkeleton();
                  if (snap.hasError || !snap.hasData || snap.data!.isEmpty) {
                    return Center(
                      child: TextButton.icon(
                        icon: const Icon(Icons.refresh),
                        label: const Text(
                          'Trending konnte nicht geladen werden – erneut versuchen',
                        ),
                        onPressed: () =>
                            setState(() => trendingFuture = fetchTrending()),
                      ),
                    );
                  }
                  final list = snap.data!;
                  // Vollbreiten-Grid: Spalten nach Fensterbreite, Umbruch in die nächste Zeile
                  return LayoutBuilder(
                    builder: (c, cons) {
                      final count = (cons.maxWidth / 138).floor().clamp(2, 10);
                      final cellW =
                          (cons.maxWidth - 32 - 14 * (count - 1)) / count;
                      return GridView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: count,
                          crossAxisSpacing: 14,
                          mainAxisSpacing: 14,
                          mainAxisExtent: cellW + 86,
                        ),
                        itemCount: list.length,
                        itemBuilder: (c, idx) {
                          final pp = list[idx];
                          return InkWell(
                            onTap: () =>
                                openPodcast(c, pp, widget.player, widget.store),
                            child: Stack(
                              children: [
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    art(pp.image, cellW, pp.title),
                                    const SizedBox(height: 8),
                                    Text(
                                      pp.title,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    Text(
                                      pp.artist,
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
                                Positioned(
                                  right: 6,
                                  top: cellW - 44,
                                  child: FloatingActionButton.small(
                                    heroTag: 'sub-${pp.feedUrl}',
                                    backgroundColor: Theme.of(c)
                                        .colorScheme
                                        .secondaryContainer,
                                    onPressed: () => widget.store.toggle(pp),
                                    child: Icon(
                                      widget.store.isSub(pp)
                                          ? Icons.check
                                          : Icons.add,
                                      size: 18,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      );
                    },
                  );
                },
              ),
              const SizedBox(height: 16),
            ],
            if (res.isEmpty && err != null)
              Padding(
                padding: const EdgeInsets.all(24),
                child: Center(child: Text(err!)),
              ),
            if (res.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    '${res.length} Treffer',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
              SizedBox(
                height: 40,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  children: [
                    for (final mode in [
                      'Beliebtheit',
                      'A-Z',
                      'Z-A',
                      'Neu \u2192 Alt',
                      'Alt \u2192 Neu',
                    ])
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(mode),
                          selected: sortMode == mode,
                          onSelected: (_) => setState(() => sortMode = mode),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 4),
            ],
            ...sortedRes.map(
              (p) => ListTile(
                leading: art(p.image, 56),
                title: Text(p.title),
                subtitle: Text('${p.artist} · ${p.genre}'),
                trailing: IconButton(
                  icon: Icon(
                    widget.store.isSub(p)
                        ? Icons.check_circle
                        : Icons.add_circle_outline,
                  ),
                  tooltip: 'Abonnieren',
                  onPressed: () => widget.store.toggle(p),
                ),
                onTap: () => openPodcast(c, p, widget.player, widget.store),
              ),
            ),
          ],
        ),
      ),
    ],
  );
}
