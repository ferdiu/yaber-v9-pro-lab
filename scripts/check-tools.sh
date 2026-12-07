#!/usr/bin/env bash
# check-tools.sh — verify the host has everything the repo's scripts need.
set -u

printf '%-14s %s\n' tool status
printf '%-14s %s\n' '--------------' '------'
missing=0
for tool in adb git sha256sum gzip tar dtc file strings xxd; do
    if command -v "$tool" >/dev/null 2>&1; then
        printf '%-14s %s\n' "$tool" OK
    else
        printf '%-14s %s\n' "$tool" MISSING
        missing=1
    fi
done

# Kernel build tools (Phase 5a; only needed for scripts/build-kernel.sh)
for tool in make gcc bc bison flex openssl arm-linux-gnu-gcc; do
    if command -v "$tool" >/dev/null 2>&1; then
        printf '%-14s %s\n' "$tool" OK
    else
        printf '%-14s %s\n' "$tool" "MISSING (kernel build only)"
    fi
done

# Serial terminal (Phase 4 UART; either picocom or minicom is fine)
if command -v picocom >/dev/null 2>&1; then
    printf '%-14s %s\n' picocom OK
elif command -v minicom >/dev/null 2>&1; then
    printf '%-14s %s\n' minicom OK
else
    printf '%-14s %s\n' picocom "MISSING (UART only; minicom also acceptable)"
fi

if [ "$missing" -eq 1 ]; then
    echo
    echo "Install the missing tools before using the other scripts."
    echo "Debian/Fedora hints: adb -> 'adb'/'android-tools', dtc -> 'device-tree-compiler'."
    exit 1
fi
