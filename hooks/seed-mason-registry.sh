#!/usr/bin/env bash
# Seed mason's package catalogue on a cold machine: lsp.lua never refreshes it (an
# unguarded refresh discarded the first write on an offline launch). Does nothing
# once there is a catalogue; exits 0 on every failure.
set -u

tag=mason
. "$(dirname "$0")/lib.sh"

# A probe sets this to a scratch root.
DATA="${MASON_SEED_DATA_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/nvim/mason}"

if ! command -v nvim >/dev/null 2>&1; then
    warn "nvim is not on PATH — the registry stays unseeded"
    exit 0
fi

seeded() { [ -n "$(ls -A "$DATA/registries" 2>/dev/null)" ]; }
seeded && exit 0

log "cold registry at $DATA — syncing plugins, then seeding"

# A fresh machine has no mason.nvim yet.
if ! nvim --headless "+Lazy! sync" +qa >/dev/null 2>&1; then
    warn "lazy sync failed — mason may not be installed; skipping the seed"
    exit 0
fi

# Lazy-loaded: without this `:MasonUpdate` does not exist, and nvim still exits 0.
if nvim --headless "+Lazy! load mason.nvim" "+MasonUpdate" +qa >/dev/null 2>&1; then
    if seeded; then
        log "registry seeded"
    else
        # The exit code proves nothing: look for the registry.
        warn "MasonUpdate exited 0 but wrote no registry — ensure_installed cannot resolve a server name. Re-run \`nvim --headless +MasonUpdate +qa\` when the network is back"
    fi
else
    warn "MasonUpdate failed (offline?) — the registry is unseeded. Re-run \`nvim --headless +MasonUpdate +qa\` when the network is back"
fi

exit 0
