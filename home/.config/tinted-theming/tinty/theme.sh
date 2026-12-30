#!/bin/bash
# shellcheck disable=SC2154  # baseXX are assigned by `printf -v` from the yaml
# tinty keeps the scheme catalog; this paints a scheme and records the pick.
# manual → internals/tmux, Palette delivery.
#
#   theme.sh             paint the current scheme (tinty hook, tmux attach, Esc)
#   theme.sh --apply ID  paint and record ID, also as its variant's slot (F5 t s)
#   theme.sh --toggle    switch to the other variant's slot: dark <-> light (F5 t t)
#   theme.sh --preview ID  paint ID everywhere, unrecorded; print a swatch
#   theme.sh --list      current, then the curated list of its variant
#   theme.sh --palette ID  baseXX=#hex lines (nvim, theme-desktop)
#
# TRAP: an exec cost ~80 ms on the Mac: builtins only, tmux called once.

DATA="${XDG_DATA_HOME:-$HOME/.local/share}/tinted-theming/tinty"
SLOTS="${XDG_STATE_HOME:-$HOME/.local/state}/tinted-theming"
CONF="${XDG_CONFIG_HOME:-$HOME/.config}/tmux/colors.conf"

# TRAP: tinty 0.35 clones the catalog to scheme-repos/, older ones to repos/.
yaml_of() {
    local f
    for f in "$DATA"/{scheme-repos/schemes,repos/schemes,custom-schemes}/"${1%%-*}/${1#*-}".{yaml,yml}; do
        [[ -f "$f" ]] && { yaml="$f"; return; }
    done
    yaml=""
}
variant_of() {
    local l; variant=dark
    [[ -f "$1" ]] || return
    while IFS= read -r l; do
        [[ "$l" =~ ^variant:[[:space:]]*\"?([a-z]+) ]] && { variant="${BASH_REMATCH[1]}"; return; }
    done < "$1"
}

# `read`, never `$(< f)`, which forks. Two slots, dark and light: F5 t t swaps them.
idre='^base(16|24)-[A-Za-z0-9._-]+$'
readid() { local v=""; [[ -f "$1" ]] && read -r v < "$1"; [[ "$v" =~ $idre ]] || v=""; printf -v "$2" '%s' "$v"; }
cur="" old=""; readid "$DATA/current_scheme" cur
yaml_of "$cur"; variant_of "$yaml"; active="$variant"

mode="${1:-}" id="${2:-}" id="${id%% (*}"  # --list tags the head " (current)"

case "$mode" in
--list)
    [[ -n "$cur" ]] && echo "$cur (current)"
    # themes.txt, in its order: only ids that exist and match the active variant.
    CURATED="${XDG_CONFIG_HOME:-$HOME/.config}/tinted-theming/tinty/themes.txt"
    if [[ -r "$CURATED" ]]; then
        while IFS= read -r id || [[ -n "$id" ]]; do
            id="${id%%#*}" id="${id//[[:space:]]/}"
            [[ "$id" =~ $idre && "$id" != "$cur" ]] || continue
            yaml_of "$id"; [[ -n "$yaml" ]] || continue
            variant_of "$yaml"
            [[ "$variant" == "$active" ]] && echo "$id"
        done < "$CURATED"
    else
        # No curated list: the whole catalog of that variant, in one rg.
        rg -l --sort path "^variant: *\"?$active" "$DATA"/{scheme-repos/schemes,repos/schemes,custom-schemes}/base{16,24} 2>/dev/null |
        while IFS= read -r f; do
            s="${f%/*}" s="${s##*/}-${f##*/}" s="${s%.y*ml}"
            [[ "$s" != "$cur" ]] && echo "$s"
        done
    fi
    exit 0 ;;
--toggle)
    [[ "$active" == light ]] && want=dark || want=light
    # Remember the scheme being left, also one set outside --apply.
    [[ -n "$cur" ]] && { mkdir -p "$SLOTS"; printf '%s\n' "$cur" > "$SLOTS/$active.txt"; }
    readid "$SLOTS/$want.txt" id
    [[ -z "$id" && "$want" == dark ]] && id=base16-gruvbox-material-dark-medium
    [[ -z "$id" && "$want" == light ]] && id=base16-gruvbox-material-light-medium
    mode=--apply ;;
--preview) CONF="${CONF%.conf}.preview.conf" ;;
"") id="$cur" ;;
esac
# Ids from files are checked too: a slot once held raw OSC bytes.
[[ "$id" =~ $idre ]] || { [[ -n "$id" ]] && echo "theme.sh: not a scheme id" >&2; exit 0; }
[[ "$mode" == --apply && "$id" == "$cur" ]] && exit 0

system="${id%%-*}"
yaml_of "$id"; [[ -n "$yaml" ]] || exit 0

# Every `baseXX: "#hex"` becomes a variable `baseXX`.
name="$id" variant="?"
re='^[[:space:]]*base([0-9A-Fa-f]{2}):[[:space:]]*"?(#[0-9A-Fa-f]{6})'
while IFS= read -r l || [[ -n "$l" ]]; do
    if [[ "$l" =~ $re ]]; then
        k="${BASH_REMATCH[1]}"
        k="${k//A/a}" k="${k//B/b}" k="${k//C/c}" k="${k//D/d}" k="${k//E/e}" k="${k//F/f}"
        printf -v "base$k" '%s' "${BASH_REMATCH[2]}"
    elif [[ "$l" =~ ^(name|variant):[[:space:]]*\"?([^\"]*) ]]; then
        printf -v "${BASH_REMATCH[1]}" '%s' "${BASH_REMATCH[2]}"
    fi
done < "$yaml"
# A scheme that did not parse must never overwrite a good conf.
[[ -z "${base00:-}" || -z "${base05:-}" || -z "${base02:-}" || -z "${base03:-}" ]] && exit 0

[[ "$mode" == --palette ]] && { echo "variant=$variant"; for v in $(compgen -A variable base); do echo "$v=${!v}"; done; exit 0; }

# WezTerm's wallpaper tint: the `bg` user var below recolours open windows at
# once; this file seeds new ones. Not the file alone: a reload takes ~700 ms.
tbg="${XDG_STATE_HOME:-$HOME/.local/state}/wezterm/theme-bg"
if [[ "$mode" != --preview ]]; then
    [[ -f "$tbg" ]] && IFS= read -r oldbg < "$tbg"
    [[ "${oldbg:-}" == "$base00" ]] || { mkdir -p "${tbg%/*}"; printf '%s\n' "$base00" > "$tbg"; }
fi

# The inactive panes' foreground, blended 45% into the background. A COLOUR: tmux
# styles have no percentage and `dim` emits nothing.
mix45() {
    local h="${1#\#}" g="${2#\#}" o="" i
    for i in 0 2 4; do
        printf -v o '%s%02x' "$o" $(( (0x${h:i:2} * 55 + 0x${g:i:2} * 45) / 100 ))
    done
    printf -v "$3" '#%s' "$o"
}
mix45 "$base05" "$base00" dim

# Only styles, never formats: tmux.conf owns the bar's shape.
conf="# Generated by theme.sh — do not edit (scheme: $id)
set -g status-style 'bg=default,fg=$base03'
set -g message-style 'bg=$base02,fg=$base05'
set -g message-command-style 'bg=$base02,fg=$base05'
setw -g window-status-style 'bg=default,fg=$base03'
setw -g window-status-current-style 'fg=$base0d'
setw -g window-status-activity-style 'bg=default,fg=$base0a'
setw -g mode-style 'bg=$base02,fg=$base05'
setw -g pane-border-style 'fg=$base01'
setw -g pane-active-border-style 'fg=$base04'
setw -g window-style 'fg=$dim,bg=terminal'
setw -g window-active-style 'fg=terminal,bg=terminal'"
if [[ -n "$CONF" ]]; then
    [[ -f "$CONF" ]] && IFS= read -r -d '' old < "$CONF"
    [[ "$conf"$'\n' == "$old" ]] || { mkdir -p "${CONF%/*}"; printf '%s\n' "$conf" > "$CONF"; }
fi

# OSC 4 slots 0-15, 18 = base01 (the gauges' empty cells), then 10/11/12.
# TRAP: ESC as a character, never through `printf %b`, which doubled a backslash.
E=$'\033' ST=$'\033\\' seq="" i=0
for c in "$base00" "$base08" "$base0b" "$base0a" "$base0d" "$base0e" "$base0c" "$base05" \
         "$base03" "$base08" "$base0b" "$base0a" "$base0d" "$base0e" "$base0c" "${base07:-$base05}"; do
    seq+="$E]4;$i;$c$ST"; i=$((i + 1))
done
seq+="$E]4;18;$base01$ST$E]10;$base05$ST$E]11;$base00$ST$E]12;$base05$ST"
seq+="$E]1337;SetUserVar=bg=$(printf '%s' "$base00" | base64)$ST"

# As tmux passthrough into each client's active pane: a raw write to the tty
# lands inside tmux's own escape stream.
# TRAP: `$TMUX` names the CALLING shell's server.
pt="${E}Ptmux;${seq//$E/$E$E}${E}\\"
sock=(); [[ -n "${TMUX:-}" ]] && sock=(-S "${TMUX%%,*}")
src=(); [[ -n "$CONF" ]] && src=(source-file "$CONF" \;)
if [[ "${OS-}" == Windows_NT ]]; then
    # No pane tty there: tmux-paint reaches the terminal itself.
    [[ -z "$CONF" ]] || tmux "${sock[@]}" source-file "$CONF" 2>/dev/null
    printf '%s' "$seq" | "$HOME/.local/bin/tmux-paint" 2>/dev/null
else
while IFS= read -r tty; do
    [[ "$tty" == /dev/* && -w "$tty" ]] && printf '%s' "$pt" > "$tty" 2>/dev/null
done < <(tmux "${sock[@]}" "${src[@]}" list-clients -F '#{pane_tty}' 2>/dev/null | sort -u)
fi

# Omarchy's desktop follows. setsid: fzf kills its preview's process group.
# THEME_DESKTOP=0 is Omarchy's own hook calling, the desktop has changed already.
desk="$HOME/.local/bin/theme-desktop"
if [[ -x "$desk" && "${THEME_DESKTOP:-1}" != 0 ]]; then
    case "$mode" in
    --preview|--apply)
        { echo "variant=$variant"; for v in ${!base@}; do echo "$v=${!v}"; done; } |
            setsid "$desk" "${mode#--}" "$id" > /dev/null 2>&1 & ;;
    "") [[ -e "${XDG_RUNTIME_DIR:-/tmp}/theme-desktop/previewing" ]] &&
            setsid "$desk" restore < /dev/null > /dev/null 2>&1 & ;;
    esac
fi

case "$mode" in
--apply)
    # As tinty would. No `tinty apply`: late enough to revert a quick second F5 t t.
    printf '%s\n' "$id" > "$DATA/current_scheme"
    mkdir -p "$SLOTS"; printf '%s\n' "$id" > "$SLOTS/${variant:-dark}.txt" ;;
--preview)
    rgb() { local h="${1#\#}"; printf -v "$2" '\033[38;2;%d;%d;%dm' "0x${h:0:2}" "0x${h:2:2}" "0x${h:4:2}"; }
    R=$'\033[0m'; rgb "$base05" HI; rgb "$base03" DIM
    printf '%s\033[1m%s%s  %s(%s · %s)%s\n\n%s── palette ──────────────────────%s\n' \
        "$HI" "$name" "$R" "$DIM" "$system" "$variant" "$R" "$DIM" "$R"
    keys=(00 01 02 03 04 05 06 07 08 09 0a 0b 0c 0d 0e 0f)
    [[ "$system" == base24 ]] && keys+=(10 11 12 13 14 15 16 17)
    for i in "${!keys[@]}"; do
        v="base${keys[i]}" v="${!v:-#000000}"; rgb "$v" C
        (( i % 2 )) && printf '   ' || printf ' '
        printf '%s████%s %s%s%s %s%s%s' "$C" "$R" "$HI" "${keys[i]}" "$R" "$DIM" "$v" "$R"
        (( i % 2 )) && echo
    done ;;
esac
exit 0
