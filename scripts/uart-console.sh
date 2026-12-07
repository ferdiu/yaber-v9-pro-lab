#!/usr/bin/env bash
# uart-console.sh — open the projector's serial console with logging.
#
# Picks the first available /dev/ttyUSB* adapter and starts picocom at
# 115200 8N1 (the ttyAMA0 console, see docs/UART-PREP.md). Every session
# is logged to uart-logs/ (gitignored — raw captures may contain
# device-specific data; sanitize before archiving to artifacts/captures/).
#
# Usage:
#   ./scripts/uart-console.sh            # first ttyUSB*, 115200
#   ./scripts/uart-console.sh /dev/ttyUSB1
#   ./scripts/uart-console.sh --baud 57600
#
# Wiring reminder (docs/UART-PREP.md): 3.3 V adapter ONLY, GND connected
# first, adapter VCC never connected. All interaction is READ-ONLY:
# no U-Boot setenv/saveenv/mw/gzwrite/otpwrite, no device writes.
#
# picocom escape: Ctrl-a Ctrl-x to exit.
# Requires: picocom or minicom (run ./scripts/check-tools.sh first).

set -euo pipefail
cd "$(dirname "$0")/.."

BAUD=115200
PORT=""
while [ $# -gt 0 ]; do
    case "$1" in
        --baud) BAUD="${2:?--baud needs a value}"; shift 2 ;;
        -h|--help) sed -n '2,20p' "$0"; exit 0 ;;
        *) PORT="$1"; shift ;;
    esac
done

# Pick the first available USB serial adapter if none was given.
if [ -z "$PORT" ]; then
    for dev in /dev/ttyUSB*; do
        [ -e "$dev" ] || continue
        PORT="$dev"
        break
    done
fi

if [ -z "$PORT" ] || [ ! -e "$PORT" ]; then
    echo "error: no /dev/ttyUSB* adapter found — is the CP2102 plugged in?" >&2
    exit 1
fi

# Access check with an actionable hint (group changes need re-login).
if [ ! -r "$PORT" ] || [ ! -w "$PORT" ]; then
    echo "error: cannot open $PORT: permission denied" >&2
    ls -l "$PORT" >&2
    group="$(stat -c %G "$PORT")"
    if ! id -nG "$USER" | tr ' ' '\n' | grep -qx "$group"; then
        echo "hint: sudo usermod -aG $group \$USER  (then log out and back in," >&2
        echo "      or run 'newgrp $group' in this shell)" >&2
    fi
    exit 1
fi

mkdir -p uart-logs
LOG="uart-logs/uart-$(date +%Y%m%d-%H%M%S).log"

if command -v picocom >/dev/null 2>&1; then
    echo "port: $PORT  baud: $BAUD  log: $LOG"
    echo "exit with Ctrl-a Ctrl-x"
    exec picocom -b "$BAUD" -g "$LOG" "$PORT"
elif command -v minicom >/dev/null 2>&1; then
    echo "port: $PORT  baud: $BAUD  log: $LOG"
    echo "exit with Ctrl-a x"
    exec minicom -D "$PORT" -b "$BAUD" -C "$LOG"
else
    echo "error: neither picocom nor minicom found (see ./scripts/check-tools.sh)" >&2
    exit 1
fi
