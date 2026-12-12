#!/usr/bin/env bash
# prepare-usb-custom-payload.sh — assemble the CUSTOM kernel RAM-boot
# payload (our 5.10 board kernel) for the bootatf32 recipe validated on
# stock images in experiment 025.
#
# Produces artifacts/usb-custom-payload/:
#   atf-payload.bin    stock atf.img payload -> 0x17D00000 (BL31 entry,
#                      linked address; unchanged vendor slice, same bytes
#                      that booted in exp 025)
#   uImage-5.10.bin    artifacts/build/zImage wrapped in a legacy 64-byte
#                      uImage header by ./scripts/mk-uimage.sh
#                      -> 0x00080000 (the booter enters at addr + 0x40 and
#                      skips the header itself, so the header must be there)
#   yaber-pro-v9.dtb   artifacts/build/yaber-pro-v9.dtb
#                      -> 0x0A000000 (the booter injects 13 /memreserve/
#                      entries into it IN PLACE, so the blob needs slack)
#   boot-commands.txt  the manual U-Boot sequence + expected magic bytes
#   SHA256SUMS         verify after copying to the physical stick
#
# Copy the files to an MBR+FAT32 USB stick (GPT is NOT understood by this
# U-Boot — experiment 022). The script never touches the stick itself; the
# copy step is manual.
#
# Device side (fastboot# prompt), with the stick inserted:
#   fatload usb 0:1 0x17d00000 atf-payload.bin
#   fatload usb 0:1 0x80000    uImage-5.10.bin
#   fatload usb 0:1 0xa000000  yaber-pro-v9.dtb
#   bootatf32 0x17d00000 0x80000 0xa000000
#
# Every fatload must print "N bytes read": a SILENT fatload means the file
# was not found and the destination keeps whatever was there (exp 025, the
# stale-stick incident) — hence the md.b magic checks below.
#
# Expected: load_bootatf -> BL31 banner -> "Uncompressing Linux..." ->
# our initramfs. The initramfs must be EMBEDDED in the kernel
# (./scripts/build-usbstick.sh embed): this boot path has no ramdisk
# argument and mach-s5 never uses initrd_phys (exp 025 requirements).
#
# RAM-only test: no eMMC writes; recovery is a power cycle. NOTE: the
# lamp and a static boot image are ON for every lab boot — the bootloader
# (not our driver-less kernel) lights the panel before the prompt appears.
# Every session is therefore burn-in-limited: keep it short and power off
# promptly; if a test hangs, UNPLUG IMMEDIATELY (LCD burn-in risk,
# UART-PREP §6). Wait 20-30 s before replugging.

set -euo pipefail
cd "$(dirname "$0")/.."

BACKUP=artifacts/backups/2026-12-05
ATF="$BACKUP/atf.img"
ZIMAGE=artifacts/build/zImage
DTB=artifacts/build/yaber-pro-v9.dtb
OUT=artifacts/usb-custom-payload

# The booter grows the FDT's /memreserve/ map by 13 entries x 16 bytes
# (fdt_add_mem, exp 025 transcript) before handing it to BL33, so the blob
# must have room. We require a healthy margin instead of the bare 208
# bytes: a dtb emitted with zero slack (what `make dtbs` produces) is only
# tolerable because the vendor patcher happens to grow the blob past the
# header's totalsize — a stricter libfdt would fail with -FDT_ERR_NOSPACE.
# Regenerate a padded blob with:  dtc -I dts -O dtb -p 4096 ...
MEMRSV_ENTRIES=13
MEMRSV_BYTES=$(( MEMRSV_ENTRIES * 16 ))
MIN_SLACK=512

for f in "$ATF" "$ZIMAGE" "$DTB"; do
    [ -f "$f" ] || { echo "error: missing $f" >&2; exit 1; }
done
[ -s "$ZIMAGE" ] || { echo "error: $ZIMAGE is empty" >&2; exit 1; }

# FDT header magic (big-endian d00dfeed).
fdt_magic=$(od -An -tx1 -N4 "$DTB" | tr -d ' \n')
[ "$fdt_magic" = "d00dfeed" ] \
    || { echo "error: $DTB lacks the FDT magic (got $fdt_magic)" >&2; exit 1; }

# libfdt header: totalsize @4, off_dt_struct @8, off_dt_strings @16,
# size_dt_strings @32, size_dt_struct @36 (all big-endian u32).
read -r FDT_TOTAL FDT_STRUCT_END FDT_SLACK FDT_TAIL_SLACK < <(python3 - "$DTB" <<'PY'
import struct
import sys

hdr = open(sys.argv[1], "rb").read(40)
(totalsize, off_struct, off_strings, _rsv, _ver, _last, _cpu,
 size_strings, size_struct) = struct.unpack(">9I", hdr[4:40])
struct_end = off_struct + size_struct
print(totalsize, struct_end, totalsize - struct_end,
      totalsize - (off_strings + size_strings))
PY
)
echo "dtb: totalsize $FDT_TOTAL, structure block ends at $FDT_STRUCT_END," \
     "$FDT_SLACK bytes free after it ($FDT_TAIL_SLACK after the strings block)"
[ -n "$FDT_SLACK" ] || { echo "error: cannot read the FDT header of $DTB" >&2; exit 1; }
if [ "$FDT_SLACK" -lt "$MIN_SLACK" ]; then
    echo "error: $DTB has only $FDT_SLACK bytes of slack, need >= $MIN_SLACK" \
         "($MEMRSV_BYTES for $MEMRSV_ENTRIES memreserve entries)" >&2
    echo "       rebuild the board dtb with padding, e.g." >&2
    echo "       dtc -I dts -O dtb -p 4096 -o $DTB <board>.dts" >&2
    exit 1
fi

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

sdk_payload "$ATF" "$OUT/atf-payload.bin"

# The slice must start at BL31's entry instruction pair — this is exactly
# the `md.b 0x17d00000 8` line from the validated stock run (exp 025). A
# wrong offset/size from a future backup fails here, not on the device.
atf_entry=$(od -An -tx1 -N8 "$OUT/atf-payload.bin" | tr -d ' \n')
[ "$atf_entry" = "000180d2010280d2" ] \
    || { echo "error: atf payload does not start with the BL31 entry" \
              "(got $atf_entry)" >&2; exit 1; }

# Kernel: legacy uImage at 0x00080000, entry field 0x00080040.
./scripts/mk-uimage.sh "$ZIMAGE" "$OUT/uImage-5.10.bin"
cp "$DTB" "$OUT/yaber-pro-v9.dtb"

cat > "$OUT/boot-commands.txt" <<'EOF'
# YABER Pro V9 — CUSTOM 5.10 kernel RAM boot. Same invocation as the
# stock payload that booted in experiment 025, so any failure from here
# on is a kernel/DT problem, not a boot-path problem.
# Read-only w.r.t. eMMC: everything below loads to RAM; nothing touches
# the stick or the eMMC.
usb start
fatls usb 0:1 /
# Every fatload MUST print "N bytes read". A silent fatload = file not
# found, and the destination keeps stale bytes (exp 025).
fatload usb 0:1 0x17d00000 atf-payload.bin
fatload usb 0:1 0x80000    uImage-5.10.bin
fatload usb 0:1 0xa000000  yaber-pro-v9.dtb
# Magic checks — do NOT skip them (md.b = bytes, md.w words):
#   atf  -> 00 01 80 d2 01 02 80 d2   (BL31 entry, linked address)
#   uImg -> 27 05 19 56              (uImage magic, big-endian)
#   dtb  -> d0 0d fe ed              (FDT magic, big-endian)
md.b 0x17d00000 8
md.b 0x80000 8
md.b 0xa000000 4
bootatf32 0x17d00000 0x80000 0xa000000
# Expected: load_bootatf -> 13x fdt_add_mem -> "bl33_ep->spsr = 0x1D3" ->
# BL31 v2.0 banner -> "Uncompressing Linux..." -> our initramfs.
# NOTE: the lamp and a static boot image are ON for the whole session —
# the BOOTLOADER lights the panel, not our kernel. Keep sessions short
# and power off promptly; on any hang, unplug immediately (LCD burn-in,
# UART-PREP §6); wait 20-30 s before replugging.
EOF

(cd "$OUT" && sha256sum atf-payload.bin uImage-5.10.bin \
                          yaber-pro-v9.dtb > SHA256SUMS)
ls -l "$OUT"
echo
cat "$OUT/SHA256SUMS"
echo
echo "Copy these to the MBR+FAT32 stick. Device commands:"
echo "  fatload usb 0:1 0x17d00000 atf-payload.bin"
echo "  fatload usb 0:1 0x80000    uImage-5.10.bin"
echo "  fatload usb 0:1 0xa000000  yaber-pro-v9.dtb"
echo "  bootatf32 0x17d00000 0x80000 0xa000000"
echo "Sanity check on device (before bootatf32):"
echo "  md.b 0x17d00000 8  -> 00 01 80 d2 01 02 80 d2"
echo "  md.b 0x80000 8     -> 27 05 19 56"
echo "  md.b 0xa000000 4   -> d0 0d fe ed"
