#!/bin/bash
# deploy hook — join the cockpit to an Omarchy desktop; elsewhere a no-op.
# bindings.lua stays the user's file: it gets one require line, once. The
# Omarchy event hooks are plain files under home/.config/omarchy/hooks.
set -u
[ -d "${OMARCHY_PATH:-/usr/share/omarchy}" ] && command -v pacman > /dev/null || exit 0
warn() { printf '\033[1;33m!!\033[0m omarchy: %s\n' "$*" >&2; }

bindings="$HOME/.config/hypr/bindings.lua"
line='require("hypr.dotfiles")'
[ -f "$bindings" ] || : > "$bindings"
grep -Fqx "$line" "$bindings" || printf '\n%s\n' "$line" >> "$bindings"

# The Shard submenu goes at the top of the menu file, between its two markers;
# the rest of the file is yours.
menu="$HOME/.config/omarchy/extensions/omarchy-menu.jsonc"
ours="$(cd "$(dirname "$0")/.." && pwd)/omarchy/menu.jsonc"
mkdir -p "${menu%/*}"; [ -s "$menu" ] || printf '{\n}\n' > "$menu"
new=$(sed '/>>> \.files/,/<<< \.files/d' "$menu" | awk -v f="$ours" '
    { print } !done && /^[[:space:]]*\{/ { while ((getline l < f) > 0) print l; done = 1 }')
[ "$new" = "$(cat "$menu")" ] || printf '%s\n' "$new" > "$menu"

# foot sits flush with its window at WezTerm's size, so both share the cell
# hypr/dotfiles.lua computes the gaps from. Only Omarchy's own default
# is replaced: foot.ini is a file `omarchy font set` writes, and yours.
foot="$HOME/.config/foot/foot.ini"
[ ! -f "$foot" ] || ! grep -qx 'pad=14x14' "$foot" || sed -i 's/^pad=14x14$/pad=0x0/; s/^\(font=[^,]*:size=\)9$/\110.5/' "$foot"

# Closing Spotify's window keeps the music playing. The setting lives in a file
# Spotify writes per account, so it exists after the first login, and a running
# Spotify would write its own copy back.
if ! pgrep -x spotify > /dev/null; then
    for prefs in "$HOME"/.config/spotify/Users/*/prefs; do
        [ ! -f "$prefs" ] || grep -q '^ui\.minimize_to_tray=' "$prefs" || echo 'ui.minimize_to_tray=true' >> "$prefs"
    done
fi

# The terminal follows the desktop's wallpaper (wallpaper-desktop follow).
systemctl --user daemon-reload
systemctl --user enable --now --quiet wallpaper-desktop.path || warn "the wallpaper watch did not start"

# The dock stays out of sight until the pointer reaches its edge, unless you
# have chosen a setting for it yourself.
jq -e '.dock.visibility' "$HOME/.config/omarchy/shell.json" > /dev/null 2>&1 \
    || omarchy dock visibility hidden > /dev/null || warn "the dock could not be hidden"

# The sphere, a plugin of ours, has to be switched on once; a later choice is yours.
state="${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles"; mkdir -p "$state"
if [ ! -e "$state/sphere.on" ]; then
    omarchy-shell -q shell rescanPlugins
    omarchy plugin enable shard.sphere > /dev/null && omarchy bar put shard.sphere --section centerEnd --index 0 > /dev/null && : > "$state/sphere.on" || warn "the sphere could not be switched on"
fi

# First deploy only: later the theme-set hook keeps the palette in step, and
# running it here would undo an F5 t s pick on every deploy.
data="${XDG_DATA_HOME:-$HOME/.local/share}/tinted-theming/tinty"
[ -s "$data/current_scheme" ] || bash "$HOME/.config/omarchy/hooks/theme-set.d/50-dotfiles" \
    || warn "the Omarchy theme could not be read"

if [ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]; then
    hyprctl reload > /dev/null
    err=$(hyprctl configerrors 2> /dev/null | grep -v '^no errors$' | grep .)
    [ -z "$err" ] || warn "Hyprland reports: $err"
fi
exit 0
