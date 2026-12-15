<div align="center">
  <img src="assets/icons/ic_launcher_foreground.png" alt="LumaCast Logo" width="96" />
  <h1>LumaCast</h1>
  <p><strong>Ein moderner, schlanker Material-You-Podcast-Client für Android, Linux und Windows.</strong></p>
  <p>Kein Algorithmus-Ballast, keine Abo-Paywalls, kein Tracking – einfach nur Podcasts.</p>
</div>

<div align="center">
  <img src="screenshots/entdecken.png" alt="LumaCast Entdecken-Ansicht mit Beliebt & Trend" width="100%" />
</div>

---

## Überblick

**LumaCast** bringt das puristische, schnelle Hörgefühl klassischer Podcast-Apps zurück und verbindet es mit einer modernen **Material-3-Oberfläche (Material You)** samt adaptiver Desktop- und Smartphone-Navigation. Egal ob unterwegs auf dem Smartphone oder entspannt am Rechner: Deine Abos, Warteschlange und Wiedergabestände bleiben jederzeit übersichtlich und unter deiner vollen Kontrolle.

## Features

- **Modernes Material You Design:** Wählbarer System-, Hell- und Dunkel-Modus, dynamische Farben (Android 13+ Themed Icons inklusive Monochrome-Support).
- **Adaptives Layout:** Auf dem Smartphone mit klassischer Bottom-Navigation, auf Desktop-Bildschirmen (Linux & Windows) automatisch mit übersichtlicher Navigation Rail.
- **Startseite & „Weiter hören“:** Angefangene Episoden werden sekundengenau an der gespeicherten Stelle fortgesetzt, ergänzt durch eine kompakte Übersicht der neuesten Folgen deiner Abos (chronologisch sortiert, deutsches Datumsformat in lokaler Zeit).
- **Entdecken & Suche:** Schnelle Podcast-Suche über iTunes- und GPodder-Verzeichnisse (inklusive Direkteingabe einer Feed-URL), kuratierte Kategorien (*Nachrichten*, *Technik*, *Wirtschaft*, *Wissenschaft*, *Auto & Mobilität*, *Comedy*, *Kunst*) mit Filter-Reset per erneutem Tippen, Sortierung (Beliebtheit, A–Z, Z–A, Neu→Alt, Alt→Neu) und eine Vollbreiten-Trending-Ansicht der Apple Top-Podcasts.
- **Volle Aktivitätskontrolle:** Eigene Tabs für **Warteschlange** (sortierbar), **Verlauf** (inklusive „Gespielt“-Markierung) und **Abos**.
- **Smarte Wiedergabe:**
  - Episoden-Detailansicht mit Beschreibung und Sprungmarken (automatisch erkannt aus der Beschreibung oder per Podcast-Chapters)
  - *Stille überspringen* (automatisches Übergehen von Sprechpausen)
  - Frei konfigurierbare Sprungintervalle für Vor- und Zurückspulen (5 Sek. bis 5 Min., sinnvoll skaliert)
  - Sleep-Timer, variable Geschwindigkeit (0,75×–2,0×) und ein großer, animierter Play/Pause-Knopf
  - **Google Cast:** Geräte im WLAN werden gefunden, die laufende Episode kann per Cast-V2-Protokoll an Chromecast/Android-TV geschickt und von dort gesteuert werden (Play/Pause, Seek)
- **Volle Datenhoheit (Import & Export):**
  - **`.json`-Backup:** Sicherung und Wiederherstellung der Abos als JSON
  - **`.opml`-Kompatibilität:** Problemloser Umzug deiner RSS-Feed-Liste von und zu anderen Podcast-Clients

## Plattformen

- **Android** (inklusive Adaptive- & Monochrome-Icon-Support)
- **Linux** (Desktop, mit App-Icon und Desktop-Datei im Bundle)
- **Windows** (Desktop)

## Screenshots

| Start & Weiter hören | Verlauf |
| :---: | :---: |
| ![Start](screenshots/start.png) | ![Verlauf](screenshots/aktivitaet-verlauf.png) |

| Abos | Einstellungen (Material 3) |
| :---: | :---: |
| ![Abos](screenshots/aktivitaet-abos.png) | ![Einstellungen](screenshots/einstellungen.png) |

## Installation & Build

Voraussetzung ist eine aktuelle **Flutter-SDK**-Installation. Alle Schritte (Plattform-Abhängigkeiten, Starten und Bauen für Android, Linux und Windows) stehen in der [Build- & Run-Dokumentation](docs/BUILD_AND_RUN.md).

Kurzfassung:

```bash
git clone https://github.com/whosaidtim/LumaCast.git
cd LumaCast
flutter pub get
flutter run            # z. B. Linux, Windows oder Android
```

## Technik

Der Code ist in `lib/backend/` (Modelle, Quellen wie Apple-Charts/iTunes/GPodder, Player-Engine, Store, Import/Export, Cast) und `lib/frontend/` (Seiten, Widgets, Player) getrennt. Die Wiedergabe nutzt media_kit (libmpv) — ganz ohne GStreamer-Abhängigkeit auf Linux. Details zu Architektur und Build siehe [docs/BUILD_AND_RUN.md](docs/BUILD_AND_RUN.md).
