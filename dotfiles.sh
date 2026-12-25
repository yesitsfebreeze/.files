#!/bin/sh
# dotfiles.sh — the whole deploy: copy home/ over $HOME, then run the hooks.
#
# This replaces chezmoi. The repo's home/ tree keeps REAL filenames — what
# you see in the tree is what lands in $HOME — and deployment is a replace:
# every file in home/ overwrites its target, hooks run after the copy, and
# nothing is templated. Dynamic values are runtime concerns, not deploy-time
# ones: secrets are read from the Keychain by the shell (env.nu, capsule.nu),
# and the one thing that used to be a template (gitconfig's name and email)
# is written below as plain text.
#
#   sh dotfiles.sh                # deploy: copy, retire, hooks (what `rr` runs)
#   sh dotfiles.sh --status       # dry-run: what a deploy would change + drift
#   sh dotfiles.sh --adopt <path> # copy a live file back into home/
#   sh dotfiles.sh --install      # fresh machine: packages, tools, then deploy
#   sh dotfiles.sh --manual       # regenerate the manual's generated halves
#   sh dotfiles.sh --push         # stage, commit, push — git only, no deploy
#
# The contract, explicit:
#   1. PATH first — hooks run tools (the generator runs brew's nushell).
#   2. A preflight exec-bit guard: every .sh and every .local/bin file must
#      be +x in the tree, or the deploy warns — the rename once lost three
#      exec bits and shipped dead scripts (git 258ae5e's root cause).
#   3. The copy: every file under home/ overwrites its target (cp -p; the
#      exec bit rides git, no name prefixes). .DS_Store, .git and
#      __pycache__ are excluded by the find.
#   4. Hooks: hooks/*.sh in a fixed order, each non-fatal — one failure
#      warns and the rest run. The reload comes last (a running tmux keeps
#      the config it started with).
#
# RETIRING A FILE is two actions in one change: delete the source in home/
# and rm the live copy in $HOME — explicit, once, at the moment you decide.
# There is no retirement ledger: the old removed.txt fired its whole life
# on paths that were already gone, and a stale entry would silently delete
# any future file created at a retired path. No hidden state survives.
#
# --status changes nothing and runs no hooks; it reports two buckets:
# NEW (no target yet) and DIFFERS (source and target disagree — WHICH SIDE
# moved is `git status` in the repo, there is no state database by design).
set -u

repo=$(cd "$(dirname "$0")" && pwd)
home_src=$repo/home

log()  { printf '\033[1;34m::\033[0m %s\n' "$*" >&2; }
warn() { printf '\033[1;33m!!\033[0m %s\n' "$*" >&2; }
have() { command -v "$1" >/dev/null 2>&1; }
. "$repo/omarchy/setup.sh"    # Arch and Omarchy: packages, font, backup

# --- the tree walk, shared by deploy and status -------------------------------
# Two trees: home/ everywhere, omarchy/home/ on top of it on an Omarchy desktop
# (which has no use for ~/Library). walk TREE prints its files.
is_omarchy() { have pacman && [ -d "${OMARCHY_PATH:-/usr/share/omarchy}" ]; }
trees() { echo "$home_src"; if is_omarchy; then echo "$repo/omarchy/home"; fi; }
walk() {
    (cd "$1" && find . -type f ! -name .DS_Store ! -path '*/.git/*' ! -path '*/__pycache__/*') \
        | if is_omarchy; then grep -v '^\./Library/'; else cat; fi
}

# --- preflight: nothing that must run ships without +x ------------------------
preflight() {
    trees | while read -r t; do
        find "$t" -type f \( -name '*.sh' -o -path '*/.local/bin/*' \) ! -perm -u+x
    done | while read -r f; do
        warn "not executable, would ship dead: $f"
    done
}

# --- --status: the dry-run -----------------------------------------------------
status() {
    trees | while read -r t; do walk "$t" | while read -r f; do
        if   [ ! -e "$HOME/$f" ]; then printf 'NEW     %s\n' "$f"
        elif ! cmp -s "$t/$f" "$HOME/$f"; then printf 'DIFFERS %s\n' "$f"
        fi
    done; done
}

# --- --adopt: live file into the repo ------------------------------------------
# The reverse direction: $HOME/.config/x/y becomes home/.config/x/y, so the
# next deploy owns it. Refuses anything outside $HOME (~/dev/... is not a
# dotfile) and anything that would escape home/.
adopt() {
    [ $# -eq 1 ] || { warn "usage: sh dotfiles.sh --adopt <path>"; exit 1; }
    src=$1
    case $src in
        "$HOME"/*) rel=${src#"$HOME"/} ;;
        *) warn "adopt: not under \$HOME: $src"; exit 1 ;;
    esac
    # `..` segments escape the tree; a plain leading dot is just a dotfile.
    case $rel in
        ..|../*|*/../*|*/..) warn "adopt: refuses to escape home/: $rel"; exit 1 ;;
    esac
    [ -e "$src" ] || { warn "adopt: no such file: $src"; exit 1; }
    dst="$home_src/$rel"
    [ -e "$dst" ] && { warn "adopt: already in the tree: $rel"; exit 1; }
    mkdir -p "$(dirname "$dst")"
    cp -Rp "$src" "$dst"
    printf '%s\n' "adopted: home/$rel"
}

# --- 0. PATH: everything below runs tools -------------------------------------
# Homebrew is the package manager on macOS (/opt/homebrew) and WSL
# (/home/linuxbrew/.linuxbrew); Arch takes the same Brewfile through pacman.
brew_env() {
    for _b in /opt/homebrew/bin/brew /home/linuxbrew/.linuxbrew/bin/brew; do
        [ -x "$_b" ] && { eval "$("$_b" shellenv)"; break; }
    done
    export PATH="$HOME/.local/bin:$HOME/.cargo/bin:$PATH"
}
brew_env

# npm CLIs that the Windows host also installs. The /mnt/c interop PATH exposes those
# shims, so `command -v` finds one — and it then dies, because the Windows codex has no
# @openai/codex-linux-x64 binary. A hit under /mnt/ therefore counts as NOT installed:
# only a distro-local copy runs. $1 binary, $2 npm package.
node_tool() {
    _p=$(command -v "$1" 2>/dev/null || true)
    case "$_p" in
        ''|/mnt/*) sudo npm install -g "$2" || warn "$1: npm install failed" ;;
    esac
}

# The tmux fork (yesitsfebreeze/tmux, branch personal) into ~/.local/bin: the
# rounded per-pane frames (`pane-border-type`) exist only there, and apt's
# tmux keeps the plain seams. Rebuilt only when the pull moved HEAD or no
# binary is installed. A running server keeps its binary until it restarts.
tmux_fork() {
    _src=$HOME/dev/tmux
    _old=$(git -C "$_src" rev-parse HEAD 2>/dev/null)
    if [ -d "$_src/.git" ]; then
        git -C "$_src" pull --ff-only --quiet || warn "tmux fork: pull failed"
    else
        git clone --quiet -b personal https://github.com/yesitsfebreeze/tmux "$_src" \
            || { warn "tmux fork: clone failed"; return; }
    fi
    [ -x "$HOME/.local/bin/tmux" ] && [ "$_old" = "$(git -C "$_src" rev-parse HEAD)" ] && return
    log "building the tmux fork"
    (cd "$_src" && sh autogen.sh && ./configure -q --prefix="$HOME/.local" \
        && make -s -j"$(nproc)" && command install -m 755 tmux "$HOME/.local/bin/tmux") >/dev/null 2>&1 \
        && log "installed $("$HOME/.local/bin/tmux" -V)" || warn "tmux fork: build failed"
}

# --- WSL: Windows is only the window ------------------------------------------
# Under WSL the whole environment runs in the distro; Windows runs WezTerm,
# whose config is the same wezterm.lua (its Windows branch launches tmux-main
# through wsl.exe). Detected by the kernel, not $WSL_DISTRO_NAME, which a
# sudo or a cron run does not carry.
is_wsl() { grep -qi microsoft /proc/sys/kernel/osrelease 2>/dev/null; }

# The Windows profile dir as a WSL path. cmd.exe by full path (the Windows
# PATH is not appended, see wsl_host) and from /mnt/c, since cmd refuses a
# UNC working directory.
win_home() {
    _w=$(cd /mnt/c && /mnt/c/Windows/System32/cmd.exe /c 'echo %USERPROFILE%' 2>/dev/null | tr -d '\r')
    [ -n "$_w" ] && wslpath -u "$_w"
}

# Every deploy: wezterm.lua to %USERPROFILE%\.config\wezterm, where WezTerm on
# Windows reads it.
wsl_wezterm() {
    _wh=$(win_home) || { warn "wezterm: no Windows profile dir"; return; }
    [ -d "$_wh" ] || { warn "wezterm: no Windows profile dir"; return; }
    mkdir -p "$_wh/.config/wezterm"
    cp "$home_src/.config/wezterm/wezterm.lua" "$_wh/.config/wezterm/wezterm.lua" \
        && printf '%s\n' "(windows) .config/wezterm/wezterm.lua"
}

# What only Windows holds, made reachable from WSL. Once, at --install.
# - API keys live as Windows USER environment variables (*_KEY, *_TOKEN,
#   *_SECRET). Their NAMES go into the user's WSLENV, so every wsl.exe —
#   WezTerm's included — hands the values into the distro at launch; nothing
#   secret is written on this side (macOS reads its keys from the Keychain
#   at runtime, the same rule). A key added on Windows later needs another
#   --install. A running tmux server gets the values once, here.
# - The SSH key pair is COPIED: ssh refuses a key on /mnt/c (it is 0777
#   there). Never overwrites a key the distro already has; known_hosts is
#   merged, CRLF stripped.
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

# Once, at --install. TRAP: WSL appends every Windows PATH dir (57 here) to
# the distro PATH, and each command lookup that misses walks them over 9P:
# measured 132 ms per miss with them, 3 ms without. nushell looks commands up
# as you type and in its hooks, which is the sluggish shell. Takes effect
# after `wsl --shutdown`.
wsl_host() {
    if ! grep -q '^appendWindowsPath *= *false' /etc/wsl.conf 2>/dev/null; then
        printf '\n[interop]\nappendWindowsPath = false\n' | sudo tee -a /etc/wsl.conf >/dev/null \
            && warn "WSL: Windows PATH dropped — run 'wsl --shutdown' in Windows, then reopen WezTerm"
    fi
    # WezTerm NIGHTLY, as on macOS: wezterm.lua sets options the 2024 stable
    # rejects (macos_fullscreen_extend_behind_notch is a config error there).
    # TRAP: winget's wez.wezterm.nightly fails "Installer hash does not match"
    # (the nightly asset changes daily), so the official setup is run as is.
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
    # The fonts the Brewfile's font casks give macOS, per user (no admin):
    # the files into the user font dir plus one HKCU value each, which is
    # what makes Windows (and so WezTerm's DirectWrite) list a per-user font.
    # Each pair: nerd-fonts release zip, file prefix inside it.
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

# What Linux needs before Homebrew and the tmux fork can build: brew's own
# prerequisites, the fork's build deps, node for the npm CLIs. Every tool the
# environment uses comes from the Brewfile, as on macOS — the apt-and-release
# subset that stood here left tinty, yazi, bat, eza, fd, delta and lazygit out
# (an empty theme picker, unpainted palette slots).
linux_base() {
    log "installing base packages (apt)"
    sudo apt-get update -qq || warn "apt update failed"
    sudo apt-get install -y --no-install-recommends \
        build-essential procps curl file git ca-certificates iproute2 unzip nodejs npm \
        autoconf automake pkg-config bison libevent-dev libncurses-dev libluajit-5.1-dev \
        || warn "apt install incomplete"
    mkdir -p "$HOME/.local/bin"
    tmux_fork
    node_tool claude @anthropic-ai/claude-code
    node_tool codex @openai/codex
}

# --- --install: the fresh-machine bootstrap, then fall through to the deploy ---
# Order is the contract: every tool is on PATH before the deploy, because the
# hooks generate shell init by running those tools. A failed step warns and
# the run continues — a missing tool must be a warning, never a dead install.
install() {
    if have pacman; then arch_base
    elif [ "$(uname -s)" != Darwin ]; then linux_base; fi
    if have pacman; then :
    elif ! have brew; then
        log "installing Homebrew"
        NONINTERACTIVE=1 /bin/bash -c \
            "$(curl -fsSL --max-time 60 https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)" \
            || warn "Homebrew: bootstrap failed — install it by hand and re-run"
        brew_env
    fi
    if have pacman; then :
    elif have brew; then
        # TRAP: Homebrew 6 refuses a formula from an untrusted third-party tap
        # and `brew bundle` will not trust one for you — without this the
        # Brewfile's tinty is skipped with an error, and tinty owns the palette.
        brew trust --tap tinted-theming/tinted || warn "could not trust the tinted tap"
        brew bundle install --file "$home_src/.config/Brewfile" \
            || warn "brew bundle incomplete"
    else
        warn "no brew — nothing was installed"
    fi
    # The scheme catalog theme.sh lists and paints from (F5 t s, `theme`).
    have tinty && { tinty install >/dev/null || warn "tinty install failed"; }
    is_wsl && wsl_host

    # Remote access: sshd over the tailnet. The GUI cask cannot be a Tailscale
    # SSH server on macOS, so tailnet peers reach this machine over the built-in
    # sshd with a key. Loading its launchd job is Remote Login; the one sudo
    # prompt in the run (launchctl, not `systemsetup`, which wants Full Disk
    # Access on top of sudo).
    if [ "$(uname -s)" = Darwin ]; then
        if launchctl print system/com.openssh.sshd >/dev/null 2>&1; then
            log "Remote Login already on"
        else
            sudo launchctl load -w /System/Library/LaunchDaemons/ssh.plist && log "Remote Login on" \
                || warn "Remote Login: could not load sshd — System Settings > General > Sharing"
        fi
        [ -x /Applications/Tailscale.app/Contents/MacOS/Tailscale ] \
            && ! /Applications/Tailscale.app/Contents/MacOS/Tailscale status >/dev/null 2>&1 \
            && warn "Tailscale: open Tailscale.app and sign in"
    fi

    is_omarchy && omarchy_font

    # tmux-mcp: no package manager has it; prebuilt release. TRAP: the assets
    # are named with an UNDERSCORE, tmux-mcp_<os>_<arch>.
    if ! have tmux-mcp; then
        case "$(uname -m)" in arm64|aarch64) a=arm64 ;; *) a=amd64 ;; esac
        t="$(curl -fsSL --max-time 30 https://api.github.com/repos/MadAppGang/tmux-mcp/releases/latest \
            | sed -n 's/.*"tag_name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n1)"
        d="$(mktemp -d)"
        if [ -n "$t" ] && curl -fsSL --max-time 300 -o "$d/a.tgz" \
            "https://github.com/MadAppGang/tmux-mcp/releases/download/$t/tmux-mcp_$(uname -s | tr A-Z a-z)_$a.tar.gz" \
            && tar -xf "$d/a.tgz" -C "$d"; then
            mkdir -p "$HOME/.local/bin"
            command install -m 755 "$d/tmux-mcp" "$HOME/.local/bin/tmux-mcp" && log "installed tmux-mcp $t"
        else
            warn "tmux-mcp: could not install (GitHub rate limit?)"
        fi
        rm -rf "$d"
    fi

    # tmux plugins: the path must equal tmux.conf's two `run-shell` lines. No
    # tpm — the install and the deploy keep them updated instead.
    P="${XDG_DATA_HOME:-$HOME/.local/share}/tmux/plugins"
    for r in tmux-resurrect tmux-continuum; do
        if [ -d "$P/$r/.git" ]; then
            git -C "$P/$r" pull --ff-only --quiet || warn "$r: pull failed"
        else
            mkdir -p "$P"
            git clone --depth 1 --quiet "https://github.com/tmux-plugins/$r" "$P/$r" \
                || warn "$r: clone failed"
        fi
    done
}

case ${1-} in
    --status)
        status
        exit 0
        ;;
    --adopt)
        shift
        adopt "$@"
        exit 0
        ;;
    --manual)
        node "$repo/hooks/generate-manual.mjs" || warn "manual regeneration failed"
        exit 0
        ;;
    --push)
        git -C "$repo" add --all
        git -C "$repo" diff --cached --quiet || git -C "$repo" commit -m "chore: update"
        git -C "$repo" push
        exit 0
        ;;
    --install)
        install
        ;;
esac

preflight
is_omarchy && omarchy_backup

# --- 2. The copy ---------------------------------------------------------------
trees | while read -r t; do walk "$t" | while read -r f; do
    mkdir -p "$HOME/$(dirname "$f")"
    cp -p "$t/$f" "$HOME/$f"
    printf '%s\n' "$f"
done; done
log "deployed $(trees | while read -r t; do walk "$t"; done | wc -l | tr -d ' ') files into $HOME"
is_wsl && wsl_wezterm

# --- 3. Hooks ------------------------------------------------------------------
for h in \
    install-shell-env.sh \
    install-omarchy.sh \
    generate-shell-init.sh \
    install-claude-hooks.sh \
    register-mcp.sh \
    seed-mason-registry.sh \
    sync-claude-plugins.sh \
    reload-tmux.sh
do
    if [ -f "$repo/hooks/$h" ]; then
        "$repo/hooks/$h" || warn "$h: failed"
    else
        warn "$h: hook missing from hooks/"
    fi
done

# --- 4. Built with what was just deployed (omarchy/setup.sh) --------------------
if [ "${1-}" = --install ] && is_omarchy; then mai_and_shard; shard_hub; fi

exit 0
