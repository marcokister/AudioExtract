<p align="center"><img src="docs/images/icon.png" width="128" alt="AudioExtract-Symbol"></p>

<h1 align="center">AudioExtract</h1>

<p align="center"><b>Tonspur aus Videos per Drag & Drop extrahieren, am Mac.</b><br>
Ein kleiner roter Punkt auf dem Schreibtisch: Video drauf ziehen, fertig.</p>

<p align="center">
  <a href="https://github.com/marcokister/AudioExtract/releases/latest/download/AudioExtract.dmg"><b>⬇︎ AudioExtract herunterladen (DMG)</b></a> ·
  <a href="https://www.marcokister.de/AudioExtract/">Webseite</a> ·
  <a href="https://github.com/marcokister/AudioExtract/releases">Alle Versionen</a>
</p>

<p align="center"><img src="docs/images/hero.png" alt="AudioExtract: schwebender Punkt und aufgeklapptes Fenster mit der Formatwahl" width="800"></p>

## Funktionen

- **Schwebender Punkt** (40 px) über allen Fenstern, auf allen Schreibtischen und über Vollbild-Apps. Ziehen verschiebt ihn, Rechtsklick zeigt ein Schnellmenü.
- **Video auf den Punkt ziehen:** Die Tonspur wird sofort als neue Datei neben dem Video gespeichert, mit dem Zusatz `_audio` (`Urlaub.mp4` → `Urlaub_audio.m4a`). Existiert die Datei schon, entsteht `Urlaub_audio 2.m4a`. Nichts wird überschrieben.
- **Stapel:** Mehrere Videos auf einmal werden nacheinander verarbeitet. Der Ring des Punktes zeigt den Fortschritt, danach kurz ein Häkchen. Fehler (keine Tonspur, nicht unterstütztes Format) erscheinen gesammelt in einem Hinweis.
- **Klick auf den Punkt** öffnet das Fenster mit der Formatwahl:

  | Format | Einstellung |
  |---|---|
  | M4A (Standard) | AAC 256 kbit/s; ist der Ton schon AAC, wird er verlustfrei 1:1 übernommen |
  | MP3 | VBR V0, ca. 245 kbit/s (LAME) |
  | WAV / AIFF | unkomprimiert, 16 Bit |
  | FLAC | verlustfrei komprimiert, 16 Bit |

- **Transparenz-Schieber** für Punkt und Fenster, **Autostart**-Schalter, **Menüleisten-Symbol** (auch „Videos auswählen …“).
- **Merkt sich die Position pro Bildschirm** (wie AudioIQ).

Unterstützt wird alles, was macOS selbst lesen kann: MP4, MOV, M4V. MKV, WebM und AVI nicht. Mehrkanal-Ton wird auf Stereo heruntergemischt.

## Installation

1. [AudioExtract.dmg herunterladen](https://github.com/marcokister/AudioExtract/releases/latest/download/AudioExtract.dmg) und öffnen.
2. **AudioExtract** in den Ordner **Programme** ziehen und starten.

### Beim ersten Start (einmalig)

AudioExtract ist kostenlos und nicht bei Apple registriert (kein kostenpflichtiges Entwicklerkonto). macOS zeigt deshalb beim ersten Start „Apple konnte nicht überprüfen …“.

1. Die Meldung mit **Fertig** schließen.
2. **Systemeinstellungen › Datenschutz & Sicherheit** öffnen und nach unten zum Abschnitt **Sicherheit** scrollen.
3. Bei „AudioExtract wurde blockiert …“ auf **Dennoch öffnen** klicken und mit Passwort oder Touch ID bestätigen.

Seit macOS 15 funktioniert „Rechtsklick › Öffnen“ dafür nicht mehr. Alternativ im Terminal:

```bash
xattr -dr com.apple.quarantine /Applications/AudioExtract.app
```

Beim ersten Video vom Schreibtisch, aus Dokumente oder Downloads fragt macOS einmalig, ob AudioExtract auf den Ordner zugreifen darf. Mit **Erlauben** bestätigen.

**Voraussetzungen:** macOS 13 (Ventura) oder neuer, Apple Silicon oder Intel.

## Selbst bauen

Es genügen die Xcode Command Line Tools.

```bash
xcode-select --install
./build.sh
```

Beim ersten Mal lädt `Tools/build_lame.sh` den LAME-Quellcode (3.100, Prüfsumme wird kontrolliert) nach `.cache/` und baut ihn als Universal-Bibliothek. Ohne LAME baut die App trotzdem, nur ohne MP3.

Ergebnis in `build/`: `AudioExtract.app` (Universal Binary, ad-hoc signiert), `AudioExtract-<Version>.dmg` und `.zip`.

| Datei | Inhalt |
|---|---|
| `Sources/Extractor.swift` | Tonspur lesen (AVFoundation), schreiben (ExtAudioFile), M4A-Passthrough, Dateinamen |
| `Sources/MP3Writer.swift` | MP3 über LAME |
| `Sources/ExtractModel.swift` | Stapelverarbeitung und Zustand für die Oberfläche |
| `Sources/PanelView.swift` | SwiftUI-Oberfläche von Punkt und Fenster |
| `Sources/Windows.swift` | Schwebende Fenster, Klick-vs.-Ziehen, Drag & Drop |
| `Sources/Placement.swift`, `LoginItem.swift` | Position pro Bildschirm, Autostart |
| `Sources/AppDelegate.swift` | Fenstersteuerung, Menüleiste |
| `Sources/TestDriver.swift` | Nur für automatisierte Tests (aktiv nur mit `AUDIOEXTRACT_TEST_DRIVER`) |
| `Tools/` | App-Symbol, Titelbild, Testvideo-Erzeugung, LAME-Build |
| `docs/` | Webseite (GitHub Pages) |

## English

AudioExtract is a tiny macOS floating-dot app: drop one or more videos onto the dot and the audio track is saved right next to each video as `<name>_audio.<ext>` (M4A, MP3, WAV, AIFF or FLAC; click the dot to choose). Download the [DMG](https://github.com/marcokister/AudioExtract/releases/latest/download/AudioExtract.dmg), move AudioExtract to Applications and, on first launch, allow it under *System Settings › Privacy & Security › Open Anyway* (the app is free and not notarized). Requires macOS 13 or later, Apple Silicon or Intel.

## Lizenz

[MIT](LICENSE) © 2026 Marco Kister. MP3-Kodierung mit [LAME](https://lame.sourceforge.io) (LGPL, statisch eingebunden; der Quellcode dieser App ist offen und kann mit einer anderen LAME-Version neu gebaut werden).
