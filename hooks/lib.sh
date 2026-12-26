# shellcheck shell=bash
# Sourced by the bash hooks. $tag names the hook in its messages.
log()  { printf '\033[1;34m::\033[0m %s: %s\n' "$tag" "$*" >&2; }
warn() { printf '\033[1;33m!!\033[0m %s: %s\n' "$tag" "$*" >&2; }

# put_settings FILE JSON VERB: write only a change, through a file beside it: a
# truncated settings.json takes a whole Claude profile with it.
put_settings() {
    local f=$1 name="~${1#"$HOME"}" tmp
    [ "$2" = "$(cat "$f")" ] && return
    tmp=$(mktemp "$f.XXXXXX") || { warn "mktemp failed for $name"; return; }
    printf '%s\n' "$2" > "$tmp" && mv "$tmp" "$f" && log "$3 $name" \
        || { warn "write failed for $name"; rm -f "$tmp"; }
}
