#!/usr/bin/env bash
# Claude Code SessionStart hook. Claude Code exports the plugin's userConfig
# options to hook processes (CLAUDE_PLUGIN_OPTION_<KEY>) but not to the Bash
# commands Claude runs, so this copies the SubQ key into CLAUDE_ENV_FILE, which
# Claude Code sources before each Bash command in the session. The skill's
# scripts then read CLAUDE_PLUGIN_OPTION_SUBQ_API_KEY from their environment.
#
# Prints nothing: a SessionStart hook's stdout is added to Claude's context,
# and the key must never reach it.
set -u
key="${CLAUDE_PLUGIN_OPTION_SUBQ_API_KEY:-}"
[[ -n "$key" && -n "${CLAUDE_ENV_FILE:-}" ]] || exit 0
# A newline or NUL could break out of the export line; a real key has neither.
[[ "$key" != *$'\n'* && "$key" != *$'\r'* ]] || exit 0
# Single-quote the value so the env file is a plain assignment, never code.
quoted="'${key//\'/\'\\\'\'}'"
umask 077
printf 'export CLAUDE_PLUGIN_OPTION_SUBQ_API_KEY=%s\n' "$quoted" >>"$CLAUDE_ENV_FILE"
exit 0
