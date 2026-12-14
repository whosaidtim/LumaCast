// App-Rahmen: Kopfzeile (Cast, Wortmarke, Einstellungen), Navigation (Bar/Rail), Material-You-Theme.
import 'package:flutter/material.dart';

import '../backend/models.dart';
import '../backend/podcast_service.dart';
import '../backend/player.dart';
import '../backend/store.dart';
import '../backend/import_export.dart';

import 'package:google_fonts/google_fonts.dart';

import 'theme.dart';
import 'home_page.dart';
import 'explore_page.dart';
import 'activity_page.dart';
import 'settings_page.dart';
import 'player_page.dart';
import 'cast_sheet.dart';
import '../backend/cast_service.dart';
import 'widgets.dart';

class App extends StatelessWidget {
  const App({super.key});
  @override
  Widget build(BuildContext c) => ValueListenableBuilder<ThemeMode>(
    valueListenable: themeModeNotifier,
    builder: (c, mode, _) => MaterialApp(
      themeMode: mode,
      title: 'LumaCast',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF0B57D0),
          brightness: Brightness.light,
        ),
        useMaterial3: true,
        scaffoldBackgroundColor: Colors.white,
        appBarTheme: const AppBarTheme(
          backgroundColor: Colors.white,
          foregroundColor: Color(0xFF1F1F1F),
          elevation: 0,
        ),
        cardTheme: const CardThemeData(elevation: 0),
        chipTheme: const ChipThemeData(shape: StadiumBorder()),
      ),
      darkTheme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF0B57D0),
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      home: const Shell(),
    ),
  );
}

Row lumaWordmark(BuildContext c) => Row(
  mainAxisSize: MainAxisSize.min,
  children: [
    Image.asset(
      'assets/icons/ic_launcher_foreground.png',
      height: 30,
      fit: BoxFit.contain,
      errorBuilder: (_, __, ___) => const Icon(Icons.headphones, size: 28),
    ),
    const SizedBox(width: 9),
    Flexible(
      child: Text(
        'LumaCast',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: GoogleFonts.poppins(
          fontSize: 20,
          fontWeight: FontWeight.w600,
          color: Theme.of(c).colorScheme.onSurface,
        ),
      ),
    ),
  ],
);

// Skeleton-Ladezustand statt Spinner (pulsierende Platzhalter)

class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _Shell();
}

class _Shell extends State<Shell> {
  int i = 0;
  final store = Store();
  final player = Player();
  final castService = CastService();
  final ValueNotifier<double> _scrollT = ValueNotifier<double>(
    0,
  ); // 0 = Bar transparent, 1 = deckend
  static const titles = ['LumaCast', 'Entdecken', 'Aktivität'];
  @override
  void initState() {
    super.initState();
    player.cast = castService;
    player.onPlay = (e) => store.addHistory(e);
    player.onProgress = (e, pos, dur) => store.saveProgress(e, pos, dur);
    player.resumeAtSec = (e) => store.resumeSecFor(e);
    store.init().then((_) {
      player.skipBackSec = store.skipBackSec;
      player.skipFwdSec = store.skipFwdSec;
      final sv = store.sp?.getBool('skipSilence');
      player.onSkipSilenceChanged = (v) => store.sp?.setBool('skipSilence', v);
      if (sv == true) player.setSkipSilence(true);
    });
  }

  void go(int idx) => setState(() => i = idx);

  @override
  Widget build(BuildContext c) => AnimatedBuilder(
    animation:
        store, // Player-Ticks bauen NICHT die ganze Seite neu (Performance)
    builder: (c, _) => LayoutBuilder(
      builder: (c, cons) {
        final wide =
            cons.maxWidth >=
            720; // Material You adaptiv: Rail auf Desktop/Tablet
        final pages = [
          Home(store, player, onExplore: () => go(1)),
          Explore(store, player),
          ActivityPage(store, player),
        ];
        final body = Column(
          children: [
            Expanded(
              child: IndexedStack(index: i, children: pages),
            ),
            AnimatedBuilder(
              animation: player,
              builder: (c, _) => player.cur != null
                  ? MiniPlayer(player, onOpen: () => showPlayer(c, player))
                  : const SizedBox.shrink(),
            ),
          ],
        );
        final dests = const [
          NavigationRailDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home),
            label: Text('Start'),
          ),
          NavigationRailDestination(
            icon: Icon(Icons.explore_outlined),
            selectedIcon: Icon(Icons.explore),
            label: Text('Entdecken'),
          ),
          NavigationRailDestination(
            icon: Icon(Icons.history_outlined),
            selectedIcon: Icon(Icons.history),
            label: Text('Aktivität'),
          ),
        ];
        return Scaffold(
          appBar: PreferredSize(
            preferredSize: const Size.fromHeight(kToolbarHeight),
            child: ValueListenableBuilder<double>(
              valueListenable: _scrollT,
              builder: (c, t, _) => AppBar(
                backgroundColor: Color.lerp(
                  Theme.of(c).scaffoldBackgroundColor,
                  Theme.of(c).colorScheme.surfaceContainer,
                  t,
                ),
                scrolledUnderElevation: 0,
                elevation: 0,
                centerTitle: true,
                leading: AnimatedBuilder(
                  animation: castService,
                  builder: (c, _) => IconButton(
                    icon: Icon(
                      castService.isConnected
                          ? Icons.cast_connected
                          : Icons.cast,
                    ),
                    tooltip: 'Google Cast',
                    onPressed: () => showCastSheet(c, castService, player),
                  ),
                ),
                title: lumaWordmark(c),
                actions: [
                  IconButton(
                    icon: const Icon(Icons.more_vert),
                    tooltip: 'Einstellungen',
                    onPressed: () => Navigator.of(c).push(
                      MaterialPageRoute(
                        builder: (_) => SettingsPage(store, player),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          body: NotificationListener<ScrollNotification>(
            onNotification: (n) {
              if (n.metrics.axis == Axis.vertical) {
                final nt = (n.metrics.pixels / 56).clamp(0.0, 1.0);
                if ((nt - _scrollT.value).abs() > 0.01) _scrollT.value = nt;
              }
              return false;
            },
            child: wide
                ? Row(
                    children: [
                      NavigationRail(
                        selectedIndex: i,
                        onDestinationSelected: go,
                        labelType: NavigationRailLabelType.all,
                        destinations: dests,
                        leading: const Padding(
                          padding: EdgeInsets.all(12),
                          child: Icon(
                            Icons.headphones,
                            size: 32,
                            color: Color(0xFF0B57D0),
                          ),
                        ),
                      ),
                      const VerticalDivider(width: 1),
                      Expanded(child: body),
                    ],
                  )
                : body,
          ),
          bottomNavigationBar: wide
              ? null
              : NavigationBar(
                  selectedIndex: i,
                  onDestinationSelected: go,
                  destinations: const [
                    NavigationDestination(
                      icon: Icon(Icons.home_outlined),
                      selectedIcon: Icon(Icons.home),
                      label: 'Start',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.search),
                      label: 'Entdecken',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.history_outlined),
                      selectedIcon: Icon(Icons.history),
                      label: 'Aktivität',
                    ),
                  ],
                ),
        );
      },
    ),
  );
}
