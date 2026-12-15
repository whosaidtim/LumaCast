# Build & Run – LumaCast

Zurück zur [README](../README.md).

## Voraussetzungen

- **Flutter SDK** (aktuell, Stable-Kanal) inkl. Dart
- **Linux:** Standard-Buildwerkzeuge für Desktop-Apps (`clang`, `cmake`, `ninja-build`, `pkg-config`, GTK-3-Entwicklungsbibliothek, z. B. unter Debian/Ubuntu: `sudo apt install clang cmake ninja-build pkg-config libgtk-3-dev`). Für die Audio-Wiedergabe wird **kein GStreamer benötigt** — media_kit bringt libmpv gebündelt mit.
- **Windows:** Visual Studio 2022 mit Workload „Desktopentwicklung mit C++“
- **Android:** Android SDK (API-Level wie von `flutter doctor` empfohlen) und ein Gerät/Emulator. Beim ersten Build lädt media_kit die libmpv-Jars für alle ABIs herunter — danach sind keine weiteren Downloads nötig (Java-8-Warnungen der Plugins sind unterdrückt).

## Repository holen

```bash
git clone https://github.com/whosaidtim/LumaCast.git
cd LumaCast
flutter pub get
```

## Starten (Debug)

```bash
# Standardgerät (verbundenes Handy / Desktop)
flutter run

# gezielt
flutter run -d linux
flutter run -d windows
flutter run -d android
flutter devices   # verfügbare Geräte anzeigen
```

## Bauen (Release)

```bash
flutter build linux     # Bundle unter build/linux/x64/release/bundle/
flutter build windows   # Bundle unter build/windows/x64/runner/Release/
flutter build apk       # build/app/outputs/flutter-apk/app-release.apk
```

## Hinweise pro Plattform

- **Linux:** Das Bundle enthält App-Icon (512 px, abgerundet) und `de.whosaidtim.lumacast.desktop` unter `share/` (`share/icons/hicolor/512x512/apps/`, `share/applications/`). Das Fenster startet mit 1240×820, die Mindestgröße ist 680×640. Für die Installation ins Nutzermenü Icon + Desktop-Datei nach `~/.local/share/icons/hicolor/512x512/apps/` bzw. `~/.local/share/applications/` kopieren und `gtk-update-icon-cache` ausführen.
- **Android:** App-ID `de.whosaidtim.lumacast`, Adaptive Icon mit Monochrome-Layer (Material You/Themed Icons ab Android 13). Die Icons lassen sich jederzeit mit `python3 tools/generate_android_icon.py` aus `assets/lumacast-icon.png` neu erzeugen.
- **Cast:** Geräte werden per mDNS im selben WLAN gesucht (`_googlecast._tcp`). Zum Senden muss die Episode im Player geladen sein; Steuerung (Play/Pause, Seek, Sprungmarken) läuft dann über die App ans Gerät.

## Fehlerbehebung

- **Alte Build-Caches** (z. B. „Invalid depfile“ oder fehlende `build/`-Dateien): `flutter clean` ausführen, danach `flutter pub get` und erneut bauen.
- **Plugins nicht gefunden** (z. B. `url_launcher` nach `pub add`): App komplett neu bauen statt Hot-Reload verwenden.
- **Fenster-Overflow unter Linux/Windows:** Mindestgröße beachten (680×640); bei kleineren Fenstern greifen die responsiven Layouts (u. a. NavigationRail vs. Bottom-Navigation ab 720 px Breite).

---
Zurück zur [README](../README.md).
