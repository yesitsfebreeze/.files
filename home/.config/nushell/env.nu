# manual → internals/nushell-modules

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

$env.KERN_YOLO = "1"

$env.KERN_DEV = "1"

$env.SHELL = $nu.current-exe

$env.DOTFILES = ($env.DOTFILES? | default ($nu.home-dir | path join "dev" "dotfiles"))

# F5 e e writes these (~/.local/bin/envs), outside the repo: they may be secrets.
let kept_env = ($env.XDG_STATE_HOME? | default ($nu.home-dir | path join ".local" "state") | path join "env" "vars")
if ($kept_env | path exists) {
    open --raw $kept_env | lines
    | parse --regex '^(?<k>[A-Za-z_][A-Za-z0-9_]*)=(?<v>.*)$'
    | reduce --fold {} {|it, acc| $acc | upsert $it.k $it.v }
    | load-env
}

# ── Start dir (R7) ──────────────────────────────────────────────────────────
# TRAP: only OUTSIDE tmux: inside, this `cd` defeats every `-c`.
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


# TypeSafe key from the Keychain. Bounded: a locked Keychain blocks `security`.
# Read once per tmux server, whose environment hands it to later panes (~25 ms).
if $nu.is-interactive and (which security | is-not-empty) and ($env.TYPESAFE_API_KEY? | default "" | is-empty) {
    $env.TYPESAFE_API_KEY = (try { ^bounded 3 security find-generic-password -a typesafe/api-key -s kern -w | str trim } catch { "" })
    if ($env.TMUX? | default "" | is-not-empty) and ($env.TYPESAFE_API_KEY | is-not-empty) {
        ^tmux set-environment -g TYPESAFE_API_KEY $env.TYPESAFE_API_KEY
    }
}
