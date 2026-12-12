#!/usr/bin/env bash
# check-tools.sh — verify the host has everything the repo's scripts need.
set -u
# Resolve $0 through symlinks first, and load the shared .env loader before the
# cd, so the loader path and ./.env can never disagree about where we are.
SELF="$(readlink -f "$0" 2>/dev/null || printf '%s' "$0")"
SCRIPT_DIR="$(cd "$(dirname "$SELF")" && pwd)"
# shellcheck source=lib/env.sh
. "$SCRIPT_DIR/lib/env.sh"
cd "$SCRIPT_DIR/.." || exit 1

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

# Remote UART host (scripts/uart-console.sh remote mode). .env is optional and
# shares one loader with that script, so both see the same target and the same
# precedence (an exported UART_SSH wins over the file). A broken .env is
# reported here but is NOT a missing tool: this check stays exit 0 so an ADB-only
# workflow is not blocked by a UART config typo.
if ! load_env; then
    printf '%-14s %s\n' .env "BAD (could not be read; see the error above)"
fi

if [ -n "${UART_SSH:-}" ]; then
    case "$UART_SSH" in
        -*) printf '%-14s %s\n' "uart@$UART_SSH" "BAD (must be host or user@host, not an option)"
            UART_SSH="" ;;
    esac
fi
if [ -n "${UART_SSH:-}" ]; then
    # ssh/scp run locally; the serial terminal runs on the far end.
    local_ssh=1
    for tool in ssh scp; do
        if command -v "$tool" >/dev/null 2>&1; then
            printf '%-14s %s\n' "$tool" OK
        else
            printf '%-14s %s\n' "$tool" "MISSING (needed for UART_SSH)"
            missing=1
            [ "$tool" = ssh ] && local_ssh=0
        fi
    done

    if [ "$local_ssh" -eq 0 ]; then
        # Probing without ssh would fail for the wrong reason, so do not.
        printf '%-14s %s\n' "uart@$UART_SSH" "NOT PROBED (no local ssh)"
    else
        # One BatchMode probe so an unreachable RPi fails fast instead of
        # waiting for a password nobody is there to type. UART_SSH is an
        # address, so it is only ever echoed as the "uart@<target>" label the
        # operator chose.
        if remote="$(ssh -o BatchMode=yes -o ConnectTimeout=5 "$UART_SSH" \
            'command -v picocom >/dev/null 2>&1 && echo picocom || { command -v minicom >/dev/null 2>&1 && echo minicom || echo MISSING; }' \
            2>/dev/null)"; then
            case "$remote" in
                *minicom*) status='minicom OK' ;;
                *picocom*) status='picocom OK' ;;
                *) status='MISSING (install picocom on the RPi)' ;;
            esac
        else
            # Reported, not fatal: a powered-down RPi is not a broken workstation.
            status='UNREACHABLE (ssh probe failed — is the RPi up?)'
        fi
        printf '%-14s %s\n' "uart@$UART_SSH" "$status"
    fi
fi

if [ "$missing" -eq 1 ]; then
    echo
    echo "Install the missing tools before using the other scripts."
    echo "Debian/Fedora hints: adb -> 'adb'/'android-tools', dtc -> 'device-tree-compiler'."
    exit 1
fi
