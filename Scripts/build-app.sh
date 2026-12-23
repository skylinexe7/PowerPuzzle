#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="PowerPuzzle"
VERSION="1.1.4"
BUILD="7"
SCRATCH="${TMPDIR:-/tmp}/powerpuzzle-build-release"
DIST="$ROOT/dist"
APP="$DIST/$APP_NAME.app"
X86_SCRATCH="$SCRATCH/x86_64"
ARM_SCRATCH="$SCRATCH/arm64"
BIN_DIR_X86="$X86_SCRATCH/x86_64-apple-macosx/release"
BIN_DIR_ARM="$ARM_SCRATCH/arm64-apple-macosx/release"

cd "$ROOT"
echo "==> 构建 x86_64 可执行文件"
swift build -c release --arch x86_64 --disable-sandbox --scratch-path "$X86_SCRATCH" --product PowerPuzzle
swift build -c release --arch x86_64 --disable-sandbox --scratch-path "$X86_SCRATCH" --product powerpuzzle-helper
swift build -c release --arch x86_64 --disable-sandbox --scratch-path "$X86_SCRATCH" --product PowerPuzzleWatchdog

echo "==> 构建 arm64 可执行文件"
swift build -c release --arch arm64 --disable-sandbox --scratch-path "$ARM_SCRATCH" --product PowerPuzzle
swift build -c release --arch arm64 --disable-sandbox --scratch-path "$ARM_SCRATCH" --product powerpuzzle-helper
swift build -c release --arch arm64 --disable-sandbox --scratch-path "$ARM_SCRATCH" --product PowerPuzzleWatchdog

for binary in PowerPuzzle powerpuzzle-helper PowerPuzzleWatchdog; do
    if [[ ! -x "$BIN_DIR_X86/$binary" ]]; then
        echo "缺少 x86_64 构建产物：$BIN_DIR_X86/$binary" >&2
        exit 1
    fi
    if [[ ! -x "$BIN_DIR_ARM/$binary" ]]; then
        echo "缺少 arm64 构建产物：$BIN_DIR_ARM/$binary" >&2
        exit 1
    fi
done

echo "==> 组装通用 App bundle"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Helpers" "$APP/Contents/Resources"
lipo -create "$BIN_DIR_X86/PowerPuzzle" "$BIN_DIR_ARM/PowerPuzzle" -output "$APP/Contents/MacOS/PowerPuzzle"
lipo -create "$BIN_DIR_X86/powerpuzzle-helper" "$BIN_DIR_ARM/powerpuzzle-helper" -output "$APP/Contents/Helpers/powerpuzzle-helper"
lipo -create "$BIN_DIR_X86/PowerPuzzleWatchdog" "$BIN_DIR_ARM/PowerPuzzleWatchdog" -output "$APP/Contents/Helpers/PowerPuzzleWatchdog"
chmod 0755 "$APP/Contents/MacOS/PowerPuzzle" "$APP/Contents/Helpers/powerpuzzle-helper" "$APP/Contents/Helpers/PowerPuzzleWatchdog"

echo "==> 校验通用二进制"
for binary in "$APP/Contents/MacOS/PowerPuzzle" "$APP/Contents/Helpers/powerpuzzle-helper" "$APP/Contents/Helpers/PowerPuzzleWatchdog"; do
    lipo -info "$binary"
done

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
rm -f "$DIST/PowerPuzzle-$VERSION-universal.zip"
/usr/bin/ditto --norsrc -c -k --keepParent "$APP" "$DIST/PowerPuzzle-$VERSION-universal.zip"

echo "完成：$APP"
echo "压缩包：$DIST/PowerPuzzle-$VERSION-universal.zip"
