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

# This machine's own hub, linked to the main one. Its passkey is random and
# local: nothing else needs it. The link needs a credential made once on the
# main hub (README, "Joining the hub"); it is a secret and never in this repo.
SHARD_HUB=https://shard.taild2c9f4.ts.net/mcp
# What this laptop offers on the hub, as two projects:
#   desktop   omarchy/desktop, the typed desktop actions and nothing else: what
#             Shard adds to a project by itself (files, exec, ...) is excluded
#   dotfiles  this repository, with Shard's session manager, so an agent can be
#             started or resumed here from any conversation on the hub
hub_projects() {
    _lib=$HOME/.local/lib/omarchy-desktop; _st=$HOME/.local/state; _repo=${home_src%/home}
    mkdir -p "$_lib/root" "$_st/shard-sessions" && chmod 700 "$_st/shard-sessions"
    _rev=$(cat "$_repo/omarchy/desktop"/*.mai "$_st/dotfiles/shard.rev" 2>/dev/null | sha256sum | cut -c1-64)
    if [ ! -x "$_lib/desktop" ] || [ ! -x "$_lib/sessions" ] || [ "$(cat "$_st/dotfiles/desktop.rev" 2>/dev/null)" != "$_rev" ]; then
        _mai=$HOME/.local/bin/mai; _shsrc=$HOME/dev/shard
        "$_mai" build "$_repo/omarchy/desktop" "-out:$_lib/desktop.new" "-collection:mcps=$_shsrc/builtin/mcps" \
            && "$_mai" build "$_shsrc/src/sessions/mcp" "-out:$_lib/sessions.new" \
            && mv "$_lib/desktop.new" "$_lib/desktop" && mv "$_lib/sessions.new" "$_lib/sessions" \
            && printf '%s\n' "$_rev" > "$_st/dotfiles/desktop.rev" \
            || { warn "shard: desktop or session server not built"; return; }
        _restart=1
    fi
    put_json "$HOME/.shard/sessions.json" "$(jq -n --arg st "$_st/shard-sessions" --arg repo "$_repo" \
        --arg claude "$(command -v claude)" --arg codex "$(command -v codex)" '{
        version: 1, machine: "omarchy", state_dir: $st,
        workspaces: {dotfiles: {root: $repo, project: "dotfiles"}},
        harnesses: ({claude: {command: [$claude], env: []}, codex: {command: [$codex], env: []}}
            | with_entries(select(.value.command[0] != "")))}')"
    put_json "$HOME/.shard/config.json" "$(jq --arg lib "$_lib" --arg repo "$_repo" --arg cfg "$HOME/.shard/sessions.json" '
        .projects.desktop = {
            root: ($lib + "/root"),
            servers: {desktop: {command: [$lib + "/desktop"], timeout_ms: 40000}},
            exclude: ["fs", "memory", "planning", "search", "code", "events", "exec", "knowledge"]}
        | .projects.dotfiles = {
            root: $repo,
            servers: {sessions: {command: [$lib + "/sessions", "--config", $cfg], timeout_ms: 30000}},
            exclude: ["exec", "memory", "knowledge", "planning", "events"]}' "$HOME/.shard/config.json")"
}

# Writes only a real change, and notes that the hub has to read it.
put_json() {
    [ -n "$2" ] || { warn "shard: $1 not written"; return; }
    [ "$2" != "$(cat "$1" 2>/dev/null)" ] || return 0
    (umask 077; printf '%s\n' "$2" > "$1.new") && mv "$1.new" "$1"; _restart=1
}

shard_hub() {
    [ -x "$HOME/.local/bin/shard" ] || return
    _sh=$HOME/.shard; _local=http://127.0.0.1:8766/mcp
    PATH="$HOME/.local/bin:$PATH"
    mkdir -p "$_sh" && chmod 700 "$_sh"
    [ -f "$_sh/config.json" ] \
        || printf '{\n  "hub": { "name": "omarchy", "port": 8766 }\n}\n' > "$_sh/config.json"
    if [ ! -f "$_sh/state/passkey" ]; then
        SHARD_PASSKEY=$(od -An -N32 -tx1 /dev/urandom | tr -d ' \n'); export SHARD_PASSKEY
        shard passkey set || warn "shard: passkey not set"
        _new=1
    fi
    systemctl --user daemon-reload
    _restart=""; hub_projects
    [ -z "$_restart" ] || systemctl --user try-restart shard.service
    systemctl --user enable --now --quiet shard.service || warn "shard: service did not start"
    if [ -n "${_new-}" ]; then
        _n=0; until curl -fsS -o /dev/null --max-time 2 http://127.0.0.1:8766/ 2>/dev/null || [ $_n -ge 30 ]; do _n=$((_n + 1)); sleep 1; done
        shard claim || warn "shard: claim failed"
        shard machine login "$_local" || warn "shard: local login failed"
        unset SHARD_PASSKEY
    fi
    _cred=$_sh/relay-omarchy.json
    if [ ! -f "$_cred" ]; then
        warn "shard: not joined to the hub yet, see omarchy/README.md"
    elif [ ! -f "$_sh/.linked" ]; then
        shard peer link "$SHARD_HUB" omarchy --credential "$_cred" && : > "$_sh/.linked" \
            || warn "shard: link failed"
    fi
    # Agents talk to the main hub, where every machine is listed. Each person
    # signs this laptop in once: `shard login $SHARD_HUB`.
    for _a in claude codex; do
        have "$_a" || continue
        "$_a" mcp get shard > /dev/null 2>&1 && continue
        [ "$_a" = claude ] && _s="--scope user" || _s=""
        # shellcheck disable=SC2086
        "$_a" mcp add $_s shard -- "$HOME/.local/bin/shard" mcp --hub-url "$SHARD_HUB" > /dev/null \
            && log "registered Shard in $_a" || warn "shard: not registered in $_a"
    done
    [ -d "$_sh/remotes" ] && grep -rqs "$SHARD_HUB" "$_sh/remotes" || warn "shard: run \`shard login $SHARD_HUB\`"
}
