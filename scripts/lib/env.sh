#!/usr/bin/env bash
# lib/env.sh — the one .env loader (sourced by the scripts, never executed).
#
# Why this exists: uart-console.sh and check-tools.sh each hand-rolled their
# own ".env" handling, and they drifted — one let the exported environment win
# over the file, the other let the file win. One loader, one precedence, no
# drift. (adb-device.sh and backup-partitions.sh still source .env bare; they
# predate this loader and are not migrated here.)
#
# Contract:
#   load_env [path]     default path: ./.env
#     - returns 0 when the file is absent (a .env is optional everywhere);
#     - returns non-zero, after explaining why, when it is present but broken:
#       a shell syntax error, or a line that is not KEY=value. This is checked
#       *before* sourcing, because `.` returns only the status of the LAST
#       command in the file — a typo on an earlier line would otherwise pass
#       unnoticed and silently drop the caller into the wrong mode;
#     - values already exported by the caller win over the file (the dotenv
#       convention). Presence-based, not non-empty: an exported, empty
#       `UART_SSH=` means "be local for this run", so it wins too.
#     The caller decides whether a broken .env is fatal (uart-console.sh: yes;
#     check-tools.sh: report and carry on with the exported values).
#
# Usage:
#   # shellcheck source=lib/env.sh
#   . "$(dirname "$0")/lib/env.sh"
#   load_env || exit 1

load_env() {
    local path="${1:-./.env}"
    [ -f "$path" ] || return 0

    # 1. Reject anything the shell would choke on, before it can half-apply.
    #    Keep bash's own message: it carries the file:line the operator needs.
    local syntax
    if ! syntax="$(bash -n "$path" 2>&1)"; then
        echo "error: $path is not valid shell syntax:" >&2
        printf '%s\n' "$syntax" | sed 's/^/  /' >&2
        return 1
    fi

    # 2. Reject what the shell would misread without failing: `UART_SSH = dev`
    #    (space before =) becomes a command, and `UART_SSH=dev pi` becomes
    #    "run `pi`" — either way the variable silently ends up unset and the
    #    caller quietly falls back to local mode.
    local n=0 line name value
    while IFS= read -r line || [ -n "$line" ]; do
        n=$((n + 1))
        case "$line" in
            ''|'#'*|[[:space:]]*'#'*) continue ;;
            *$'\r'*)
                echo "error: $path:$n: CRLF line ending (fix: dos2unix $path)" >&2
                return 1
                ;;
        esac
        case "$line" in
            'export '*) line="${line#export }" ;;
        esac
        case "$line" in
            *=*) ;;
            *)
                echo "error: $path:$n: expected KEY=value, got: $line" >&2
                return 1
                ;;
        esac
        name="${line%%=*}"
        value="${line#*=}"
        case "$name" in
            ''|*[!A-Za-z0-9_]*|[0-9]*)
                echo "error: $path:$n: not a variable name: '$name'" >&2
                return 1
                ;;
        esac
        # A wholly quoted value may contain anything; a bare one may not
        # contain whitespace (that is shell word splitting, not a value).
        case "$value" in
            "'"*"'") ;;
            '"'*'"') ;;
            *[[:space:]]*)
                echo "error: $path:$n: unquoted whitespace in the value — quote it:" >&2
                echo "  $name='$value'" >&2
                return 1
                ;;
        esac
    done < "$path"

    # 3. Source it, then put back whatever the caller had already exported.
    local _e_ssh _e_ssh_v _e_port _e_port_v _e_ldir _e_ldir_v
    _e_ssh="${UART_SSH+set}";            _e_ssh_v="${UART_SSH-}"
    _e_port="${UART_REMOTE_PORT+set}";   _e_port_v="${UART_REMOTE_PORT-}"
    _e_ldir="${UART_REMOTE_LOG_DIR+set}"; _e_ldir_v="${UART_REMOTE_LOG_DIR-}"

    # shellcheck source=/dev/null
    if ! . "$path"; then
        echo "error: $path could not be sourced" >&2
        return 1
    fi

    if [ -n "$_e_ssh" ];  then UART_SSH="$_e_ssh_v"; fi
    if [ -n "$_e_port" ]; then UART_REMOTE_PORT="$_e_port_v"; fi
    if [ -n "$_e_ldir" ]; then UART_REMOTE_LOG_DIR="$_e_ldir_v"; fi
    return 0
}
