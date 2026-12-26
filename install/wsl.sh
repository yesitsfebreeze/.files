# shellcheck shell=sh
# WSL: the environment runs in the distro, Windows only runs WezTerm. Sourced by
# dotfiles.sh. Detected by the kernel: sudo and cron carry no $WSL_DISTRO_NAME.
is_wsl() { grep -qi microsoft /proc/sys/kernel/osrelease 2>/dev/null; }

# The Windows profile dir as a WSL path. cmd refuses a UNC working directory,
# and the Windows PATH is not appended (wsl_host): full path, from /mnt/c.
win_home() {
    _w=$(cd /mnt/c && /mnt/c/Windows/System32/cmd.exe /c 'echo %USERPROFILE%' 2>/dev/null | tr -d '\r')
    [ -n "$_w" ] && wslpath -u "$_w"
}

# Every deploy: wezterm.lua to where WezTerm on Windows reads it.
wsl_wezterm() {
    _wh=$(win_home) || { warn "wezterm: no Windows profile dir"; return; }
    [ -d "$_wh" ] || { warn "wezterm: no Windows profile dir"; return; }
    mkdir -p "$_wh/.config/wezterm"
    cp "$home_src/.config/wezterm/wezterm.lua" "$_wh/.config/wezterm/wezterm.lua" \
        && printf '%s\n' "(windows) .config/wezterm/wezterm.lua"
}

# What only Windows holds, made reachable from WSL. Once, at --install.
# - API keys are Windows user variables (*_KEY, *_TOKEN, *_SECRET). Their NAMES go
#   into WSLENV, so every wsl.exe hands the values over; nothing secret is written.
# - The SSH keys are COPIED: ssh refuses a key on /mnt/c (0777). Never overwrites.
wsl_secrets() {
    _reg=/mnt/c/Windows/System32/reg.exe
    _names=$(cd /mnt/c && "$_reg" query 'HKCU\Environment' 2>/dev/null | tr -d '\r' \
        | awk '$2 ~ /^REG_/ && $1 ~ /(_KEY|_TOKEN|_SECRET)$/ { print $1 }')
    if [ -n "$_names" ]; then
        _old=$(cd /mnt/c && "$_reg" query 'HKCU\Environment' /v WSLENV 2>/dev/null | tr -d '\r' \
            | awk '$1 == "WSLENV" { print $3 }')
        _new=$(printf '%s\n' $(printf '%s' "$_old" | tr ':' ' ') $_names | awk 'NF && !s[$0]++' | paste -sd:)
        if [ "$_new" != "$_old" ]; then
            (cd /mnt/c && /mnt/c/Windows/System32/setx.exe WSLENV "$_new" >/dev/null) \
                && log "WSLENV forwards: $(printf '%s' "$_names" | paste -sd' ')" \
                || warn "WSLENV: setx failed"
        fi
        if tmux info >/dev/null 2>&1; then
            for _n in $_names; do
                _v=$(cd /mnt/c && "$_reg" query 'HKCU\Environment' /v "$_n" 2>/dev/null | tr -d '\r' \
                    | awk -v n="$_n" '$1 == n { sub(/^[^ ]+ +REG_[A-Z_]+ +/, ""); print }')
                [ -n "$_v" ] && tmux set-environment -g "$_n" "$_v"
            done
        fi
    fi

    _ws=$(win_home)/.ssh
    if [ -d "$_ws" ]; then
        mkdir -p "$HOME/.ssh" && chmod 700 "$HOME/.ssh"
        for _k in "$_ws"/id_*; do
            [ -f "$_k" ] || continue
            _t=$HOME/.ssh/$(basename "$_k")
            [ -e "$_t" ] && continue
            tr -d '\r' < "$_k" > "$_t"
            case $_t in *.pub) chmod 644 "$_t" ;; *) chmod 600 "$_t" ;; esac
            log "ssh: copied $(basename "$_k") from Windows"
        done
        if [ -f "$_ws/known_hosts" ]; then
            touch "$HOME/.ssh/known_hosts"
            tr -d '\r' < "$_ws/known_hosts" | cat "$HOME/.ssh/known_hosts" - | awk 'NF && !s[$0]++' \
                > "$HOME/.ssh/known_hosts.tmp" && mv "$HOME/.ssh/known_hosts.tmp" "$HOME/.ssh/known_hosts"
        fi
    fi
}

# Once, at --install. TRAP: WSL appends every Windows PATH dir, and each command
# lookup that misses walks them over 9P: 132 ms per miss, 3 ms without.
wsl_host() {
    if ! grep -q '^appendWindowsPath *= *false' /etc/wsl.conf 2>/dev/null; then
        printf '\n[interop]\nappendWindowsPath = false\n' | sudo tee -a /etc/wsl.conf >/dev/null \
            && warn "WSL: Windows PATH dropped — run 'wsl --shutdown' in Windows, then reopen WezTerm"
    fi
    # NIGHTLY: the 2024 stable rejects options wezterm.lua sets. TRAP: winget's
    # nightly fails on its hash (the asset changes daily), so run the setup itself.
    _wz="/mnt/c/Program Files/WezTerm/wezterm.exe"
    _v=$("$_wz" --version 2>/dev/null | sed -n 's/^wezterm \([0-9]\{8\}\).*/\1/p')
    if [ "${_v:-0}" -lt 20250101 ]; then
        log "installing WezTerm nightly on Windows"
        _t=$(cd /mnt/c && /mnt/c/Windows/System32/cmd.exe /c 'echo %TEMP%' 2>/dev/null | tr -d '\r')
        _s=$(wslpath -u "$_t")/WezTerm-nightly-setup.exe
        curl -fsSL --max-time 300 -o "$_s" \
            https://github.com/wezterm/wezterm/releases/download/nightly/WezTerm-nightly-setup.exe \
            && (cd /mnt/c && "$_s" /VERYSILENT /SUPPRESSMSGBOXES /NORESTART) \
            || warn "WezTerm: nightly install failed"
        rm -f "$_s"
    fi
    wsl_secrets
    # The Brewfile's fonts, per user: the files plus one HKCU value each, which is
    # what makes Windows list them. Pairs: release zip, file prefix inside it.
    _fd=$(win_home)/AppData/Local/Microsoft/Windows/Fonts
    for _p in CascadiaCode:CaskaydiaCoveNerdFont DepartureMono:DepartureMonoNerdFont; do
        _z=${_p%%:*} _x=${_p#*:}
        ls "$_fd/$_x"-Regular.* >/dev/null 2>&1 && continue
        log "installing $_x on Windows"
        _d=$(mktemp -d)
        if curl -fsSL --max-time 300 -o "$_d/f.zip" \
                "https://github.com/ryanoasis/nerd-fonts/releases/latest/download/$_z.zip" \
            && (cd "$_d" && unzip -q f.zip "$_x-*"); then
            mkdir -p "$_fd"
            _wfd=$(wslpath -w "$_fd")
            for _f in "$_d/$_x"-*; do
                _n=$(basename "$_f")
                cp "$_f" "$_fd/$_n"
                /mnt/c/Windows/System32/reg.exe add 'HKCU\Software\Microsoft\Windows NT\CurrentVersion\Fonts' \
                    /v "${_n%.*} (TrueType)" /t REG_SZ /d "$_wfd\\$_n" /f >/dev/null
            done
        else
            warn "font: $_x download failed"
        fi
        rm -rf "$_d"
    done
}
