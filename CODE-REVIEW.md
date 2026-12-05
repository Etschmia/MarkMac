# Code-Review für Mark

Geprüfter Stand: `509248a` vom 5. Dezember 2026. Grundlage waren die in der README beschriebenen Abläufe für Bearbeitung, Vorschau, Import, Export und Installation.

`./test.sh` lief mit **112 bestandenen Tests in 14 Testsuiten** durch. Drei Importfehler habe ich zusätzlich mit den Konvertern und kleinen Beispieldokumenten nachgestellt. Die übrigen Befunde beruhen auf dem Quellcode und beim WebKit-Callback zusätzlich auf dem installierten SDK. Es gab keinen interaktiven Finder-, Browser- oder Installationstest.

## Stand der Behebung

Alle zehn Befunde sind behoben, jeder in einem eigenen Commit (Stand `52b6de8`). Der Stand steht unter dem jeweiligen Befund. Danach liefen **121 Tests in 14 Testsuiten** durch; Import, Export und Vorschau wurden zusätzlich in der installierten App geprüft. Ein weiterer Fehler kam beim Testen hinzu, siehe Nachtrag.

## Hohe Priorität

### 1. Exportierte HTML-Dateien können aktiven Inhalt aus dem Markdown ausführen

Die Vorschau erlaubt rohes HTML. Ihre Content Security Policy unterbindet die Ausführung von Inline-Eventhandlern, die Attribute bleiben aber im DOM erhalten. Der Export übernimmt dieses DOM als HTML und entfernt lediglich die Positionsattribute. Beim Öffnen der exportierten Datei im Browser fehlt die Schutzrichtlinie. Damit kann eingebetteter Code aus einem fremden Markdown-Dokument beim Empfänger ausgeführt werden. Der Export sollte aktive Attribute und unsichere URL-Schemata entfernen und eine eigene restriktive Content Security Policy setzen. [Renderer](Sources/MarkCore/MarkdownRenderer.swift#L28) · [Vorschau-Richtlinie](Resources/web/preview.html#L7) · [DOM-Export](Resources/web/preview.js#L316) · [HTML-Ausgabe](Sources/MarkCore/HTMLExporter.swift#L23)

**Stand:** Behoben in `7d0f382`. Vor dem Export entfernt die Vorschau aktive Elemente, `on*`-Attribute sowie `javascript:`-, `vbscript:`- und Nicht-Bild-`data:`-URLs, auch in SVG-Verweisen und -Animationen. Die exportierte Datei setzt eine eigene CSP ohne Skripte, Formulare und Frames. Geprüft mit einem präparierten Dokument im echten Export; dazu ein Unit-Test für die CSP.

### 2. Der Textile-Import kann bei verschachtelter Inline-Formatierung die App beenden

Der Konverter ersetzt formatierte Teile durch nummerierte Platzhalter. Beim Verarbeiten einer Linkbeschriftung ruft er `inline` rekursiv auf. Dabei entsteht eine neue, leere Platzhalterliste, obwohl die Beschriftung bereits Platzhalter des äußeren Aufrufs enthalten kann. Beim Auflösen greift der Konverter ungeprüft auf die Liste zu. Ein ungültiger Index beendet den Prozess samt anderen offenen Dokumenten. Die Verarbeitung sollte die Zuordnung über verschachtelte Aufrufe hinweg erhalten und ausschließlich selbst erzeugte Platzhalter auflösen. [Platzhalter](Sources/MarkCore/TextileToMarkdown.swift#L328) · [Linkbeschriftung](Sources/MarkCore/TextileToMarkdown.swift#L366) · [Arrayzugriff](Sources/MarkCore/TextileToMarkdown.swift#L394)

**Stand:** Behoben in `cc0aa08`. Ein Inline-Aufruf und alle verschachtelten Aufrufe teilen sich eine Platzhalterliste; aufgelöst werden nur selbst vergebene Nummern, die Markenzeichen werden aus der Eingabe entfernt. Der Absturz ist als Test nachgestellt.

### 3. Der Textile-Import verwirft ganze Tabellen mit Deklarationszeile

Eine Tabelle mit `table(umsatz).`, unmittelbar gefolgt von Kopf- und Datenzeilen, verschwand im Konvertertest vollständig. Von einem Dokument mit anschließendem Absatz blieb nur dieser Absatz übrig. `block` liest bereits alle Zeilen bis zur Leerzeile ein, bevor der Zweig für `table` ein leeres Ergebnis zurückgibt. Die Deklaration sollte nur ihre eigene Zeile verbrauchen und die Tabellenzeilen an den Tabellenparser übergeben. [Einlesen des Blocks](Sources/MarkCore/TextileToMarkdown.swift#L132) · [Tabellenzweig](Sources/MarkCore/TextileToMarkdown.swift#L151)

**Stand:** Behoben in `6604cc3`. Die Deklaration verbraucht nur ihre eigene Zeile, die Zeilen darunter gehen an den Tabellenparser. Mit Test.

## Mittlere Priorität

### 4. Beide Importe schneiden Unicode-Text am Ende von Tabellenzellen ab

Aus einer Zelle mit `📍Berlin` wurde im HTML- und im Textile-Konverter jeweils `📍Berli`. Beide berechnen die Spaltenbreite mit Swifts `String.count` und übergeben sie als Ziellänge an Foundations `padding(toLength:…)`. Das Emoji belegt dort zwei UTF-16-Codeeinheiten. Zur Ausrichtung sollten die Konverter ausschließlich fehlende Leerzeichen anhängen. Der vorhandene Zelltext muss vollständig erhalten bleiben. [HTML-Tabelle](Sources/MarkCore/HTMLToMarkdown.swift#L281) · [Textile-Tabelle](Sources/MarkCore/TextileToMarkdown.swift#L307)

**Stand:** Behoben in `f8bae42`. Beide Konverter hängen nur fehlende Leerzeichen an (`padded(toWidth:)`) und kürzen nie. Tests für HTML und Textile, auch mit zusammengesetztem Emoji.

### 5. Beide Importe verändern Leerzeilen innerhalb von Codeblöcken

Beim Import von HTML-`pre` und einem erweiterten Textile-Codeblock (`bc..`) wurden zwei Leerzeilen zwischen `A` und `B` auf eine reduziert. Beide Konverter vereinheitlichen Zeilenumbrüche im bereits fertig zusammengesetzten Markdown. Bei einem mehrzeiligen Stringliteral kann sich dadurch sogar dessen Wert ändern. Die Konverter sollten nur die Abstände zwischen Blöcken vereinheitlichen. [HTML-Konverter](Sources/MarkCore/HTMLToMarkdown.swift#L16) · [Textile-Konverter](Sources/MarkCore/TextileToMarkdown.swift#L31)

**Stand:** Behoben in `d0ca596`. Das Zusammenfassen von Leerzeilen (`MarkdownCleanup.collapseBlankLines`) überspringt umzäunte Codeblöcke, auch eingerückt oder im Zitat. Mit Tests.

### 6. Importierten Entwürfen fehlt das Quellverzeichnis für relative Bilder und Links

Liegen `artikel.html` und `bild.png` im selben Ordner, übernimmt der Import den relativen Bildpfad. Der neue Entwurf erhält jedoch nur Text und Namen. Bis zum ersten Speichern verwendet die Vorschau deshalb das Ressourcenverzeichnis der App als Basis. Das Bild fehlt, und relative Verweise auf Nachbardokumente haben ebenfalls das falsche Ziel. Der Entwurf braucht für die Auflösung relativer Pfade ein vom Speicherziel unabhängiges Quellverzeichnis. [Entwurfserzeugung](Sources/Mark/MarkDocumentController.swift#L26) · [Basis-URL](Sources/Mark/MarkSchemeHandler.swift#L67)

**Stand:** Behoben in `d35c726`. Das Dokument merkt sich die Importquelle (`sourceURL`, auch über einen Neustart). Vorschau, Export und Druck lösen relative Pfade von der Datei, sonst von der Quelle auf. Geprüft mit einem echten Import samt Bild.

### 7. HTML-Export in einen anderen Ordner bricht relative Verweise

Zeigt `notizen/plan.md` ein benachbartes `bild.png`, funktioniert das Bild in der Vorschau. Beim Export nach `berichte/plan.html` bleibt im HTML das relative `src="bild.png"` stehen. Der Browser sucht das Bild nun unter `berichte/`. Dasselbe gilt für relative Dateilinks. Der Export kennt Quell- und Ziel-URL und sollte lokale Verweise für den Zielordner neu berechnen oder Bildressourcen einbetten. [Exportpfad](Sources/Mark/MarkdownDocument.swift#L94) · [Serialisierung](Resources/web/preview.js#L316)

**Stand:** Behoben in `3874b35`. Relative Pfade in `href`, `src`, `poster` und `xlink:href` werden vom Quell- auf den Zielordner umgerechnet. Geprüft mit Exporten in einen anderen und in denselben Ordner.

### 8. Nach dem Ende des WebKit-Inhaltsprozesses greift die Wiederherstellung nicht

Der im SDK deklarierte Callback lautet `webViewWebContentProcessDidTerminate(_:)` und hat einen Parameter. Die Methode im Vorschaucontroller hat zwei Parameter und damit einen anderen Selektor. WebKit ruft den vorgesehenen Neuladevorgang beim Prozessende folglich nicht auf. Die Vorschau kann im offenen Fenster leer bleiben. Die Methode sollte die Signatur des Delegate-Protokolls übernehmen und nach dem Neuladen den letzten Inhalt wieder anzeigen. [Vorschaucontroller](Sources/Mark/PreviewViewController.swift#L214)

**Stand:** Behoben in `b43783c`. Die Methode heißt jetzt `webViewWebContentProcessDidTerminate(_:)`; die Vorschau lädt neu und zeigt den letzten Inhalt wieder. Auch der Export-Renderer bricht in diesem Fall ab, statt zu warten. Geprüft mit `kill -9` auf den Inhaltsprozess.

### 9. Die Vorschau erlaubt zusätzliche Netzwerkzugriffe durch Audio und Video

Laut README sind externe Bilder die einzige Ausnahme vom Offline-Betrieb. Die Vorschau erlaubt jedoch ausdrücklich auch HTTP und HTTPS für `media-src`. Eingebettetes Audio oder Video kann daher eine Verbindung zum Medienserver aufbauen, etwa zum Laden von Metadaten. Für das dokumentierte Verhalten sollte die Richtlinie Medien auf lokale Quellen begrenzen. [Offline-Zusage](README.md) · [Medienrichtlinie](Resources/web/preview.html#L8)

**Stand:** Behoben in `17959f8`. `media-src` ist auf `mark:` beschränkt; die README nennt das. Nicht eigens getestet, die Änderung betrifft eine Zeile der Richtlinie.

### 10. Das Update ersetzt die installierte App trotz abgebrochenem Beenden

Bricht jemand beim Beenden den Speicherdialog ab oder läuft Mark nach der Wartezeit noch, setzt das Skript die Installation fort. Es ignoriert den Fehler des Quit-Befehls und löscht anschließend das installierte Bündel. Der alte Prozess läuft dann mit ausgetauschten Ressourcen weiter. Schlägt auch das anschließende Kopieren fehl, fehlt die bisherige Installation. Das Skript sollte den Prozessstatus vor dem Austausch prüfen und das neue Bündel vollständig am Ziel bereitstellen, bevor es das alte entfernt. [Installationsschritt](build.sh#L70)

**Stand:** Behoben in `eefc97a, 52b6de8`. Das neue Bündel wird erst vollständig neben dem Ziel bereitgestellt und geprüft, dann ausgetauscht; bei einem Fehler wird das alte zurückgelegt. Mit dem zweiten Commit beendet `build.sh` ein laufendes Mark gar nicht mehr, sondern bricht ab (siehe Nachtrag). Geprüft mit einem Prozess, der sich nicht beenden ließ, und im Normalfall.

## Nachtrag

### 11. Ein Update konnte ungesicherte Entwürfe still als Datei ablegen

`build.sh` beendete ein laufendes Mark per AppleScript. Bei ungesicherten Entwürfen zeigt macOS dann „Möchtest du dieses neue Dokument behalten?“. Läuft Mark im Hintergrund, bestätigt macOS diesen Dialog nach wenigen Sekunden selbst mit „Sichern“. Importierte oder neue Entwürfe landeten so ungefragt im zuletzt benutzten Ordner, bei Tests im Projektordner und in `~/Documents`.

**Stand:** Behoben in `52b6de8`. `build.sh` bricht ab, solange Mark läuft, und bittet um Beenden mit ⌘Q; der Nutzer entscheidet im Dialog selbst. `Tools/snapshot.sh` beendet Testinstanzen hart. Geprüft mit einem laufenden Mark samt Importentwurf: Das Skript bricht ab, es entsteht keine Datei.
