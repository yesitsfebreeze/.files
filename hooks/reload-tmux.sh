#!/bin/sh
# A running tmux server keeps the config it started with: reload it.
tmux info >/dev/null 2>&1 || exit 0
tmux source-file "${XDG_CONFIG_HOME:-$HOME/.config}/tmux/tmux.conf"
# terminal-features apply only at attach: say so on a client that lacks `sync`.
tmux list-clients -F '#{client_tty} ,#{client_termfeatures},' | grep -v ',sync,' |
    while read -r tty _; do tmux display -c "$tty" -d 5000 'no sync on this client, redraws flicker: tmux detach-client -E "tmux attach"'; done
