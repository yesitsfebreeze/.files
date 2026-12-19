#!/bin/bash
# The `font` channel of the F5 s c overlay. WezTerm owns the font; this tells it
# which. manual → internals/wezterm, Font.
#
#   font.sh --list       monospace families, the current one first (tv source)
#   font.sh --preview F  show F in every attached window, unrecorded (tv preview)
#   font.sh --apply F    record F (new windows read it) and show it in open ones
#   font.sh              drop the preview: back to the recorded font (Esc)
#
# The preview is OSC 1337 SetUserVar sent as tmux passthrough via each
# client's active pane (allow-passthrough in tmux.conf); wezterm.lua turns it into a
# per-window override. An empty value clears the override.

STATE="$HOME/.local/state/wezterm/font.txt"
cur=""
[[ -f "$STATE" ]] && read -r cur < "$STATE"

uservar() {
    local sock=() v tty
    v=$(printf '%s' "$1" | base64)
    [[ -n "${TMUX:-}" ]] && sock=(-S "${TMUX%%,*}")
    while IFS= read -r tty; do
        [[ "$tty" == /dev/* && -w "$tty" ]] &&
            printf '\033Ptmux;\033\033]1337;SetUserVar=font=%s\007\033\\' "$v" > "$tty" 2>/dev/null
    done < <(tmux "${sock[@]}" list-clients -F '#{pane_tty}' 2>/dev/null | sort -u)
}

# Monospace families WezTerm can load. Under WSL WezTerm is a Windows program,
# so the list is Windows' own font dirs (system and per user), never the
# distro's fontconfig — that offered DejaVu Sans Mono, which Windows lacks.
# TRAP: fc-scan of those dirs over 9P takes ~25 s, so the result is cached
# and rescanned only when a font dir's mtime changes (a font installed).
families() {
    if ! grep -qi microsoft /proc/sys/kernel/osrelease 2>/dev/null; then
        fc-list :spacing=mono family | while IFS=, read -r f _; do echo "$f"; done
        return
    fi
    local up dirs key cache="$HOME/.cache/wezterm/fonts.txt"
    up=$(cd /mnt/c && /mnt/c/Windows/System32/cmd.exe /c 'echo %LOCALAPPDATA%' 2>/dev/null | tr -d '\r')
    dirs=(/mnt/c/Windows/Fonts "$(wslpath -u "$up")/Microsoft/Windows/Fonts")
    key=$(stat -c %Y "${dirs[@]}" 2>/dev/null | tr '\n' ' ')
    if [[ "$(head -n1 "$cache" 2>/dev/null)" != "$key" ]]; then
        mkdir -p "${cache%/*}"
        { echo "$key"
          find "${dirs[@]}" -maxdepth 1 -iregex '.*\.\(ttf\|otf\|ttc\)' -print0 2>/dev/null \
            | xargs -0 fc-scan --format '%{spacing} %{family[0]}\n' 2>/dev/null \
            | sed -n 's/^100 //p' | sort -u
        } > "$cache.tmp" && mv "$cache.tmp" "$cache"
    fi
    tail -n +2 "$cache"
}

id="${2:-}"
id="${id%% (current)}"
case "${1:-}" in
--list)
    [[ -n "$cur" ]] && echo "$cur (current)"
    families | while IFS= read -r f; do
        [[ "$f" == .* || "$f" == *Emoji* || "$f" == "$cur" ]] || echo "$f"
    done | sort -u ;;
--preview)
    uservar "$id"
    printf '%s\n\n' "$id"
    printf '%s\n' 'The quick brown fox jumps over the lazy dog' \
        '0O o 1lI| {}[]() <= >= != -> => :: ~/ --' \
        'fn main() { let x = vec![1, 2, 3]; }' \
        '         ' ;;
--apply)
    mkdir -p "${STATE%/*}"
    printf '%s\n' "$id" > "$STATE"
    # The pick stays as the open windows' override too: their reload watch on
    # font.txt does not fire across //wsl.localhost, so clearing it would
    # snap them back to the old font until restart. New windows read font.txt.
    uservar "$id" ;;
*)
    uservar "$cur" ;;
esac
exit 0
