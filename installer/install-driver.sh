#!/bin/sh
# Installed copy of the driver. Run as root by the installer app.
#
# The payload is inside the app bundle, so this script never needs a checkout,
# Python, Xcode or the HP driver. Everything the queue needs is beside it.

set -eu

PATH=/usr/bin:/bin:/usr/sbin:/sbin
export PATH

DEST=/Library/Printers/p1100
QUEUE_FALLBACK=HP-LaserJet-Professional-P1100
QUEUE=$QUEUE_FALLBACK
DISPLAY_NAME="HP LaserJet Professional P1100 (Open Source)"
DEVICE=
VERSION=
APP_PATH="/Applications/P1100 Utility Driver.app"
NOQUEUE=0
MARKER=.p1100-installed
SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
PAYLOAD=$SCRIPT_DIR/payload

usage() {
    cat <<EOF
usage: $0 --device URI [--version X.Y.Z] [--app PATH] [--dest DIR] [--no-queue]
EOF
}

while [ $# -gt 0 ]; do
    case "$1" in
        --device) DEVICE=$2; shift ;;
        --version) VERSION=$2; shift ;;
        --app) APP_PATH=$2; shift ;;
        --dest) DEST=$2; shift ;;
        --no-queue) NOQUEUE=1 ;;
        -h|--help) usage; exit 0 ;;
        *) echo "error: unknown option: $1" >&2; usage >&2; exit 2 ;;
    esac
    shift
done

die() { echo "error: $*" >&2; exit 1; }

# The queue is named after the model the USB device reports, like HP's own queue, and its
# display name marks it as open source so the two can coexist. A non-USB or malformed URI
# uses the family fallback.
queue_model_from_uri() {
    uri=$1
    model=
    case "$uri" in
        usb://*)
            model=${uri#usb://}
            model=${model#*/}
            model=${model%%\?*}
            model=$(printf '%s' "$model" | sed 's/%20/ /g')
            ;;
    esac
    case "$model" in
        "HP LaserJet Professional P110"[0-9]) ;;
        *) model="HP LaserJet Professional P1100" ;;
    esac
    printf '%s\n' "$model"
}

queue_name_from_uri() {
    printf '%s\n' "$(queue_model_from_uri "$1" | tr ' ' '-')"
}

[ -n "$VERSION" ] || VERSION=$(cat "$PAYLOAD/VERSION" 2>/dev/null || true)
case "$VERSION" in
    [0-9]*.[0-9]*.[0-9]*) ;;
    *) die "invalid version '$VERSION'" ;;
esac

[ -d "$PAYLOAD" ] || die "payload directory is missing: $PAYLOAD"
for f in p1100-filter p1100-usbink p1100.ppd p1100.icns p1100-400.tones p1100-600.tones; do
    [ -e "$PAYLOAD/$f" ] || die "payload is incomplete: $PAYLOAD/$f"
done
[ -x "$PAYLOAD/p1100-filter" ] || die "payload filter is not executable"
[ -x "$PAYLOAD/p1100-usbink" ] || die "payload command filter is not executable"

case "$DEST" in
    */hp|*/hp/*|/Library/Printers/PPDs*|/usr/libexec/cups*|/etc/cups*|/private/etc/cups*)
        die "refusing to install into $DEST" ;;
esac
[ -n "$DEST" ] || die "empty destination"
[ "$DEST" != / ] || die "refusing to install into /"
case "$DEST" in
    /*) ;;
    *) die "destination must be absolute: $DEST" ;;
esac
[ -d "$(dirname "$DEST")" ] || die "parent directory does not exist: $(dirname "$DEST")"
[ ! -L "$DEST" ] || die "refusing symlink destination: $DEST"
[ -d "$APP_PATH" ] || die "the application bundle is missing: $APP_PATH"
UTILITY_LINK="$DEST/P1100 Utility.app"

SYSTEM=0
case "$DEST" in /Library/Printers/*) SYSTEM=1 ;; esac
if [ "$SYSTEM" = 1 ] && [ "$(id -u)" -ne 0 ]; then
    die "installing into $DEST needs administrator privileges"
fi

if [ "$NOQUEUE" = 0 ]; then
    [ -n "$DEVICE" ] || die "no printer URI was supplied"
    case "$DEVICE" in
        usb://*|ipp://*|ipps://*|dnssd://*|socket://*|lpd://*) ;;
        *) die "unsupported printer URI: $DEVICE" ;;
    esac
    QUEUE=$(queue_name_from_uri "$DEVICE")
    DISPLAY_NAME="$(queue_model_from_uri "$DEVICE") (Open Source)"
    LEGACY_DEFAULT=0
    for old in HP_LaserJet_P1100_native "$QUEUE-Native"; do
        [ "$old" = "$QUEUE" ] && continue
        lpstat -p "$old" >/dev/null 2>&1 || continue
        old_ppd="/etc/cups/ppd/$old.ppd"
        if [ -f "$old_ppd" ]; then
            grep -Fq "*cupsFilter: \"application/vnd.cups-raster 100 $DEST/p1100-filter\"" "$old_ppd" \
                || continue
        fi
        [ -z "$(lpstat -o "$old" 2>/dev/null)" ] || continue
        case "$(lpstat -d 2>/dev/null)" in
            *"system default destination: $old"*) LEGACY_DEFAULT=1 ;;
        esac
        lpadmin -x "$old" 2>/dev/null || true
        echo "retired the earlier queue: $old"
    done
fi

if [ -e "$DEST" ]; then
    [ -d "$DEST" ] && [ ! -L "$DEST" ] || die "destination is not a directory: $DEST"
    if [ ! -f "$DEST/$MARKER" ] \
       && [ -f "$DEST/p1100-filter" ] \
       && [ -f "$DEST/p1100.ppd" ] \
       && grep -Fq "*cupsFilter: \"application/vnd.cups-raster 100 $DEST/p1100-filter\"" "$DEST/p1100.ppd"; then
        : # an installation made before version markers existed
    elif [ ! -f "$DEST/$MARKER" ]; then
        # macOS find does not implement -mindepth/-maxdepth; test the directory directly.
        nonempty=0
        for entry in "$DEST"/* "$DEST"/.[!.]* "$DEST"/..?*; do
            if [ -e "$entry" ] || [ -L "$entry" ]; then nonempty=1; break; fi
        done
        [ "$nonempty" = 0 ] || die "refusing non-empty destination not owned by this driver: $DEST"
    fi
fi

if [ "$NOQUEUE" = 0 ] && lpstat -p "$QUEUE" >/dev/null 2>&1; then
    queue_ppd=/etc/cups/ppd/$QUEUE.ppd
    [ -f "$queue_ppd" ] && [ ! -L "$queue_ppd" ] \
        && grep -Fq "*cupsFilter: \"application/vnd.cups-raster 100 $DEST/p1100-filter\"" "$queue_ppd" \
        || die "queue '$QUEUE' exists but does not belong to this driver; refusing to touch it"
fi

echo "P1100 Utility Driver $VERSION"
echo "destination: $DEST"
[ "$NOQUEUE" = 1 ] || echo "printer:     $DEVICE"

mkdir -p "$DEST"
OWNER=
if [ "$SYSTEM" = 1 ]; then
    OWNER="-o root -g wheel"
fi

/usr/bin/install -m 0755 $OWNER "$PAYLOAD/p1100-filter" "$DEST/p1100-filter"
/usr/bin/install -m 0755 $OWNER "$PAYLOAD/p1100-usbink" "$DEST/p1100-usbink"
/usr/bin/install -m 0644 $OWNER "$PAYLOAD/p1100.icns" "$DEST/p1100.icns"
if [ -L "$UTILITY_LINK" ]; then
    target=$(readlink "$UTILITY_LINK")
    old_id=$(/usr/bin/plutil -extract CFBundleIdentifier raw -o - "$target/Contents/Info.plist" 2>/dev/null || true)
    [ "$old_id" = "org.p1100drivers.utility" ] || die "refusing to replace foreign link $UTILITY_LINK"
elif [ -e "$UTILITY_LINK" ]; then
    old_id=$(/usr/bin/plutil -extract CFBundleIdentifier raw -o - "$UTILITY_LINK/Contents/Info.plist" 2>/dev/null || true)
    [ "$old_id" = "org.p1100drivers.utility" ] || die "refusing to replace $UTILITY_LINK"
    rm -rf "$UTILITY_LINK"
fi
/usr/bin/install -m 0644 $OWNER "$PAYLOAD/p1100-400.tones" "$DEST/p1100-400.tones"
/usr/bin/install -m 0644 $OWNER "$PAYLOAD/p1100-600.tones" "$DEST/p1100-600.tones"
if [ "$DEST" = /Library/Printers/p1100 ]; then
    /usr/bin/install -m 0644 $OWNER "$PAYLOAD/p1100.ppd" "$DEST/p1100.ppd"
else
    # A rehearsal into a scratch directory has to point the PPD at that directory, or CUPS
    # would invoke the system copy instead of the one under test.
    /usr/bin/sed "s|/Library/Printers/p1100|$DEST|g" "$PAYLOAD/p1100.ppd" > "$DEST/p1100.ppd"
    chmod 0644 "$DEST/p1100.ppd"
fi
# macOS only offers the Printer Info Utility tab when the app lives under /Library/Printers.
# A symlink to the copy in Applications satisfies that without a second app bundle.
/bin/ln -sfn "$APP_PATH" "$UTILITY_LINK"
/usr/bin/sed -i '' "s|^\\*APPrinterUtilityPath:.*|*APPrinterUtilityPath: \"$UTILITY_LINK\"|" "$DEST/p1100.ppd"

printf 'version=%s\ninstalled=%s\nqueue=%s\n' \
    "$VERSION" "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" "$QUEUE" > "$DEST/$MARKER"
chmod 0644 "$DEST/$MARKER"
[ "$SYSTEM" = 0 ] || chown root:wheel "$DEST/$MARKER"

if [ -x /usr/bin/cupstestppd ]; then
    report=$(/usr/bin/cupstestppd -I filters -I profiles "$DEST/p1100.ppd" 2>&1 || true)
    if printf '%s\n' "$report" | grep -q '\*\*FAIL\*\*'; then
        printf '%s\n' "$report" >&2
        die "the installed PPD failed CUPS conformance"
    fi
fi

if [ "$NOQUEUE" = 0 ]; then
    lpadmin -p "$QUEUE" -E -D "$DISPLAY_NAME" -v "$DEVICE" -P "$DEST/p1100.ppd" \
        || die "CUPS refused the queue definition"
    lpadmin -p "$QUEUE" -o printer-is-shared=false >/dev/null 2>&1 || true
    cupsenable "$QUEUE" >/dev/null 2>&1 || true
    cupsaccept "$QUEUE" >/dev/null 2>&1 || true
    if [ "${LEGACY_DEFAULT:-0}" = 1 ]; then
        lpadmin -d "$QUEUE" >/dev/null 2>&1 || true
    fi
    echo "queue:       $QUEUE"
fi

echo "installed:   $VERSION"
exit 0
