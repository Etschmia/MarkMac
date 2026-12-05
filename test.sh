#!/bin/bash
# Führt die Tests aus. Mit nur den Command Line Tools findet SwiftPM das Makro-Plugin
# von Swift Testing nicht zuverlässig; der Plugin-Pfad wird daher ausdrücklich übergeben.
set -euo pipefail
cd "$(dirname "$0")"
PLUGINS="$(xcode-select -p)/usr/lib/swift/host/plugins/testing"
ARGS=()
if [[ -d "$PLUGINS" ]]; then
    ARGS=(-Xswiftc -plugin-path -Xswiftc "$PLUGINS")
fi
exec swift test "${ARGS[@]}" "$@"
