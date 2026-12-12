#!/usr/bin/env bash
# uart-console.sh — open the projector's serial console with logging.
#
# Two transports, picked from .env or the CLI:
#   local  — the first available /dev/ttyUSB* adapter on this machine
#   remote — the adapter sits on a Raspberry Pi; picocom runs there under
#            ssh and its receive-only -g log is pulled back into uart-logs/
# Both run 115200 8N1 (the ttyAMA0 console, see docs/UART-PREP.md) and log
# every session to uart-logs/ (gitignored — raw captures may contain
# device-specific data; sanitize before archiving to artifacts/captures/).
#
# Usage:
#   ./scripts/uart-console.sh              # first ttyUSB*, 115200
#   ./scripts/uart-console.sh /dev/ttyUSB1
#   ./scripts/uart-console.sh --baud 57600
#   ./scripts/uart-console.sh --local      # ignore UART_SSH, use this PC
#   ./scripts/uart-console.sh --ssh dev-pi
#
# Remote mode reads three optional keys from ./.env (see .env.example):
#   UART_SSH             ssh target (alias or user@host); empty => local mode
#   UART_REMOTE_PORT     serial device on that host; empty => probe
#                        ttyUSB0, ttyUSB1, ttyAMA0, serial0
#   UART_REMOTE_LOG_DIR  where the remote log waits; default /tmp
# The remote log path is printed before the session starts, so a link that
# dies mid-session still leaves a file that can be pulled back by hand.
#
# Wiring reminder (docs/UART-PREP.md): 3.3 V adapter ONLY, GND connected
# first, adapter VCC never connected. All interaction is READ-ONLY:
# no U-Boot setenv/saveenv/mw/gzwrite/otpwrite, no device writes.
#
# picocom escape: Ctrl-a Ctrl-x to exit.
# Requires: picocom or minicom (run ./scripts/check-tools.sh first), plus
# ssh and scp on this machine for remote mode.

set -euo pipefail
# Resolve $0 through symlinks *before* the cd: `-h` and the lib/env.sh lookup
# below both need the real script directory, not the directory the operator
# happened to call it from.
SELF="$(readlink -f "$0" 2>/dev/null || printf '%s' "$0")"
SCRIPT_DIR="$(cd "$(dirname "$SELF")" && pwd)"
cd "$SCRIPT_DIR/.."

BAUD=115200
PORT=""
CLI_TARGET=""
FORCE_LOCAL=0
while [ $# -gt 0 ]; do
    case "$1" in
        --baud) BAUD="${2:?--baud needs a value}"; shift 2 ;;
        --local) FORCE_LOCAL=1; shift ;;
        --ssh) CLI_TARGET="${2:?--ssh needs a target}"; shift 2 ;;
        -h|--help) sed -n '2,33p' "$SELF"; exit 0 ;;
        *) PORT="$1"; shift ;;
    esac
done

# .env is optional: local mode needs nothing from it. A .env that is present
# but broken is reported and fatal here — a typo there would otherwise
# silently drop the operator back to the local adapter. Values already
# exported by the caller win over .env (dotenv convention), so a one-off
# `UART_SSH=other ./scripts/uart-console.sh` needs no edit to the shared file.
# shellcheck source=lib/env.sh
. "$SCRIPT_DIR/lib/env.sh"
load_env || exit 1

# Transport resolution: --local > --ssh <target> > UART_SSH > local adapter.
TARGET=""
if [ "$FORCE_LOCAL" -eq 0 ]; then
    if [ -n "$CLI_TARGET" ]; then
        TARGET="$CLI_TARGET"
    elif [ -n "${UART_SSH:-}" ]; then
        TARGET="$UART_SSH"
    fi
fi

shquote() {
    # Quote for the remote shell only when the value needs it, so the command
    # we print stays readable: paths and baud rates are normally bare.
    case "$1" in
        ''|*[!A-Za-z0-9/._:@%+=-]*)
            local escaped="${1//\'/\'\\\'\'}"
            printf "'%s'" "$escaped"
            ;;
        *) printf '%s' "$1" ;;
    esac
}

local_session() {
    # Pick the first available USB serial adapter if none was given.
    if [ -z "$PORT" ]; then
        local dev
        for dev in /dev/ttyUSB*; do
            [ -e "$dev" ] || continue
            PORT="$dev"
            break
        done
    fi

    if [ -z "$PORT" ] || [ ! -e "$PORT" ]; then
        echo "error: no /dev/ttyUSB* adapter found — is the CP2102 plugged in?" >&2
        echo "       (adapter wired to a Raspberry Pi? set UART_SSH in .env)" >&2
        exit 1
    fi

    # Access check with an actionable hint (group changes need re-login).
    if [ ! -r "$PORT" ] || [ ! -w "$PORT" ]; then
        echo "error: cannot open $PORT: permission denied" >&2
        ls -l "$PORT" >&2
        local group
        group="$(stat -c %G "$PORT")"
        if ! id -nG "$USER" | tr ' ' '\n' | grep -qx "$group"; then
            echo "hint: sudo usermod -aG $group \$USER  (then log out and back in," >&2
            echo "      or run 'newgrp $group' in this shell)" >&2
        fi
        exit 1
    fi

    mkdir -p uart-logs
    local log
    log="uart-logs/uart-$(date +%Y%m%d-%H%M%S).log"

    if command -v picocom >/dev/null 2>&1; then
        echo "port: $PORT  baud: $BAUD  log: $log"
        echo "exit with Ctrl-a Ctrl-x"
        exec picocom -b "$BAUD" -g "$log" "$PORT"
    elif command -v minicom >/dev/null 2>&1; then
        echo "port: $PORT  baud: $BAUD  log: $log"
        echo "exit with Ctrl-a x"
        exec minicom -D "$PORT" -b "$BAUD" -C "$log"
    else
        echo "error: neither picocom nor minicom found (see ./scripts/check-tools.sh)" >&2
        exit 1
    fi
}

# BatchMode + ConnectTimeout: a probe must fail fast instead of waiting for
# a password that nobody is there to type.
probe() {
    ssh -o BatchMode=yes -o ConnectTimeout=5 "$TARGET" "$@"
}

remote_session() {
    if ! command -v ssh >/dev/null 2>&1 || ! command -v scp >/dev/null 2>&1; then
        echo "error: remote mode needs ssh and scp here (see ./scripts/check-tools.sh)" >&2
        exit 1
    fi

    # 1. Which terminal program does the far end have?
    local tool
    if ! tool="$(probe 'command -v picocom >/dev/null 2>&1 && echo picocom || { command -v minicom >/dev/null 2>&1 && echo minicom || echo MISSING; }')"; then
        echo "error: cannot reach $TARGET over ssh (BatchMode probe failed — is the RPi up and is the key authorized?)" >&2
        exit 1
    fi
    case "$tool" in
        *minicom*) tool=minicom ;;
        *picocom*) tool=picocom ;;
        *)
            echo "error: picocom/minicom not found on $TARGET (install picocom there)" >&2
            exit 1
            ;;
    esac

    # 2. Which serial device? Only probe when .env does not pin it.
    local port="${UART_REMOTE_PORT:-}"
    if [ -z "$port" ]; then
        # tail -1: a chatty ~/.bashrc on the far end would otherwise prefix the
        # device path with banner text and produce a bogus device argument.
        port="$(probe 'for p in /dev/ttyUSB0 /dev/ttyUSB1 /dev/ttyAMA0 /dev/serial0; do if [ -e "$p" ]; then printf "%s\n" "$p"; break; fi; done' 2>/dev/null | tail -1 || true)"
    fi
    if [ -z "$port" ]; then
        echo "error: no serial device found on $TARGET (set UART_REMOTE_PORT in .env)" >&2
        exit 1
    fi

    local ts logdir remote_log log
    ts="$(date +%Y%m%d-%H%M%S)"
    logdir="${UART_REMOTE_LOG_DIR:-/tmp}"
    # The remote path is also an scp argument, where we cannot shell-quote it;
    # keep it boring enough that picocom, rm and scp all see the same path.
    case "$logdir" in
        *[!A-Za-z0-9/._-]*)
            echo "error: UART_REMOTE_LOG_DIR must be a plain path (letters, digits, / . _ -): '$logdir'" >&2
            exit 1
            ;;
    esac
    remote_log="$logdir/uart-$ts.log"
    mkdir -p uart-logs
    log="uart-logs/uart-$ts.log"

    # 3. picocom creates the logfile but not its directory: make it now, so a
    #    missing dir fails here with a named error instead of killing picocom.
    if ! probe "mkdir -p $(shquote "$logdir")" >/dev/null 2>&1; then
        echo "error: cannot create $logdir on $TARGET (check permissions there, or set UART_REMOTE_LOG_DIR in .env)" >&2
        exit 1
    fi

    echo "transport: ssh $TARGET  port: $port  baud: $BAUD"
    echo "log: $log  (remote copy: $remote_log)"
    if [ "$tool" = minicom ]; then
        echo "exit with Ctrl-a x"
    else
        echo "exit with Ctrl-a Ctrl-x"
    fi

    # 4. Interactive session: -t because picocom needs a pty, and BatchMode
    #    stays off here so ssh can authenticate normally.
    local rc=0
    if [ "$tool" = minicom ]; then
        ssh -t "$TARGET" "minicom -D $(shquote "$port") -b $(shquote "$BAUD") -C $(shquote "$remote_log")" || rc=$?
    else
        ssh -t "$TARGET" "picocom -b $(shquote "$BAUD") -g $(shquote "$remote_log") $(shquote "$port")" || rc=$?
    fi

    # 5. Pull the receive-only log, then drop the remote copy. A failed pull
    #    leaves the file on the far end; name it and the recovery command.
    #    Neither step may abort the script: the session's status is what the
    #    operator needs back.
    if scp -q "$TARGET:$remote_log" "$log"; then
        if ! chmod 600 "$log"; then
            echo "warning: could not chmod 600 $log" >&2
        fi
        probe "rm -f $(shquote "$remote_log")" >/dev/null 2>&1 || true
    else
        echo "warning: could not pull $remote_log from $TARGET" >&2
        echo "  recover with: scp '$TARGET:$remote_log' '$(pwd)/$log'" >&2
    fi

    exit "$rc"
}

if [ -n "$TARGET" ]; then
    # A target is an ssh destination, never an option: `UART_SSH=-oProxyCommand=…`
    # would otherwise be parsed by ssh as a flag.
    case "$TARGET" in
        -*) echo "error: UART_SSH must be an ssh destination (host or user@host), not an option: '$TARGET'" >&2 ; exit 1 ;;
    esac
    if [ -n "$PORT" ]; then
        echo "error: a positional port applies to local mode — use --local for a local adapter, or UART_REMOTE_PORT in .env for the remote device" >&2
        exit 1
    fi
    remote_session
else
    local_session
fi
