# Mark

Ein schlanker, nativer Markdown-Editor für macOS mit Live-Vorschau.
Mark ist in Swift geschrieben (AppKit) und läuft vollständig offline.

![Mark in Aktion: Text tippen, Vorschau mit Checkliste, Tabelle und Mermaid-Diagramm aktualisiert sich live](docs/demo.gif)

## Voraussetzungen

- Mac mit Apple Silicon, macOS 26 oder neuer
- Command Line Tools für Xcode (Xcode selbst wird nicht gebraucht):

  ```bash
  xcode-select --install
  ```

## Bauen und installieren

```bash
git clone git@github.com:Etschmia/MarkMac.git
cd MarkMac
./build.sh
```

`build.sh` macht Folgendes:

1. Release-Build mit dem Swift Package Manager.
2. Setzt `Mark.app` von Hand zusammen: Binary, `Info.plist`, Icon und Ressourcen.
3. Signiert ad hoc (`codesign --sign -`). Es ist kein Developer-Account nötig.
4. Kopiert die App nach `/Applications` und registriert sie bei Launch Services. Der Finder kennt die Dateitypen damit sofort.

Läuft Mark beim Bauen, bricht `build.sh` vor der Installation ab: Beende Mark mit ⌘Q und starte das Skript erneut. So entscheidest du selbst über ungesicherte Dokumente, und die laufende App behält ihre Dateien.

Der erste Build braucht Internet:

- Der Swift Package Manager holt `swift-cmark`, GitHubs Markdown-Parser.
- `Tools/fetch-vendor.sh` lädt highlight.js und Mermaid in festen Versionen und prüft sie per SHA-256.

Beide werden in `.build/` zwischengespeichert und nicht eingecheckt. Danach arbeitet Mark vollständig offline. Die Vorschau lädt nichts aus dem Netz, nur Bilder mit `http(s)`-Adresse, wenn ein Dokument sie enthält. Audio und Video spielt sie nur aus lokalen Dateien ab.

**Aktualisieren** auf einem anderen Mac:

```bash
git pull && ./build.sh
```

Weitere Optionen: `./build.sh --open` startet die App nach der Installation.
`./build.sh --no-install` baut nur nach `.build/Mark.app`.

## Tests

```bash
./test.sh
```

`test.sh` ruft `swift test` auf und übergibt den Pfad zum Makro-Plugin von Swift Testing. Ohne Xcode findet SwiftPM dieses Plugin sonst nur sporadisch. Weitere Argumente reicht das Skript durch, zum Beispiel `./test.sh --filter Textile`.

## Demo-GIF neu aufnehmen

```bash
Tools/record-demo.sh
```

Das Skript startet die installierte App als eigene Instanz und spielt `Tools/demo/script.txt` ab. Mark rendert dabei selbst die Einzelbilder, Bildschirmaufnahme-Rechte braucht es also nicht. `Tools/make-gif.swift` baut daraus `docs/demo.gif` und speichert pro Bild nur die geänderten Bereiche.

## Finder-Integration

- **Markdown** (`.md`, `.markdown`): Mark öffnet und speichert die Datei normal.
- **Textdateien und Quelltext** (`.txt`, `.log`, `.sh`, `.sql`, `.ts` und jede andere Endung): Mark öffnet und speichert sie unverändert; Endung, Kodierung und Ausführrecht bleiben erhalten (nur wenn neue Zeichen nicht in die alte Kodierung passen, sichert Mark als UTF-8). Enthält die Datei kein Markdown, erscheint nur der Editor. Die Vorschau lässt sich mit ⌘2 oder ⌘3 einblenden. Binärdateien lehnt Mark ab.
- **HTML** (`.html`, `.htm`) und **Textile** (`.textile`): Mark konvertiert die Datei nach Markdown und öffnet sie als neues, ungespeichertes Dokument. Das Original bleibt unverändert.
  Diese Typen erscheinen nur unter „Öffnen mit". Mark macht sich nicht ungefragt zum Standardprogramm für HTML.

Mark als Standard für alle `.md`-Dateien festlegen: im Finder eine `.md`-Datei auswählen, ⌘I drücken, unter „Öffnen mit" Mark wählen und „Alle ändern …" klicken.

## Tastenkürzel

| Befehl | Kürzel |
|---|---|
| Nur Editor / Editor und Vorschau / Nur Vorschau | ⌘1 / ⌘2 / ⌘3 |
| Fett, Kursiv, Durchgestrichen | ⌘B, ⌘I, ⇧⌘X |
| Inline-Code, Codeblock | ⌥⌘C, ⌥⇧⌘C |
| Link, Bild | ⌘K, ⇧⌘K |
| Überschrift 1–6, normaler Text | ⌥⌘1 … ⌥⌘6, ⌥⌘0 |
| Zitat | ⌘' |
| Aufzählung, nummerierte Liste, Checkliste | ⇧⌘7, ⇧⌘9, ⇧⌘L |
| HTML/Textile importieren | ⇧⌘I |
| Als HTML exportieren | ⇧⌘E |
| Vergrößern / Verkleinern / Originalgröße | ⌘+ / ⌘− / ⌘0 |
| Statusleiste aus-/einblenden | ⌘/ |
| Einstellungen | ⌘, |
| Markdown-Kurzreferenz | ⇧⌘? |

Steht beim Einfügen eines Links eine Adresse in der Zwischenablage, verwendet Mark sie als Ziel.

## Darstellung und Zoom

- **Erscheinungsbild:** Mark folgt dem System (Hell/Dunkel). Unter „Darstellung › Erscheinungsbild" oder in den Einstellungen lässt sich das für Mark fest einstellen.
- **Zoom:** Editor und Vorschau haben jeweils eine eigene Größe. ⌘+, ⌘− und ⌘0 wirken auf den Bereich, in dem du gerade arbeitest. Auf dem Trackpad geht es auch mit zwei Fingern. Mark merkt sich beide Werte.
- **Statusleiste:** Unter Editor und Vorschau sitzt je eine schmale Leiste mit Zoom-Regler. Ein Klick auf die Prozentzahl öffnet die gängigen Zoomstufen. „Darstellung › Statusleiste ausblenden" (⌘/) blendet beide Leisten aus.
- **Syntaxfarben:** Erkennt Mark die Sprache an Endung, Dateiname oder Shebang, färbt der Editor den Quelltext in denselben zurückhaltenden Farben wie Markdown.
- **Tabs anordnen:** „Darstellung › Tabs" zeigt die Tabs oben oder in einer Seitenleiste links oder rechts.
- **Ungesicherte Änderungen:** Ein Punkt am Tab zeigt, dass Änderungen noch nicht in der Datei stehen. Er verschwindet, sobald du mit ⌘S sicherst oder Mark nach kurzer Zeit automatisch sichert. „Bearbeitet" im Fenstertitel kommt von macOS und bleibt bis zum nächsten ⌘S stehen.
- **Tabs verschieben:** Tabs lassen sich zwischen Mark-Fenstern ziehen, oben wie in der Seitenleiste. Verliert ein Fenster seinen letzten Tab, schließt es sich. Damit auch ein einzelner Tab greifbar ist, zeigen alle Fenster die Tab-Leiste, sobald mehrere offen sind.
- **Dateien in Tabs:** Eine Datei, die du in einem leeren, unberührten Tab oder Fenster öffnest, ersetzt dieses Dokument, wie in TextEdit. Sonst bekommt sie ein eigenes Fenster bzw. einen eigenen Tab.
- **Weiter, wo du aufgehört hast:** Beim Beenden merkt sich Mark alle Fenster und Tabs samt ungesicherten Entwürfen und öffnet sie beim nächsten Start wieder, auch die Anordnung der Tabs. Mit „Beenden und alle Fenster schließen" (⌥⌘Q) startet Mark das nächste Mal leer.

## Deinstallieren

```bash
rm -rf /Applications/Mark.app
```

## Lizenz

MIT, siehe [LICENSE](LICENSE).
