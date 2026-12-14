// Öffentliche API für Tests/Integrationen (wie früher alles in main.dart)
export 'frontend/shell.dart';
export 'frontend/widgets.dart';
export 'backend/models.dart';
export 'backend/player.dart';
export 'backend/store.dart';
export 'backend/import_export.dart';
export 'backend/podcast_service.dart';

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart' as mk;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:window_manager/legacy.dart';

import 'frontend/shell.dart';
import 'frontend/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final sp = await SharedPreferences.getInstance();
  final tm = sp.getInt('themeMode') ?? 0;
  themeModeNotifier.value = tm == 1
      ? ThemeMode.light
      : (tm == 2 ? ThemeMode.dark : ThemeMode.system);
  mk.MediaKit.ensureInitialized(); // media_kit: keine System-GStreamer-Abhängigkeit nötig
  // Mindestfenstergröße auf Linux/Windows (sonst läuft das Layout über)
  if (Platform.isLinux || Platform.isWindows) {
    try {
      await windowManager.ensureInitialized();
      const options = WindowOptions(
        size: Size(1240, 820),
        minimumSize: Size(680, 640),
        center: true,
        title: 'LumaCast',
      );
      await windowManager.waitUntilReadyToShow(options, () async {
        await windowManager.show();
        await windowManager.focus();
      });
    } catch (_) {}
  }
  runApp(const App());
}
