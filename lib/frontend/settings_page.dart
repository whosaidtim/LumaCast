import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:flutter/services.dart';

import '../backend/import_export.dart';
import '../backend/player.dart';
import '../backend/store.dart';
import 'theme.dart';

// Einstellungsseite im Material-You-Karten-Design:
// Darstellung (SegmentedButton), Wiedergabe (Schalter + Skip-Slider),
// Daten & Abos (Import/Export als JSON/OPML, Verlauf/Fortschritt löschen), Über.
class SettingsPage extends StatelessWidget {
  final Store store;
  final Player player;
  const SettingsPage(this.store, this.player, {super.key});

  Widget _section(BuildContext c, String title, List<Widget> children) => Card(
    elevation: 0,
    color: Theme.of(c).colorScheme.surfaceContainerLow,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
    margin: const EdgeInsets.only(bottom: 16),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 10),
            child: Text(
              title,
              style: TextStyle(
                color: Theme.of(c).colorScheme.primary,
                fontWeight: FontWeight.w600,
                fontSize: 13,
              ),
            ),
          ),
          ...children,
        ],
      ),
    ),
  );

  Widget _iconCircle(BuildContext c, IconData icon, {Color? bg, Color? fg}) =>
      CircleAvatar(
        radius: 20,
        backgroundColor: bg ?? Theme.of(c).colorScheme.surfaceContainerHighest,
        child: Icon(
          icon,
          size: 20,
          color: fg ?? Theme.of(c).colorScheme.onSurfaceVariant,
        ),
      );

  Widget _skipSlider(
    BuildContext c, {
    required String title,
    required IconData icon,
    required int seconds,
    required void Function(int) onValue,
    required void Function(int) onEnd,
  }) => Padding(
    padding: const EdgeInsets.only(top: 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            _iconCircle(c, icon),
            const SizedBox(width: 12),
            Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(width: 10),
            Chip(
              visualDensity: VisualDensity.compact,
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              labelPadding: const EdgeInsets.symmetric(horizontal: 6),
              side: BorderSide.none,
              label: Text(
                seconds < 60 ? '$seconds Sek.' : '${seconds ~/ 60} Min.',
                style: const TextStyle(fontSize: 11),
              ),
            ),
          ],
        ),
        Slider(
          value: secondsToSkipIndex(seconds).toDouble(),
          min: 0,
          max: 15,
          divisions: 15,
          label: skipLabel(seconds),
          onChanged: (v) => onValue(skipIndexToSeconds(v.round())),
          onChangeEnd: (v) => onEnd(skipIndexToSeconds(v.round())),
        ),
        const Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('5s', style: TextStyle(fontSize: 11, color: Colors.grey)),
            Text('5 Min.', style: TextStyle(fontSize: 11, color: Colors.grey)),
          ],
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext c) => Scaffold(
    appBar: AppBar(centerTitle: true, title: const Text('Einstellungen')),
    body: AnimatedBuilder(
      animation: Listenable.merge([store, themeModeNotifier, player]),
      builder: (c, _) => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _section(c, 'Darstellung', [
            LayoutBuilder(
              builder: (c, cons) {
                final label = Row(
                  children: [
                    _iconCircle(c, Icons.palette_outlined),
                    const SizedBox(width: 12),
                    const Text(
                      'Design-Modus',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ],
                );
                final segmented = SegmentedButton<ThemeMode>(
                  showSelectedIcon: false,
                  style: const ButtonStyle(
                    visualDensity: VisualDensity.compact,
                  ),
                  segments: const [
                    ButtonSegment(
                      value: ThemeMode.system,
                      icon: Icon(Icons.desktop_windows, size: 16),
                      label: Text('System'),
                    ),
                    ButtonSegment(
                      value: ThemeMode.light,
                      icon: Icon(Icons.light_mode, size: 16),
                      label: Text('Hell'),
                    ),
                    ButtonSegment(
                      value: ThemeMode.dark,
                      icon: Icon(Icons.dark_mode, size: 16),
                      label: Text('Dunkel'),
                    ),
                  ],
                  selected: {themeModeNotifier.value},
                  onSelectionChanged: (s) => saveThemeMode(s.first),
                );
                return cons.maxWidth < 560
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          label,
                          const SizedBox(height: 12),
                          segmented,
                        ],
                      )
                    : Row(
                        children: [
                          Expanded(child: label),
                          const SizedBox(width: 12),
                          segmented,
                        ],
                      );
              },
            ),
          ]),
          _section(c, 'Wiedergabe', [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              secondary: _iconCircle(c, Icons.volume_off),
              title: const Text(
                'Stille überspringen',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: const Text(
                'Pausen ohne Ton werden automatisch übergangen',
              ),
              value: player.skipSilence,
              onChanged: (v) async {
                await player.setSkipSilence(v);
                await store.sp?.setBool('skipSilence', v);
              },
            ),
            _skipSlider(
              c,
              title: 'Zurück springen',
              icon: Icons.replay,
              seconds: store.skipBackSec,
              onValue: (sec) {
                store.skipBackSec = sec;
                player.skipBackSec = sec;
                store.notifyListeners();
              },
              onEnd: (sec) => store.setSkipDurations(sec, store.skipFwdSec),
            ),
            _skipSlider(
              c,
              title: 'Vorwärts springen',
              icon: Icons.forward,
              seconds: store.skipFwdSec,
              onValue: (sec) {
                store.skipFwdSec = sec;
                player.skipFwdSec = sec;
                store.notifyListeners();
              },
              onEnd: (sec) => store.setSkipDurations(store.skipBackSec, sec),
            ),
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text(
                'Bis 1 Minute in 5-Sekunden-Schritten, danach in Minuten-Schritten (max. 5 Min.)',
                style: TextStyle(fontSize: 12, color: Colors.grey),
              ),
            ),
          ]),
          _section(c, 'Daten & Abos', [
            const Text(
              'Abos importieren',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: FilledButton.tonalIcon(
                    onPressed: () => importSubs(c, store, 'json'),
                    icon: const Icon(Icons.download, size: 18),
                    label: const Text('.json importieren'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton.tonalIcon(
                    onPressed: () => importSubs(c, store, 'opml'),
                    icon: const Icon(Icons.download, size: 18),
                    label: const Text('.opml importieren'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            const Text(
              'Abos exportieren',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            Text(
              '${store.subs.length} Abos gesichert',
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(c).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => exportSubs(c, store, 'json'),
                    icon: const Icon(Icons.upload, size: 18),
                    label: const Text('.json exportieren'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => exportSubs(c, store, 'opml'),
                    icon: const Icon(Icons.upload, size: 18),
                    label: const Text('.opml exportieren'),
                  ),
                ),
              ],
            ),
            const Divider(height: 32),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: _iconCircle(
                c,
                Icons.delete_outline,
                bg: Theme.of(c).colorScheme.errorContainer,
                fg: Theme.of(c).colorScheme.onErrorContainer,
              ),
              title: const Text(
                'Verlauf löschen',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: Text('${store.history.length} Einträge löschen'),
              onTap: () async {
                store.history.clear();
                await store.sp?.remove('history');
                store.notifyListeners();
                if (c.mounted)
                  ScaffoldMessenger.of(c).showSnackBar(
                    const SnackBar(content: Text('Verlauf gelöscht')),
                  );
              },
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: _iconCircle(c, Icons.replay),
              title: const Text(
                'Fortschritt zurücksetzen',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: const Text(
                'Positionen und Gespielt-Markierungen löschen',
              ),
              onTap: () async {
                store.progress.clear();
                await store.sp?.remove('progress');
                store.notifyListeners();
                if (c.mounted)
                  ScaffoldMessenger.of(c).showSnackBar(
                    const SnackBar(content: Text('Fortschritt gelöscht')),
                  );
              },
            ),
          ]),
          _section(c, 'Über', [
            InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () async {
                const url = 'https://github.com/whosaidtim/LumaCast';
                bool ok = false;
                try {
                  ok = await launchUrl(
                    Uri.parse(url),
                    mode: LaunchMode.externalApplication,
                  );
                } catch (_) {
                  ok = false;
                }
                if (!ok && c.mounted) {
                  await Clipboard.setData(const ClipboardData(text: url));
                  ScaffoldMessenger.of(c).showSnackBar(
                    const SnackBar(
                      content: Text(
                        'Link in Zwischenablage kopiert: github.com/whosaidtim/LumaCast',
                      ),
                    ),
                  );
                }
              },
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.asset(
                      'assets/icons/ic_launcher.png',
                      width: 44,
                      height: 44,
                      errorBuilder: (_, __, ___) =>
                          const Icon(Icons.headphones, size: 36),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Expanded(
                              child: Text(
                                'LumaCast',
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 16,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Chip(
                              visualDensity: VisualDensity.compact,
                              materialTapTargetSize:
                                  MaterialTapTargetSize.shrinkWrap,
                              side: BorderSide.none,
                              backgroundColor: Theme.of(c)
                                  .colorScheme
                                  .surfaceContainerHighest,
                              label: const Text(
                                'v1.0.0',
                                style: TextStyle(fontSize: 11),
                              ),
                            ),
                          ],
                        ),
                        Text(
                          'Ein moderner Podcast Player im Material You Design',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: Theme.of(c).colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ]),
        ],
      ),
    ),
  );
}
