#!/bin/bash
# Nimmt das Demo-GIF für das README auf: startet die installierte App mit
# Tools/demo/script.txt, lässt sie Einzelbilder rendern und baut daraus docs/demo.gif.
# Braucht keine Bildschirmaufnahme-Rechte; ein laufendes Mark bleibt unberührt.
#   Tools/record-demo.sh [Ausgabe.gif]
set -euo pipefail
cd "$(dirname "$0")/.."
OUTPUT="${1:-docs/demo.gif}"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

cp Tools/demo/Wochenplan.md "$WORK/"
swiftc -O Tools/make-gif.swift -o .build/make-gif

# Eigene Instanz ohne wiederhergestellte Fenster; sie beendet sich am Ende selbst.
open -g -n -a /Applications/Mark.app \
    --env MARK_DEMO_SCRIPT="$PWD/Tools/demo/script.txt" \
    --env MARK_DEMO_DIR="$WORK/frames" \
    --env MARK_DEMO_FILE="$WORK/Wochenplan.md" \
    "$WORK/Wochenplan.md" --args -ApplePersistenceIgnoreState YES

for _ in {1..120}; do [[ -f "$WORK/frames/done.txt" ]] && break; sleep 1; done
cat "$WORK/frames/done.txt" 2>/dev/null || { echo "Aufnahme nicht fertig geworden" >&2; exit 1; }
mkdir -p "$(dirname "$OUTPUT")"
.build/make-gif "$WORK/frames" "$OUTPUT" 3
