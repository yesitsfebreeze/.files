# env.nu
# Why this file is shaped the way it is:
#   manual → internals/nushell-modules

# ── PATH repair (R1) ────────────────────────────────────────────────────────
$env.PATH = (
    $env.PATH
    | prepend ($nu.home-dir | path join ".local" "bin")
    | prepend ($nu.home-dir | path join ".cargo" "bin")
    | prepend ($nu.home-dir | path join ".opencode" "bin")
    | append [
        "/opt/homebrew/bin"
        "/opt/homebrew/sbin"
        "/home/linuxbrew/.linuxbrew/bin"
        "/home/linuxbrew/.linuxbrew/sbin"
        "/usr/local/bin"
        "/usr/bin"
        "/bin"
        "/usr/sbin"
        "/sbin"
    ]
    | uniq
)

# ── Environment (R2) ────────────────────────────────────────────────────────
$env.XDG_CONFIG_HOME = ($nu.home-dir | path join ".config")
$env.XDG_DATA_HOME = ($env.XDG_DATA_HOME? | default ($nu.home-dir | path join ".local" "share"))

$env.RIPGREP_CONFIG_PATH = ($nu.home-dir | path join ".config" "ripgrep" "config")

$env.EDITOR = "nvim"
$env.VISUAL = "nvim"

# Kern host: skip its ask-before-act confirmations.
$env.KERN_YOLO = "1"

# Kern development mode: the daemon hot-reloads its logic and keeps memory.
$env.KERN_DEV = "1"

$env.SHELL = $nu.current-exe

# This repo's clone: `rr` pulls and deploys from here (dotfiles.sh).
$env.DOTFILES = ($nu.home-dir | path join "dev" "dotfiles")

# Kept variables: F5 e e writes them as KEY=VALUE lines (~/.local/bin/envs).
# The file lives outside this repo because it may hold secrets.
let kept_env = ($env.XDG_STATE_HOME? | default ($nu.home-dir | path join ".local" "state") | path join "env" "vars")
if ($kept_env | path exists) {
    open --raw $kept_env | lines
    | parse --regex '^(?<k>[A-Za-z_][A-Za-z0-9_]*)=(?<v>.*)$'
    | reduce --fold {} {|it, acc| $acc | upsert $it.k $it.v }
    | load-env
}

# ── Start dir (R7) ──────────────────────────────────────────────────────────
# TRAP: only OUTSIDE tmux — inside it this `cd` defeats every `-c` (splits
# inherit, an F5 tile starts at `~`); `tmux-main` seeds the session instead.
# manual → internals/tmux, "Where the start dir is read".
if $nu.is-interactive and ($env.TMUX? | is-empty) {
    let dev_dir = ($nu.home-dir | path join "dev")
    mkdir $dev_dir
    let state = ($env.XDG_STATE_HOME? | default ($nu.home-dir | path join ".local" "state"))
    let startdir_file = ($state | path join "nushell" "startdir.txt")
    let start = (if ($startdir_file | path exists) {
        let d = (open --raw $startdir_file | str trim)
        if (($d | is-not-empty) and ($d | path exists)) { $d } else { null }
    } else { null })
    cd (if ($start == null) { $dev_dir } else { $start })
}

# No Ollama probe (R2, retired): `ollama-host` only ever answered
# `http://127.0.0.1:11434`, which is every Ollama client's default, so the
# spawn set nothing the clients did not already assume.

# TypeSafe key for orly / fast-jev-compaction, read from the Keychain (never
# stored here). Interactive only, and bounded: a locked Keychain can block
# `security` indefinitely. Read once per tmux server: the first shell hands
# it to the server's global environment and every later pane inherits it,
# so a new pane pays no Keychain round trip (~25 ms).
if $nu.is-interactive and (which security | is-not-empty) and ($env.TYPESAFE_API_KEY? | default "" | is-empty) {
    $env.TYPESAFE_API_KEY = (try { ^bounded 3 security find-generic-password -a typesafe/api-key -s kern -w | str trim } catch { "" })
    if ($env.TMUX? | default "" | is-not-empty) and ($env.TYPESAFE_API_KEY | is-not-empty) {
        ^tmux set-environment -g TYPESAFE_API_KEY $env.TYPESAFE_API_KEY
    }
}
