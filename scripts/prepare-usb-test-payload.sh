#!/usr/bin/env bash
# prepare-usb-test-payload.sh — assemble the stock-first RAM-boot test
# payload (experiments 023/024 + boot-path reverse engineering) from
# our verified backups.
#
# Produces artifacts/usb-test-payload/ with the EXACT byte ranges and
# load addresses the hardcoded boot path uses (auto_load @ 0x10c0f3f8):
#   atf-payload.bin   atf.img payload  -> 0x17D00000 (BL31 entry, linked addr)
#   uImage-stock.bin  boot.img kernel, WITH the 64-byte uImage header
#                     -> 0x00080000 (booter enters at addr+0x40)
#   dtbo-payload.dtb  dtbo.img payload -> 0x0A000000 (pristine dtb; the
#                     booter patches memreserves into it in place)
#
# Copy the files to an MBR+FAT32 USB stick (GPT is NOT understood by
# this U-Boot — experiment 022). The script never touches the stick
# itself; the copy step is manual.
#
# Device side (fastboot# prompt), with the stick inserted:
#   fatload usb 0:1 0x17d00000 atf-payload.bin
#   fatload usb 0:1 0x80000    uImage-stock.bin
#   fatload usb 0:1 0xa000000  dtbo-payload.dtb
#   bootatf32 0x17d00000 0x80000 0xa000000
#
# Expected: load_bootatf -> BL31 banner -> "Uncompressing Linux..." ->
# stock Android boots from RAM. RAM-only test: no eMMC writes;
# recovery is a power cycle. If it hangs with the lens lit: UNPLUG
# IMMEDIATELY (LCD burn-in risk, UART-PREP §6).

set -euo pipefail
cd "$(dirname "$0")/.."

BACKUP=artifacts/backups/2026-12-05
ATF="$BACKUP/atf.img"
BOOT="$BACKUP/boot.img"
DTBO="$BACKUP/dtbo.img"
OUT=artifacts/usb-test-payload

for f in "$ATF" "$BOOT" "$DTBO"; do
    [ -f "$f" ] || { echo "error: missing $f" >&2; exit 1; }
done
mkdir -p "$OUT"

# SDK_VER! header: magic(8) len(u64 LE @+8) data_off(u64 LE @+16).
sdk_payload() {  # $1=image $2=output
    [ "$(dd if="$1" bs=8 count=1 status=none)" = "SDK_VER!" ] \
        || { echo "error: $1 lacks SDK_VER! magic" >&2; exit 1; }
    local len off
    len=$(od -An -tu8 -j 8  -N8 "$1" | tr -d ' ')
    off=$(od -An -tu8 -j 16 -N8 "$1" | tr -d ' ')
    echo "$(basename "$1"): payload len $len at offset $off"
    dd if="$1" of="$2" bs=1 skip="$off" count="$len" status=none
}

sdk_payload "$ATF"  "$OUT/atf-payload.bin"
sdk_payload "$DTBO" "$OUT/dtbo-payload.dtb"

# ANDROID! bootimg: kernel_size(u32 @8), page(u32 @36); kernel sits at
# page 1 — keep the uImage header intact (the booter skips it itself).
[ "$(dd if="$BOOT" bs=8 count=1 status=none)" = "ANDROID!" ] \
    || { echo "error: $BOOT is not an Android bootimg" >&2; exit 1; }
KSIZE=$(od -An -tu4 -j 8  -N4 "$BOOT" | tr -d ' ')
PAGE=$(od -An -tu4 -j 36 -N4 "$BOOT" | tr -d ' ')
echo "boot.img: kernel $KSIZE bytes (page $PAGE), keeping uImage header"
dd if="$BOOT" of="$OUT/uImage-stock.bin" bs="$PAGE" skip=1 \
   count=$(( (KSIZE + PAGE - 1) / PAGE )) status=none
truncate -s "$KSIZE" "$OUT/uImage-stock.bin"

ls -l "$OUT"
echo
echo "Copy these to the MBR+FAT32 stick. Device commands:"
echo "  fatload usb 0:1 0x17d00000 atf-payload.bin"
echo "  fatload usb 0:1 0x80000    uImage-stock.bin"
echo "  fatload usb 0:1 0xa000000  dtbo-payload.dtb"
echo "  bootatf32 0x17d00000 0x80000 0xa000000"
echo "Sanity check on device: 'md.b 0x17d00000' must start: 00 01 80 d2 01 02 80 d2"
