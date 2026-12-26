#!/usr/bin/env bash
# One plugin set for every Claude profile. Plugins are installed once, but
# `enabledPlugins` and `extraKnownMarketplaces` live in each profile's copied
# settings.json: write the union back to all. Enabled anywhere wins; nothing else
# in the file is touched.
set -u

tag=claude-plugins
. "$(dirname "$0")/lib.sh"

if ! command -v jq > /dev/null 2>&1; then
    warn "jq is not on PATH — plugin sets stay unsynced (install jq, then re-run \`rr\`)"
    exit 0
fi

files=()
for f in "$HOME/.claude/settings.json" "$HOME"/.claude/*/settings.json; do
    [ -f "$f" ] || continue
    jq -e . "$f" > /dev/null 2>&1 || { warn "~${f#$HOME} is not valid JSON — skipped"; continue; }
    files+=("$f")
done
[ "${#files[@]}" -ge 2 ] || exit 0

union=$(jq -s '{
    enabledPlugins: (map(.enabledPlugins // {}) | add // {}
        | with_entries(.value = true)),
    extraKnownMarketplaces: (map(.extraKnownMarketplaces // {}) | add // {})
}' "${files[@]}") || { warn "jq failed computing the union — nothing written"; exit 0; }

for f in "${files[@]}"; do
    out=$(jq --argjson u "$union" '. + $u' "$f") || { warn "jq failed on ~${f#$HOME} — left alone"; continue; }
    put_settings "$f" "$out" synced
done

exit 0
