#!/bin/bash
# The F5 t w picker over ~/wallpapers. manual → internals/wezterm, Background.
#
#   wallpaper.sh --list       images, the current one first, `off` last
#   wallpaper.sh --preview F  put F behind every window (wezterm-bg F), header below
#   wallpaper.sh --apply F    keep F
#   wallpaper.sh dark|blur|tint ±N  nudge darkness, blur (px) or theme tint (%)
#   wallpaper.sh folder       open ~/wallpapers in the system's file manager
#   wallpaper.sh              put back what the picker opened on (Esc)
#
# A preview IS a wezterm-bg apply, so the state the picker opened on is parked in
# background.orig; empty means there was no image. On Omarchy the list has the
# desktop's wallpapers too, and a kept image becomes the desktop's (not `off`).

DIR="$HOME/.local/state/wezterm"
STATE="$DIR/background.txt"
ORIG="$DIR/background.orig"
WALL="${WALLPAPERS:-$HOME/wallpapers}"
cur="" blur=20 dark=60 tint=0
[[ -f "$STATE" ]] && { read -r cur; read -r blur; read -r dark; read -r tint; } < "$STATE"
tint=${tint:-0}
[[ -f "$DIR/background" ]] || cur=""

id="${2:-}"
id="${id%% (current)}"
DESK="$HOME/.local/bin/wallpaper-desktop"
[[ -x "$DESK" ]] || DESK=""
if [[ -n "$DESK" && "$id" == */* && "$id" != /* && ! -f "$WALL/$id" ]]; then id=$("$DESK" path "$id") || exit 1; fi
[[ "$id" == off || "$id" == "" || "$id" == /* ]] || id="$WALL/$id"
show() { if [[ "$1" == off ]]; then wezterm-bg off; else wezterm-bg "$1"; fi; }
park() { [[ -f "$ORIG" ]] || { [[ -n "$cur" ]] && cat "$STATE" || :; } > "$ORIG"; }
header() { printf 'dark %s  ←/→      blur %spx  shift-←/→      tint %s%%  alt-←/→      folder  ^o\n' "$dark" "$blur" "$tint"; }
case "${1:-}" in
--list)
    [[ -n "$cur" ]] && echo "${cur#"$WALL"/} (current)"
    find "$WALL" -maxdepth 1 -type f \( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' -o -iname '*.gif' -o -iname '*.webp' \) \
        -not -path "$cur" -exec basename {} \; 2>/dev/null | sort
    [[ -z "$DESK" ]] || "$DESK" list
    [[ -n "$cur" ]] && echo off || echo "off (current)" ;;
--preview)
    park
    [[ "$id" == "$cur" ]] || show "$id"
    header
    [[ "$id" == off ]] || magick identify -format '\n%f  %wx%h\n' "$id" 2>/dev/null ;;
--apply)
    rm -f "$ORIG"; [[ "$id" == "$cur" ]] || show "$id"
    [[ -z "$DESK" || "$id" == off ]] || "$DESK" set "$id" < /dev/null ;;
folder) mkdir -p "$WALL"; "$HOME/.local/bin/open" "$WALL" ;;
dark|blur|tint)
    park
    case $1 in dark) v=$dark ;; blur) v=$blur ;; tint) v=$tint ;; esac
    ((v += ${2:-0})); ((v < 0)) && v=0
    wezterm-bg "$1" "$v"
    { read -r _; read -r blur; read -r dark; read -r tint; } < "$STATE"
    header ;;
*)
    [[ -f "$ORIG" ]] || exit 0
    if [[ -s "$ORIG" ]]; then cp "$ORIG" "$STATE"; show "$(head -1 "$ORIG")"; else show off; fi
    rm -f "$ORIG" ;;
esac
exit 0
