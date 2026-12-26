# The prompt's cached segments. manual → internals/nushell-modules

# `git status` can take seconds and PROMPT_COMMAND blocks every Enter, so the
# prompt draws the cached segment and a pre_prompt job refreshes it for the next
# render (`⋯` marks the one between). Language versions: the same, for an hour.
# Caches are written by rename. Segments are plain text; prompt.nu owns the SGR.

def _seg_dir [name: string] { (_state_dir) | path join $name }

# No spawn: this is the render path. `path exists`, as `.git` is a FILE in a worktree.
def _gitseg_root [] {
    mut p = $env.PWD
    loop {
        if ($"($p)/.git" | path exists) { return $p }
        let parent = ($p | path dirname)
        if $parent == $p { return null }
        $p = $parent
    }
}

def _gitseg_key [root: string] { $root | hash sha256 | str substring 0..15 }

def _gitseg_file [root: string] { (_seg_dir "gitseg") | path join (_gitseg_key $root) }

# One query for all panes (file lock), 10 s limit; an error keeps the last cache.
def _gitseg_refresh [root: string] {
    let worker = ($nu.home-dir | path join ".local/bin/prompt-git")
    ^python3 $worker $root (_gitseg_file $root)
}

def _gitseg [] {
    let root = (_gitseg_root)
    if ($root == null) { return "" }
    let f = (_gitseg_file $root)
    if not ($f | path exists) { return " ⋯ " }
    open --raw $f
}

def --env _gitseg_revalidate [] {
    let root = (_gitseg_root)
    if ($root == null) { return }
    let f = (_gitseg_file $root)
    let now = (date now)
    if ($f | path exists) {
        let age = ($now - (ls $f | get 0.modified))
        if $age >= 0sec and $age < 750ms { return }
    }
    let last = ($env._GITSEG_LAST? | default null)
    if $last != null and $last.root == $root and ($now - $last.at) < 750ms { return }
    $env._GITSEG_LAST = {root: $root, at: $now}
    job spawn { _gitseg_refresh $root } | ignore
}

# ── language versions ────────────────────────────────────────────────────────
# Markers are looked up in the current directory, then at the repo root.

const LANGSEG_MARKERS = [
    [lang marker];
    [nodejs "package.json"]
    [nodejs "node_modules"]
    [nodejs ".nvmrc"]
    [rust "Cargo.toml"]
    [rust "Cargo.lock"]
    [golang "go.mod"]
    [golang "go.sum"]
    [golang "go.work"]
    [python ".python-version"]
    [python "pyproject.toml"]
    [python "requirements.txt"]
    [python "setup.py"]
    [python "setup.cfg"]
]
const LANGSEG_ORDER = [nodejs rust golang python]

def _langseg_present [] {
    let root = (_gitseg_root)
    let dirs = ([$env.PWD] | append (if ($root == null) { [] } else { [$root] }))
    ($dirs | each {|d|
        $LANGSEG_MARKERS
        | where {|m| ($d | path join $m.marker | path exists) }
        | get lang
    } | flatten | uniq)
}

def _langseg_file [lang: string] { (_seg_dir "langseg") | path join $"($lang).ver" }

def _langseg_refresh [langs: list<string>] {
    for lang in $langs {
        let v = (try {
            match $lang {
                "nodejs" => { (^node --version | str trim) }
                "rust" => { "v" + (^rustc --version | split row " " | get 1) }
                "golang" => { (^go version | split row " " | get 1) }
                "python" => { (^python3 --version | split row " " | get 2) }
                _ => { "" }
            }
        } catch { "" })
        let d = (_seg_dir "langseg")
        mkdir $d
        let tmp = ($d | path join $".($lang).($nu.pid).new")
        ($v | str trim) | save -f --raw $tmp
        mv -f $tmp (_langseg_file $lang)
    }
}

def _langseg [] {
    let present = (_langseg_present)
    $LANGSEG_ORDER
    | where {|lang| $lang in $present }
    | each {|lang|
        let f = (_langseg_file $lang)
        if not ($f | path exists) { return "" }
        let v = (open --raw $f | str trim)
        if ($v | is-empty) { "" } else { $"  ($v) " }
    }
    | str join ""
}

# An empty file counts as an answer: that tool is absent.
def --env _langseg_revalidate [] {
    let present = (_langseg_present)
    if ($present | is-empty) { return }
    let stale = ($present | where {|lang|
        let f = (_langseg_file $lang)
        if not ($f | path exists) { true } else { (ls $f | get 0.modified) < ((date now) - 1hr) }
    })
    if ($stale | is-empty) { return }
    job spawn { _langseg_refresh $stale } | ignore
}

$env.config.hooks.pre_prompt = (
    ($env.config.hooks.pre_prompt? | default [])
    | append {|| _gitseg_revalidate }
)
$env.config.hooks.pre_prompt = (
    ($env.config.hooks.pre_prompt? | default [])
    | append {|| _langseg_revalidate }
)