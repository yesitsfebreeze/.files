# config.nu — manual → internals/nushell. Read it before changing a TRAP line.
# nushell binds names at PARSE time: `def`s are order-free within a block, but
# `alias` and `source` bind textually, so the section order is load-bearing.

# ── CONFIG ──
$env.config = {
    show_banner: false
    edit_mode: emacs
    cursor_shape: {
        emacs: block
    }
    # to the macOS Trash, scripts included; `-p` unlinks
    rm: { always_trash: true }
    table: {
        mode: rounded
        index_mode: auto
        header_on_separator: true
    }
    history: {
        max_size: 100_000
        sync_on_enter: true
        file_format: sqlite
        isolation: false
    }
    completions: {
        case_sensitive: false
        quick: true
        partial: true
        algorithm: fuzzy
        external: {
            enable: true
            max_results: 100
        }
    }
    filesize: { unit: binary }
    # OFF: reedline's kitty query reply leaks through the WezTerm pty as `^[[?0u`.
    use_kitty_protocol: false
    shell_integration: {
        # OFF: reedline re-marking a two-line prompt paints phantom blank lines.
        osc133: false
        osc633: false
        osc7: true
    }
    # Empty: two sections append a PWD closure each.
    hooks: {
        env_change: { PWD: [] }
    }
}

# ── ALIASES ──
alias cat = bat --paging=never
alias grep = rg
alias g = git
alias lg = lazygit
alias nv = nvim
alias vi = nvim
# a fresh timestamped note in ~/.notes
def nn [] {
    let dir = ("~/.notes" | path expand)
    mkdir $dir
    nvim ($dir | path join $"(date now | format date '%Y-%m-%d_%H%M%S').md")
}
alias y = yazi

alias q = exit
alias ":q" = exit
alias "/exit" = exit

# pull the repo and deploy it
def rr [] {
    git -C $env.DOTFILES pull
    sh ($env.DOTFILES | path join "dotfiles.sh")
}

def cf [file: path] {
    let f = ($file | path expand)
    if not ($f | path exists) {
        error make { msg: $"cf: no such file: ($file)" }
    }
    open --raw $f | pbcopy
    print $"copied ($f) to clipboard"
}

# ── LISTING ──

# Copied from nvim-web-devicons (lazy-lock.json pin). Directories have none.
const LS_ICONS = {
    rs: "", js: "", mjs: "", cjs: "", ts: "", tsx: "", jsx: "",
    py: "", go: "", lua: "", rb: "", php: "", java: "", c: "", h: "",
    cpp: "", hpp: "", cc: "", cs: "󰌛", swift: "", kt: "", scala: "", clj: "",
    ex: "", exs: "", vim: "",
    json: "", jsonc: "", toml: "", yaml: "", yml: "", ini: "", conf: "", cfg: "",
    md: "", markdown: "", txt: "󰈙", pdf: "", log: "󰌱", sql: "", csv: "",
    sh: "", bash: "", zsh: "", fish: "", nu: "", ps1: "󰨊",
    html: "", htm: "", css: "", scss: "", sass: "", vue: "", svelte: "",
    png: "", jpg: "", jpeg: "", gif: "", bmp: "", svg: "󰜡", webp: "", ico: "",
    mp3: "", wav: "", flac: "", ogg: "", mp4: "", mkv: "", mov: "", webm: "",
    zip: "", tar: "", gz: "", xz: "", zst: "", bz2: "", "7z": "", rar: "",
    lock: "", db: "", sqlite: "", sqlite3: "",
}

const LS_ICON_DEFAULT = ""

# TRAP: before `def ls`, so core-ls stays the builtin and the wrapper cannot recurse.
alias core-ls = ls

def decorate-ls []: table -> table {
    $in
    | sort-by type modified
    | insert icon {|row|
        if $row.type == "dir" {
            ""
        } else {
            $LS_ICONS
            | get --optional ($row.name | path parse | get extension | str lowercase)
            | default $LS_ICON_DEFAULT
        }
    }
    | move icon --before name
}

# Flags are redeclared, not --wrapped, so the builtin parses them. Only a leading
# `~` is expanded: a full `path expand` would absolutize `.`.
def ls [
    --all (-a)
    --long (-l)
    --short-names (-s)
    --full-paths (-f)
    --du (-d)
    --directory (-D)
    --mime-type (-m)
    ...pattern: string
] {
    let paths = (if ($pattern | is-empty) { ["."] } else {
        $pattern | each {|p| if ($p | str starts-with "~") { $p | path expand } else { $p } }
    })
    core-ls --all=$all --long=$long --short-names=$short_names --du=$du --directory=$directory --mime-type=$mime_type ...$paths
    | decorate-ls
}

def l  [path: string = "."] { ls    $path }
def ll [path: string = "."] { ls -l $path }
def la [path: string = "."] { ls -a $path }

# ── FUNNEL ──
source ~/.config/nushell/dirstack.nu

# Every navigation lands here: cd, zoxide, pickers, the bare-word fallback.
# A blank key confirms creating a missing dir; any other aborts.
# TRAP: never name a variable `ans`: a builtin since nushell 0.115.
def --env mkcd [dir?: path] {
    let target = if ($dir | is-empty) { $env.HOME
    } else if $dir == "-" { "-"
    } else { $dir | path expand }
    if $target != "-" and not ($target | path exists) {
        let reply = (input --numchar 1 $"Create '($target)' ? Enter to confirm. All else will cancel. ")
        if ($reply | str trim) != "" {
            print "aborted"
            return
        }
        mkdir $target
    }
    cd $target
    _startdir_save $env.PWD
}

# TRAP: after the def, so `cd` inside mkcd is the builtin, and before GENERATED,
# whose zoxide init binds `cd` when it is parsed.
alias cd = mkcd

# ── HOOKS ──
# A full-screen tool that crashed leaves the pty half-raw. This marks the
# commandlines that ran one; only then does the PWD hook pay for `stty sane`.
const TUI_WORDS = [
    tv nvim vi nv nn y yazi lazygit lg btop htop fzf less more man claude cc cr
]

$env.config.hooks.pre_execution = (
    ($env.config.hooks.pre_execution? | default [])
    | append {||
        try {
            if (commandline | split row -r '\s+' | any {|t| $t in $TUI_WORDS }) {
                $env._TUI_RAN = "1"
            }
        }
    }
)

# ── PANE KEY ENCODING ──
# `tv` (finder.nu) turns on modifyOtherKeys for its pane. If it was interrupted
# before restoring it, this does: reedline does not speak csi-u.
$env.config.hooks.pre_prompt = (
    ($env.config.hooks.pre_prompt? | default [])
    | append {||
        if ($env._TV_KEYS? | default "" | is-not-empty) {
            $env._TV_KEYS = ""
            print -n --stderr "\e[>4m"
        }
    }
)

# TRAP: the dirstack append stays FIRST: an error in a PWD closure aborts every
# closure after it.
$env.config.hooks.env_change.PWD = (
    $env.config.hooks.env_change.PWD
    | append {|before, after|
        if $before != null and $after != $before and $nu.is-interactive {
            _dirstack_push $after
        }
    }
)

$env.config.hooks.env_change.PWD = (
    $env.config.hooks.env_change.PWD
    | append {|before, after|
        if $before != null and $after != $before and $nu.is-interactive {
            # A ~50 ms spawn. `which`, not `e> /dev/null`: with nothing to spawn, nushell
            # raises before a redirect can guard it.
            if ($env._TUI_RAN? | default "" | is-not-empty) {
                $env._TUI_RAN = ""
                if (which stty | is-not-empty) { ^stty sane e> /dev/null }
            }
            # TRAP: the width test guards a HANG: at 0 columns an empty directory spins the
            # shell at 100% CPU. `print`, as the hook runner discards a closure's value.
            if ($env._NAV? | default "" | is-empty) and (term size).columns > 0 {
                try { la | print }
            }
        }
    }
)

# ── GENERATED ──
# Written by hooks/generate-shell-init.sh.
# TRAP: a `source` of a MISSING file discards this WHOLE file, so the generator
# always writes both, empty if the tool is missing.
source ~/.cache/nushell/init/zoxide.nu
source ~/.cache/nushell/init/television.nu

# ── MODULES ──
# TRAP: recents.nu before zoxide.nu and finder.nu (they call _recents_add),
# quicklist.nu after finder.nu.
source ~/.config/nushell/pass.nu
source ~/.config/nushell/claude.nu
source ~/.config/nushell/recents.nu
source ~/.config/nushell/zoxide.nu
source ~/.config/nushell/history.nu
source ~/.config/nushell/capsule.nu
source ~/.config/nushell/finder.nu
source ~/.config/nushell/quicklist.nu
source ~/.config/nushell/gitseg.nu
source ~/.config/nushell/prompt.nu

# ── PROMPT ──
# TRAP: the last module: it calls gitseg's defs, which exist only once sourced.

# TRAP: not in help.nu: `use std/help` and `def help` in one file fail to parse.
# `core-help` precedes the shadow.
use std/help
alias core-help = help
source ~/.config/nushell/help.nu

# ── THEME ──
# `theme` picks with a live preview, `theme toggle` is F5 t t.
def theme [sub?: string] {
    let sh = ($nu.home-dir | path join ".config/tinted-theming/tinty/theme.sh")
    if $sub == "toggle" { ^$sh --toggle; return }
    ^tv-go act theme
}

# ── SCREEN ──
# A fresh shell and `clear` park the prompt at the BOTTOM of the pane, so output
# grows upward. A cursor move, not newlines, which would scroll blank rows into
# the scrollback. Ctrl-L is bound to this below.
alias core-clear = clear
def _screen_bottom [] {
    let rows = (try { (term size).rows } catch { return })
    print -n (ansi -e $"(([($rows - 1) 1] | math max));1H")
}
def clear [--keep-scrollback (-k)] {
    if $keep_scrollback { core-clear --keep-scrollback } else { core-clear }
    _screen_bottom
}
if $nu.is-interactive { _screen_bottom }

# ── KEYBINDINGS ──
# LAST: reedline keeps the later of two records for a key, so these beat tv's.
# `name: quicklist` is named by a manual entry.
# TRAP: `tv_completion`'s `event: null` frees Ctrl-T from tv's own binding.
const KB_MODES = [vi_normal vi_insert emacs]

$env.config = (
    $env.config | upsert keybindings (
        $env.config.keybindings | append [
            { name: esc_clear, modifier: none, keycode: escape, mode: [emacs vi_insert], event: { edit: clear } }
            { name: clear_bottom, modifier: control, keycode: char_l, mode: $KB_MODES, event: { send: executehostcommand, cmd: "clear" } }
            { name: hist_picker_local, modifier: control, keycode: char_r, mode: $KB_MODES, event: { send: executehostcommand, cmd: "tv_history_local" } }
            { name: hist_picker_global, modifier: alt, keycode: char_r, mode: $KB_MODES, event: { send: executehostcommand, cmd: "tv_shell_history" } }
            { name: hist_up_local, modifier: none, keycode: up, mode: $KB_MODES, event: { until: [{ send: menuup } { send: executehostcommand, cmd: "_hist_local" }] } }
            { name: hist_down_local, modifier: none, keycode: down, mode: $KB_MODES, event: { until: [{ send: menudown } { send: executehostcommand, cmd: "_hist_local --down" }] } }
            { name: hist_up_global, modifier: shift, keycode: up, mode: $KB_MODES, event: { until: [{ send: menuup } { send: previoushistory }] } }
            { name: hist_down_global, modifier: shift, keycode: down, mode: $KB_MODES, event: { until: [{ send: menudown } { send: nexthistory }] } }
            { name: tv_completion, modifier: control, keycode: char_t, mode: $KB_MODES, event: null }
            { name: quicklist, modifier: control, keycode: char_q, mode: $KB_MODES, event: { send: executehostcommand, cmd: "quicklist" } }
        ]
    )
)

