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

## Review vom 14. Dezember 2026 zum Commit `de8e1b1`

Geprüft wurde der Unterschied zu `c30d20f`. `./test.sh` lief mit **144 bestandenen Tests in 18 Testsuiten** durch. Zusätzlich habe ich die Kodierung, die Spracherkennung und das Rendering mit kleinen Eingaben geprüft und die Speicherfreigabe in zwei unsichtbaren AppKit-Testfenstern verglichen. Die Laufzeiten stammen aus dem Release-Build und betreffen jeweils nur die genannte Funktion. Das Ziehen von Tabs und tatsächliche Netzwerkanfragen habe ich nicht interaktiv geprüft.

### Stand der Behebung

Alle zehn Befunde waren berechtigt und sind behoben; der Stand steht unter dem jeweiligen Befund. Danach liefen **150 Tests in 18 Testsuiten** durch. Die Befunde 14 und 15 sind mit dem alten Build in der laufenden App nachgestellt und mit dem neuen gegengeprüft.

### Hohe Priorität

#### 12. Schon eine kleine Änderung kann eine UTF-32LE-Datei unlesbar machen

Die UTF-32LE-Kennung `FF FE 00 00` beginnt wie eine UTF-16LE-Kennung. Mark akzeptiert die Datei deshalb ungeprüft als Text und liest das einzelne Zeichen `A` aus `FF FE 00 00 41 00 00 00` als `\0A\0`. Beim Anhängen von `B` schrieb der Encoder nur `42 00` dazu. Die zehn Bytes bilden keine gültige UTF-32-Datei mehr. Mark sollte die längeren Kennungen zuerst prüfen und UTF-32 entweder vollständig unterstützen oder vor der Bearbeitung ablehnen. [Binärprüfung](Sources/MarkCore/TextDecoding.swift#L67) · [Kodierungserkennung](Sources/MarkCore/TextDecoding.swift#L44) · [Sichern](Sources/Mark/MarkdownDocument.swift#L97)

**Stand:** Behoben. UTF-32 (beide Byte-Reihenfolgen) wird vor UTF-16 erkannt, gelesen und in derselben Kodierung gesichert. Auch der Lesepfad für Markdown erkennt es. Mit Tests; in der App eine UTF-32LE-Datei geändert und gesichert.

#### 13. Beim Einlesen mit Byte-Order-Mark können Bytes unbemerkt verschwinden

Bei `FF FE 41 00 42` ignorierte Foundation das einzelne Schlussbyte. Nach Lesen und erneuter Ausgabe über `MarkdownDocument` blieben nur `FF FE 41 00`. Auch bei gültigem UTF-8 ging Inhalt verloren. Aus `EF BB BF EF BB BF 41` wurde `EF BB BF 41`, weil Mark die Kennung entfernt und Foundation das anschließende Zeichen U+FEFF ebenfalls überspringt. Der Zweig für Dateien mit Kennung sollte wie der Zweig darunter die Rückkodierung mit den Eingabebytes vergleichen. Bei Abweichungen sollte Mark verlustfrei dekodieren oder das Öffnen mit einer Fehlermeldung abbrechen. [Dekodierung](Sources/MarkCore/TextDecoding.swift#L47) · [Bisherige Testfälle](Tests/MarkCoreTests/CodeSyntaxTests.swift#L216)

**Stand:** Behoben. Dateien mit Kennung werden ohne Foundation dekodiert und wie die übrigen mit den Eingabebytes verglichen. Ein zweites U+FEFF bleibt erhalten, beschädigtes UTF-16 oder UTF-32 lehnt Mark beim Öffnen ab. Mit Tests.

#### 14. Ein wiederverwendeter Tab kann externe Bilder aus einer Textdatei in der ausgeblendeten Vorschau laden

Ist ein leerer Tab in geteilter Ansicht offen, setzt `show` zuerst den Text. Der geladene Editor meldet die Änderung und plant damit noch im alten Modus eine Vorschau. Erst danach wechselt Mark zu „Nur Editor“. Der Auftrag läuft nach 120 ms trotzdem. Im Test erkannte Mark eine Logdatei mit `<img src="https://example.org/a.png">` als `.plain`, gab das Element aber unverändert an die HTML-Ausgabe weiter. Die bereits aktive WebView darf das Bild laden. Auch bei bewusst geöffneter Vorschau und beim Druck verschwinden dadurch wörtlich gemeinte HTML-Tags aus dem Text.

Beim Wechsel zu „Nur Editor“ sollte Mark ausstehende Aufträge abbrechen und bereits berechnete Ergebnisse verwerfen. Für reinen Text sollte die Ausgabe HTML-Zeichen maskieren und die Abstände und Zeilenumbrüche erhalten. [Tab übernehmen](Sources/Mark/DocumentWindowController.swift#L70) · [Text einsetzen](Sources/Mark/EditorViewController.swift#L124) · [Reihenfolge](Sources/Mark/DocumentContentController.swift#L56) · [Renderauftrag](Sources/Mark/DocumentContentController.swift#L187) · [Textausgabe](Sources/MarkCore/MarkdownRenderer.swift#L27) · [Bildrichtlinie](Resources/web/preview.html#L8)

**Stand:** Behoben. `show` wechselt erst zu „Nur Editor“ und setzt dann den Text; der Wechsel verwirft geplante und laufende Aufträge. Einfacher Text wird maskiert und mit Abständen und Umbrüchen ausgegeben. Schreibt jemand Markdown in eine Textdatei, erkennt Mark das vor dem Rendern. Geprüft mit einem lokalen Webserver: Der alte Build lud das Bild einer Logdatei in der ausgeblendeten Vorschau, der neue weder ausgeblendet noch eingeblendet. Export und Druck nutzen dieselbe Ausgabe, wurden aber nicht eigens geprüft.

### Mittlere Priorität

#### 15. Die Seitenleiste hält geschlossene Dokumentfenster samt Editor im Speicher

Im AppKit-Test wurden Fenster, Inhaltscontroller und Editor nach dem Schließen mit Tabs oben freigegeben. Mit linker Seitenleiste blieben alle drei erhalten, obwohl der Fenstercontroller freigegeben war. Das Fenster hält seinen Inhaltscontroller, dieser die Seitenleiste und die Seitenleiste über `current` und `windows` wieder das eigene Fenster. Schon ein einzelner Tab genügt. Die Seitenleiste sollte Fenster nur schwach referenzieren oder sie bei Bedarf über die Tab-Gruppe auflösen. Beim Ausblenden und Schließen sollte sie auch gespeicherte Verweise auf andere Tabs freigeben. [Fensterinhalt](Sources/Mark/DocumentWindowController.swift#L27) · [Seitenleiste](Sources/Mark/WindowRootController.swift#L7) · [Fensterreferenzen](Sources/Mark/TabSidebar.swift#L21) · [Aktualisierung](Sources/Mark/TabSidebar.swift#L90)

**Stand:** Behoben. Die Seitenleiste und ihr Kontextmenü verweisen nur noch schwach auf Fenster. Geprüft mit `heap`: Nach dem Schließen blieben im alten Build vier Fenster samt Editor bei zwei offenen Dokumenten, im neuen eines bei einem.

#### 16. Die Markdown-Erkennung kann das Öffnen kleiner Logdateien für Sekunden blockieren

Für eine einzelne Zeile mit 4.000, 8.000 und 16.000 öffnenden eckigen Klammern benötigte `DocumentKind.detect` bei einer `.log`-Datei rund 0,12, 0,46 und 1,85 Sekunden. Der reguläre Ausdruck für Links sucht ab jeder öffnenden Klammer erneut bis zum Zeilenende nach einer schließenden. Die Laufzeit wächst quadratisch, obwohl das Dokument noch weit unter der Stichprobengrenze von 100.000 Zeichen liegt. Eine lineare Suche nach `](` mit anschließender Prüfung der Kandidaten würde diese wiederholten Durchläufe vermeiden. [Erkennung beim Öffnen](Sources/Mark/MarkdownDocument.swift#L26) · [Linkprüfung](Sources/MarkCore/DocumentKind.swift#L54) · [Suchmuster](Sources/MarkCore/DocumentKind.swift#L75)

**Stand:** Behoben. Eine lineare Suche ersetzt den regulären Ausdruck. Ein Zufallsvergleich mit 300.000 Eingaben wich nur bei Zielen ab, die mit einem Emoji beginnen; diese gelten jetzt als Link. Mit Tests für Links und Laufzeit.

#### 17. Unvollständige Shell-Variablen bremsen jeden Tastendruck aus

Eine Zeile aus wiederholten `${` ohne schließende Klammer benötigte in `CodeSyntax.tokens` bei 32.000, 64.000 und 128.000 Zeichen rund 0,14, 0,56 und 2,15 Sekunden. Für jede begonnene Variable durchsucht `variableEnd` den gesamten Zeilenrest erneut. Das Suchbudget für Zeichenketten greift hier nicht. Der Editor analysiert bei jeder Änderung synchron die ganze Datei, auch wenn man in einer anderen Zeile tippt. Die Klammerpaare sollten pro Zeile einmal ermittelt oder alle Suchläufe zusammen begrenzt werden. [Variablenende](Sources/MarkCore/CodeSyntax.swift#L270) · [Aufruf im Tokenizer](Sources/MarkCore/CodeSyntax.swift#L378) · [Bearbeitung im Editor](Sources/Mark/EditorHighlighter.swift#L87)

**Stand:** Behoben. Die Klammerpaare werden je Zeile nur einmal ermittelt. Derselbe Fehler steckte in regulären Ausdrücken (`/[/[/[` in TypeScript); sie zählen jetzt zum Suchbudget. Eine Suche mit rund 1.000 Zeichenmustern in 28 Sprachen fand keine weiteren langsamen Fälle. Mit Tests.

#### 18. Binärdaten hinter den ersten 8 KiB gelangen in den Editor

Bei 8.192 ASCII-Zeichen gefolgt von 10.000 Nullbytes lieferte `looksBinary` im Test `false`. Der gesamte Inhalt lässt sich als UTF-8 dekodieren, sodass auch die nächste Stufe ihn akzeptiert. Damit kann Mark eine Datei mit Textkopf und binärem Anhang zur Bearbeitung und automatischen Sicherung öffnen. Für Dateien ohne Mehrbyte-Kennung sollte Mark die ohnehin vollständig eingelesenen Daten auf Nullbytes prüfen. Bei einer UTF-16-Kennung sollte es zuerst die Kodierung validieren und anschließend den dekodierten Text prüfen. [Öffnen beliebiger Endungen](Sources/Mark/MarkDocumentController.swift#L10) · [Stichprobe](Sources/MarkCore/TextDecoding.swift#L67) · [Einlesen](Sources/Mark/MarkdownDocument.swift#L115)

**Stand:** Behoben. Mark prüft die ganze Datei auf Nullzeichen, bei UTF-16 und UTF-32 den dekodierten Text. Mit Tests; in der App wird die Beispieldatei abgelehnt.

#### 19. Die Quelltextvorschau speichert bis zu 500 vollständige Dokumentstände

Mark rendert eine Quelltextdatei als einen einzigen Codeblock. Der vorhandene Cache in `highlightCode` hält für jede geänderte Fassung den gesamten Text im Schlüssel und das eingefärbte HTML als Wert. Bei offener Vorschau und kurzen Schreibpausen erzeugt jede Aktualisierung einen neuen Eintrag. Bei 500 Fassungen einer 1 MB großen ASCII-Datei enthalten allein die Schlüssel rund 500 Millionen Zeichen. Das HTML kommt hinzu. Für `pre.source` sollte die Vorschau höchstens den letzten Stand behalten oder die Cachegröße in Bytes begrenzen. [Gesamter Quelltext als Block](Sources/MarkCore/MarkdownRenderer.swift#L42) · [Cache der Vorschau](Resources/web/preview.js#L41)

**Stand:** Behoben. Von einer Quelltextdatei bleibt nur die letzte Fassung im Cache, insgesamt ist er auf 4 Millionen Zeichen begrenzt. Geprüft mit dem Code aus `preview.js` in JavaScriptCore: 200 Fassungen zu 100.000 Zeichen belegten vorher 40 Millionen Zeichen, jetzt 0,2 Millionen.

### Niedrige Priorität

#### 20. Windows-Zeilenenden verschieben den Endanker der Quelltextvorschau

Für `a\r\nb\r\n` erzeugte der Renderer `data-sourcepos="1:1-3:1"`, für denselben Text mit LF dagegen `1:1-2:1`. Swift behandelt CRLF als ein gemeinsames Zeichen, sodass `hasSuffix("\n")` den letzten Umbruch übersieht. Die Vorschau verteilt den Bildlauf damit auf eine zusätzliche Zeile. Der Renderer sollte den letzten Umbruch anhand der UTF-16-Einheiten prüfen und LF und CRLF gleich behandeln. [Zeilenzahl](Sources/MarkCore/MarkdownRenderer.swift#L40) · [Endanker](Resources/web/preview.js#L175)

**Stand:** Behoben. Die Zeilenzahl richtet sich nach dem letzten Byte, CRLF wird in der Ausgabe zu LF. Mit Tests für Quelltext und einfachen Text.

#### 21. Das erste Ziel eines Makefiles erhält keine Syntaxfarbe

Bei `all: main.o` in Zeile 1 lieferte der Tokenizer keine Tokens. Nach einer vorangestellten Leerzeile erkannte er `all` als Schlüssel. `makeTarget()` läuft erst nach einem Zeilenumbruch. Die Prüfung sollte auch am Dateianfang erfolgen. Der vorhandene Test beginnt mit einer Variablenzuweisung und deckt diesen Fall daher nicht ab. [Zeilenanfang](Sources/MarkCore/CodeSyntax.swift#L349) · [Makefile-Test](Tests/MarkCoreTests/CodeSyntaxTests.swift#L119)

**Stand:** Behoben. Die Prüfung läuft auch am Dateianfang. Mit Test.
