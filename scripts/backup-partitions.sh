#!/usr/bin/env bash
# backup-partitions.sh — read-only backup of the projector's eMMC partitions.
#
# Streams every by-name partition (plus the two eMMC hardware boot areas) to
# the host and verifies each image's SHA-256 against a hash computed ON THE
# DEVICE. Nothing is ever written to the device.
#
# Transfers use chunked 'dd' reads (64 MiB chunks, per-chunk size check and
# retries) because single long 'adb exec-out' streams over TCP were observed
# to stall mid-partition on this device. The device busybox dd does NOT
# accept 'bs=1M'-style suffixes — always pass byte counts.
#
# WARNING: some partitions (versioninfo, deviceinfo, securestore, userdata,
# cache, log, atv) contain personal data (serial numbers, MAC addresses,
# Wi-Fi credentials). The output directory is gitignored; do not publish it.
#
# Usage:
#   ./scripts/backup-partitions.sh [-o OUTDIR] [-s]
#     -o OUTDIR  output directory (default: artifacts/backups/<date>)
#     -s         skip the large data partitions (system, vendor, userdata,
#                cache, log, atv) — boot-chain-only backup
#
# Requires: adb, sha256sum (run ./scripts/check-tools.sh first).

set -euo pipefail
cd "$(dirname "$0")/.."

OUTDIR="artifacts/backups/$(date +%F)"
SKIP_LARGE=0
while getopts "o:sh" opt; do
    case "$opt" in
        o) OUTDIR="$OPTARG" ;;
        s) SKIP_LARGE=1 ;;
        h|*) sed -n '2,26p' "$0"; [ "${opt}" = h ] && exit 0 || exit 1 ;;
    esac
done

BYNAME=/dev/block/platform/soc/f9830000.emmc/by-name
CHUNK=64 # MiB per chunk

# Complete partition map, sizes in MiB (see docs/ROADMAP.md, experiment 001).
SIZES="fastboot:8 bootargs:1 bootargsbak:1 slaveboot:2 recovery:40
panelparam:8 deviceinfo:2 logo:40 boot:40 dtbo:1 atf:2 trustedcore:8
securestore:10 versioninfo:1 misc:1 bootmusic:1 bootmusicsec:1
tconparam:1 demura:1 system:1226 vendor:200 atv:50 log:20 cache:100
userdata:1963"
LARGE=" system vendor atv log cache userdata "
BOOT_AREAS="mmcblk0boot0:4 mmcblk0boot1:4"

mkdir -p "$OUTDIR"
TMP="$(mktemp)"
trap 'rm -f "$TMP"' EXIT

# dump_chunked <device-path> <size-mib> <outfile>
dump_chunked() {
    local dev="$1" total="$2" out="$3" skip n want got try ok
    : > "$out"
    for ((skip=0; skip<total; skip+=CHUNK)); do
        n=$(( total-skip < CHUNK ? total-skip : CHUNK ))
        want=$(( n*1048576 ))
        ok=0
        for try in 1 2 3 4 5 6; do
            # timeout: adbd on this device degrades during long sessions and
            # exec-out streams can hang forever; kill and reconnect instead.
            timeout 180 ./scripts/adb-device.sh --root --raw \
                "dd if=$dev bs=1048576 skip=$skip count=$n 2>/dev/null" > "$TMP" 2>/dev/null || true
            got=$(stat -c %s "$TMP")
            if [ "$got" = "$want" ]; then ok=1; break; fi
            echo "chunk @$skip MiB of $dev: try $try got $got/$want" >&2
            adb disconnect "$DEVICE" >/dev/null 2>&1 || true
            sleep 2; adb connect "$DEVICE" >/dev/null 2>&1 || true
        done
        if [ "$ok" != 1 ]; then
            echo "error: chunk @$skip MiB of $dev failed after retries" >&2
            exit 1
        fi
        cat "$TMP" >> "$out"
        printf '\r    %-14s %d/%d MiB' "$(basename "$out" .img)" $((skip+n)) "$total" >&2
    done
    printf '\n' >&2
}

# shellcheck disable=SC1091
. ./.env

echo "==> streaming partitions to $OUTDIR"
NAMES=""
for entry in $SIZES $BOOT_AREAS; do
    name="${entry%%:*}"; size="${entry##*:}"
    if [ "$SKIP_LARGE" -eq 1 ] && [[ "$LARGE" == *" $name "* ]]; then
        continue
    fi
    NAMES="$NAMES $name"
    case "$entry" in
        mmcblk0boot*) dev="/dev/block/$name" ;;
        *)            dev="$BYNAME/$name" ;;
    esac
    dump_chunked "$dev" "$size" "$OUTDIR/$name.img"
done

echo "==> hashing on device"
{
    for name in $NAMES; do
        case "$name" in
            mmcblk0boot*) echo "/dev/block/$name" ;;
            *)            echo "$BYNAME/$name" ;;
        esac
    done
} | ./scripts/adb-device.sh --root "sh -c 'while read -r f; do sha256sum \"\$f\"; done'" \
    | tr -d '\r' > "$OUTDIR/device.sha256"

# NOTE: rw-mounted partitions (userdata, cache, log, atv) can legitimately
# mismatch if Android writes to them between the dump and the device-side
# hash. Re-dump the affected partition and re-hash immediately to confirm;
# the block-level image is still a valid (if slightly racy) backup.
echo "==> hashing on host and verifying"
( cd "$OUTDIR" && sha256sum *.img > host.sha256 )

fail=0
while read -r hash path; do
    name="$(basename "$path").img"
    host_hash="$(awk -v n="$name" '$2 == n {print $1}' "$OUTDIR/host.sha256")"
    if [ "$hash" != "$host_hash" ]; then
        echo "    MISMATCH: $name" >&2
        fail=1
    fi
done < "$OUTDIR/device.sha256"

if [ "$fail" -eq 1 ]; then
    echo "error: hash verification failed — do NOT trust this backup" >&2
    exit 1
fi

echo "==> all hashes match — backup verified: $OUTDIR"
