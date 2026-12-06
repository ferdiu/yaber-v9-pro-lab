#!/usr/bin/env bash
# Assemble the USB-stick payload for the first U-Boot boot attempt
# (Phase 5a step 4). HOST-SIDE ONLY — writing the stick itself is done
# by the user, on the PC, never by scripts against the projector.
#
# Output: artifacts/build/usbstick/
#   zImage              5.10_s5 kernel            (experiment 016)
#   yaber-pro-v9.dtb    board DTB                 (experiment 017)
#   rootfs.cpio.gz      initramfs + fanctl        (experiment 018)
#   boot-commands.txt   manual U-Boot sequence (read to the UART session)
#   SHA256SUMS          verify after copying to the physical stick
#
# Usage:
#   ./scripts/build-usbstick.sh            # assemble + verify
#   ./scripts/build-usbstick.sh embed      # first rebuild zImage with the
#                                          #   initramfs baked in (recommended
#                                          #   for the first attempt: no
#                                          #   ramdisk-arg unknowns)
#   ./scripts/build-usbstick.sh img        # also make a raw FAT image
#                                          # (needs mkfs.vfat: dnf install dosfstools)
set -euo pipefail
cd "$(dirname "$0")/.."

B=artifacts/build
D=$B/usbstick
for f in "$B/zImage" "$B/yaber-pro-v9.dtb" "$B/rootfs.cpio.gz"; do
    [ -f "$f" ] || { echo "missing $f — run build-kernel.sh / build-initramfs.sh first"; exit 1; }
done

if [ "${1:-}" = embed ]; then
    # Bake the initramfs into zImage: CONFIG_INITRAMFS_SOURCE points at
    # the assembled root (same tree build-initramfs.sh packs).
    ./scripts/build-initramfs.sh build   # refresh /tmp/opencode/initramfs-root
    (
        cd raw/kernel_linux_5.10
        export ARCH=arm CROSS_COMPILE=arm-linux-gnu-
        scripts/config --enable CONFIG_INITRAMFS_SOURCE \
                       --set-str CONFIG_INITRAMFS_SOURCE /tmp/opencode/initramfs-root
        make olddefconfig >/dev/null
        make -j"$(nproc)" zImage 2>&1 | tail -2
        cp arch/arm/boot/zImage ../../$B/zImage
    )
    echo "zImage rebuilt with embedded initramfs:"
    ls -la "$B/zImage"
fi

rm -rf "$D"; mkdir -p "$D"
cp "$B/zImage" "$B/yaber-pro-v9.dtb" "$B/rootfs.cpio.gz" "$D/"

# Load addresses: all inside the first 256 MiB, below every reserved
# carve-out (lowest is RuntimePart at 0x10e00000) — see kernel-dts/.
cat > "$D/boot-commands.txt" <<'EOF'
# YABER Pro V9 — first USB boot attempt (manual sequence for the UART
# session; gate G2/G3). Read-only w.r.t. eMMC: nothing here touches it.
# Commands verified to exist in this U-Boot: usb, fatload, tftpboot,
# bootatf32 (exp 012). Exact bootatf32 argument order is confirmed with
# `help bootatf32` during the session — DO NOT GUESS IT BLINDLY.

usb start
fatls usb 0:1 /

fatload usb 0:1 0x02000000 zImage
fatload usb 0:1 0x03000000 yaber-pro-v9.dtb

# (rootfs.cpio.gz is also on the stick as a spare; the recommended
# zImage has the initramfs EMBEDDED — ./scripts/build-usbstick.sh embed —
# so no ramdisk argument is needed at all.)

# Expected jump (CONFIRM WITH `help bootatf32` FIRST):
#   bootatf32 <atf?> <kernel> <fdt> ...
# If bootatf32 wants an ATF image: we do NOT load one — the running ATF
# stays in place; use the kernel-only form if offered.
# Fallbacks if bootatf32 refuses: `go 0x02000000` (raw zImage needs the
# dtb in r2 — `go` can't set that; last resort is mkimage-wrapped
# uImage via the vendor bootmode path — see USB-BOOT-PLAN strategy A).
#
# Kernel cmdline comes from the DTB chosen/bootargs (rdinit=/init).
EOF

(cd "$D" && sha256sum zImage yaber-pro-v9.dtb rootfs.cpio.gz > SHA256SUMS)
echo "USB stick payload:"
ls -la "$D"
echo
echo "Copy the directory contents to a FAT32 stick (single partition,"
echo "files at the root), then verify on the stick with:"
echo "  sha256sum -c SHA256SUMS"

if [ "${1:-}" = img ]; then
    command -v mkfs.vfat >/dev/null || { echo "mkfs.vfat missing: sudo dnf install dosfstools"; exit 1; }
    IMG=$B/usbstick.img
    dd if=/dev/zero of="$IMG" bs=1M count=64 status=none
    mkfs.vfat -n YABERLAB "$IMG" >/dev/null
    MNT=$(mktemp -d)
    if mount -o loop "$IMG" "$MNT" 2>/dev/null; then
        cp -r "$D"/* "$MNT"/; umount "$MNT"
        echo "image: $IMG (write with dd to the stick)"
    else
        echo "loop mount not permitted (sandbox?) — copy files manually instead"
    fi
    rmdir "$MNT"
fi
