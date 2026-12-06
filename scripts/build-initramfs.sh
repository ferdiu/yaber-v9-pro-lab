#!/usr/bin/env bash
# Assemble the lab initramfs (Phase 5a step 3). HOST-SIDE ONLY.
#
# Inputs:
#   raw/prebuilt/busybox-armv7l     static busybox (fetch step below)
#   initramfs/                      repo-tracked overlay (init, fanctl, etc)
#   artifacts/captures/vendor-etc-ZYCustom.ini  (fan/thermal spec copy)
# Output:
#   artifacts/build/rootfs.cpio.gz
#
# Usage: ./scripts/build-initramfs.sh [fetch|build|all]
set -euo pipefail
cd "$(dirname "$0")/.."

BB=raw/prebuilt/busybox-armv7l
BB_SHA256=cd04052b8b6885f75f50b2a280bfcbf849d8710c8e61d369c533acf307eda064
ROOT=/tmp/opencode/initramfs-root
OUT=artifacts/build/rootfs.cpio.gz

cmd_fetch() {
    mkdir -p raw/prebuilt
    if [ -f "$BB" ] && echo "$BB_SHA256  $BB" | sha256sum -c - >/dev/null 2>&1; then
        echo "busybox-armv7l present and verified"
    else
        echo "ERROR: $BB missing. Fetch with:"
        echo "  (javascript sandbox) fetch https://busybox.net/downloads/binaries/1.31.0-defconfig-multiarch-musl/busybox-armv7l"
        echo "  expected sha256: $BB_SHA256"
        exit 1
    fi
}

cmd_build() {
    cmd_fetch
    rm -rf "$ROOT"; mkdir -p "$ROOT"/{bin,sbin,etc,proc,sys,dev,tmp}
    cp "$BB" "$ROOT/bin/busybox"
    # applet symlinks (only what our scripts need)
    for a in sh mount umount cat echo grep awk sed sleep ps dmesg devmem \
             ls cp mv rm mkdir vi less find xargs free df uname ip ping \
             udhcpc ifconfig route switch_root env test '['; do
        ln -sf busybox "$ROOT/bin/$a"
    done
    # repo overlay
    cp initramfs/init "$ROOT/init"; chmod +x "$ROOT/init"
    cp initramfs/bin/fanctl "$ROOT/bin/fanctl"; chmod +x "$ROOT/bin/fanctl"
    cp initramfs/etc/fanregs.conf "$ROOT/etc/"
    cp artifacts/captures/vendor-etc-ZYCustom.ini "$ROOT/etc/ZYCustom.ini"
    mkdir -p artifacts/build
    (cd "$ROOT" && find . | cpio -o -H newc 2>/dev/null | gzip -9) > "$OUT"
    echo "built: $OUT ($(stat -c%s "$OUT") bytes)"
    gzip -dc "$OUT" | cpio -t 2>/dev/null | head -8
}

case "${1:-all}" in
    fetch) cmd_fetch ;;
    build) cmd_build ;;
    all)   cmd_build ;;
    *) echo "usage: $0 {fetch|build|all}"; exit 1 ;;
esac
