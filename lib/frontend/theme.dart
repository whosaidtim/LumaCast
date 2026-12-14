// App-weites Theme (Hell/Dunkel/System), wird in den Einstellungen gewählt und gespeichert.
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
final ValueNotifier<ThemeMode> themeModeNotifier = ValueNotifier(
  ThemeMode.system,
);

Future<void> saveThemeMode(ThemeMode m) async {
  themeModeNotifier.value = m;
  final sp = await SharedPreferences.getInstance();
  await sp.setInt(
    'themeMode',
    m == ThemeMode.light ? 1 : (m == ThemeMode.dark ? 2 : 0),
  );
}

// Skalierung der Skip-Slider: bis 60s in 5s-Schritten, danach in Minuten-Schritten (max. 5 Min.)
// Indizes 0..15 -> 5,10,...,60,120,180,240,300 Sekunden
