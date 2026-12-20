#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="PowerPuzzle"
VERSION="1.0.0"
BUILD="1"
SCRATCH="${TMPDIR:-/tmp}/powerpuzzle-build-release"
DIST="$ROOT/dist"
APP="$DIST/$APP_NAME.app"

cd "$ROOT"
echo "==> 构建 x86_64 可执行文件"
swift build -c release --arch x86_64 --scratch-path "$SCRATCH" --product PowerPuzzle
swift build -c release --arch x86_64 --scratch-path "$SCRATCH" --product powerpuzzle-helper
swift build -c release --arch x86_64 --scratch-path "$SCRATCH" --product PowerPuzzleWatchdog

BIN_DIR="$SCRATCH/x86_64-apple-macosx/release"
for binary in PowerPuzzle powerpuzzle-helper PowerPuzzleWatchdog; do
    if [[ ! -x "$BIN_DIR/$binary" ]]; then
        echo "缺少构建产物：$BIN_DIR/$binary" >&2
        exit 1
    fi
done

echo "==> 组装 App bundle"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Helpers" "$APP/Contents/Resources"
cp "$BIN_DIR/PowerPuzzle" "$APP/Contents/MacOS/PowerPuzzle"
cp "$BIN_DIR/powerpuzzle-helper" "$APP/Contents/Helpers/powerpuzzle-helper"
cp "$BIN_DIR/PowerPuzzleWatchdog" "$APP/Contents/Helpers/PowerPuzzleWatchdog"
chmod 0755 "$APP/Contents/MacOS/PowerPuzzle" "$APP/Contents/Helpers/powerpuzzle-helper" "$APP/Contents/Helpers/PowerPuzzleWatchdog"

cp "$ROOT/Resources/install-privilege.sh" "$APP/Contents/Resources/install-privilege.sh"
cp "$ROOT/Resources/uninstall-privilege.sh" "$APP/Contents/Resources/uninstall-privilege.sh"
chmod 0755 "$APP/Contents/Resources/install-privilege.sh" "$APP/Contents/Resources/uninstall-privilege.sh"

if [[ -f "$ROOT/Resources/AppIcon.icns" ]]; then
    cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
fi

cp "$ROOT/Resources/BuilderAvatar.png" "$APP/Contents/Resources/BuilderAvatar.png"
cp "$ROOT/Resources/XLogo.svg" "$APP/Contents/Resources/XLogo.svg"
cp "$ROOT/Resources/GitHubLogo.svg" "$APP/Contents/Resources/GitHubLogo.svg"
cp "$ROOT/Resources/MenuBarIcon.png" "$APP/Contents/Resources/MenuBarIcon.png"
cp "$ROOT/Resources/MenuBarIcon@2x.png" "$APP/Contents/Resources/MenuBarIcon@2x.png"
cp "$ROOT/Resources/MenuBarIcon@3x.png" "$APP/Contents/Resources/MenuBarIcon@3x.png"

sed -e "s/__VERSION__/$VERSION/g" -e "s/__BUILD__/$BUILD/g" \
    "$ROOT/Resources/Info.plist.template" > "$APP/Contents/Info.plist"
printf 'APPL????' > "$APP/Contents/PkgInfo"
/usr/bin/plutil -lint "$APP/Contents/Info.plist" >/dev/null

echo "==> ad-hoc 签名"
xattr -cr "$APP"
/usr/bin/codesign --force --sign - --identifier com.powerpuzzle.helper "$APP/Contents/Helpers/powerpuzzle-helper"
/usr/bin/codesign --force --sign - --identifier com.powerpuzzle.watchdog "$APP/Contents/Helpers/PowerPuzzleWatchdog"
/usr/bin/codesign --force --sign - --identifier com.powerpuzzle.app "$APP"
/usr/bin/codesign --verify --deep --strict --verbose=2 "$APP"

echo "==> 生成压缩包"
rm -f "$DIST/PowerPuzzle-$VERSION-x86_64.zip"
/usr/bin/ditto --norsrc -c -k --keepParent "$APP" "$DIST/PowerPuzzle-$VERSION-x86_64.zip"

echo "完成：$APP"
echo "压缩包：$DIST/PowerPuzzle-$VERSION-x86_64.zip"
