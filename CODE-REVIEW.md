# Code-Review für Mark

Geprüfter Stand: `509248a` vom 5. Dezember 2026. Grundlage waren die in der README beschriebenen Abläufe für Bearbeitung, Vorschau, Import, Export und Installation.

`./test.sh` lief mit **112 bestandenen Tests in 14 Testsuiten** durch. Drei Importfehler habe ich zusätzlich mit den Konvertern und kleinen Beispieldokumenten nachgestellt. Die übrigen Befunde beruhen auf dem Quellcode und beim WebKit-Callback zusätzlich auf dem installierten SDK. Es gab keinen interaktiven Finder-, Browser- oder Installationstest.

## Hohe Priorität

### 1. Exportierte HTML-Dateien können aktiven Inhalt aus dem Markdown ausführen

Die Vorschau erlaubt rohes HTML. Ihre Content Security Policy unterbindet die Ausführung von Inline-Eventhandlern, die Attribute bleiben aber im DOM erhalten. Der Export übernimmt dieses DOM als HTML und entfernt lediglich die Positionsattribute. Beim Öffnen der exportierten Datei im Browser fehlt die Schutzrichtlinie. Damit kann eingebetteter Code aus einem fremden Markdown-Dokument beim Empfänger ausgeführt werden. Der Export sollte aktive Attribute und unsichere URL-Schemata entfernen und eine eigene restriktive Content Security Policy setzen. [Renderer](Sources/MarkCore/MarkdownRenderer.swift#L28) · [Vorschau-Richtlinie](Resources/web/preview.html#L7) · [DOM-Export](Resources/web/preview.js#L316) · [HTML-Ausgabe](Sources/MarkCore/HTMLExporter.swift#L23)

### 2. Der Textile-Import kann bei verschachtelter Inline-Formatierung die App beenden

Der Konverter ersetzt formatierte Teile durch nummerierte Platzhalter. Beim Verarbeiten einer Linkbeschriftung ruft er `inline` rekursiv auf. Dabei entsteht eine neue, leere Platzhalterliste, obwohl die Beschriftung bereits Platzhalter des äußeren Aufrufs enthalten kann. Beim Auflösen greift der Konverter ungeprüft auf die Liste zu. Ein ungültiger Index beendet den Prozess samt anderen offenen Dokumenten. Die Verarbeitung sollte die Zuordnung über verschachtelte Aufrufe hinweg erhalten und ausschließlich selbst erzeugte Platzhalter auflösen. [Platzhalter](Sources/MarkCore/TextileToMarkdown.swift#L328) · [Linkbeschriftung](Sources/MarkCore/TextileToMarkdown.swift#L366) · [Arrayzugriff](Sources/MarkCore/TextileToMarkdown.swift#L394)

### 3. Der Textile-Import verwirft ganze Tabellen mit Deklarationszeile

Eine Tabelle mit `table(umsatz).`, unmittelbar gefolgt von Kopf- und Datenzeilen, verschwand im Konvertertest vollständig. Von einem Dokument mit anschließendem Absatz blieb nur dieser Absatz übrig. `block` liest bereits alle Zeilen bis zur Leerzeile ein, bevor der Zweig für `table` ein leeres Ergebnis zurückgibt. Die Deklaration sollte nur ihre eigene Zeile verbrauchen und die Tabellenzeilen an den Tabellenparser übergeben. [Einlesen des Blocks](Sources/MarkCore/TextileToMarkdown.swift#L132) · [Tabellenzweig](Sources/MarkCore/TextileToMarkdown.swift#L151)

## Mittlere Priorität

### 4. Beide Importe schneiden Unicode-Text am Ende von Tabellenzellen ab

Aus einer Zelle mit `📍Berlin` wurde im HTML- und im Textile-Konverter jeweils `📍Berli`. Beide berechnen die Spaltenbreite mit Swifts `String.count` und übergeben sie als Ziellänge an Foundations `padding(toLength:…)`. Das Emoji belegt dort zwei UTF-16-Codeeinheiten. Zur Ausrichtung sollten die Konverter ausschließlich fehlende Leerzeichen anhängen. Der vorhandene Zelltext muss vollständig erhalten bleiben. [HTML-Tabelle](Sources/MarkCore/HTMLToMarkdown.swift#L281) · [Textile-Tabelle](Sources/MarkCore/TextileToMarkdown.swift#L307)

### 5. Beide Importe verändern Leerzeilen innerhalb von Codeblöcken

Beim Import von HTML-`pre` und einem erweiterten Textile-Codeblock (`bc..`) wurden zwei Leerzeilen zwischen `A` und `B` auf eine reduziert. Beide Konverter vereinheitlichen Zeilenumbrüche im bereits fertig zusammengesetzten Markdown. Bei einem mehrzeiligen Stringliteral kann sich dadurch sogar dessen Wert ändern. Die Konverter sollten nur die Abstände zwischen Blöcken vereinheitlichen. [HTML-Konverter](Sources/MarkCore/HTMLToMarkdown.swift#L16) · [Textile-Konverter](Sources/MarkCore/TextileToMarkdown.swift#L31)

### 6. Importierten Entwürfen fehlt das Quellverzeichnis für relative Bilder und Links

Liegen `artikel.html` und `bild.png` im selben Ordner, übernimmt der Import den relativen Bildpfad. Der neue Entwurf erhält jedoch nur Text und Namen. Bis zum ersten Speichern verwendet die Vorschau deshalb das Ressourcenverzeichnis der App als Basis. Das Bild fehlt, und relative Verweise auf Nachbardokumente haben ebenfalls das falsche Ziel. Der Entwurf braucht für die Auflösung relativer Pfade ein vom Speicherziel unabhängiges Quellverzeichnis. [Entwurfserzeugung](Sources/Mark/MarkDocumentController.swift#L26) · [Basis-URL](Sources/Mark/MarkSchemeHandler.swift#L67)

### 7. HTML-Export in einen anderen Ordner bricht relative Verweise

Zeigt `notizen/plan.md` ein benachbartes `bild.png`, funktioniert das Bild in der Vorschau. Beim Export nach `berichte/plan.html` bleibt im HTML das relative `src="bild.png"` stehen. Der Browser sucht das Bild nun unter `berichte/`. Dasselbe gilt für relative Dateilinks. Der Export kennt Quell- und Ziel-URL und sollte lokale Verweise für den Zielordner neu berechnen oder Bildressourcen einbetten. [Exportpfad](Sources/Mark/MarkdownDocument.swift#L94) · [Serialisierung](Resources/web/preview.js#L316)

### 8. Nach dem Ende des WebKit-Inhaltsprozesses greift die Wiederherstellung nicht

Der im SDK deklarierte Callback lautet `webViewWebContentProcessDidTerminate(_:)` und hat einen Parameter. Die Methode im Vorschaucontroller hat zwei Parameter und damit einen anderen Selektor. WebKit ruft den vorgesehenen Neuladevorgang beim Prozessende folglich nicht auf. Die Vorschau kann im offenen Fenster leer bleiben. Die Methode sollte die Signatur des Delegate-Protokolls übernehmen und nach dem Neuladen den letzten Inhalt wieder anzeigen. [Vorschaucontroller](Sources/Mark/PreviewViewController.swift#L214)

### 9. Die Vorschau erlaubt zusätzliche Netzwerkzugriffe durch Audio und Video

Laut README sind externe Bilder die einzige Ausnahme vom Offline-Betrieb. Die Vorschau erlaubt jedoch ausdrücklich auch HTTP und HTTPS für `media-src`. Eingebettetes Audio oder Video kann daher eine Verbindung zum Medienserver aufbauen, etwa zum Laden von Metadaten. Für das dokumentierte Verhalten sollte die Richtlinie Medien auf lokale Quellen begrenzen. [Offline-Zusage](README.md) · [Medienrichtlinie](Resources/web/preview.html#L8)

### 10. Das Update ersetzt die installierte App trotz abgebrochenem Beenden

Bricht jemand beim Beenden den Speicherdialog ab oder läuft Mark nach der Wartezeit noch, setzt das Skript die Installation fort. Es ignoriert den Fehler des Quit-Befehls und löscht anschließend das installierte Bündel. Der alte Prozess läuft dann mit ausgetauschten Ressourcen weiter. Schlägt auch das anschließende Kopieren fehl, fehlt die bisherige Installation. Das Skript sollte den Prozessstatus vor dem Austausch prüfen und das neue Bündel vollständig am Ziel bereitstellen, bevor es das alte entfernt. [Installationsschritt](build.sh#L70)
