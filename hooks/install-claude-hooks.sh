#!/usr/bin/env bash
# Wire Claude Code's state hooks (~/.local/bin/tmux-claude-state) into every
# profile's settings.json. See internals/tmux.
#
# TRAP: those files are the user's: the block is MERGED in, and only entries naming
# tmux-claude-state are replaced.
# TRAP: EVERY profile: `cc` runs Claude under ~/.claude/<profile>, whose
# settings.json is a copy, not a link.
set -u

tag=claude-hooks
. "$(dirname "$0")/lib.sh"

cmd="$HOME/.local/bin/tmux-claude-state"

if ! command -v jq > /dev/null 2>&1; then
    warn "jq is not on PATH — hooks stay unwired (install jq, then re-run \`rr\`)"
    exit 0
fi

root="$HOME/.claude/settings.json"
[ -f "$root" ] || { mkdir -p "$(dirname "$root")"; printf '{}\n' > "$root"; }

# Notification is the idle nudge: a finished turn nobody came back to. Both session
# events CLEAR, as a pane outlives the Claude in it.
wire() {
    local f=$1 out
    jq -e . "$f" > /dev/null 2>&1 || { warn "~${f#$HOME} is not valid JSON — left alone"; return; }

    out=$(jq --arg cmd "$cmd" '
      def keep(ev):
          ((.hooks[ev] // [])
           | map(.hooks |= map(select((.command // "") | test("tmux-claude-state") | not)))
           | map(select((.hooks | length) > 0)));
      def wire(ev; state):
          .hooks[ev] = (keep(ev) + [{hooks: [{type: "command",
              command: (if state == "" then $cmd else $cmd + " " + state end)}]}]);
      (.hooks //= {})
      | wire("UserPromptSubmit"; "working")
      | wire("Notification";     "waiting")
      | wire("Stop";             "done")
      | wire("SessionStart";     "")
      | wire("SessionEnd";       "")
    ' "$f") || { warn "jq failed on ~${f#$HOME} — left alone"; return; }

    put_settings "$f" "$out" wired
}

wire "$root"
for f in "$HOME"/.claude/*/settings.json; do
    [ -f "$f" ] && wire "$f"
done

exit 0
