#!/usr/bin/env bash
# Builds build/AgyMeter.app. With --install, also copies it to
# ~/Applications (replacing an older copy) and opens it.
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release --product AgyMeter
bin="$(swift build -c release --show-bin-path)/AgyMeter"

app=build/AgyMeter.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
cp "$bin" "$app/Contents/MacOS/AgyMeter"
cp Resources/Info.plist "$app/Contents/Info.plist"
# Ad-hoc signature: enough to run locally and register as a login item.
codesign --force --sign - "$app"
echo "Built $app"

if [[ "${1:-}" == "--install" ]]; then
  dest="$HOME/Applications/AgyMeter.app"
  mkdir -p "$HOME/Applications"
  pkill -x AgyMeter 2>/dev/null || true
  rm -rf "$dest"
  cp -R "$app" "$dest"
  open "$dest"
  echo "Installed and opened $dest"
fi
