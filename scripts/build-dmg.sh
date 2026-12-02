#!/bin/sh
# Build the P1100 Utility disk image locally.
#
# The result is self-contained: P1100 Utility Driver.app carries the filter, the
# command filter, the icon and our PPD. The target Mac does not need Xcode,
# Python, a checkout or HP's driver.
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
VERSION=$(tr -d ' \t\r\n' < "$ROOT/VERSION")
BUILD_NUMBER=${P1100_BUILD_NUMBER:-$(git -C "$ROOT" rev-list --count HEAD 2>/dev/null || echo 1)}
OUT=${P1100_DIST:-$ROOT/dist}
SKIP_BUILD=0
SKIP_PKG=0
STAGE_ONLY=0
NO_LAYOUT=0

usage() {
    cat <<EOF
usage: $0 [--skip-build] [--skip-pkg] [--stage-only] [--no-layout] [--out DIR] [--build-number N]
EOF
}

while [ $# -gt 0 ]; do
    case "$1" in
        --skip-build) SKIP_BUILD=1 ;;
        --skip-pkg) SKIP_PKG=1 ;;
        --stage-only) STAGE_ONLY=1 ;;
        --no-layout) NO_LAYOUT=1 ;;
        --out) OUT=$2; shift ;;
        --build-number) BUILD_NUMBER=$2; shift ;;
        -h|--help) usage; exit 0 ;;
        *) echo "error: unknown option: $1" >&2; usage >&2; exit 2 ;;
    esac
    shift
done

die() { echo "error: $*" >&2; exit 1; }

sh "$ROOT/scripts/version.sh" check >/dev/null || die "version files disagree"
case "$BUILD_NUMBER" in ''|*[!0-9]*) die "build number must be numeric: $BUILD_NUMBER" ;; esac

RUST_BIN=$ROOT/target/release
UTILITY_APP="$ROOT/target/P1100 Utility.app"

if [ "$SKIP_BUILD" = 0 ]; then
    echo "==> building the Rust filters and CLI"
    "$ROOT/scripts/build-native.sh"
    echo "==> building the P1100 Utility"
    P1100_BUILD_NUMBER=$BUILD_NUMBER "$ROOT/native/build-app.sh"
fi

for f in "$RUST_BIN/p1100-filter" "$RUST_BIN/p1100-usbink" "$RUST_BIN/p1100" "$UTILITY_APP/Contents/MacOS/P1100Utility" "$ROOT/assets/p1100.icns" "$ROOT/packaging/p1100.ppd"; do
    [ -e "$f" ] || die "missing build artifact: $f"
done

echo "==> checking the PPD with CUPS"
if [ -x /usr/bin/cupstestppd ]; then
    report=$(/usr/bin/cupstestppd -I filters -I profiles "$ROOT/packaging/p1100.ppd" 2>&1 || true)
    if printf '%s\n' "$report" | grep -q '\*\*FAIL\*\*'; then
        printf '%s\n' "$report" >&2
        die "packaging/p1100.ppd failed cupstestppd"
    fi
fi

echo "==> assembling P1100 Utility Driver $VERSION"
APP="$ROOT/target/dmg/P1100 Utility Driver.app"
rm -rf "$ROOT/target/dmg"
mkdir -p "$ROOT/target/dmg"
/usr/bin/ditto "$UTILITY_APP" "$APP"
RES="$APP/Contents/Resources"
mkdir -p "$RES/payload"
cp "$ROOT/installer/install-driver.sh" "$RES/install-driver.sh"
cp "$ROOT/installer/uninstall-driver.sh" "$RES/uninstall-driver.sh"
chmod 0755 "$RES/install-driver.sh" "$RES/uninstall-driver.sh"
cp "$RUST_BIN/p1100-filter" "$RES/payload/p1100-filter"
cp "$RUST_BIN/p1100-usbink" "$RES/payload/p1100-usbink"
cp "$ROOT/assets/p1100.icns" "$RES/payload/p1100.icns"
cp "$ROOT/packaging/p1100.ppd" "$RES/payload/p1100.ppd"
"$RUST_BIN/p1100" tones "$RES/payload" >/dev/null
printf '%s\n' "$VERSION" > "$RES/payload/VERSION"
chmod 0755 "$RES/payload/p1100-filter" "$RES/payload/p1100-usbink"
chmod 0644 "$RES/payload/p1100-400.tones" "$RES/payload/p1100-600.tones"

if [ "$SKIP_PKG" = 0 ]; then
    "$ROOT/scripts/build-pkg.sh"
else
    [ -f "$ROOT/target/pkg/P1100 Utility Driver.pkg" ] || die "--skip-pkg was given but the package is missing"
fi

if [ "$STAGE_ONLY" = 1 ]; then
    echo "staged app: $APP"
    echo "staged pkg: $ROOT/target/pkg/P1100 Utility Driver.pkg"
    exit 0
fi

echo "==> creating the disk image"
[ -f "$ROOT/packaging/dmg-background.png" ] \
    || die "packaging/dmg-background.png is missing; run scripts/make-dmg-background.py"
STAGE=$ROOT/target/dmg-stage
rm -rf "$STAGE"
mkdir -p "$STAGE"
/usr/bin/ditto "$ROOT/target/pkg/P1100 Utility Driver.pkg" "$STAGE/P1100 Utility Driver.pkg"
cp "$ROOT/packaging/README.md" "$STAGE/README.md"
cp "$ROOT/packaging/LICENSE.txt" "$STAGE/LICENSE.txt"
mkdir -p "$STAGE/.background"
cp "$ROOT/packaging/dmg-background.png" "$STAGE/.background/background.png"

mkdir -p "$OUT"
DMG=$OUT/P1100-Utility-Driver-$VERSION.dmg
rm -f "$DMG" "$DMG.sha256"

if [ "$NO_LAYOUT" = 1 ]; then
    hdiutil create -quiet -volname "P1100 Utility Driver $VERSION" \
        -srcfolder "$STAGE" -ov -format UDZO "$DMG"
else
    LAYOUT_DMG=$ROOT/target/p1100-layout.dmg
    VOLUME="P1100 Utility Driver $VERSION"
    MOUNT_DIR="/Volumes/$VOLUME"
    rm -f "$LAYOUT_DMG"
    hdiutil detach "$MOUNT_DIR" >/dev/null 2>&1 || true
    hdiutil create -quiet -volname "$VOLUME" -srcfolder "$STAGE" \
        -ov -format UDRW -fs HFS+ "$LAYOUT_DMG"
    hdiutil attach -nobrowse -readwrite "$LAYOUT_DMG" >/dev/null
    if [ ! -d "$MOUNT_DIR" ]; then
        hdiutil detach "$MOUNT_DIR" >/dev/null 2>&1 || true
        rm -f "$LAYOUT_DMG"
        die "the disk image did not mount at $MOUNT_DIR"
    fi
    python3 "$ROOT/scripts/dmg-layout.py" "$MOUNT_DIR" "P1100 Utility Driver.pkg" "background.png" \
        || { hdiutil detach "$MOUNT_DIR" >/dev/null 2>&1 || true; rm -f "$LAYOUT_DMG"; die "could not write the DMG layout"; }
    sync
    hdiutil detach "$MOUNT_DIR" >/dev/null
    hdiutil convert "$LAYOUT_DMG" -format UDZO -imagekey zlib-level=9 -o "$DMG" >/dev/null
    rm -f "$LAYOUT_DMG"
fi
shasum -a 256 "$DMG" > "$DMG.sha256"

echo
echo "built: $DMG"
echo "sha256: $(cut -d' ' -f1 "$DMG.sha256")"
