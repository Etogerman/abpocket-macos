#!/bin/zsh

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
BUILD_ROOT="$PROJECT_DIR/build"
DIST_DIR="$PROJECT_DIR/dist"

mkdir -p "$BUILD_ROOT" "$DIST_DIR"

DERIVED_DATA="$(mktemp -d "$BUILD_ROOT/ABPocket-public.XXXXXX")"
DMG_STAGE="$(mktemp -d "$BUILD_ROOT/ABPocket-dmg.XXXXXX")"

cleanup() {
  /bin/rm -rf "$DERIVED_DATA" "$DMG_STAGE"
}

trap cleanup EXIT

xcodebuild \
  -project "$PROJECT_DIR/Clipboard.xcodeproj" \
  -scheme Clipboard \
  -configuration Release \
  -destination "platform=macOS,arch=arm64" \
  -derivedDataPath "$DERIVED_DATA" \
  ARCHS=arm64 \
  ONLY_ACTIVE_ARCH=YES \
  CODE_SIGNING_ALLOWED=NO \
  build

APP_PATH="$DERIVED_DATA/Build/Products/Release/ABPocket.app"

if [[ ! -d "$APP_PATH" ]]; then
  print -u2 "Сборка ABPocket.app не найдена: $APP_PATH"
  exit 1
fi

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP_PATH/Contents/Info.plist")"
BUILD_NUMBER="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$APP_PATH/Contents/Info.plist")"
DMG_PATH="$DIST_DIR/ABPocket-$VERSION-macOS-arm64.dmg"

# Бесплатная публичная сборка использует локальную ad-hoc подпись. Она
# обеспечивает целостность пакета, но не заменяет Developer ID и notarization.
/usr/bin/codesign --force --deep --sign - --options runtime "$APP_PATH"
/usr/bin/codesign --verify --deep --strict --verbose=2 "$APP_PATH"

/usr/bin/ditto "$APP_PATH" "$DMG_STAGE/ABPocket.app"
/bin/ln -s /Applications "$DMG_STAGE/Applications"
/bin/cp "$PROJECT_DIR/Distribution/INSTALL_RU.txt" "$DMG_STAGE/УСТАНОВКА.txt"

/usr/bin/hdiutil create \
  -volname "ABPocket $VERSION" \
  -srcfolder "$DMG_STAGE" \
  -format UDZO \
  -ov \
  "$DMG_PATH"

# В некоторых версиях macOS hdiutil оставляет только что созданный образ
# подключённым без точки монтирования. Отключаем именно наш образ перед
# проверкой, иначе verify возвращает «Ресурс временно недоступен».
ATTACHED_DEVICE="$(/usr/bin/hdiutil info | /usr/bin/awk -v image_path="$DMG_PATH" '
  $1 == "image-path" {
    current_path = $0
    sub(/^[^:]*:[[:space:]]*/, "", current_path)
    is_target = (current_path == image_path)
    next
  }
  is_target && $1 ~ /^\/dev\/disk[0-9]+$/ {
    print $1
    exit
  }
')"

if [[ -n "$ATTACHED_DEVICE" ]]; then
  /usr/bin/hdiutil detach "$ATTACHED_DEVICE"
fi

/usr/bin/hdiutil verify "$DMG_PATH"
(
  cd "$DIST_DIR"
  /usr/bin/shasum -a 256 "$(basename "$DMG_PATH")" > "$(basename "$DMG_PATH").sha256"
)

print "Готово: ABPocket $VERSION ($BUILD_NUMBER)"
print "DMG: $DMG_PATH"
print "SHA-256: $DMG_PATH.sha256"
