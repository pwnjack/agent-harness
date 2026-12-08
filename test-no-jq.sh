#!/usr/bin/env bash
# Exercise the installed entry points with no jq, Cargo or Python on PATH.
set -euo pipefail

src=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
helper=${HARNESS_TOOL:-$src/bin/harness-tool}
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
repo="$tmp/harness checkout"
stub="$tmp/path"
mkdir -p "$stub" "$repo/bin"
for file in setup.sh claude codex githooks herdr lib; do
  cp -R "$src/$file" "$repo/"
done
git init -q "$repo"

for name in awk bash basename cat chmod cksum cmp cp cut date dirname env find git grep ln ls mkdir mktemp mv readlink rm sed sh sleep tail tr uname wc; do
  ln -s "$(command -v "$name")" "$stub/$name"
done
test_path() { PATH="$stub" "$@"; }
test_path bash -c '! command -v jq && ! command -v cargo && ! command -v rustc && ! command -v python && ! command -v python3'

unset HARNESS_TOOL HERDR_CONFIG_PATH HERDR_PANE_ID HERDR_SOCKET_PATH HARNESS_ROLE HARNESS_SIDEBAR_SYNC HARNESS_LEAF
export HOME="$tmp/home" CLAUDE_CONFIG_DIR="$tmp/claude custom" CODEX_HOME="$tmp/codex custom"
export XDG_STATE_HOME="$tmp/state" XDG_CONFIG_HOME="$tmp/config"
export GIT_CEILING_DIRECTORIES="$tmp"
export CALLS="$tmp/herdr-calls"
mkdir -p "$HOME" "$CLAUDE_CONFIG_DIR" "$CODEX_HOME"

# A machine without the integrations needs no JSON executable at all.
test_path bash "$repo/setup.sh"
[ "$(git -C "$repo" config --local core.hooksPath)" = githooks ]
git -C "$repo" config --local --unset core.hooksPath

for name in claude codex; do
  printf '#!/bin/sh\nexit 0\n' > "$stub/$name"
done
cat > "$stub/herdr" <<'SH'
#!/bin/sh
if [ "$1 $2" = 'integration status' ]; then
  printf 'claude: current\ncodex: current\n'
elif [ "$1 $2" = 'pane report-metadata' ]; then
  printf '%s\n' "$*" >> "$CALLS"
fi
SH
chmod +x "$stub/claude" "$stub/codex" "$stub/herdr"
if test_path bash "$repo/setup.sh" >"$tmp/refusal" 2>&1; then
  echo 'setup unexpectedly allowed installing agent integration with no JSON backend' >&2
  exit 1
fi
grep -F 'require jq or a matching bin/harness-tool' "$tmp/refusal"
test ! -e "$HOME/.claude/harness"
if git -C "$repo" config --local --get core.hooksPath; then exit 1; fi

# An override limited to setup cannot keep installed hooks working later.
if HARNESS_TOOL="$helper" test_path bash "$repo/setup.sh" >"$tmp/refusal" 2>&1; then
  echo 'setup unexpectedly accepted a transient JSON backend' >&2
  exit 1
fi
grep -F 'require jq or a matching bin/harness-tool' "$tmp/refusal"
test ! -e "$HOME/.claude/harness"
if git -C "$repo" config --local --get core.hooksPath; then exit 1; fi

# Put the executable in the documented checkout location, not on PATH.
if [ -n "${HARNESS_RELEASE_DIR:-}" ]; then
  mkdir "$repo/tooling"
  cp "$src/tooling/"{Cargo.toml,release.sh} "$repo/tooling/"
  for name in install sha256sum shasum; do
    command -v "$name" >/dev/null || continue
    ln -s "$(command -v "$name")" "$stub/$name"
  done
  install_release() { test_path bash "$repo/tooling/release.sh" install "$1"; }
  install_release "$HARNESS_RELEASE_DIR"
  cmp "$helper" "$repo/bin/harness-tool"

  # A tampered download must not replace the executable already in use.
  mkdir "$tmp/corrupt"
  cp "$HARNESS_RELEASE_DIR"/harness-tool-v* "$tmp/corrupt/"
  for binary in "$tmp/corrupt"/harness-tool-v*; do
    [[ $binary = *.sha256 ]] || printf 'tampered\n' >> "$binary"
  done
  if install_release "$tmp/corrupt" >"$tmp/refusal" 2>&1; then
    echo 'installer accepted a corrupt release binary' >&2
    exit 1
  fi
  grep -F 'checksum mismatch' "$tmp/refusal"
  cmp "$helper" "$repo/bin/harness-tool"
else
  install -m 755 "$helper" "$repo/bin/harness-tool"
fi
test_path bash "$repo/setup.sh"
test -L "$HOME/.claude/harness"
claude="$CLAUDE_CONFIG_DIR/settings.json"
codex="$CODEX_HOME/hooks.json"
jq -e '.statusLine.command and (.hooks.PreToolUse | length == 2)' "$claude" >/dev/null
jq -e '(.hooks | keys | length) == 4' "$codex" >/dev/null

# Upgrade pre-existing configs with unknown keys, old paths and other hooks.
mkdir -p "$CLAUDE_CONFIG_DIR/hooks"
touch "$CLAUDE_CONFIG_DIR/hooks/present.sh"
cat > "$claude" <<'JSON'
{
  "keep": {"user": 123456789012345678901234567890},
  "permissions": {"allow": ["Read(/x)", "Read(/x)"], "deny": ["Read(/secret)"]},
  "hooks": {
    "PreToolUse": [{"matcher":"Bash","hooks":[
      {"type":"command","command":"bash /old/pkill-guard.sh"},
      {"type":"command","command":"bash ~/.claude/hooks/missing.sh"},
      {"type":"command","command":"bash ~/.claude/hooks/present.sh"}
    ]}],
    "Stop": [{"hooks":[{"type":"command","command":"user-hook"}]}]
  }
}
JSON
cat > "$codex" <<'JSON'
{"keep":true,"hooks":{"Stop":[{"hooks":[{"type":"command","command":"other-stop"}]}]}}
JSON
chmod 640 "$claude" "$codex"
cp -p "$claude" "$tmp/mode-ref"
if [ -n "${HARNESS_RELEASE_DIR:-}" ]; then
  # Simulate the old executable left in a checkout when switching tags.
  printf '#!/bin/sh\nexit 1\n' > "$repo/bin/harness-tool"
  install_release "$HARNESS_RELEASE_DIR"
  cmp "$helper" "$repo/bin/harness-tool"
fi
test_path bash "$repo/setup.sh"
test "$(ls -ld "$claude" | cut -d ' ' -f 1)" = "$(ls -ld "$tmp/mode-ref" | cut -d ' ' -f 1)"
test "$(ls -ld "$codex" | cut -d ' ' -f 1)" = "$(ls -ld "$tmp/mode-ref" | cut -d ' ' -f 1)"
grep -F '123456789012345678901234567890' "$claude"
jq -e '.permissions.allow == ["Read(/x)"] and .permissions.deny[0] == "Read(/secret)"
  and .hooks.Stop[0].hooks[0].command == "user-hook"
  and ([.hooks.PreToolUse[].hooks[].command] | any(endswith("/present.sh"))
       and all(contains("missing.sh") or startswith("bash /old/") | not))' "$claude" >/dev/null
jq -e '.keep and (.hooks.Stop | length == 2) and .hooks.Stop[0].hooks[0].command == "other-stop"' "$codex" >/dev/null
cp "$claude" "$tmp/claude-once"; cp "$codex" "$tmp/codex-once"
test_path bash "$repo/setup.sh"
cmp "$claude" "$tmp/claude-once"; cmp "$codex" "$tmp/codex-once"

# Prove runtime behaviour with the commands installed by setup.
status=$(jq -r '.statusLine.command' "$claude")
payload='{"model":{"display_name":"Example (test)"},"effort":{"level":"high"},"context_window":{"used_percentage":42}}'
out=$(printf '%s\n' "$payload" | test_path bash -c "$status")
expected=$(printf '%s\n' "$payload" | bash -c "$status")
[ "$out" = "$expected" ] && [[ $out == *Example* ]] || exit 1
for pair in 'pkill-guard.sh:pkill -f example' 'commit-pipe-guard.sh:check | tail && git commit -m x' 'git-patch-guard.sh:git add -p'; do
  name=${pair%%:*}
  fixture=$(jq -cn --arg c "${pair#*:}" '{tool_input:{command:$c}}')
  entry=$(jq -r --arg name "$name" '.hooks.PreToolUse[].hooks[].command | select(endswith($name))' "$claude")
  out=$(printf '%s\n' "$fixture" | test_path bash -c "$entry")
  expected=$(printf '%s\n' "$fixture" | bash -c "$entry")
  test "$(jq -cS . <<<"$out")" = "$(jq -cS . <<<"$expected")"
  jq -e '.hookSpecificOutput.permissionDecision == "deny"' <<<"$out" >/dev/null
  out=$(printf '%s\n' '{"tool_input":{"command":"printf ok"}}' | test_path bash -c "$entry")
  test -z "$out"
done

jq '.advisorModel = "legacy"' "$claude" > "$tmp/advisor"
cp "$tmp/advisor" "$claude"
startup=$(jq -r '.hooks.SessionStart[].hooks[].command | select(endswith("advisor-reset.sh"))' "$claude")
test_path sh -c "$startup"
jq -e 'has("advisorModel") | not' "$claude" >/dev/null

entry=$(jq -r '.hooks.SessionStart[0].hooks[0].command' "$codex")
printf '%s\n' '{"type":"turn_context","payload":{"effort":"high"}}' '{"type":"turn_context",' > "$tmp/transcript"
input=$(jq -cn --arg cwd "$repo" --arg file "$tmp/transcript" '{model:"gpt-6.1-sol",cwd:$cwd,transcript_path:$file}')
out=$(printf '%s\n' "$input" | HERDR_PANE_ID=test:1 test_path bash -c "$entry")
test -z "$out"
grep -E 'report-metadata test:1 .*--seq [0-9]+ .*repo=harness checkout .*model=.*Sol 6.1 .*effort=high' "$CALLS"

printf '{} {}\n' > "$tmp/bad"
cp "$tmp/bad" "$claude"
if test_path bash "$repo/claude/apply-settings.sh"; then exit 1; fi
cmp "$claude" "$tmp/bad"
printf '{} # not JSON\n' > "$tmp/bad"
cp "$tmp/bad" "$codex"
if test_path bash "$repo/codex/apply-hooks.sh"; then exit 1; fi
cmp "$codex" "$tmp/bad"

echo 'ok: setup, upgrade and default hooks without jq'
