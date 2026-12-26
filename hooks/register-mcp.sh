#!/usr/bin/env bash
# Register the tmux MCP server with Claude Code.
# TRAP: `mcpServers` in ~/.claude.json (user scope), NOT ~/.claude/settings.json,
# where it is ignored (measured). See internals/provisioning.
set -u

tag=mcp
. "$(dirname "$0")/lib.sh"

if ! command -v claude > /dev/null 2>&1; then
    warn "claude is not on PATH — tmux-mcp stays unregistered (install Claude Code, then re-run \`claude mcp add --scope user tmux-mcp\`)"
    exit 0
fi

# tmux-mcp 2.4 dropped -scope and exits on it: drop a registration that has it.
if jq -e '.mcpServers["tmux-mcp"].args // [] | index("-scope")' "$HOME/.claude.json" > /dev/null 2>&1; then
    env -u CLAUDE_CONFIG_DIR claude mcp remove --scope user tmux-mcp > /dev/null 2>&1
fi

log "registering tmux-mcp (user scope, shell-type bash)"
out="$(env -u CLAUDE_CONFIG_DIR claude mcp add --scope user tmux-mcp -- \
    "$HOME/.local/bin/tmux-mcp" -shell-type bash 2>&1)" \
    && log "tmux-mcp registered (${out##*$'\n'})" \
    || case "$out" in
        *"already exists"*) log "tmux-mcp already registered — nothing to do" ;;
        *) warn "claude mcp add failed: ${out:-no error text}" ;;
       esac

exit 0