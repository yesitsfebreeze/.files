#!/bin/sh
# dotfiles.sh — the whole deploy: copy home/ over $HOME, then run the hooks.
# Nothing is templated; secrets are read at runtime. docs/llms/deploy.txt.
#
#   sh dotfiles.sh                # deploy: copy, hooks (what `rr` runs)
#   sh dotfiles.sh --status       # dry-run: NEW and DIFFERS, changes nothing
#   sh dotfiles.sh --adopt <path> # copy a live file back into home/
#   sh dotfiles.sh --install      # fresh machine: packages, tools, then deploy
#   sh dotfiles.sh --manual       # regenerate the manual's generated halves
#   sh dotfiles.sh --push         # stage, commit, push — git only, no deploy
#
# Retiring a file: delete it in home/ and its live copy in $HOME, in one change.
set -u

repo=$(cd "$(dirname "$0")" && pwd)
home_src=$repo/home

# Native Windows (Git Bash) has its own, smaller deploy.
if [ "${OS-}" = Windows_NT ] && [ $# = 0 ]; then exec bash "$repo/install/windows.sh"; fi

log()  { printf '\033[1;34m::\033[0m %s\n' "$*" >&2; }
warn() { printf '\033[1;33m!!\033[0m %s\n' "$*" >&2; }
have() { command -v "$1" >/dev/null 2>&1; }
. "$repo/install/packages.sh"
. "$repo/install/wsl.sh"
. "$repo/omarchy/setup.sh"

# home/ everywhere, omarchy/home/ on top of it on Omarchy (which has no use for
# ~/Library). `files` prints TREE<tab>FILE for all of them.
is_omarchy() { have pacman && [ -d "${OMARCHY_PATH:-/usr/share/omarchy}" ]; }
trees() { echo "$home_src"; if is_omarchy; then echo "$repo/omarchy/home"; fi; }
walk() {
    (cd "$1" && find . -type f ! -name .DS_Store ! -path '*/.git/*' ! -path '*/__pycache__/*') \
        | if is_omarchy; then grep -v '^\./Library/'; else cat; fi
}
files() { trees | while read -r t; do walk "$t" | sed "s|^|$t	|"; done; }

# A script that lost its exec bit would ship dead.
preflight() {
    trees | while read -r t; do
        find "$t" -type f \( -name '*.sh' -o -path '*/.local/bin/*' \) ! -perm -u+x
    done | while read -r f; do
        warn "not executable, would ship dead: $f"
    done
}

status() {
    files | while IFS='	' read -r t f; do
        if   [ ! -e "$HOME/$f" ]; then printf 'NEW     %s\n' "$f"
        elif ! cmp -s "$t/$f" "$HOME/$f"; then printf 'DIFFERS %s\n' "$f"
        fi
    done
}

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

# Homebrew on macOS and WSL; Arch takes the same Brewfile through pacman.
brew_env() {
    for _b in /opt/homebrew/bin/brew /home/linuxbrew/.linuxbrew/bin/brew; do
        [ -x "$_b" ] && { eval "$("$_b" shellenv)"; break; }
    done
    export PATH="$HOME/.local/bin:$HOME/.cargo/bin:$PATH"
}
brew_env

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

# --- the copy ------------------------------------------------------------------
files | while IFS='	' read -r t f; do
    mkdir -p "$HOME/$(dirname "$f")"
    cp -p "$t/$f" "$HOME/$f"
    printf '%s\n' "$f"
done
log "deployed $(files | wc -l | tr -d ' ') files into $HOME"
is_wsl && wsl_wezterm

# --- the hooks: a fixed order, none fatal, the reload last -----------------------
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

# Built with what was just deployed.
if [ "${1-}" = --install ] && is_omarchy; then mai_and_shard; shard_hub; fi

exit 0
