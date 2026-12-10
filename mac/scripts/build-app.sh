#!/usr/bin/env bash
# Builds build/AiMeter.app. With --install, also copies it to
# ~/Applications (replacing an older copy) and opens it.
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release --product AiMeter
bin="$(swift build -c release --show-bin-path)/AiMeter"

app=build/AiMeter.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
cp "$bin" "$app/Contents/MacOS/AiMeter"
cp Resources/Info.plist "$app/Contents/Info.plist"
# Ad-hoc signature: enough to run locally and register as a login item.
codesign --force --sign - "$app"
echo "Built $app"

if [[ "${1:-}" == "--install" ]]; then
  dest="$HOME/Applications/AiMeter.app"
  mkdir -p "$HOME/Applications"
  pkill -x AiMeter 2>/dev/null || true
  rm -rf "$dest"
  cp -R "$app" "$dest"
  open "$dest"
  echo "Installed and opened $dest"
fi
