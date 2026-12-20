#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SOURCE="${1:-$ROOT/Resources/AppIcon-1024.png}"
TMP_DIR="${TMPDIR:-/tmp}/powerpuzzle-icon"
ICONSET="$TMP_DIR/AppIcon.iconset"

[[ -s "$SOURCE" ]] || { echo "缺少图标源文件：$SOURCE" >&2; exit 1; }
rm -rf "$TMP_DIR"
mkdir -p "$ICONSET"

make_icon() {
    local size="$1" name="$2"
    /usr/bin/sips -z "$size" "$size" "$SOURCE" --out "$ICONSET/$name" >/dev/null
}
make_icon 16  icon_16x16.png
make_icon 32  icon_16x16@2x.png
make_icon 32  icon_32x32.png
make_icon 64  icon_32x32@2x.png
make_icon 128 icon_128x128.png
make_icon 256 icon_128x128@2x.png
make_icon 256 icon_256x256.png
make_icon 512 icon_256x256@2x.png
make_icon 512 icon_512x512.png
make_icon 1024 icon_512x512@2x.png

/usr/bin/iconutil -c icns "$ICONSET" -o "$ROOT/Resources/AppIcon.icns"
echo "AppIcon.icns 已生成（源：${SOURCE}）"
