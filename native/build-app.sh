#!/bin/sh
set -eu

ROOT="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
BUILD_DIR="$ROOT/target/native-build"
APP="$ROOT/target/P1100 Utility.app"
STAGE="$ROOT/target/.P1100 Utility.app.tmp"
VERSION=$(tr -d ' \t\r\n' < "$ROOT/VERSION")
BUILD_NUMBER=${P1100_BUILD_NUMBER:-$(git -C "$ROOT" rev-list --count HEAD 2>/dev/null || echo 1)}

# SwiftPM otherwise writes its module cache under $HOME, which is not writable in every
# build sandbox. Keeping it in target/ makes the script work the same way there.
MODULE_CACHE=${CLANG_MODULE_CACHE_PATH:-$ROOT/target/swift-module-cache}
mkdir -p "$MODULE_CACHE"
CLANG_MODULE_CACHE_PATH=$MODULE_CACHE
SWIFTPM_MODULECACHE_OVERRIDE=$MODULE_CACHE
export CLANG_MODULE_CACHE_PATH SWIFTPM_MODULECACHE_OVERRIDE

ARCH_FLAG=
if [ -n "${P1100_ARCH:-}" ]; then
  ARCH_FLAG="--arch $P1100_ARCH"
fi

# The settings builder's assertions live in backend/main.swift, which is top-level code and
# therefore outside the SwiftPM library target. Compile and run them here so the PJL bytes for
# settings, information pages and inquiries are checked on every host build.
if [ -z "${P1100_ARCH:-}" ]; then
  mkdir -p "$ROOT/target/backend-check"
  "${SWIFTC:-swiftc}" -module-name P1100SettingsBackend \
    -o "$ROOT/target/backend-check/settings-backend-check" \
    "$ROOT/native/backend/SettingsBackend.swift" "$ROOT/native/backend/main.swift"
  "$ROOT/target/backend-check/settings-backend-check"
fi

swift build \
  --disable-sandbox \
  -debug-info-format none \
  $ARCH_FLAG \
  --package-path "$ROOT/native" \
  --configuration release \
  --build-path "$BUILD_DIR"

sh "$ROOT/native/inquiry/build.sh"

rm -rf "$STAGE"
mkdir -p "$STAGE/Contents/MacOS" "$STAGE/Contents/Resources"
cp "$BUILD_DIR/release/P1100Utility" "$STAGE/Contents/MacOS/P1100Utility"
cp "$ROOT/target/inquiry/p1100-inquire" "$STAGE/Contents/MacOS/p1100-inquire"
cat > "$STAGE/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key><string>en</string>
    <key>CFBundleExecutable</key><string>P1100Utility</string>
    <key>CFBundleIdentifier</key><string>org.p1100drivers.utility</string>
    <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
    <key>CFBundleName</key><string>P1100 Utility Driver</string>
    <key>CFBundleDisplayName</key><string>P1100 Utility Driver</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>__VERSION__</string>
    <key>CFBundleVersion</key><string>__BUILD__</string>
    <key>LSMinimumSystemVersion</key><string>13.0</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSPrincipalClass</key><string>NSApplication</string>
</dict>
</plist>
PLIST
sed -i '' -e "s/__VERSION__/$VERSION/" -e "s/__BUILD__/$BUILD_NUMBER/" "$STAGE/Contents/Info.plist"
chmod +x "$STAGE/Contents/MacOS/P1100Utility"
chmod +x "$STAGE/Contents/MacOS/p1100-inquire"
mkdir -p "$STAGE/Contents/Resources"
if [ -f "$ROOT/assets/p1100-app.icns" ]; then
    cp "$ROOT/assets/p1100-app.icns" "$STAGE/Contents/Resources/AppIcon.icns"
fi
rm -rf "$APP"
mv "$STAGE" "$APP"
printf 'Built %s\n' "$APP"
