#!/usr/bin/env bash
# Regenerate the files config.nu `source`s, so launching a shell does no setup.
# TRAP: the path is a literal, not XDG_CACHE_HOME, and each file must exist even
# when its tool does not. See internals/provisioning.
set -uo pipefail

INIT_DIR="$HOME/.cache/nushell/init"
mkdir -p "$INIT_DIR"

# Renamed into place, and only when the tool exited 0.
gen_init() {
    local out="$1"; shift
    local tmp="$out.tmp"
    rm -f "$tmp"
    if command -v "$1" > /dev/null 2>&1 && "$@" > "$tmp" 2> /dev/null; then
        mv -f "$tmp" "$out"
    else
        rm -f "$tmp"
        : > "$out"
    fi
}

gen_init "$INIT_DIR/zoxide.nu"      zoxide init nushell
gen_init "$INIT_DIR/television.nu"  tv init nu

exit 0
