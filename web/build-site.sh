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

# The UI mockups, each marked with the commit it's from: GitHub shows the
# files as source, and this copy is only as new as the last release.
python3 - "$root" "$out/mockups" <<'PY'
import html, pathlib, re, subprocess, sys
root, out = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
git = lambda *a: subprocess.run(["git", "-C", str(root), *a], capture_output=True, text=True).stdout.strip()
commit, date = git("rev-parse", "HEAD"), git("log", "-1", "--format=%cs")
edited = " (with uncommitted changes)" if git("status", "--porcelain", "docs/mockups") else ""
repo = "https://github.com/al8/ai-meter/blob"
out.mkdir(parents=True, exist_ok=True)
links = []
for page in sorted((root / "docs/mockups").glob("*.html")):
    text = page.read_text()
    path = f"docs/mockups/{page.name}"
    banner = (
        '<div style="all:initial;display:block;box-sizing:border-box;width:100%;padding:8px 14px;'
        'background:#2b2d33;color:#e5e5ea;font:13px/1.5 -apple-system,BlinkMacSystemFont,sans-serif;'
        'text-align:center;border-bottom:1px solid #44464d">'
        f'A copy of <code>{path}</code> from commit {commit[:7]}, {date}{edited}. '
        f'<a style="color:#6cb4ff" href="{repo}/{commit}/{path}">This version on GitHub</a> · '
        f'<a style="color:#6cb4ff" href="{repo}/main/{path}">the latest</a></div>')
    text, n = re.subn(r"(<body[^>]*>)", lambda m: m.group(1) + "\n" + banner, text, count=1)
    assert n == 1, page
    (out / page.name).write_text(text)
    title = re.search(r"<title>(.*?)</title>", text, re.S)
    links.append(f'<li><a href="{page.name}">{page.name}</a>: {title.group(1).strip() if title else ""}</li>')
(out / "index.html").write_text(f"""<!doctype html><html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1"><title>AiMeter UI mockups</title>
<style>:root{{color-scheme:dark;font:16px/1.55 -apple-system,sans-serif;background:#101114;color:#f5f5f7}}
body{{margin:0 auto;padding:40px 20px;max-width:720px}} a{{color:#6cb4ff}} li{{margin:6px 0}}</style></head><body>
<h1>AiMeter UI mockups</h1>
<p>Interactive mockups of the Mac panel and the desk display, from commit
<a href="https://github.com/al8/ai-meter/tree/{commit}/docs/mockups">{commit[:7]}</a>, {date}{edited}.
The <a href="https://github.com/al8/ai-meter/tree/main/docs/mockups">repository</a> may have newer ones;
<a href="https://github.com/al8/ai-meter/blob/main/docs/ui-design.md">docs/ui-design.md</a> describes them.</p>
<ul>{"".join(links)}</ul></body></html>""")
PY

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
