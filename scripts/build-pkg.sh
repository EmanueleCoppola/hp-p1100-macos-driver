#!/bin/sh
# Build the installer package used inside the DMG.
#
# The package is a distribution product with the standard macOS Installer wizard:
# Introduction, Read Me, Licence, Destination, Install, Summary.
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
VERSION=$(tr -d ' \t\r\n' < "$ROOT/VERSION")
APP="$ROOT/target/dmg/P1100 Utility Driver.app"
FILTER=$ROOT/target/release/p1100-filter
USBINK=$ROOT/target/release/p1100-usbink
TONES=$ROOT/target/release/p1100
ICON=$ROOT/assets/p1100.icns
PPD=$ROOT/packaging/p1100.ppd
APP_ICON=$ROOT/assets/p1100-app.icns

die() { echo "error: $*" >&2; exit 1; }

for f in "$APP/Contents/MacOS/P1100Utility" "$FILTER" "$USBINK" "$TONES" "$ICON" "$PPD" "$APP_ICON"; do
    [ -e "$f" ] || die "missing build artifact: $f"
done

WORK=$ROOT/target/pkg
ROOTFS=$WORK/root
SCRIPTS=$WORK/scripts
RESOURCES=$WORK/resources
COMPONENT=$WORK/P1100-Driver-component.pkg
PKG="$WORK/P1100 Utility Driver.pkg"

rm -rf "$WORK"
mkdir -p "$ROOTFS/Applications" "$ROOTFS/Library/Printers/p1100" "$SCRIPTS" "$RESOURCES"

/usr/bin/ditto "$APP" "$ROOTFS/Applications/P1100 Utility Driver.app"
/usr/bin/install -m 0755 "$FILTER" "$ROOTFS/Library/Printers/p1100/p1100-filter"
/usr/bin/install -m 0755 "$USBINK" "$ROOTFS/Library/Printers/p1100/p1100-usbink"
/usr/bin/install -m 0644 "$ICON" "$ROOTFS/Library/Printers/p1100/p1100.icns"
/usr/bin/install -m 0644 "$PPD" "$ROOTFS/Library/Printers/p1100/p1100.ppd"
# The two screening tables are generated from the filter's own code, so the packaged
# install carries them beside the filter and never needs HP's driver to find its tables.
"$TONES" tones "$ROOTFS/Library/Printers/p1100" >/dev/null
chmod 0644 "$ROOTFS/Library/Printers/p1100/p1100-400.tones" \
           "$ROOTFS/Library/Printers/p1100/p1100-600.tones"

sed "s/__VERSION__/$VERSION/g" "$ROOT/packaging/pkg-scripts/postinstall" > "$SCRIPTS/postinstall"
chmod 0755 "$SCRIPTS/postinstall"

cp "$ROOT/packaging/pkg-resources/welcome.html" "$RESOURCES/welcome.html"
cp "$ROOT/packaging/pkg-resources/readme.html" "$RESOURCES/readme.html"
cp "$ROOT/packaging/pkg-resources/conclusion.html" "$RESOURCES/conclusion.html"
cp "$ROOT/packaging/pkg-resources/LICENSE.txt" "$RESOURCES/LICENSE.txt"
# Reflow the licence's hard-wrapped source lines into paragraphs; the Installer wraps the
# RTF itself, and keeping the source's 80-column breaks makes the page look broken.
awk 'BEGIN { RS = ""; ORS = "\n\n" } { gsub(/\n[ \t]*/, " "); print }' \
    "$ROOT/packaging/pkg-resources/LICENSE.txt" > "$WORK/LICENSE.reflowed.txt"
/usr/bin/textutil -convert rtf -font Helvetica -fontsize 12 \
    -output "$RESOURCES/LICENSE.rtf" "$WORK/LICENSE.reflowed.txt"
cp "$APP_ICON" "$RESOURCES/installer.icns"

sed "s/__VERSION__/$VERSION/g" "$ROOT/packaging/distribution.xml" > "$WORK/distribution.xml"

echo "==> building the component package"
pkgbuild --root "$ROOTFS" \
    --identifier org.p1100drivers.driver \
    --version "$VERSION" \
    --install-location / \
    --scripts "$SCRIPTS" \
    --ownership recommended \
    "$COMPONENT"

echo "==> building the installer wizard"
productbuild --distribution "$WORK/distribution.xml" \
    --resources "$RESOURCES" \
    --package-path "$WORK" \
    "$PKG"

echo "built: $PKG"
