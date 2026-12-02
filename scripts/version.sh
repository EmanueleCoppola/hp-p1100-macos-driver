#!/bin/sh
# One version number for the whole product. VERSION is the source of truth;
# Cargo.toml, Cargo.lock, the utility app, the installer app and the DMG all
# read it from here.
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
VERSION_FILE="$ROOT/VERSION"

current() {
    tr -d ' \t\r\n' < "$VERSION_FILE"
}

valid() {
    printf '%s\n' "$1" | grep -Eq '^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$'
}

write_cargo_version() {
    version=$1
    tmp=$(mktemp -t p1100-cargo-toml) || exit 1
    awk -v v="$version" '
        /^\[workspace\.package\][[:space:]]*$/ { section = 1; print; next }
        /^\[/ { section = 0 }
        section && /^version[[:space:]]*=/ && !done {
            print "version = \"" v "\""; done = 1; next
        }
        { print }
        END { if (!done) exit 3 }
    ' "$ROOT/Cargo.toml" > "$tmp" || { rm -f "$tmp"; echo "error: cannot find [workspace.package] version" >&2; exit 1; }
    mv "$tmp" "$ROOT/Cargo.toml"

    if [ -f "$ROOT/Cargo.lock" ]; then
        tmp=$(mktemp -t p1100-cargo-lock) || exit 1
        awk -v v="$version" '
            /^name = "p1100-/ { ours = 1 }
            ours && /^version = / { print "version = \"" v "\""; ours = 0; next }
            { print }
        ' "$ROOT/Cargo.lock" > "$tmp"
        mv "$tmp" "$ROOT/Cargo.lock"
    fi
}

set_version() {
    new=$1
    valid "$new" || { echo "error: '$new' is not X.Y.Z" >&2; exit 2; }
    printf '%s\n' "$new" > "$VERSION_FILE"
    write_cargo_version "$new"
    printf '%s\n' "$new"
}

bump() {
    old=$(current)
    valid "$old" || { echo "error: VERSION is not X.Y.Z: $old" >&2; exit 2; }
    major=${old%%.*}
    rest=${old#*.}
    minor=${rest%%.*}
    patch=${rest#*.}
    case "$1" in
        major) major=$((major + 1)); minor=0; patch=0 ;;
        minor) minor=$((minor + 1)); patch=0 ;;
        patch) patch=$((patch + 1)) ;;
        *) echo "usage: $0 bump major|minor|patch" >&2; exit 2 ;;
    esac
    set_version "$major.$minor.$patch"
}

check() {
    version=$(current)
    valid "$version" || { echo "error: VERSION is not X.Y.Z: $version" >&2; exit 1; }
    cargo_version=$(awk '
        /^\[workspace\.package\][[:space:]]*$/ { section = 1; next }
        /^\[/ { section = 0 }
        section && /^version[[:space:]]*=/ { split($0, a, "\""); print a[2]; exit }
    ' "$ROOT/Cargo.toml")
    [ "$cargo_version" = "$version" ] \
        || { echo "error: Cargo.toml says $cargo_version, VERSION says $version" >&2; exit 1; }
    if [ -f "$ROOT/Cargo.lock" ] && grep -q '^name = "p1100-' "$ROOT/Cargo.lock"; then
        bad=$(awk -v v="$version" '
            /^name = "p1100-/ { ours = 1; next }
            ours && /^version = / {
                if ($0 != "version = \"" v "\"") print $0
                ours = 0
            }
        ' "$ROOT/Cargo.lock")
        [ -z "$bad" ] || { echo "error: Cargo.lock has stale p1100 versions:" >&2; echo "$bad" >&2; exit 1; }
    fi
    tag=$(git -C "$ROOT" describe --tags --exact-match HEAD 2>/dev/null || true)
    # A version bump intentionally leaves HEAD on the previous tag until the new commit and tag
    # exist. Only enforce the tag when the tree is clean, which is the release state.
    if [ -n "$tag" ] && [ -z "$(git -C "$ROOT" status --porcelain)" ]; then
        [ "$tag" = "v$version" ] \
            || { echo "error: HEAD is tagged $tag, VERSION is $version" >&2; exit 1; }
    fi
    printf '%s\n' "$version"
}

case "${1:-current}" in
    current) current ;;
    check) check ;;
    set) [ $# -eq 2 ] || { echo "usage: $0 set X.Y.Z" >&2; exit 2; }; set_version "$2" ;;
    bump) [ $# -eq 2 ] || { echo "usage: $0 bump major|minor|patch" >&2; exit 2; }; bump "$2" ;;
    -h|--help)
        cat <<EOF
usage: $0 [current|check|set X.Y.Z|bump major|minor|patch]
EOF
        ;;
    *) echo "unknown command: $1" >&2; exit 2 ;;
esac
