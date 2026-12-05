#!/bin/bash
# Startet die installierte App frisch mit den angegebenen Dateien und lässt sie
# Fensterbilder und einen Bericht nach $OUT schreiben (Standard: .build/snapshot).
#   Tools/snapshot.sh [Datei …]
#   Tools/snapshot.sh --quit     nur alle Instanzen beenden
set -euo pipefail
cd "$(dirname "$0")/.."
OUT="${OUT:-$PWD/.build/snapshot}"
DELAY="${DELAY:-2.5}"
# Alle laufenden Instanzen hart beenden. Kein AppleScript-„quit": Im Hintergrund
# bestätigt macOS den Dialog „Dokument behalten?" selbst und sichert Testentwürfe als
# Datei in den zuletzt benutzten Ordner.
while pgrep -x Mark >/dev/null; do
    pkill -x Mark 2>/dev/null || true
    for _ in {1..20}; do pgrep -x Mark >/dev/null || break; sleep 0.1; done
    pkill -9 -x Mark 2>/dev/null || true
    sleep 0.2
done
[[ "${1:-}" == "--quit" ]] && exit 0
rm -rf "$OUT"; mkdir -p "$OUT"
open -g -n -a /Applications/Mark.app --env MARK_SNAPSHOT_DIR="$OUT" --env MARK_SNAPSHOT_DELAY="$DELAY" "$@"
for _ in {1..100}; do [[ -f "$OUT/report.txt" ]] && break; sleep 0.1; done
sleep 0.3
cat "$OUT/report.txt" 2>/dev/null || { echo "Kein Bericht erzeugt" >&2; exit 1; }
ls "$OUT"
