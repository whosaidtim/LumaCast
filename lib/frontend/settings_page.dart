// Einstellungsseite: Darstellung, Wiedergabe (Skip-Dauern, Stille), Daten (Import/Export).
import 'package:flutter/material.dart';
import '../backend/models.dart';
import '../backend/podcast_service.dart';
import '../backend/player.dart';
import '../backend/store.dart';
import '../backend/import_export.dart';
import 'theme.dart';
class SettingsPage extends StatelessWidget {
  final Store store;
  final Player player;
  const SettingsPage(this.store, this.player, {super.key});
  @override
  Widget build(BuildContext c) => Scaffold(
    appBar: AppBar(centerTitle: true, title: const Text('Einstellungen')),
    body: AnimatedBuilder(
      animation: Listenable.merge([store, themeModeNotifier, player]),
      builder: (c, _) => ListView(
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 20, 16, 8),
            child: Text(
              'Darstellung',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: Color(0xFF0B57D0),
              ),
            ),
          ),
          RadioListTile<ThemeMode>(
            title: const Text('System'),
            value: ThemeMode.system,
            groupValue: themeModeNotifier.value,
            onChanged: (m) {
              if (m != null) saveThemeMode(m);
            },
          ),
          RadioListTile<ThemeMode>(
            title: const Text('Hell'),
            value: ThemeMode.light,
            groupValue: themeModeNotifier.value,
            onChanged: (m) {
              if (m != null) saveThemeMode(m);
            },
          ),
          RadioListTile<ThemeMode>(
            title: const Text('Dunkel'),
            value: ThemeMode.dark,
            groupValue: themeModeNotifier.value,
            onChanged: (m) {
              if (m != null) saveThemeMode(m);
            },
          ),
          const Divider(),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Text(
              'Wiedergabe',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: Color(0xFF0B57D0),
              ),
            ),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.volume_off),
            title: const Text('Stille überspringen'),
            subtitle: const Text(
              'Pausen ohne Ton werden automatisch übergangen',
            ),
            value: player.skipSilence,
            onChanged: (v) async {
              await player.setSkipSilence(v);
              await store.sp?.setBool('skipSilence', v);
            },
          ),
          ListTile(
            leading: const Icon(Icons.replay_10),
            title: const Text('Zurück springen'),
            trailing: Text(
              skipLabel(store.skipBackSec),
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Slider(
              value: secondsToSkipIndex(store.skipBackSec).toDouble(),
              min: 0,
              max: 15,
              divisions: 15,
              label: skipLabel(store.skipBackSec),
              onChanged: (v) {
                final sec = skipIndexToSeconds(v.round());
                store.skipBackSec = sec;
                player.skipBackSec = sec;
                store.notifyListeners();
              },
              onChangeEnd: (v) => store.setSkipDurations(skipIndexToSeconds(v.round()), store.skipFwdSec),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.forward_30),
            title: const Text('Vorwärts springen'),
            trailing: Text(
              skipLabel(store.skipFwdSec),
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Slider(
              value: secondsToSkipIndex(store.skipFwdSec).toDouble(),
              min: 0,
              max: 15,
              divisions: 15,
              label: skipLabel(store.skipFwdSec),
              onChanged: (v) {
                final sec = skipIndexToSeconds(v.round());
                store.skipFwdSec = sec;
                player.skipFwdSec = sec;
                store.notifyListeners();
              },
              onChangeEnd: (v) => store.setSkipDurations(store.skipBackSec, skipIndexToSeconds(v.round())),
            ),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              'Bis 1 Minute in 5-Sekunden-Schritten, danach in Minuten-Schritten (max. 5 Min.)',
              style: TextStyle(fontSize: 12, color: Colors.grey),
            ),
          ),
          const Divider(),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Text(
              'Daten & Abos',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: Color(0xFF0B57D0),
              ),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.file_download),
            title: const Text('Abos importieren'),
            subtitle: const Text('JSON oder OPML'),
            onTap: () async {
              final fmt = await _pickFormat(c, import: true);
              if (fmt != null && c.mounted) importSubs(c, store, fmt);
            },
          ),
          ListTile(
            leading: const Icon(Icons.file_upload),
            title: const Text('Abos exportieren'),
            subtitle: Text(
              '${store.subs.length} Abos als JSON oder OPML sichern',
            ),
            onTap: () async {
              final fmt = await _pickFormat(c, import: false);
              if (fmt != null && c.mounted) exportSubs(c, store, fmt);
            },
          ),
          ListTile(
            leading: const Icon(Icons.history),
            title: const Text('Verlauf löschen'),
            subtitle: Text('${store.history.length} Einträge'),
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
            leading: const Icon(Icons.play_circle_outline),
            title: const Text('Fortschritt zurücksetzen'),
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
          const Divider(),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Text(
              'Über',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: Color(0xFF0B57D0),
              ),
            ),
          ),
          const ListTile(
            leading: Icon(Icons.headphones),
            title: Text('LumaCast'),
            subtitle: Text(
              'Material-You-Rebuild für Linux, Windows & Android\nInspiriert vom Original (2019) und dem Web-Snapshot vom 02.01.2024',
            ),
          ),
        ],
      ),
    ),
  );
}

Future<String?> _pickFormat(BuildContext c, {required bool import}) =>
    showDialog<String>(
      context: c,
      builder: (c) => SimpleDialog(
        title: Text(
          import
              ? 'Aus welchem Format importieren?'
              : 'In welchem Format exportieren?',
        ),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(c, 'json'),
            child: const Text('JSON (.json)'),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(c, 'opml'),
            child: const Text('OPML (.opml)'),
          ),
        ],
      ),
    );

