# Markdown-Kurzreferenz

Diese Übersicht ist ein normales, ungesichertes Dokument: Probier alles direkt hier aus.
Links steht der Markdown-Text, rechts die Vorschau (⌘2).

## Text auszeichnen

| Schreibweise          | Ergebnis              | Kurzbefehl |
| --------------------- | --------------------- | ---------- |
| `**fett**`            | **fett**              | ⌘B         |
| `*kursiv*`            | *kursiv*              | ⌘I         |
| `~~durchgestrichen~~` | ~~durchgestrichen~~   | ⇧⌘X        |
| `` `Code` ``          | `Code`                | ⌥⌘C        |
| `[Link](https://…)`   | [Link](https://example.org) | ⌘K   |

## Überschriften

```markdown
# Ebene 1
## Ebene 2
### Ebene 3
```

Mit ⌥⌘1 bis ⌥⌘6 wird die aktuelle Zeile zur Überschrift, ⌥⌘0 macht wieder normalen Text daraus.

## Listen

- Aufzählung mit `-`
  - eingerückt mit zwei Leerzeichen
1. Nummeriert mit `1.`
2. Die Zahlen zählt Markdown selbst

- [x] Erledigte Aufgabe: `- [x]`
- [ ] Offene Aufgabe: `- [ ]`

## Zitate und Code

> Ein Zitat beginnt mit `>`.

```swift
// Codeblock mit drei Backticks und Sprachangabe
let gruss = "Hallo, Mark!"
```

## Tabellen

| Links | Mitte | Rechts |
| :---- | :---: | -----: |
| a     |   b   |      c |

Doppelpunkte in der Trennzeile legen die Ausrichtung fest.

## Bilder, Linien, Fußnoten

`![Beschreibung](bild.png)` bindet ein Bild ein – relativ zum Ort des Dokuments.

Drei Striche `---` ergeben eine Trennlinie:

---

Fußnoten setzt man so[^1].

[^1]: Und der Text der Fußnote steht irgendwo im Dokument.

## Diagramme

```mermaid
flowchart LR
    A[Markdown] --> B(Vorschau)
    B --> C{Export}
    C --> D[HTML]
    C --> E[Drucken / PDF]
```

## Ansicht und Zoom

| Befehl                      | Kurzbefehl |
| --------------------------- | ---------- |
| Nur Editor / Geteilt / Nur Vorschau | ⌘1 / ⌘2 / ⌘3 |
| Vergrößern / Verkleinern    | ⌘+ / ⌘−    |
| Originalgröße               | ⌘0         |
| Statusleiste aus/ein        | ⌘/         |
| Als HTML exportieren        | ⇧⌘E        |
| HTML oder Textile importieren | ⇧⌘I      |

Der Zoom gilt für den Bereich, in dem du gerade arbeitest – Editor und Vorschau haben
jeweils ihre eigene Größe. Ohne Trackpad hilft der Regler in der Statusleiste unter
jedem Bereich; ein Klick auf die Prozentzahl zeigt die Zoomstufen. Auf dem Trackpad
zoomst du mit zwei Fingern.
