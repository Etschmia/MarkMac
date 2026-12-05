#!/bin/bash
# Baut Mark.app, signiert ad hoc, installiert nach /Applications und registriert die App
# bei Launch Services.
#
#   ./build.sh               bauen und installieren
#   ./build.sh --no-install  nur bauen (Ergebnis: .build/Mark.app)
#   ./build.sh --open        bauen, installieren und starten
set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="Mark"
BUNDLE_ID="de.brendler.mark"
INSTALL_DIR="/Applications"
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"

INSTALL=1
OPEN=0
for arg in "$@"; do
    case "$arg" in
        --no-install) INSTALL=0 ;;
        --open) OPEN=1 ;;
        -h|--help) sed -n '2,8p' "$0"; exit 0 ;;
        *) echo "Unbekannte Option: $arg" >&2; exit 2 ;;
    esac
done

step() { printf '\n\033[1m==> %s\033[0m\n' "$*"; }

# ---------------------------------------------------------------------------
step "Release-Build"
swift build -c release --product "$APP_NAME"
BIN_DIR="$(swift build -c release --show-bin-path)"

# ---------------------------------------------------------------------------
step "App-Bündel zusammensetzen"
APP=".build/$APP_NAME.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/de.lproj"

cp "$BIN_DIR/$APP_NAME" "$APP/Contents/MacOS/$APP_NAME"

VERSION="$(tr -d '[:space:]' < VERSION)"
BUILD_NUMBER="$(git rev-list --count HEAD 2>/dev/null || echo 1)"
sed -e "s/__VERSION__/$VERSION/" -e "s/__BUILD__/$BUILD_NUMBER/" Resources/Info.plist > "$APP/Contents/Info.plist"
plutil -lint -s "$APP/Contents/Info.plist"
printf 'APPL????' > "$APP/Contents/PkgInfo"

if [[ ! -f Resources/AppIcon.icns ]]; then
    swift Tools/make-icon.swift Resources/AppIcon.iconset
    iconutil -c icns Resources/AppIcon.iconset -o Resources/AppIcon.icns
fi
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

cp -R Resources/web "$APP/Contents/Resources/web"
cp Resources/Kurzreferenz.md "$APP/Contents/Resources/Kurzreferenz.md"
Tools/fetch-vendor.sh "$APP/Contents/Resources/web/vendor"

# ---------------------------------------------------------------------------
step "Ad-hoc-Signatur"
codesign --force --sign - --timestamp=none "$APP"
codesign --verify --strict "$APP"

if [[ $INSTALL -eq 0 ]]; then
    step "Fertig: $APP"
    exit 0
fi

# ---------------------------------------------------------------------------
step "Installation nach $INSTALL_DIR"
# Mark nicht selbst beenden: Ein Beenden per AppleScript lässt macOS bei ungesicherten
# Entwürfen den Dialog „Dokument behalten?" im Hintergrund nach wenigen Sekunden
# selbst mit „Sichern" bestätigen – die Entwürfe landeten still als Datei irgendwo.
# Außerdem darf ein laufendes Mark nicht seine Ressourcen unter sich ausgetauscht bekommen.
if pgrep -x "$APP_NAME" >/dev/null; then
    echo "$APP_NAME läuft noch. Bitte mit ⌘Q beenden (dabei ungesicherte Dokumente sichern oder" >&2
    echo "verwerfen) und ./build.sh erneut ausführen. Die Installation wurde nicht geändert;" >&2
    echo "das neue Bündel liegt in $APP." >&2
    exit 1
fi

# Erst vollständig neben dem Ziel bereitstellen, dann austauschen: Schlägt das Kopieren
# fehl, bleibt die bisherige Installation unberührt.
TARGET="$INSTALL_DIR/$APP_NAME.app"
STAGED="$INSTALL_DIR/.$APP_NAME.app.neu.$$"
BACKUP="$INSTALL_DIR/.$APP_NAME.app.alt.$$"
rm -rf "$STAGED" "$BACKUP"
if ! ditto "$APP" "$STAGED"; then
    rm -rf "$STAGED"
    echo "Fehler: Kopieren nach $INSTALL_DIR fehlgeschlagen. Installation nicht geändert." >&2
    exit 1
fi
if ! codesign --verify --strict "$STAGED"; then
    rm -rf "$STAGED"
    echo "Fehler: Signatur der Kopie ungültig. Installation nicht geändert." >&2
    exit 1
fi
if [[ -e "$TARGET" ]]; then
    mv "$TARGET" "$BACKUP"
fi
if ! mv "$STAGED" "$TARGET"; then
    [[ -e "$BACKUP" ]] && mv "$BACKUP" "$TARGET"
    rm -rf "$STAGED"
    echo "Fehler: Austausch fehlgeschlagen, bisherige Installation wiederhergestellt." >&2
    exit 1
fi
rm -rf "$BACKUP"

step "Bei Launch Services registrieren"
"$LSREGISTER" -f -R -trusted "$TARGET"

step "Fertig: $TARGET (Version $VERSION, Build $BUILD_NUMBER)"

if [[ $OPEN -eq 1 ]]; then
    open "$TARGET"
fi
