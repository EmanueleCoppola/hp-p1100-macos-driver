#!/bin/sh
# Build p1100-inquire and run its hardware-free suites.
#
# P1100_ARCH selects a cross-build architecture (for example x86_64 on an arm64 host).
# P1100_SKIP_INQUIRY_TESTS=1 builds only, for a caller that has already run the suites.
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
out="$root/target/inquiry"
mkdir -p "$out"
cc=${CC:-cc}

ARCH_FLAG=
if [ -n "${P1100_ARCH:-}" ]; then
    ARCH_FLAG="-arch $P1100_ARCH"
fi
"$cc" -std=c11 -Wall -Wextra -Werror -O2 \
    $ARCH_FLAG \
    "$root/native/inquiry/main.c" -o "$out/p1100-inquire" \
    -framework IOKit -framework CoreFoundation -lcups

if [ "${P1100_SKIP_INQUIRY_TESTS:-0}" = 1 ]; then
    "$out/p1100-inquire" --help >/dev/null
    exit 0
fi
"$cc" -std=c11 -Wall -Wextra -Werror -O1 -g \
    $ARCH_FLAG \
    -fsanitize=address,undefined "$root/native/inquiry/test.c" -o "$out/inquiry-tests"
"$out/inquiry-tests"
"$cc" -std=c11 -Wall -Wextra -Werror -O1 -g -fsanitize=address,undefined \
    $ARCH_FLAG \
    "$root/native/inquiry/platform-test.c" -o "$out/platform-tests" \
    -framework IOKit -framework CoreFoundation -lcups
"$out/platform-tests"
"$out/p1100-inquire" --help
