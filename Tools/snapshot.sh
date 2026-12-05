#!/bin/bash
# Startet die installierte App frisch mit den angegebenen Dateien und lässt sie
# Fensterbilder und einen Bericht nach $OUT schreiben (Standard: .build/snapshot).
#   Tools/snapshot.sh [Datei …]
set -euo pipefail
cd "$(dirname "$0")/.."
OUT="${OUT:-$PWD/.build/snapshot}"
DELAY="${DELAY:-2.5}"
rm -rf "$OUT"; mkdir -p "$OUT"
osascript -e 'tell application id "de.brendler.mark" to quit' >/dev/null 2>&1 || true
for _ in {1..50}; do pgrep -x Mark >/dev/null || break; sleep 0.1; done
open -n -a /Applications/Mark.app --env MARK_SNAPSHOT_DIR="$OUT" --env MARK_SNAPSHOT_DELAY="$DELAY" "$@"
for _ in {1..100}; do [[ -f "$OUT/report.txt" ]] && break; sleep 0.1; done
sleep 0.3
cat "$OUT/report.txt" 2>/dev/null || { echo "Kein Bericht erzeugt" >&2; exit 1; }
ls "$OUT"
