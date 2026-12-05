#!/usr/bin/env bash
# adb-device.sh — single entry point for talking to the projector over ADB.
#
# Loads the device endpoint from .env (see .env.example), connects if needed,
# and runs a shell command on the device. All commands are expected to be
# READ-ONLY: this repo's safety rules forbid any write to the device.
#
# Usage:
#   ./scripts/adb-device.sh 'uname -a'           # run as the shell user (uid 2000)
#   ./scripts/adb-device.sh --root 'cat /proc/cmdline'
#                                                # run through the vendor 'su 0'
#   ./scripts/adb-device.sh --root --raw 'cat /dev/block/.../by-name/boot' > boot.img
#                                                # stream raw bytes (adb exec-out)
#
# Requires: adb (run ./scripts/check-tools.sh first).

set -euo pipefail
cd "$(dirname "$0")/.."

if ! command -v adb >/dev/null 2>&1; then
    echo "error: adb not found on PATH (see ./scripts/check-tools.sh)" >&2
    exit 1
fi

if [ ! -f .env ]; then
    echo "error: .env missing — copy .env.example to .env and set DEVICE" >&2
    exit 1
fi
# shellcheck disable=SC1091
. ./.env
: "${DEVICE:?DEVICE is not set in .env}"

ROOT=0
RAW=0
while [ $# -gt 0 ]; do
    case "$1" in
        --root) ROOT=1; shift ;;
        --raw)  RAW=1;  shift ;;
        --) shift; break ;;
        *) break ;;
    esac
done

if [ $# -lt 1 ]; then
    sed -n '2,17p' "$0"
    exit 1
fi
CMD="$*"

adb connect "$DEVICE" >/dev/null

if [ "$RAW" -eq 1 ]; then
    if [ "$ROOT" -eq 1 ]; then
        exec adb -s "$DEVICE" exec-out "su 0 $CMD"
    else
        exec adb -s "$DEVICE" exec-out "$CMD"
    fi
else
    if [ "$ROOT" -eq 1 ]; then
        exec adb -s "$DEVICE" shell "su 0 $CMD"
    else
        exec adb -s "$DEVICE" shell "$CMD"
    fi
fi
