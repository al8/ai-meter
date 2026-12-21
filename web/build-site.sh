#!/usr/bin/env bash
# Puts the web installer together: the page, ESP Web Tools and the firmware
# already built by `pio run`. Usage: web/build-site.sh <version> <output folder>
set -euo pipefail
version="$1"; out="$2"
root="$(cd "$(dirname "$0")/.." && pwd)"
build="$root/firmware/.pio/build/waveshare-c6-amoled-216"
packages="${PLATFORMIO_CORE_DIR:-$HOME/.platformio}/packages"

# Pinned, and checked: this code writes to people's boards.
tools_version=10.5.2
tools_sha512=i5qsHv1bnrb/9gmKEN7qIaDTMOMy6OctrgFVXStrU2s79erY2Z7IKydveNk0eDhQTarfwyR4eXspOUIF6kYawg==

mkdir -p "$out/esp-web-tools" "$out/firmware"
cp "$root/web/index.html" "$out/"

tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
curl -fsSL "https://registry.npmjs.org/esp-web-tools/-/esp-web-tools-$tools_version.tgz" -o "$tmp/tools.tgz"
[[ "$(openssl dgst -sha512 -binary "$tmp/tools.tgz" | openssl base64 -A)" == "$tools_sha512" ]] ||
  { echo "ESP Web Tools isn't the expected download" >&2; exit 1; }
tar xzf "$tmp/tools.tgz" -C "$tmp"
cp "$tmp"/package/dist/web/*.js "$tmp/package/LICENSE" "$out/esp-web-tools/"

cp "$build/bootloader.bin" "$build/partitions.bin" "$build/firmware.bin" "$out/firmware/"
cp "$packages/framework-arduinoespressif32/tools/partitions/boot_app0.bin" "$out/firmware/"

# Four parts, not firmware.factory.bin: that one also covers the settings
# area between them (0x9000), so an update would lose the pairing.
# new_install_prompt_erase: without it, every install erases the whole board.
cat > "$out/manifest.json" <<JSON
{
  "name": "AiMeter",
  "version": "$version",
  "new_install_prompt_erase": true,
  "new_install_improv_wait_time": 0,
  "builds": [{
    "chipFamily": "ESP32-C6",
    "parts": [
      { "path": "firmware/bootloader.bin", "offset": 0 },
      { "path": "firmware/partitions.bin", "offset": 32768 },
      { "path": "firmware/boot_app0.bin", "offset": 57344 },
      { "path": "firmware/firmware.bin", "offset": 65536 }
    ]
  }]
}
JSON
echo "Built $out"
