#!/bin/bash
# WezTerm's font. manual → internals/wezterm, Font.
#
#   font.sh --list       monospace families, the current one first (tv source)
#   font.sh --preview F  show F in every attached window, unrecorded (tv preview)
#   font.sh --apply F    record F (new windows read it) and show it in open ones
#   font.sh              drop the preview: back to the recorded font (Esc)
#
# Sent as a user var (OSC 1337); wezterm.lua makes it a window override.

STATE="$HOME/.local/state/wezterm/font.txt"
cur=""
[[ -f "$STATE" ]] && read -r cur < "$STATE"

uservar() {
    local sock=() v tty
    v=$(printf '%s' "$1" | base64)
    if [[ "${OS-}" == Windows_NT ]]; then
        printf '\033]1337;SetUserVar=font=%s\007' "$v" | "$HOME/.local/bin/tmux-paint" 2>/dev/null
        return
    fi
    [[ -n "${TMUX:-}" ]] && sock=(-S "${TMUX%%,*}")
    while IFS= read -r tty; do
        [[ "$tty" == /dev/* && -w "$tty" ]] &&
            printf '\033Ptmux;\033\033]1337;SetUserVar=font=%s\007\033\\' "$v" > "$tty" 2>/dev/null
    done < <(tmux "${sock[@]}" list-clients -F '#{pane_tty}' 2>/dev/null | sort -u)
}

# Under WSL these are Windows' own font dirs, never the distro's.
# TRAP: fc-scan over 9P takes ~25 s: cached until a font dir's mtime changes.
families() {
    if [[ "${OS-}" == Windows_NT ]]; then windows_families; return; fi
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

# Monospace: i and W are equally wide. ~1 s, so cached the same way.
windows_families() {
    local key cache="$HOME/.cache/wezterm/fonts.txt"
    key=$(stat -c %Y /c/Windows/Fonts "$HOME/AppData/Local/Microsoft/Windows/Fonts" 2>/dev/null | tr '\n' ' ')
    if [[ "$(head -n1 "$cache" 2>/dev/null)" != "$key" ]]; then
        mkdir -p "${cache%/*}"
        { echo "$key"
          powershell.exe -NoProfile -Command '
            [Console]::OutputEncoding = [Text.Encoding]::UTF8
            Add-Type -AssemblyName System.Drawing
            $g = [Drawing.Graphics]::FromImage((New-Object Drawing.Bitmap 1, 1))
            $t = [Drawing.StringFormat]::GenericTypographic
            foreach ($f in (New-Object Drawing.Text.InstalledFontCollection).Families) {
                if (-not $f.IsStyleAvailable("Regular")) { continue }
                $n = New-Object Drawing.Font $f, 40
                $w = foreach ($c in "i", "W", ".") { [math]::Round($g.MeasureString($c, $n, 9999, $t).Width, 1) }
                if ($w[0] -gt 0 -and $w[0] -eq $w[1] -and $w[1] -eq $w[2]) { $f.Name }
            }' | tr -d '\r'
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
    # The override stays: the reload watch on font.txt does not fire across
    # //wsl.localhost.
    uservar "$id" ;;
*)
    uservar "$cur" ;;
esac
exit 0
