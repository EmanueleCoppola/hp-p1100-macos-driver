#!/bin/sh
# Remove the queue and files installed by install-driver.sh. Nothing Apple or
# HP installed is touched.

set -eu

PATH=/usr/bin:/bin:/usr/sbin:/sbin
export PATH

DEST=/Library/Printers/p1100
QUEUE=HP-LaserJet-Professional-P1100
MARKER=.p1100-installed

while [ $# -gt 0 ]; do
    case "$1" in
        --dest) DEST=$2; shift ;;
        --yes) ;;
        -h|--help) echo "usage: $0 [--dest DIR] [--yes]"; exit 0 ;;
        *) echo "error: unknown option: $1" >&2; exit 2 ;;
    esac
    shift
done

die() { echo "error: $*" >&2; exit 1; }

case "$DEST" in
    */hp|*/hp/*|/Library/Printers/PPDs*|/usr/libexec/cups*|/etc/cups*|/private/etc/cups*)
        die "refusing to delete $DEST" ;;
esac
[ -n "$DEST" ] && [ "$DEST" != / ] || die "refusing to delete '$DEST'"
case "$DEST" in
    /*) ;;
    *) die "destination must be absolute: $DEST" ;;
esac
[ ! -L "$DEST" ] || die "refusing symlink destination: $DEST"

SYSTEM=0
case "$DEST" in /Library/Printers/*) SYSTEM=1 ;; esac
if [ "$SYSTEM" = 1 ] && [ "$(id -u)" -ne 0 ]; then
    die "removing $DEST needs administrator privileges"
fi

[ -e "$DEST" ] || { echo "P1100 Driver is not installed."; exit 0; }

owned=0
[ -f "$DEST/$MARKER" ] && owned=1
if [ "$owned" = 0 ] && [ -f "$DEST/p1100-filter" ] && [ -f "$DEST/p1100.ppd" ] \
   && grep -Fq "*cupsFilter: \"application/vnd.cups-raster 100 $DEST/p1100-filter\"" "$DEST/p1100.ppd"; then
    owned=1
fi
[ "$owned" = 1 ] || die "refusing unowned destination: $DEST"

if [ -f "$DEST/$MARKER" ]; then
    recorded=$(sed -n 's/^queue=//p' "$DEST/$MARKER" | head -1)
    [ -z "$recorded" ] || QUEUE=$recorded
fi

if [ "$DEST" = /Library/Printers/p1100 ] && lpstat -p "$QUEUE" >/dev/null 2>&1; then
    queue_ppd="/etc/cups/ppd/$QUEUE.ppd"
    [ -f "$queue_ppd" ] && [ ! -L "$queue_ppd" ] \
        && grep -Fq "*cupsFilter: \"application/vnd.cups-raster 100 $DEST/p1100-filter\"" "$queue_ppd" \
        || die "queue '$QUEUE' does not belong to this driver; refusing to delete it"
    lpadmin -x "$QUEUE" || die "could not delete queue '$QUEUE'"
    echo "removed queue: $QUEUE"
fi

for f in "$MARKER" p1100-filter p1100-usbink p1100.ppd p1100.icns p1100-400.tones p1100-600.tones; do
    [ ! -e "$DEST/$f" ] || rm -f "$DEST/$f"
done
if [ -L "$DEST/P1100 Utility.app" ]; then
    target=$(readlink "$DEST/P1100 Utility.app")
    old_id=$(/usr/bin/plutil -extract CFBundleIdentifier raw -o - "$target/Contents/Info.plist" 2>/dev/null || true)
    [ "$old_id" = "org.p1100drivers.utility" ] || die "refusing a utility app link that is not ours: $DEST/P1100 Utility.app -> $target"
    rm -f "$DEST/P1100 Utility.app"
else
    if [ -e "$DEST/P1100 Utility.app" ]; then
        old_id=$(/usr/bin/plutil -extract CFBundleIdentifier raw -o - "$DEST/P1100 Utility.app/Contents/Info.plist" 2>/dev/null || true)
        [ "$old_id" = "org.p1100drivers.utility" ] \
            || die "refusing to remove a foreign app at $DEST/P1100 Utility.app"
        rm -rf "$DEST/P1100 Utility.app"
    fi
fi
rmdir "$DEST" 2>/dev/null || echo "kept $DEST because it contains unrelated files"
echo "P1100 Driver removed."
