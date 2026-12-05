#!/bin/bash
# Lädt die JavaScript-Bibliotheken der Vorschau in festen Versionen und prüft sie per SHA-256.
# Sie werden nicht eingecheckt, sondern in .build/vendor zwischengespeichert.
# Quelle: jsDelivr liefert die Dateien der npm-Pakete unverändert aus (byte-gleich mit den
# Tarballs auf registry.npmjs.org); so muss nicht das 28-MB-Mermaid-Paket geladen werden.
#
#   Tools/fetch-vendor.sh <Zielverzeichnis>
set -euo pipefail
cd "$(dirname "$0")/.."
DEST="${1:?Zielverzeichnis fehlt}"
CACHE=".build/vendor"
mkdir -p "$CACHE" "$DEST"

# Dateiname im Bündel | URL | SHA-256
MANIFEST=(
    "highlight.min.js|https://cdn.jsdelivr.net/npm/@highlightjs/cdn-assets@11.12.0/highlight.min.js|8ab71eb09c51f501e5e25157d9cff100e46cc29bcbfc744d0b746d451fca7f53"
    "LICENSE-highlight.js.txt|https://cdn.jsdelivr.net/npm/@highlightjs/cdn-assets@11.12.0/LICENSE|6c081431591d9df696c82dc598fe1423765b8a299b200ed00b281afd0f64c490"
    "mermaid.min.js|https://cdn.jsdelivr.net/npm/mermaid@12.4.1/dist/mermaid.min.js|9b5293fd4b93ee841010d1089147c585d2a29a7f9605070d2a0d8d3c32f90820"
    "LICENSE-mermaid.txt|https://cdn.jsdelivr.net/npm/mermaid@12.4.1/LICENSE|ec9fb67dcb25eccc416ed56e1aab819222c805a2a4bfe4cb19e7556bf2ffde80"
)

sha() { shasum -a 256 "$1" | cut -c1-64; }

for entry in "${MANIFEST[@]}"; do
    IFS='|' read -r name url expected <<< "$entry"
    cached="$CACHE/$expected-$name"
    if [[ ! -f "$cached" ]]; then
        echo "Lade $name …"
        curl -fsSL --retry 3 -o "$cached.part" "$url"
        actual="$(sha "$cached.part")"
        if [[ "$actual" != "$expected" ]]; then
            rm -f "$cached.part"
            echo "Prüfsumme stimmt nicht für $name (erwartet $expected, erhalten $actual)" >&2
            exit 1
        fi
        mv "$cached.part" "$cached"
    fi
    cp "$cached" "$DEST/$name"
done
