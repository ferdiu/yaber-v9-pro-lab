#!/usr/bin/env bash
# prepare-usb-test-payload.sh — assemble the stock-first RAM-boot test
# payload (experiment 023 recipe) from our verified backups.
#
# Produces artifacts/usb-test-payload/ with:
#   zImage-stock   stock kernel extracted from the boot partition backup
#                  (loaded at 0x10008000 per the bootimg header)
#   fdt.dtb        the authoritative running FDT capture
#   atf-payload.bin  raw BL31 (atf.img[0x1000:0x64000], linked at
#                  0x11000000) — only needed if pointing bootatf32 at
#                  the resident BL31 does not work
#
# Copy the files to an MBR+FAT32 USB stick (GPT is NOT understood by
# this U-Boot — experiment 022). The script never touches the stick
# itself; the copy step is manual.
#
# Device side (fastboot# prompt), with the stick inserted:
#   fatload usb 0:1 0x02000000 zImage-stock   (uImage load/entry address)
#   fatload usb 0:1 0x16000000 fdt.dtb
#   bootatf32 0x11000000 0x02000000 0x16000000
#
# RAM-only test: no eMMC writes; recovery is a power cycle.

set -euo pipefail
cd "$(dirname "$0")/.."

BACKUP=artifacts/backups/2026-12-05
BOOT="$BACKUP/boot.img"
ATF="$BACKUP/atf.img"
FDT=artifacts/captures/fdt.dtb
OUT=artifacts/usb-test-payload

for f in "$BOOT" "$ATF" "$FDT"; do
    [ -f "$f" ] || { echo "error: missing $f" >&2; exit 1; }
done

# Parse the Android bootimg header (v0-2 layout): magic, kernel size
# at offset 8 (LE32), page size at offset 36 (LE32).
magic=$(dd if="$BOOT" bs=8 count=1 status=none)
[ "$magic" = "ANDROID!" ] || { echo "error: $BOOT is not an Android bootimg" >&2; exit 1; }
le32() { od -An -tu4 -j "$1" -N4 "$BOOT" | tr -d ' '; }
KSIZE=$(le32 8)
PAGE=$(le32 36)
echo "bootimg: kernel size $KSIZE bytes, page size $PAGE"

mkdir -p "$OUT"

# Kernel starts at page boundary 1, padded to whole pages.
dd if="$BOOT" of="$OUT/zImage-stock.uimage" bs="$PAGE" skip=1 \
   count=$(( (KSIZE + PAGE - 1) / PAGE )) status=none
truncate -s "$KSIZE" "$OUT/zImage-stock.uimage"

# The stock kernel is a uImage (magic 0x27051956, load/entry
# 0x02000000): strip the 64-byte header to get the raw zImage.
magic4=$(od -An -tx4 -N4 "$OUT/zImage-stock.uimage" | tr -d ' ')
[ "$magic4" = "56190527" ] || { echo "error: kernel is not a uImage (magic $magic4)" >&2; exit 1; }
tail -c +65 "$OUT/zImage-stock.uimage" > "$OUT/zImage-stock"
rm "$OUT/zImage-stock.uimage"

cp "$FDT" "$OUT/fdt.dtb"

# Raw BL31: skip the 0x1000 SDK_VER! header, keep 0x63000 bytes
# (descriptor table in U-Boot, experiment 023).
dd if="$ATF" of="$OUT/atf-payload.bin" bs=1 skip=$((0x1000)) \
   count=$((0x63000)) status=none

ls -l "$OUT"
echo
echo "Copy these to the MBR+FAT32 stick. Device commands:"
echo "  fatload usb 0:1 0x02000000 zImage-stock"
echo "  fatload usb 0:1 0x16000000 fdt.dtb"
echo "  bootatf32 0x11000000 0x02000000 0x16000000"
echo "(if the resident BL31 fails: fatload usb 0:1 0x11000000 atf-payload.bin first)"
