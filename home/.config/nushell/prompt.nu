# The prompt, drawn in nushell. manual → internals/nushell-modules

# ~0.1 ms a render: every block is a constant, an env lookup or gitseg's cache.
# TRAP: sourced LAST: it calls gitseg's defs (config.nu, MODULES).

# ── styles ──────────────────────────────────────────────────────────────────
const P_SGR0    = "\e[90m"        # fg surface0, the line opener
const P_OS      = "\e[100;37m"    # os+username: bg bright-black, fg white
const P_TO_DIR  = "\e[43;90m"     # fg surface0, bg peach
const P_TO_GIT  = "\e[42;33m"     # fg peach, bg green
const P_TO_LANG = "\e[46;32m"     # fg green, bg teal
const P_TO_DUR  = "\e[44;36m"     # fg teal, bg blue
const P_FROM_DUR = "\e[0m\e[34m"  # reset, then fg blue
const P_TO_SYS  = "\e[35;41m"     # fg magenta, bg red    (header only)
const P_FROM_SYS = "\e[0m\e[41m"  # reset, then fg red   (header only)
const P_CRUST   = "\e[30m"        # text on any filled block
const P_RESET   = "\e[0m"
const P_OK      = "\e[1;32m"      # the character line, success
const P_ERR     = "\e[1;31m"      # the character line, failure

def _prompt_os [] {
    match $nu.os-info.name { "macos" => "󰀵", "windows" => "\u{f05b3}", _ => "󰌽" }
}

# ── the directory block ──────────────────────────────────────────────────────
# Inside a repo: its name plus the path below; elsewhere `~`. More than three
# components collapse to `…/`.
const P_DIR_SUBS = {
    Documents: "󰈙", Downloads: " ", Music: "󰝚", Pictures: " ", Developer: "󰲋"
}

def _prompt_dir [] {
    let root = (_gitseg_root)
    let core = (if ($root != null) {
        let rel = ($env.PWD | path relative-to $root | str trim --left --char "/")
        if ($rel | is-empty) or ($rel == ".") { [($root | path basename)] } else {
            [($root | path basename) ...($rel | split row "/")]
        }
    } else {
        ($env.PWD | str replace $nu.home-dir "~" | str replace -a "\\" "/" | split row "/")
    } | where {|c| ($c | is-not-empty) and ($c != "/") })
    let core = ($core | each {|c| $P_DIR_SUBS | get --optional $c | default $c })
    if ($core | length) > 3 {
        ["…" ...($core | last 3)] | str join "/"
    } else if ($root != null) {
        ["…" ...$core] | str join "/"
    } else {
        $core | str join "/"
    }
}

# ── the duration clock ───────────────────────────────────────────────────────
# The two most significant units: `3s`, `1m 30s`, `2h 5m`, `2d 6h`.
def _prompt_dur_text [ms: int] {
    if $ms < 1000 { $"($ms)ms"
    } else if $ms < 60000 { $"(($ms // 1000))s"
    } else if $ms < 3600000 {
        let s = (($ms mod 60000) // 1000)
        if $s > 0 { $"(($ms // 60000))m ($s)s" } else { $"(($ms // 60000))m" }
    } else if $ms < 86400000 {
        let m = (($ms mod 3600000) // 60000)
        if $m > 0 { $"(($ms // 3600000))h ($m)m" } else { $"(($ms // 3600000))h" }
    } else {
        let h = (($ms mod 86400000) // 3600000)
        if $h > 0 { $"(($ms // 86400000))d ($h)h" } else { $"(($ms // 86400000))d" }
    }
}

# No command duration here: nushell 0.115 evaluates PROMPT_COMMAND on keystrokes,
# never when a command ends (measured), so no render can know it.

# ── the render ───────────────────────────────────────────────────────────────
def _prompt [] {
    let lang = (_langseg)
    let git = (_gitseg)
    let ok = (($env.LAST_EXIT_CODE? | default 0) == 0)
    let first = ((_prompt_first) | path exists)
    let line = (if $first {
        rm -p (_prompt_first)
        (_prompt_header)
    } else {
        [
            $P_SGR0 $P_OS (_prompt_os) " " ($env.USER? | default "") " "
            $P_TO_DIR $P_CRUST " " (_prompt_dir) " "
            $P_TO_GIT (if ($git | is-empty) { "" } else { $"($P_CRUST)($git)" })
            $P_TO_LANG (if ($lang | is-empty) { "" } else { $"($P_CRUST)($lang)" })
            $P_TO_DUR $P_FROM_DUR $P_RESET
        ] | str join ""
    })
    [
        $line
        "\n" (if $ok { $P_OK } else { $P_ERR }) $P_RESET
    ] | str join ""
}

# ── the shell header ─────────────────────────────────────────────────────────
# The first prompt of a shell is wide: full path, segments, date, uptime, load
# (two spawns, once). A flag file per shell says which is first: closures cannot
# write $env.
def _prompt_first [] { (_state_dir) | path join $"first-($nu.pid).txt" }
def _prompt_uptime [] {
    let boot = (try {
        if $nu.os-info.name == "macos" {
            ^sysctl -n kern.boottime | split row " " | get 3 | str trim --char "," | into int
        } else if $nu.os-info.name == "windows" {
            (((date now) - (sys host | get uptime)) | into int) / 1_000_000_000 | math floor
        } else {
            # TRAP: kern.boottime (seconds) is macOS only; Linux has /proc/uptime.
            let now_s = ((date now | into int) / 1_000_000_000 | math floor)
            $now_s - (open /proc/uptime | split row " " | first | into float | math floor)
        }
    } catch { null })
    if $boot == null { return null }
    # TRAP: `date now | into int` is NANOSECONDS.
    let now_s = ((date now | into int) / 1_000_000_000 | math floor)
    _prompt_dur_text (($now_s - $boot) * 1000)
}

def _prompt_load [] {
    try {
        if $nu.os-info.name == "macos" {
            ^sysctl -n vm.loadavg | split row " " | get 1 | into float | math round --precision 1 | into string
        } else {
            open /proc/loadavg | split row " " | first | into float | math round --precision 1 | into string
        }
    } catch { "" }
}

def _prompt_header [] {
    let git = (_gitseg)
    let lang = (_langseg)
    let up = (_prompt_uptime)
    let load = (_prompt_load)
    let dir = ($env.PWD | str replace $nu.home-dir "~")
    let t = (date now | format date "%a %H:%M")
    [
        $P_SGR0 $P_OS (_prompt_os) " " ($env.USER? | default "") " "
        $P_TO_DIR $P_CRUST " " $dir " "
        $P_TO_GIT (if ($git | is-empty) { "" } else { $"($P_CRUST)($git)" })
        $P_TO_LANG (if ($lang | is-empty) { "" } else { $"($P_CRUST)($lang)" })
        $P_TO_DUR $P_CRUST " " $t " "
        (if $up == null { "" } else { $"($P_TO_SYS)($P_CRUST) up ($up) ($load) " })
        $P_FROM_SYS $P_RESET
    ] | str join ""
}

# ── registration ─────────────────────────────────────────────────────────────
$env.PROMPT_COMMAND = {|| _prompt }
$env.PROMPT_COMMAND_RIGHT = ""
$env.PROMPT_INDICATOR = ""
$env.PROMPT_MULTILINE_INDICATOR = "\e[90m∅\e[0m "

# Arm the first-render flag; sweep those of shells that died before a prompt.
if $nu.is-interactive {
    let d = ((_state_dir) | into string | str replace -a "\\" "/")
    let stale = (glob $"($d)/first-*.txt" | where {|f| $f != (_prompt_first)})
    if ($stale | is-not-empty) { rm -p ...$stale }
    "1" | save -f --raw (_prompt_first)
}