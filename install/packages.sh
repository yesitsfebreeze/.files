# shellcheck shell=sh
# dotfiles.sh --install: packages and tools. Sourced by dotfiles.sh, which owns
# log, warn, have and brew_env. Arch and Omarchy: omarchy/setup.sh.

# node_tool BINARY PACKAGE. A hit under /mnt/ is the Windows host's own shim, which
# dies here: it counts as not installed.
node_tool() {
    _p=$(command -v "$1" 2>/dev/null || true)
    case "$_p" in
        ''|/mnt/*) sudo npm install -g "$2" || warn "$1: npm install failed" ;;
    esac
}

# The tmux fork: only it has rounded per-pane frames. Rebuilt when the pull moved
# HEAD; a running server keeps its binary until it restarts.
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

# What Homebrew and the tmux fork build with; every tool is in the Brewfile.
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

# --- --install -------------------------------------------------------------------
# Every tool is on PATH before the deploy, as the hooks run them. A failed step
# warns and the run continues. TRAP: this shadows install(1): `command install`.
install() {
    if have pacman; then
        arch_base
    else
        [ "$(uname -s)" = Darwin ] || linux_base
        brew_bundle
    fi
    # The scheme catalog theme.sh lists.
    have tinty && { tinty install >/dev/null || warn "tinty install failed"; }
    is_wsl && wsl_host
    [ "$(uname -s)" = Darwin ] && remote_login
    is_omarchy && omarchy_font
    tmux_mcp
    tmux_plugins
}

brew_bundle() {
    if ! have brew; then
        log "installing Homebrew"
        NONINTERACTIVE=1 /bin/bash -c \
            "$(curl -fsSL --max-time 60 https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)" \
            || warn "Homebrew: bootstrap failed — install it by hand and re-run"
        brew_env
    fi
    have brew || { warn "no brew — nothing was installed"; return; }
    # TRAP: Homebrew 6 refuses a formula from an untrusted tap and `brew bundle`
    # will not trust one for you: without this tinty is skipped.
    brew trust --tap tinted-theming/tinted || warn "could not trust the tinted tap"
    brew bundle install --file "$home_src/.config/Brewfile" || warn "brew bundle incomplete"
}

# macOS: sshd over the tailnet, as the GUI Tailscale cannot be an SSH server.
# launchctl, not `systemsetup`, which wants Full Disk Access on top of sudo.
remote_login() {
    _ts=/Applications/Tailscale.app/Contents/MacOS/Tailscale
    if launchctl print system/com.openssh.sshd >/dev/null 2>&1; then
        log "Remote Login already on"
    else
        sudo launchctl load -w /System/Library/LaunchDaemons/ssh.plist && log "Remote Login on" \
            || warn "Remote Login: could not load sshd — System Settings > General > Sharing"
    fi
    [ -x "$_ts" ] && ! "$_ts" status >/dev/null 2>&1 && warn "Tailscale: open Tailscale.app and sign in"
}

# No package manager has it. TRAP: the assets have an UNDERSCORE, tmux-mcp_<os>_<arch>.
tmux_mcp() {
    have tmux-mcp && return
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
}

# No tpm. The path must equal tmux.conf's two `run-shell` lines.
tmux_plugins() {
    P="${XDG_DATA_HOME:-$HOME/.local/share}/tmux/plugins"
    mkdir -p "$P"
    for r in tmux-resurrect tmux-continuum; do
        if [ -d "$P/$r/.git" ]; then
            git -C "$P/$r" pull --ff-only --quiet || warn "$r: pull failed"
        else
            git clone --depth 1 --quiet "https://github.com/tmux-plugins/$r" "$P/$r" || warn "$r: clone failed"
        fi
    done
}
