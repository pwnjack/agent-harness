#!/bin/sh
# PreToolUse hook on the Agent tool. Inside Herdr every subagent runs in a
# visible pane through the delegate skill; this refuses the Agent tool there
# and points at delegate. Outside Herdr it is silent: the Agent tool is the
# fallback. web-fetch stands in for a page-fetch tool, not a worker, so it
# passes; JSON escaping keeps a prompt from spelling the unescaped key.
# shortcut: a user or plugin agent named web-fetch would pass too, fine while none is defined.
[ "${HERDR_ENV:-}" = 1 ] || exit 0
grep -Eq '"subagent_type"[[:space:]]*:[[:space:]]*"web-fetch"' && exit 0
printf '%s\n' '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"Inside Herdr every subagent runs in a pane: use the delegate skill (pane.sh). A skill'"'"'s '"'"'dispatch a subagent'"'"' names the role, not the tool."}}'
