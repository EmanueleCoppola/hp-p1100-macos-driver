#!/bin/sh
# Inspect the installer package and exercise its postinstall and the app's fallback setup.
# Nothing is installed into the real system and no queue is created.
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
VERSION=$(tr -d ' \t\r\n' < "$ROOT/VERSION")
PKG="$ROOT/target/pkg/P1100 Utility Driver.pkg"
APP="$ROOT/target/dmg/P1100 Utility Driver.app"

if [ ! -f "$PKG" ] || [ ! -x "$APP/Contents/MacOS/P1100Utility" ]; then
    "$ROOT/scripts/build-dmg.sh" --skip-build --stage-only >/dev/null
fi

TMP=$(mktemp -d -t p1100-pkg-rehearsal) || exit 2
trap 'rm -rf "$TMP"' EXIT INT TERM

fail() { echo "FAILED: $*" >&2; exit 1; }

pkgutil --expand-full "$PKG" "$TMP/expanded" >/dev/null
COMP=$TMP/expanded/P1100-Driver-component.pkg
[ -f "$COMP/Payload/Applications/P1100 Utility Driver.app/Contents/MacOS/P1100Utility" ] \
    || fail "the package payload is missing the app"
[ -x "$COMP/Payload/Library/Printers/p1100/p1100-filter" ] \
    || fail "the package payload is missing the filter"
[ -f "$COMP/Payload/Library/Printers/p1100/p1100.ppd" ] \
    || fail "the package payload is missing the PPD"
for tone in p1100-400.tones p1100-600.tones; do
    [ "$(wc -c <"$COMP/Payload/Library/Printers/p1100/$tone" 2>/dev/null | tr -d ' ')" = 12288 ] \
        || fail "the package payload is missing the 12288-byte $tone"
done

grep -q 'welcome.html' "$TMP/expanded/Distribution" || fail "the wizard has no welcome page"
grep -q 'readme.html' "$TMP/expanded/Distribution" || fail "the wizard has no read-me page"
grep -q 'LICENSE.rtf' "$TMP/expanded/Distribution" || fail "the wizard has no licence page"
grep -q 'hostArchitectures="arm64"' "$TMP/expanded/Distribution" || fail "the package is not arm64-only"

DEST=$TMP/Library/Printers/p1100
mkdir -p "$DEST"
cp "$ROOT/packaging/p1100.ppd" "$DEST/p1100.ppd"
P1100_DEST=$DEST P1100_APP=$APP P1100_NO_QUEUE=1 P1100_LOG=$TMP/postinstall.log \
    sh "$COMP/Scripts/postinstall"
grep -Fq "*APPrinterUtilityPath: \"$APP\"" "$DEST/p1100.ppd" \
    && fail "postinstall points the PPD at /Applications instead of the Utility link"
grep -Fq "*APPrinterUtilityPath: \"$DEST/P1100 Utility.app\"" "$DEST/p1100.ppd" \
    || fail "postinstall did not point the PPD at the Utility link"
[ -L "$DEST/P1100 Utility.app" ] || fail "postinstall did not create the Utility link"
[ "$(readlink "$DEST/P1100 Utility.app")" = "$APP" ] \
    || fail "the Utility link does not point at the installed app"

APP_DEST=$TMP/fallback
"$APP/Contents/Resources/install-driver.sh" \
    --dest "$APP_DEST" --no-queue --version "$VERSION" --app "$APP" >/dev/null
for file in p1100-filter p1100-usbink p1100.ppd p1100.icns p1100-400.tones p1100-600.tones .p1100-installed; do
    [ -e "$APP_DEST/$file" ] || fail "app fallback is missing $file"
done
[ -L "$APP_DEST/P1100 Utility.app" ] || fail "app fallback is missing the Utility link"
"$APP/Contents/Resources/uninstall-driver.sh" --dest "$APP_DEST" --yes >/dev/null
[ ! -e "$APP_DEST" ] || fail "app fallback uninstall left the destination behind"

echo "installer wizard, payload, postinstall and app fallback all check out."
