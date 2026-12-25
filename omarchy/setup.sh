# shellcheck shell=sh
# omarchy/setup.sh — what an Arch or Omarchy machine needs, sourced by
# dotfiles.sh (which owns log, warn, have, walk and the order). README.md here
# explains the folder. omarchy/home/ is the overlay deployed on top of home/.

# --- Arch / Omarchy: the Brewfile through pacman --------------------------------
# One list, one path per tool: every `brew` line is a pacman package (three
# have another name), so Homebrew never lands here. WezTerm and the font are
# casks on macOS. Not in the repos: tinty (tinty_release), the tmux fork.
arch_packages() {
    sed -n 's/^brew "\([^"]*\)".*/\1/p' "$home_src/.config/Brewfile" | while read -r p; do
        case $p in
            */tinty) ;;
            black)   echo python-black ;;
            gh)      echo github-cli ;;
            *)       echo "$p" ;;
        esac
    done
    # the terminal, its font, the wallpaper renderer, the clipboard
    printf '%s\n' wezterm ttf-cascadia-code-nerd imagemagick wl-clipboard
    # what the tmux fork builds with, and node for the manual generator
    printf '%s\n' autoconf automake bison gcc make pkgconf libevent ncurses nodejs
    # what Mai builds and links with (it supports LLVM 17-22), and the way to the hub
    is_omarchy && printf '%s\n' llvm22 clang22 lld22 python tailscale
}

# `pacman -T` prints only what is missing, so a second run asks for nothing.
arch_base() {
    _miss=$(pacman -T $(arch_packages))
    if [ -n "$_miss" ]; then
        log "installing (pacman): $(printf '%s' "$_miss" | paste -sd' ')"
        # Omarchy's installer asks sudo in a terminal, polkit's dialog without one.
        if is_omarchy; then omarchy-pkg-add-curated $_miss
        else sudo pacman -S --needed --noconfirm $_miss; fi || warn "pacman install incomplete"
    fi
    mkdir -p "$HOME/.local/bin"
    tmux_fork
    tinty_release
    # Omarchy packages both CLIs and wraps them in its account switcher.
    if is_omarchy; then
        for _a in claude codex; do
            omarchy install ai cli --check "$_a" || omarchy install ai cli "$_a" || warn "$_a: install failed"
        done
    else
        have npm || sudo pacman -S --needed --noconfirm npm
        node_tool claude @anthropic-ai/claude-code
        node_tool codex @openai/codex
    fi
}

tinty_release() {
    have tinty && return
    _t=tinty-$(uname -m)-unknown-linux-gnu
    _u=https://github.com/tinted-theming/tinty/releases/latest/download
    _d=$(mktemp -d)
    if curl -fsSL --max-time 120 -o "$_d/t.tgz" "$_u/$_t.tar.gz" \
        && _sum=$(curl -fsSL --max-time 30 "$_u/$_t.sha256") \
        && [ "$(sha256sum "$_d/t.tgz" | cut -d' ' -f1)" = "${_sum%% *}" ] \
        && tar -xzf "$_d/t.tgz" -C "$_d" && _f=$(find "$_d" -type f -name tinty) && [ -n "$_f" ]; then
        command install -m 755 "$_f" "$HOME/.local/bin/tinty" && log "installed tinty"
    else
        warn "tinty: download or checksum failed"
    fi
    rm -rf "$_d"
}

# Once, before the first deploy: what the copy would overwrite goes to
# ~/.local/state/dotfiles/backup. Omarchy's LazyVim tree MOVES there: lazy
# imports every file in lua/plugins, so its leftovers would load beside ours.
omarchy_backup() {
    _bk=${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles/backup
    [ -d "$_bk" ] && return
    mkdir -p "$_bk/.config"
    [ -f "$HOME/.config/nvim/lazyvim.json" ] && mv "$HOME/.config/nvim" "$_bk/.config/nvim"
    { walk "$home_src"; printf '%s\n' ./.config/hypr/bindings.lua ./.config/omarchy/extensions/omarchy-menu.jsonc; } \
        | while read -r f; do
        [ -f "$HOME/$f" ] || continue
        cmp -s "$home_src/$f" "$HOME/$f" && continue
        mkdir -p "$_bk/$(dirname "$f")" && cp -p "$HOME/$f" "$_bk/$f"
    done
    log "previous settings kept in $_bk"
}

# The system font. No repo package has Departure Mono's Nerd Font, so it comes
# from the nerd-fonts release, as on Windows. `omarchy font set` applies it to
# the bar, GTK and the terminals; our font-set hook hands it to WezTerm.
# Set once, when the font is first installed: a later pick is yours to keep.
OMARCHY_FONT="DepartureMono Nerd Font"
omarchy_font() {
    _fd=${XDG_DATA_HOME:-$HOME/.local/share}/fonts/DepartureMono
    [ -d "$_fd" ] && return
    log "installing $OMARCHY_FONT"
    _d=$(mktemp -d)
    if curl -fsSL --max-time 120 -o "$_d/f.tar.xz" \
            https://github.com/ryanoasis/nerd-fonts/releases/latest/download/DepartureMono.tar.xz \
        && mkdir "$_d/f" && tar -xJf "$_d/f.tar.xz" -C "$_d/f"; then
        mkdir -p "${_fd%/*}" && mv "$_d/f" "$_fd" && fc-cache "$_fd"
        # WezTerm reads this file; the hook that writes it deploys after this.
        mkdir -p "$HOME/.local/state/wezterm"
        printf '%s\n' "$OMARCHY_FONT" > "$HOME/.local/state/wezterm/font.txt"
        omarchy font set "$OMARCHY_FONT" || warn "omarchy font set failed"
    else
        warn "font: Departure Mono download failed"
    fi
    rm -rf "$_d"
}

# Mai and Shard, both private and built from source by their own documented
# recipes: neither has a full Linux release. Runs after the deploy, which ships
# ~/.local/bin/mai and mai-clang. Built again only when the checkout moved.
# private_src NAME: clone or fast-forward ~/dev/NAME; fails without a login.
private_src() {
    if [ -d "$HOME/dev/$1/.git" ]; then
        git -C "$HOME/dev/$1" pull --ff-only --quiet || warn "$1: pull failed, building what is here"
    else
        gh repo clone "yesitsfebreeze/$1" "$HOME/dev/$1" -- --quiet
    fi
}
mai_and_shard() {
    gh auth status > /dev/null 2>&1 \
        || { warn "Mai and Shard are private: run \`gh auth login\`, then --install again"; return; }
    _st=${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles; mkdir -p "$_st"
    private_src mai || { warn "mai: clone failed"; return; }
    _rev=$(git -C "$HOME/dev/mai" rev-parse HEAD)
    if [ ! -x "$HOME/dev/mai/bin/mai" ] || [ "$(cat "$_st/mai.rev" 2>/dev/null)" != "$_rev" ]; then
        log "building Mai (about 5 minutes; log: $_st/mai.log)"
        (cd "$HOME/dev/mai" && export PATH="/usr/lib/llvm22/bin:$PATH" MAI_CLANG_PATH="$HOME/.local/bin/mai-clang" \
            && just setup && just bootstrap) > "$_st/mai.log" 2>&1 \
            && printf '%s\n' "$_rev" > "$_st/mai.rev" || { warn "mai: build failed"; return; }
        log "installed Mai: $("$HOME/.local/bin/mai" version)"
    fi
    private_src shard || { warn "shard: clone failed"; return; }
    _rev=$(git -C "$HOME/dev/shard" rev-parse HEAD)
    if [ ! -x "$HOME/.local/bin/shard" ] || [ "$(cat "$_st/shard.rev" 2>/dev/null)" != "$_rev" ]; then
        log "building Shard (log: $_st/shard.log)"
        (cd "$HOME/dev/shard" && PATH="$HOME/.local/bin:$PATH" just install) > "$_st/shard.log" 2>&1 \
            && printf '%s\n' "$_rev" > "$_st/shard.rev" || warn "shard: build failed"
    fi
}
