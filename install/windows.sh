#!/usr/bin/env bash
# Native Windows: deploy the cockpit (Nu in native tmux) from Git Bash. Safe to
# run again. The checkout must be %LOCALAPPDATA%\Programs\dotfiles-windows, where
# wezterm.lua looks for the launcher; tmux belongs in Programs\tmux\current and Nu
# in Programs\nu\bin.
#
# Nushell, television and yazi read the checkout itself (tmux-windows.cmd points
# them there), so a plain Nushell keeps its own config. The rest is copied.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd) src=$repo/home programs=$(cygpath -u "$LOCALAPPDATA")/Programs
export MSYS=winsymlinks:nativestrict
say() { printf ':: %s\n' "$*"; }

mkdir -p ~/.local/bin ~/.config/{shell,wezterm,tinted-theming/tinty} ~/.local/state/wezterm ~/wallpapers
for f in "$src"/.local/bin/*; do
    case $f in *.cmd) ;; *) cp "$f" ~/.local/bin/ ;; esac
done
cp "$src"/.config/shell/*.sh ~/.config/shell/
clang -Os -fuse-ld=lld -nostdlib "$repo/install/clipboard-image.c" \
    -Wl,/entry:entry,/subsystem:console -luser32 -lkernel32 -o ~/.local/bin/clipboard-image.exe
cp "$src"/.config/wezterm/* ~/.config/wezterm/
cp "$src"/.config/tinted-theming/tinty/{theme.sh,themes.txt} ~/.config/tinted-theming/tinty/
[ -e ~/.config/tmux ] || ln -s "$src/.config/tmux" ~/.config/tmux
# tmux-windows.cmd sets NVIM_APPNAME: ~/.config/nvim stays what it is.
[ -e ~/.config/nvim-cockpit ] || ln -s "$src/.config/nvim" ~/.config/nvim-cockpit
# Two channels and the manual read ~/.config/nushell by name.
mkdir -p ~/.config/nushell
cp -n "$src"/.config/nushell/{dirstack,recents}.nu ~/.config/nushell/ || :
cp -r "$src/.config/nushell/help" ~/.config/nushell/
# ripgrep does not expand ~: a config copied from another machine names that home.
[ ! -f ~/.config/ripgrep/config ] ||
    sed -i "s|^--ignore-file=.*/\.config/fd/ignore|--ignore-file=$(cygpath -m ~)/.config/fd/ignore|" ~/.config/ripgrep/config
say "deployed the scripts"

clone() { [ -d "$2" ] || git clone --quiet --depth 1 -c core.autocrlf=false "https://github.com/$1" "$2"; }
tinty=~/.local/share/tinted-theming/tinty
clone tinted-theming/schemes $tinty/scheme-repos/schemes
[ -s $tinty/current_scheme ] || echo base16-gruvbox-material-dark-medium > $tinty/current_scheme
for p in tmux-resurrect tmux-continuum; do clone tmux-plugins/$p ~/.local/share/tmux/plugins/$p; done
say "schemes and tmux plugins are there"

# Pinned with its checksum; wezterm-bg renders the wallpaper with it.
if [ ! -x "$programs/ImageMagick/magick.exe" ]; then
    v=7.1.2-39 sum=5b7190371cac57d7670bab39b2b7b346149e918e86462519fcc0f1e1f917a895
    mkdir -p "$programs/ImageMagick"
    curl -fsSL -o "$programs/ImageMagick/m.7z" \
        "https://github.com/ImageMagick/ImageMagick/releases/download/$v/ImageMagick-$v-portable-Q16-HDRI-x64.7z"
    echo "$sum  $programs/ImageMagick/m.7z" | sha256sum -c --quiet
    (cd "$programs/ImageMagick" && /c/Windows/System32/tar.exe -xf m.7z)
    rm "$programs/ImageMagick/m.7z"
    say "installed ImageMagick $v"
fi

# nvim-treesitter builds its parsers with it and cannot start npm's .cmd shim.
if [ ! -e ~/.local/bin/tree-sitter.exe ] && command -v npm > /dev/null; then
    npm install --global --silent tree-sitter-cli
    ln -s "$(cygpath -u "$(npm root --global)")/tree-sitter-cli/tree-sitter.exe" ~/.local/bin/tree-sitter.exe
fi

fragment="$(cygpath -u "$LOCALAPPDATA")/Microsoft/Windows Terminal/Fragments/tmux-cockpit"
mkdir -p "$fragment"
cat > "$fragment/cockpit.json" <<'JSON'
{
  "profiles": [
    {
      "name": "Nu + tmux cockpit",
      "commandline": "cmd.exe /c \"%LOCALAPPDATA%\\Programs\\dotfiles-windows\\home\\.local\\bin\\tmux-windows.cmd\"",
      "startingDirectory": "%USERPROFILE%",
      "font": { "face": "CaskaydiaCove NF" }
    }
  ]
}
JSON

# config.nu sources both. jq writes CRLF on Windows.
[ -e ~/.cache/nushell/init/zoxide.nu ] || bash "$repo/hooks/generate-shell-init.sh"
jq() { command jq "$@" | tr -d '\r'; }
export -f jq
bash "$repo/hooks/install-claude-hooks.sh"
# Native Claude defaults to Alt+V. Keep any explicit Ctrl+V override.
keys=~/.claude/keybindings.json
if [ ! -e "$keys" ]; then
    mkdir -p ~/.claude
    cp "$repo/install/claude-keybindings.json" "$keys"
else
    tmp=$(mktemp "$keys.XXXXXX")
    trap 'rm -f "$tmp"' EXIT
    jq -e --slurpfile defaults "$repo/install/claude-keybindings.json" '
        if any(.bindings[]?; .context == "Chat") then
            (.bindings[] | select(.context == "Chat") | .bindings) |= ($defaults[0].bindings[0].bindings + .)
        else .bindings += $defaults[0].bindings end
    ' "$keys" > "$tmp"
    mv "$tmp" "$keys"
    trap - EXIT
fi
say "done: open WezTerm, or the 'Nu + tmux cockpit' profile in Windows Terminal"
for t in jq fzf tv rg fd bat nvim lazygit yazi zoxide python3 clang; do
    command -v $t > /dev/null || say "missing on PATH: $t"
done
