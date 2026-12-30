#!/usr/bin/env bash
# Exercise setup against old links and fresh homes, without machine state.
set -uo pipefail

repo=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
self=$repo/test-setup.sh
unset HERDR_CONFIG_PATH HERDR_PANE_ID HERDR_SOCKET_PATH HARNESS_ROLE HARNESS_SIDEBAR_SYNC
# An inherited insteadOf rule would rewrite the brain's remote.
unset GIT_CONFIG_COUNT GIT_CONFIG_PARAMETERS
export GIT_CONFIG_NOSYSTEM=1
tmp=$(mktemp -d) && tmp=$(cd -- "$tmp" && pwd -P) || exit 1   # macOS links /var to /private/var
trap 'rm -rf -- "$tmp"' EXIT
export HOME="$tmp/home" CLAUDE_CONFIG_DIR="$tmp/home/.claude" CODEX_HOME="$tmp/home/.codex"
export XDG_STATE_HOME="$tmp/state" XDG_CONFIG_HOME="$tmp/config"
mkdir -p -- "$HOME" "$CLAUDE_CONFIG_DIR/skills" "$CODEX_HOME" "$XDG_STATE_HOME" "$XDG_CONFIG_HOME" "$tmp/bin"
# systemd-analyze --user needs a runtime directory; a container has none.
export XDG_RUNTIME_DIR="$tmp/runtime"
mkdir -m 700 -- "$XDG_RUNTIME_DIR"
for command in claude codex ssh-add; do
  printf '#!/usr/bin/env bash\nexit 0\n' > "$tmp/bin/$command"
done
cat > "$tmp/bin/uname" <<'SH'
#!/usr/bin/env bash
printf '%s\n' "${TEST_UNAME:-Linux}"
SH
cat > "$tmp/bin/gh" <<'SH'
#!/usr/bin/env bash
printf '%s\n' "${TEST_VISIBILITY:-PRIVATE}"
SH
cat > "$tmp/bin/systemctl" <<'SH'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$TEST_SYSTEMCTL_LOG"
SH
export TEST_SYSTEMCTL_LOG="$tmp/systemctl.log"
: > "$TEST_SYSTEMCTL_LOG"
printf '#!/usr/bin/env bash\nprintf "claude: current\\ncodex: current\\n"\n' > "$tmp/bin/herdr"
chmod -- +x "$tmp"/bin/*
export PATH="$tmp/bin:$PATH"

# Setup configures the clone's hooks, so exercise a disposable clone too.
source_repo=$repo
prepare_clone() {
  local destination=$1 directory
  mkdir -p -- "$destination" || return 1
  cp -- "$source_repo/setup.sh" "$destination/setup.sh" || return 1
  for directory in claude codex brain githooks herdr lib; do
    cp -R -- "$source_repo/$directory" "$destination/$directory" || return 1
  done
  git init -q -b main -- "$destination"
}
prepare_clone "$tmp/clone" || exit 1
repo="$tmp/clone"

fail=0
ok() { printf 'ok   %s\n' "$1"; }
no() { printf 'FAIL %s\n' "$1"; fail=1; }
setup() {
  if bash -- "$repo/setup.sh" "$@" > "$tmp/output" 2>&1; then return 0; fi
  no "setup.sh $*"
  cat -- "$tmp/output"
  return 1
}
exec_argument() {
  sed -n 's/^ExecStart=//p' "$1" | jq -Rr --arg part "$2" '
    capture("^(?<first>\\\"([^\\\"\\\\]|\\\\.)*\\\") (?<second>.*)$")
    | .[$part] | fromjson'
}
verify_units() {
  if command -v systemd-analyze >/dev/null 2>&1; then
    if systemd-analyze --user verify "$1" "$2" > "$tmp/verify" 2>&1; then
      ok "$3"
    else no "$3"; cat -- "$tmp/verify"; fi
  else ok 'skip: systemd-analyze unavailable'; fi
}

# Set up dangling instruction and skill links.
ln -s -- "$HOME/.config/claude/CLAUDE.global.md" "$CLAUDE_CONFIG_DIR/CLAUDE.md"
ln -s -- "$HOME/.config/claude/skills/delegate" "$CLAUDE_CONFIG_DIR/skills/delegate"
ln -s -- "$HOME/.config/codex/AGENTS.global.md" "$CODEX_HOME/AGENTS.md"
ln -s -- "$repo/claude/skills/removed" "$CLAUDE_CONFIG_DIR/skills/removed"
cat > "$CLAUDE_CONFIG_DIR/settings.json" <<'JSON'
{
  "advisorModel": "fable",
  "keepMe": 1,
  "permissions": {
    "deny": ["Read(/private/user/**)", "Read(**/.env)", "Read(/private/user/**)"],
    "allow": ["Read(/public/**)"],
    "ask": ["Bash(deploy *)"]
  },
  "statusLine": {"type": "command", "command": "bash ~/.config/claude/statusline.sh"},
  "hooks": {
    "SessionStart": [{"hooks": [{"type": "command", "command": "bash '/x/herdr-agent-state.sh' session"}]}],
    "PreToolUse": [{"matcher": "Agent", "hooks": [{"type": "command", "command": "sh ~/.config/claude/hooks/agent-guard.sh"}]}]
  }
}
JSON
chmod -- 640 "$CLAUDE_CONFIG_DIR/settings.json"
cp -p -- "$CLAUDE_CONFIG_DIR/settings.json" "$tmp/mode-reference"
setup
if [ "$(readlink "$CLAUDE_CONFIG_DIR/CLAUDE.md")" = "$repo/claude/CLAUDE.global.md" ] \
   && [ "$(readlink "$CLAUDE_CONFIG_DIR/skills/delegate")" = "$repo/claude/skills/delegate" ] \
   && [ "$(readlink "$CODEX_HOME/AGENTS.md")" = "$repo/claude/CLAUDE.global.md" ]; then
  ok 'upgrade: CLAUDE.md, skills/delegate and AGENTS.md link into the new clone'
else no 'upgrade: CLAUDE.md, skills/delegate and AGENTS.md link into the new clone'; fi

if jq -e 'has("advisorModel") == false and .keepMe == 1
  and ([.hooks.SessionStart[].hooks[].command] == ["bash '\''/x/herdr-agent-state.sh'\'' session",
    "sh ~/.claude/harness/claude/hooks/advisor-reset.sh"])' \
  "$CLAUDE_CONFIG_DIR/settings.json" >/dev/null; then
  ok 'upgrade: advisorModel removed, keepMe kept, herdr hook kept'
else no 'upgrade: advisorModel removed, keepMe kept, herdr hook kept'; fi

commands_correct() {
  jq -e '[.hooks.PreToolUse[]?.hooks[]? | select(.command | contains("agent-guard.sh"))] as $guards
    | ($guards | length) == 1
      and $guards[0].command == "sh ~/.claude/harness/claude/hooks/agent-guard.sh"
      and .statusLine.command == "bash ~/.claude/harness/claude/statusline.sh"' "$CLAUDE_CONFIG_DIR/settings.json" >/dev/null
}
if commands_correct; then
  ok 'upgrade: exactly one guard hook, naming ~/.claude/harness; status line names ~/.claude/harness'
else no 'upgrade: exactly one guard hook, naming ~/.claude/harness; status line names ~/.claude/harness'; fi

if [ ! -L "$CLAUDE_CONFIG_DIR/skills/removed" ]; then ok 'upgrade: dangling harness links removed'
else no 'upgrade: dangling harness links removed'; fi
mode=$(LC_ALL=C ls -ld -- "$CLAUDE_CONFIG_DIR/settings.json")
reference=$(LC_ALL=C ls -ld -- "$tmp/mode-reference")
if [ "${mode%% *}" = "${reference%% *}" ]; then ok 'upgrade: settings mode preserved'
else no 'upgrade: settings mode preserved'; fi

cp -p -- "$CLAUDE_CONFIG_DIR/settings.json" "$tmp/once.json"
setup
if cmp -s -- "$tmp/once.json" "$CLAUDE_CONFIG_DIR/settings.json"; then ok 'upgrade: settings unchanged on second run'
else no 'upgrade: settings unchanged on second run'; fi
if jq -e --slurpfile tracked "$repo/claude/settings.json" '
  .permissions.deny == (["Read(/private/user/**)"] + $tracked[0].permissions.deny)
  and .permissions.allow == ["Read(/public/**)"]
  and .permissions.ask == ["Bash(deploy *)"]
  and ([.permissions.deny[] | select(. == "Read(**/.env)")] | length) == 1
' "$CLAUDE_CONFIG_DIR/settings.json" >/dev/null; then
  ok 'permissions: user rules survive two runs; tracked deny rules added once in order'
else no 'permissions: user rules survive two runs; tracked deny rules added once in order'; fi

# Exercise tracked allow/ask entries alongside overlapping live rules.
cp -- "$repo/claude/settings.json" "$tmp/tracked-settings"
jq '.permissions.allow = ["Read(/public/**)", "Read(/tracked/**)"]
  | .permissions.ask = ["Bash(tracked *)", "Bash(deploy *)"]' \
  "$tmp/tracked-settings" > "$repo/claude/settings.json"
setup
cp -- "$CLAUDE_CONFIG_DIR/settings.json" "$tmp/permission-once"
setup
if cmp -s -- "$tmp/permission-once" "$CLAUDE_CONFIG_DIR/settings.json" \
   && jq -e '.permissions.allow == ["Read(/public/**)", "Read(/tracked/**)"]
     and .permissions.ask == ["Bash(deploy *)", "Bash(tracked *)"]' \
     "$CLAUDE_CONFIG_DIR/settings.json" >/dev/null; then
  ok 'permissions: tracked allow and ask rules merge once after live rules'
else no 'permissions: tracked allow and ask rules merge once after live rules'; fi
cp -- "$tmp/tracked-settings" "$repo/claude/settings.json"

export HOME="$tmp/fresh" CLAUDE_CONFIG_DIR="$tmp/fresh/.claude" CODEX_HOME="$tmp/fresh/.codex"
setup --dry-run
if [ ! -e "$HOME" ]; then ok 'fresh: dry run leaves home absent'
else no 'fresh: dry run leaves home absent'; fi
setup
if [ "$(readlink "$HOME/.claude/harness")" = "$repo" ]; then ok 'fresh: ~/.claude/harness points at the clone'
else no 'fresh: ~/.claude/harness points at the clone'; fi
# The path the instructions name; setup must not link it to itself.
if bash -- "$HOME/.claude/harness/setup.sh" > "$tmp/output" 2>&1 \
   && [ "$(readlink "$HOME/.claude/harness")" = "$repo" ] \
   && [ "$(readlink "$CLAUDE_CONFIG_DIR/skills/learn")" = "$repo/claude/skills/learn" ]; then
  ok 'fresh: setup run through ~/.claude/harness keeps the links'
else no 'fresh: setup run through ~/.claude/harness keeps the links'; cat -- "$tmp/output"; fi
# Any other path to the clone is the user's choice of path, symlink or not.
ln -s -- "$repo" "$tmp/clone-alias"
if bash -- "$tmp/clone-alias/setup.sh" > "$tmp/output" 2>&1 \
   && [ "$(readlink "$HOME/.claude/harness")" = "$tmp/clone-alias" ]; then
  ok 'fresh: setup run through another symlink moves the link there'
else no 'fresh: setup run through another symlink moves the link there'; cat -- "$tmp/output"; fi

# The Herdr sidebar layout and the Codex hooks reach their live files.
export HOME="$tmp/sidebar" CLAUDE_CONFIG_DIR="$tmp/sidebar/.claude" CODEX_HOME="$tmp/sidebar/.codex"
export XDG_CONFIG_HOME="$tmp/sidebar/config"
mkdir -p -- "$CODEX_HOME"
herdr_config="$XDG_CONFIG_HOME/herdr/config.toml"
setup --dry-run
if [ ! -e "$herdr_config" ] && [ ! -e "$CODEX_HOME/hooks.json" ]; then
  ok 'dry run: neither file written'
else no 'dry run: neither file written'; fi
setup
if grep -qxF -- 'sidebar_width = 34' "$herdr_config" 2>/dev/null; then ok 'setup: herdr layout merged'
else no 'setup: herdr layout merged'; fi
if jq -e '[.hooks.SessionStart, .hooks.UserPromptSubmit, .hooks.PostToolUse, .hooks.Stop]
  | all(.[]?; any(.[].hooks[]?; .command | contains("codex/hooks/sidebar.sh")))' \
  "$CODEX_HOME/hooks.json" >/dev/null 2>&1; then
  ok 'setup: codex sidebar hooks added'
else no 'setup: codex sidebar hooks added'; fi
cp -- "$herdr_config" "$tmp/herdr-once"
cp -- "$CODEX_HOME/config.toml" "$tmp/codex-config-once"
cp -- "$CODEX_HOME/hooks.json" "$tmp/hooks-once"
setup
if cmp -s -- "$tmp/herdr-once" "$herdr_config" \
   && cmp -s -- "$tmp/codex-config-once" "$CODEX_HOME/config.toml" \
   && cmp -s -- "$tmp/hooks-once" "$CODEX_HOME/hooks.json"; then
  ok 'second setup: herdr config, codex config and hooks.json byte-identical'
else no 'second setup: herdr config, codex config and hooks.json byte-identical'; fi
export XDG_CONFIG_HOME="$tmp/config"

# The stable command path stays in ~/.claude with a custom config directory.
export HOME="$tmp/custom" CLAUDE_CONFIG_DIR="$tmp/custom-config" CODEX_HOME="$tmp/custom-codex"
mkdir -p -- "$HOME/.claude"
printf 'keep this file\n' > "$HOME/.claude/harness"
setup
if [ "$(readlink "$HOME/.claude/harness")" = "$repo" ] && commands_correct \
   && [ "$(readlink "$CLAUDE_CONFIG_DIR/CLAUDE.md")" = "$repo/claude/CLAUDE.global.md" ]; then
  ok 'custom config: stable harness link and configured instruction link'
else no 'custom config: stable harness link and configured instruction link'; fi
saved=false
for backup in "$XDG_STATE_HOME"/agent-harness-backup/*/.claude/harness*; do
  if [ -f "$backup" ] && [ "$(cat -- "$backup")" = 'keep this file' ]; then saved=true; fi
done
if "$saved"; then ok 'custom config: existing harness file backed up'
else no 'custom config: existing harness file backed up'; fi

if [ "$(git -C "$repo" config --local core.hooksPath)" = githooks ]; then
  ok 'plain setup: harness hooks configured'
else no 'plain setup: harness hooks configured'; fi
if [ ! -e "$CLAUDE_CONFIG_DIR/projects/.git" ] \
   && [ ! -e "$XDG_CONFIG_HOME/systemd/user/brain-commit.service" ] \
   && [ ! -e "$XDG_STATE_HOME/agent-brain.git" ] \
   && [ ! -s "$TEST_SYSTEMCTL_LOG" ] \
   && jq -e 'has("autoDreamEnabled") | not' "$CLAUDE_CONFIG_DIR/settings.json" >/dev/null; then
  ok 'plain setup: no brain repository, units, timer or auto-dream'
else no 'plain setup: no brain repository, units, timer or auto-dream'; fi

# Hide both agents even when they are installed on the host.
mkdir -p -- "$tmp/no-claude"
for command in awk bash basename cat cmp date dirname git grep jq ln mkdir mktemp readlink; do
  ln -s -- "$(command -v "$command")" "$tmp/no-claude/$command"
done
# rm may be a wrapper that looks up the real one on PATH.
printf '#!%s\nPATH=%q exec rm "$@"\n' "$BASH" "$PATH" > "$tmp/no-claude/rm"
chmod -- +x "$tmp/no-claude/rm"
export HOME="$tmp/without-claude" CLAUDE_CONFIG_DIR="$tmp/without-claude/config"
export CODEX_HOME="$tmp/without-claude/codex"
if PATH="$tmp/no-claude" bash -- "$repo/setup.sh" > "$tmp/output" 2>&1 \
   && [ ! -e "$HOME" ] && [ ! -L "$HOME/.claude/harness" ]; then
  ok 'neither agent: no harness link or config directory created'
else no 'neither agent: no harness link or config directory created'; fi

# Codex hooks also run through the shared harness link.
cp -- "$tmp/bin/codex" "$tmp/no-claude/codex"
export HOME="$tmp/codex-only" CLAUDE_CONFIG_DIR="$tmp/codex-only/config"
export CODEX_HOME="$tmp/codex-only/codex" XDG_STATE_HOME="$tmp/codex-only/state"
export XDG_CONFIG_HOME="$tmp/codex-only/xdg-config"
if PATH="$tmp/no-claude" bash -- "$repo/setup.sh" > "$tmp/output" 2>&1 \
   && [ "$(readlink "$HOME/.claude/harness")" = "$repo" ] \
   && [ "$(readlink "$CODEX_HOME/AGENTS.md")" = "$repo/claude/CLAUDE.global.md" ] \
   && [ -x "$HOME/.claude/harness/codex/hooks/sidebar.sh" ] \
   && [ ! -e "$CLAUDE_CONFIG_DIR" ] \
   && jq -e --arg command "bash '$HOME/.claude/harness/codex/hooks/sidebar.sh'" \
     'any(.hooks.SessionStart[].hooks[]; .command == $command)' "$CODEX_HOME/hooks.json" >/dev/null; then
  ok 'Codex only: shared harness link resolves the installed sidebar hook'
else no 'Codex only: shared harness link resolves the installed sidebar hook'; cat -- "$tmp/output"; fi

# A source archive has no local Git configuration to update.
prepare_clone "$tmp/archive" || exit 1
if [ "$repo" = "$tmp/clone" ]; then ok 'prepare_clone leaves the caller repo unchanged'
else no 'prepare_clone leaves the caller repo unchanged'; fi
mv -- "$tmp/archive/.git" "$tmp/archive-metadata"
export HOME="$tmp/archive-home" CLAUDE_CONFIG_DIR="$tmp/archive-home/config"
export CODEX_HOME="$tmp/archive-home/codex"
if bash -- "$tmp/archive/setup.sh" > "$tmp/output" 2>&1 \
   && [ "$(readlink "$HOME/.claude/harness")" = "$tmp/archive" ] \
   && jq -e '.permissions.deny | length > 0' "$CLAUDE_CONFIG_DIR/settings.json" >/dev/null; then
  ok 'archive: setup succeeds without a .git entry'
else no 'archive: setup succeeds without a .git entry'; cat -- "$tmp/output"; fi

brain_home() {
  export HOME="$tmp/brain-$1" CLAUDE_CONFIG_DIR="$tmp/brain-$1/config"
  export CODEX_HOME="$tmp/brain-$1/codex" XDG_STATE_HOME="$tmp/brain-$1/state"
  export XDG_CONFIG_HOME="$tmp/brain-$1/xdg-config"
  : > "$TEST_SYSTEMCTL_LOG"
}
refused() {
  if bash -- "$repo/setup.sh" --brain > "$tmp/output" 2>&1; then
    no "$1"
  elif [ ! -e "$HOME" ] && [ ! -s "$TEST_SYSTEMCTL_LOG" ]; then
    ok "$1"
  else no "$1"; fi
}
brain_home darwin
TEST_UNAME=Darwin refused 'brain: Darwin refused without creating anything'
brain_home public
TEST_VISIBILITY=PUBLIC refused 'brain: public remote refused without creating anything'
brain_home missing-gh
# A minimal PATH ensures an installed gh cannot hide this missing dependency.
mkdir -p -- "$tmp/no-gh"
for command in date dirname jq uname; do
  ln -s -- "$(command -v "$command")" "$tmp/no-gh/$command"
done
bash_path=$(command -v bash)
ln -s -- "$bash_path" "$tmp/no-gh/bash"
if PATH="$tmp/no-gh" "$bash_path" "$repo/setup.sh" --brain > "$tmp/output" 2>&1; then
  no 'brain: missing gh refused without creating anything'
elif [ ! -e "$HOME" ] && [ ! -s "$TEST_SYSTEMCTL_LOG" ] \
   && grep -qF -- '--brain requires gh' "$tmp/output"; then
  ok 'brain: missing gh refused without creating anything'
else no 'brain: missing gh refused without creating anything'; fi

brain_home directory
mkdir -p -- "$CLAUDE_CONFIG_DIR/projects"
git init -q -b main -- "$CLAUDE_CONFIG_DIR/projects"
printf 'untouched\n' > "$CLAUDE_CONFIG_DIR/projects/.git/sentinel"
cp -- "$CLAUDE_CONFIG_DIR/projects/.git/config" "$tmp/original-config"
if bash -- "$repo/setup.sh" --brain > "$tmp/output" 2>&1; then
  no 'brain: existing .git directory refused unchanged'
elif cmp -s -- "$tmp/original-config" "$CLAUDE_CONFIG_DIR/projects/.git/config" \
   && [ "$(cat -- "$CLAUDE_CONFIG_DIR/projects/.git/sentinel")" = untouched ] \
   && [ ! -e "$HOME/.claude" ] && [ ! -e "$XDG_STATE_HOME" ]; then
  ok 'brain: existing .git directory refused unchanged'
else no 'brain: existing .git directory refused unchanged'; fi
brain_home foreign
mkdir -p -- "$CLAUDE_CONFIG_DIR/projects"
printf 'gitdir: /some/other/repository.git\n' > "$CLAUDE_CONFIG_DIR/projects/.git"
cp -- "$CLAUDE_CONFIG_DIR/projects/.git" "$tmp/original-gitfile"
if bash -- "$repo/setup.sh" --brain > "$tmp/output" 2>&1; then
  no 'brain: foreign gitfile refused unchanged'
elif cmp -s -- "$tmp/original-gitfile" "$CLAUDE_CONFIG_DIR/projects/.git" \
   && [ ! -e "$HOME/.claude" ] && [ ! -e "$XDG_STATE_HOME" ]; then
  ok 'brain: foreign gitfile refused unchanged'
else no 'brain: foreign gitfile refused unchanged'; fi

brain_home symlink
mkdir -p -- "$CLAUDE_CONFIG_DIR/projects" "$XDG_STATE_HOME"
printf 'gitdir: %s/agent-brain.git\n' "$XDG_STATE_HOME" > "$tmp/symlink-gitfile"
ln -s -- "$tmp/symlink-gitfile" "$CLAUDE_CONFIG_DIR/projects/.git"
if bash -- "$repo/setup.sh" --brain > "$tmp/output" 2>&1; then
  no 'brain: symlinked .git refused unchanged'
elif [ "$(readlink "$CLAUDE_CONFIG_DIR/projects/.git")" = "$tmp/symlink-gitfile" ] \
   && [ "$(cat -- "$tmp/symlink-gitfile")" = "gitdir: $XDG_STATE_HOME/agent-brain.git" ] \
   && [ ! -e "$HOME/.claude" ] && [ ! -s "$TEST_SYSTEMCTL_LOG" ] \
   && grep -q -- '^setup: refusing existing repository' "$tmp/output"; then
  ok 'brain: symlinked .git refused unchanged'
else no 'brain: symlinked .git refused unchanged'; fi

brain_home orphan
mkdir -p -- "$XDG_STATE_HOME/agent-brain.git"
printf 'untouched\n' > "$XDG_STATE_HOME/agent-brain.git/sentinel"
if bash -- "$repo/setup.sh" --brain > "$tmp/output" 2>&1; then
  no 'brain: orphaned git directory refused before setup changes'
elif [ ! -e "$CLAUDE_CONFIG_DIR" ] && [ ! -e "$HOME/.claude" ] \
   && [ ! -s "$TEST_SYSTEMCTL_LOG" ] \
   && [ "$(cat -- "$XDG_STATE_HOME/agent-brain.git/sentinel")" = untouched ] \
   && grep -qF -- 'refusing existing brain git directory' "$tmp/output"; then
  ok 'brain: orphaned git directory refused before setup changes'
else no 'brain: orphaned git directory refused before setup changes'; fi

brain_home whitelist-link
setup --brain
projects="$CLAUDE_CONFIG_DIR/projects"
printf 'elsewhere\n' > "$tmp/whitelist-target"
rm -f -- "$projects/.gitignore"
ln -s -- "$tmp/whitelist-target" "$projects/.gitignore"
if bash -- "$repo/setup.sh" --brain > "$tmp/output" 2>&1; then
  no 'brain: symlinked whitelist refused on a repeat run'
elif [ "$(cat -- "$tmp/whitelist-target")" = elsewhere ] && [ -L "$projects/.gitignore" ] \
   && grep -qF -- 'refusing non-regular whitelist' "$tmp/output"; then
  ok 'brain: symlinked whitelist refused on a repeat run, its target untouched'
else no 'brain: symlinked whitelist refused on a repeat run, its target untouched'; cat -- "$tmp/output"; fi

# Recreate interruptions after each repository initialisation step.
for stage in init remote enabled config whitelist staged; do
  brain_home "interrupted-$stage"
  projects="$CLAUDE_CONFIG_DIR/projects"
  mkdir -p -- "$projects" "$XDG_STATE_HOME"
  git init -q -b main --separate-git-dir "$XDG_STATE_HOME/agent-brain.git" -- "$projects"
  if [ "$stage" != init ]; then
    git -C "$projects" remote add origin git@github.com:pwnjack/agent-brain.git
  fi
  case "$stage" in enabled|config|whitelist|staged)
    git -C "$projects" config --local brain.enabled true ;; esac
  case "$stage" in config|whitelist|staged)
    git -C "$projects" config --local brain.remote git@github.com:pwnjack/agent-brain.git ;; esac
  case "$stage" in whitelist|staged)
    cp -- "$repo/brain/gitignore" "$projects/.gitignore" ;; esac
  if [ "$stage" = staged ]; then
    git -C "$projects" add -- .gitignore
    printf 'leave staged\n' > "$projects/user-file"
    git -C "$projects" add -f -- user-file
  fi
  setup --brain
  if [ "$(git -C "$projects" remote get-url origin 2>/dev/null)" = git@github.com:pwnjack/agent-brain.git ] \
     && [ "$(git -C "$projects" config --bool brain.enabled)" = true ] \
     && [ "$(git -C "$projects" config brain.remote)" = git@github.com:pwnjack/agent-brain.git ] \
     && [ "$(git -C "$projects" ls-tree --name-only HEAD 2>/dev/null)" = .gitignore ] \
     && [ "$(git -C "$projects" rev-list --count HEAD 2>/dev/null)" = 1 ] \
     && git -C "$projects" show HEAD:.gitignore > "$tmp/repaired-ignore" \
     && cmp -s -- "$repo/brain/gitignore" "$tmp/repaired-ignore" \
     && { [ "$stage" != staged ] \
       || [ "$(git -C "$projects" diff --cached --name-only)" = user-file ]; }; then
    ok "brain: interrupted after $stage repaired with one whitelist commit"
  else no "brain: interrupted after $stage repaired with one whitelist commit"; fi
done

brain_home custom
# Preserve the same live keys and external hook as the upgrade fixture.
mkdir -p -- "$CLAUDE_CONFIG_DIR"
cp -- "$tmp/once.json" "$CLAUDE_CONFIG_DIR/settings.json"
setup --brain
projects="$CLAUDE_CONFIG_DIR/projects"
service="$XDG_CONFIG_HOME/systemd/user/brain-commit.service"
timer="$XDG_CONFIG_HOME/systemd/user/brain-commit.timer"
if [ -f "$projects/.git" ] \
   && [ "$(cat -- "$projects/.git")" = "gitdir: $XDG_STATE_HOME/agent-brain.git" ] \
   && [ "$(git -C "$projects" symbolic-ref --short HEAD 2>/dev/null)" = main ] \
   && [ "$(git -C "$projects" remote get-url origin 2>/dev/null)" = git@github.com:pwnjack/agent-brain.git ] \
   && [ "$(git -C "$projects" config --bool brain.enabled)" = true ] \
   && [ "$(git -C "$projects" config brain.remote)" = git@github.com:pwnjack/agent-brain.git ] \
   && [ "$(git -C "$projects" ls-tree --name-only HEAD 2>/dev/null)" = .gitignore ] \
   && [ "$(git -C "$projects" log -1 --format='%an <%ae> %cn <%ce> %s' 2>/dev/null)" = 'brain <brain@localhost> brain <brain@localhost> brain: start' ] \
   && cmp -s -- "$repo/brain/gitignore" "$projects/.gitignore" \
   && git -C "$projects" show HEAD:.gitignore > "$tmp/committed-ignore" \
   && cmp -s -- "$repo/brain/gitignore" "$tmp/committed-ignore"; then
  ok 'brain: separate git dir, main, remote, opt-in config and exact committed whitelist'
else no 'brain: separate git dir, main, remote, opt-in config and exact committed whitelist'; fi
if jq -e '.autoDreamEnabled == true and .keepMe == 1
  and any(.hooks.SessionStart[].hooks[]; .command == "bash '\''/x/herdr-agent-state.sh'\'' session")' \
  "$CLAUDE_CONFIG_DIR/settings.json" >/dev/null \
  && jq -e 'has("autoDreamEnabled") | not' "$repo/claude/settings.json" >/dev/null; then
  ok 'brain: auto-dream enabled only in live settings; keepMe and herdr hook preserved'
else no 'brain: auto-dream enabled only in live settings; keepMe and herdr hook preserved'; fi
if [ -f "$service" ] && [ -f "$timer" ]; then
  first=$(exec_argument "$service" first)
  second=$(exec_argument "$service" second)
  if [ "$first" = "$repo/brain/commit.sh" ] && [ -x "$first" ] \
     && [ "$second" = "$projects" ] && grep -qxF -- Type=oneshot "$service"; then
    ok 'brain: unit arguments name executable and custom config projects path'
  else no 'brain: unit arguments name executable and custom config projects path'; fi
  if grep -qxF -- OnStartupSec=2min "$timer" \
     && grep -qxF -- OnUnitActiveSec=30min "$timer" \
     && grep -qxF -- WantedBy=timers.target "$timer" \
     && [ "$(cat -- "$TEST_SYSTEMCTL_LOG")" = "--user daemon-reload
--user enable --now brain-commit.timer" ]; then
    ok 'brain: timer schedule installed and enabled through user systemctl'
  else no 'brain: timer schedule installed and enabled through user systemctl'; fi
  verify_units "$service" "$timer" 'brain: rendered units pass systemd-analyze --user verify'
  cp -- "$service" "$tmp/service-once"
  cp -- "$timer" "$tmp/timer-once"
  cp -- "$projects/.git" "$tmp/gitfile-once"
  cp -- "$XDG_STATE_HOME/agent-brain.git/config" "$tmp/config-once"
  cp -- "$CLAUDE_CONFIG_DIR/settings.json" "$tmp/brain-settings-once"
  head_once=$(git -C "$projects" rev-parse HEAD)
  setup --brain
  if [ "$(git -C "$projects" rev-parse HEAD)" = "$head_once" ] \
     && cmp -s -- "$service" "$tmp/service-once" \
     && cmp -s -- "$timer" "$tmp/timer-once" \
     && cmp -s -- "$projects/.git" "$tmp/gitfile-once" \
     && cmp -s -- "$XDG_STATE_HOME/agent-brain.git/config" "$tmp/config-once" \
     && cmp -s -- "$CLAUDE_CONFIG_DIR/settings.json" "$tmp/brain-settings-once"; then
    ok 'brain: second run leaves commit, gitfile, config, units and settings identical'
  else no 'brain: second run leaves commit, gitfile, config, units and settings identical'; fi
else
  no 'brain: service and timer installed'
fi

printf '# Updated whitelist from a harness upgrade.\n' >> "$repo/brain/gitignore"
head_before_refresh=$(git -C "$projects" rev-parse HEAD)
setup --brain --dry-run
if ! cmp -s -- "$repo/brain/gitignore" "$projects/.gitignore" \
   && [ "$(git -C "$projects" rev-parse HEAD)" = "$head_before_refresh" ]; then
  ok 'brain: dry run leaves an outdated whitelist and HEAD unchanged'
else no 'brain: dry run leaves an outdated whitelist and HEAD unchanged'; fi
setup --brain
if cmp -s -- "$repo/brain/gitignore" "$projects/.gitignore" \
   && [ "$(git -C "$projects" rev-parse HEAD)" = "$head_before_refresh" ] \
   && ! git -C "$projects" diff --quiet -- .gitignore \
   && git -C "$projects" diff --cached --quiet; then
  ok 'brain: repeat setup refreshes an outdated whitelist for the next memory commit'
else no 'brain: repeat setup refreshes an outdated whitelist for the next memory commit'; fi

# Verify systemd's parser against a real executable path containing spaces.
prepare_clone "$tmp/clone with spaces" || exit 1
repo="$tmp/clone with spaces"
brain_home spaces
setup --brain
verify_units "$XDG_CONFIG_HOME/systemd/user/brain-commit.service" \
  "$XDG_CONFIG_HOME/systemd/user/brain-commit.timer" \
  'brain: clone path with spaces passes systemd-analyze --user verify'

# Check executable-path quoting for a clone path containing quotes and backslashes.
prepare_clone "$tmp/clone with a \"quote and a \\slash" || exit 1
repo="$tmp/clone with a \"quote and a \\slash"
brain_home quoted
setup --brain
service="$XDG_CONFIG_HOME/systemd/user/brain-commit.service"
if [ -f "$service" ]; then
  first=$(exec_argument "$service" first)
  if [ "$first" = "$repo/brain/commit.sh" ] && [ -x "$first" ]; then
    ok 'brain: quoted and backslashed clone path dequotes to an existing executable'
  else no 'brain: quoted and backslashed clone path dequotes to an existing executable'; fi
else no 'brain: unit installed for quoted clone path'; fi

brain_home dry-run
setup --brain --dry-run
if [ ! -e "$HOME" ] && [ ! -s "$TEST_SYSTEMCTL_LOG" ]; then
  ok 'brain: dry run creates no repository, config, units or timer'
else no 'brain: dry run creates no repository, config, units or timer'; fi

# Before init, Git probes must not discover an unrelated enclosing repository.
brain_home dry-parent
projects="$CLAUDE_CONFIG_DIR/projects"
mkdir -p -- "$projects"
git init -q -b main -- "$HOME"
git -C "$HOME" -c user.name=test -c user.email=test@localhost \
  -c commit.gpgsign=false -c core.hooksPath=/dev/null commit -q --allow-empty -m parent
git -C "$HOME" remote add origin /unrelated-parent
cp -- "$HOME/.git/config" "$tmp/parent-config"
parent_head=$(git -C "$HOME" rev-parse HEAD)
setup --brain --dry-run
if grep -qF -- "would run: git -C $projects remote add origin git@github.com:pwnjack/agent-brain.git" "$tmp/output" \
   && grep -qF -- 'commit -m brain: start --only -- .gitignore' "$tmp/output" \
   && [ ! -e "$projects/.git" ] && [ ! -e "$XDG_STATE_HOME" ] \
   && cmp -s -- "$tmp/parent-config" "$HOME/.git/config" \
   && [ "$(git -C "$HOME" rev-parse HEAD)" = "$parent_head" ]; then
  ok 'brain: fresh dry run previews remote and commit inside an unrelated parent repo'
else no 'brain: fresh dry run previews remote and commit inside an unrelated parent repo'; fi

# The timer must not inherit a relative config path from the setup process.
brain_home relative
mkdir -p -- "$HOME"
(
  cd -- "$HOME" || exit 1
  export CLAUDE_CONFIG_DIR='relative config'
  setup --brain || exit 1
  service="$XDG_CONFIG_HOME/systemd/user/brain-commit.service"
  second=$(exec_argument "$service" second)
  [ "$second" = "$HOME/relative config/projects" ]
)
if [ "$?" -eq 0 ]; then ok 'brain: relative config resolved to an absolute projects argument'
else no 'brain: relative config resolved to an absolute projects argument'; fi

# Run the documented removal against links installed through a logical clone
# path, so its comparisons must use the link target rather than a physical path.
prepare_clone "$tmp/removal-clone" || exit 1
repo="$tmp/removal-clone"
ln -s -- "$repo" "$tmp/linked-clone"
repo="$tmp/linked-clone"
brain_home removal
setup --brain
jq '.keepMe = 1 | .hooks.SessionStart += [{"hooks": [
  {"type": "command", "command": "external-hook"}]}]' \
  "$CLAUDE_CONFIG_DIR/settings.json" > "$tmp/removal-settings"
cp -- "$tmp/removal-settings" "$CLAUDE_CONFIG_DIR/settings.json"
jq '.hooks.Stop += [{"hooks": [{"type": "command", "command": "codex-external"}]}]' \
  "$CODEX_HOME/hooks.json" > "$tmp/removal-hooks"
cp -- "$tmp/removal-hooks" "$CODEX_HOME/hooks.json"
awk '
  /^## Removing the harness$/ { section = 1 }
  section && /^```bash$/ { block = 1; next }
  block && /^```$/ { exit }
  block { print }
' "$source_repo/docs/internals/setup.md" > "$tmp/removal.sh"
if [ -s "$tmp/removal.sh" ] && bash "$tmp/removal.sh" > "$tmp/removal-output" 2>&1 \
   && [ ! -L "$HOME/.claude/harness" ] \
   && [ ! -L "$CLAUDE_CONFIG_DIR/CLAUDE.md" ] \
   && [ ! -L "$CODEX_HOME/AGENTS.md" ] \
   && [ ! -L "$CLAUDE_CONFIG_DIR/skills/delegate" ] \
   && [ ! -L "$CLAUDE_CONFIG_DIR/skills/learn" ] \
   && [ -f "$CLAUDE_CONFIG_DIR/projects/.git" ] \
   && [ "$(git -C "$CLAUDE_CONFIG_DIR/projects" config --bool brain.enabled)" = false ]; then
  ok 'removal: documented commands remove logical clone links and preserve the disabled brain'
else
  no 'removal: documented commands remove logical clone links and preserve the disabled brain'
  cat -- "$tmp/removal-output"
fi
if jq -e 'has("permissions") == false and has("autoDreamEnabled") == false
  and has("statusLine") == false and .keepMe == 1
  and [.hooks.SessionStart[].hooks[].command] == ["external-hook"]' \
  "$CLAUDE_CONFIG_DIR/settings.json" >/dev/null; then
  ok 'removal: empty permissions object removed and unrelated settings kept'
else no 'removal: empty permissions object removed and unrelated settings kept'; fi
if jq -e '[.hooks[][].hooks[].command] == ["codex-external"]' "$CODEX_HOME/hooks.json" >/dev/null; then
  ok 'removal: codex sidebar hooks removed from every event, foreign codex hook kept'
else no 'removal: codex sidebar hooks removed from every event, foreign codex hook kept'
  cat -- "$CODEX_HOME/hooks.json"; fi
cp -- "$CLAUDE_CONFIG_DIR/settings.json" "$tmp/removed-settings"
if bash "$tmp/removal.sh" > "$tmp/removal-output" 2>&1 \
   && cmp -s -- "$tmp/removed-settings" "$CLAUDE_CONFIG_DIR/settings.json" \
   && [ ! -L "$CODEX_HOME/AGENTS.md" ]; then
  ok 'removal: documented commands succeed unchanged on a second run under set -e'
else no 'removal: documented commands succeed unchanged on a second run under set -e';
  cat -- "$tmp/removal-output"; fi

# With no foreign hooks, the hooks key must disappear entirely.
brain_home removal-no-foreign
setup
if bash "$tmp/removal.sh" > "$tmp/removal-output" 2>&1 \
   && jq -e 'has("hooks") == false' "$CLAUDE_CONFIG_DIR/settings.json" >/dev/null; then
  ok 'removal: empty hooks object removed when no foreign hooks remain'
else no 'removal: empty hooks object removed when no foreign hooks remain';
  cat -- "$tmp/removal-output"; fi

# Non-empty permission objects must survive removal too.
setup --brain
jq '.permissions.deny += ["Read(/private/user/**)"]
  | .permissions.allow = ["Read(/public/**)"]' "$CLAUDE_CONFIG_DIR/settings.json" > "$tmp/removal-settings"
cp -- "$tmp/removal-settings" "$CLAUDE_CONFIG_DIR/settings.json"
if bash "$tmp/removal.sh" > "$tmp/removal-output" 2>&1 \
   && jq -e '.permissions == {"deny": ["Read(/private/user/**)"], "allow": ["Read(/public/**)"]}' \
     "$CLAUDE_CONFIG_DIR/settings.json" >/dev/null; then
  ok 'removal: user permission rules survive'
else no 'removal: user permission rules survive'; cat -- "$tmp/removal-output"; fi

# Run the same documented block on the Codex-only install above, with no
# Claude config or brain repository and a malformed hooks.json left alone.
export HOME="$tmp/codex-only" CLAUDE_CONFIG_DIR="$tmp/codex-only/config"
export CODEX_HOME="$tmp/codex-only/codex" XDG_STATE_HOME="$tmp/codex-only/state"
export XDG_CONFIG_HOME="$tmp/codex-only/xdg-config"
: > "$TEST_SYSTEMCTL_LOG"
printf '{bad\n' > "$CODEX_HOME/hooks.json"
if bash "$tmp/removal.sh" > "$tmp/removal-output" 2>&1 \
   && [ ! -L "$HOME/.claude/harness" ] && [ ! -L "$CODEX_HOME/AGENTS.md" ] \
   && [ ! -e "$CLAUDE_CONFIG_DIR" ] && [ ! -s "$TEST_SYSTEMCTL_LOG" ] \
   && [ "$(cat -- "$CODEX_HOME/hooks.json")" = '{bad' ] \
   && [ -z "$(ls -- "$CODEX_HOME" | grep '^hooks\.json\.')" ] \
   && bash "$tmp/removal.sh" >> "$tmp/removal-output" 2>&1; then
  ok 'removal: Codex-only install without Claude settings or a brain is repeatable'
else no 'removal: Codex-only install without Claude settings or a brain is repeatable';
  cat -- "$tmp/removal-output"; fi

# An inherited Herdr config path must stay untouched: run this suite again with
# a sentinel in the environment and require the sentinel to stay byte-identical.
if [ -z "${TEST_SETUP_NESTED:-}" ]; then
  printf '# sentinel\n[keys]\nprefix = "ctrl+a"\n' > "$tmp/sentinel.toml"
  cp -- "$tmp/sentinel.toml" "$tmp/sentinel.before"
  TEST_SETUP_NESTED=1 HERDR_CONFIG_PATH="$tmp/sentinel.toml" bash -- "$self" > "$tmp/nested-output" 2>&1
  if cmp -s -- "$tmp/sentinel.before" "$tmp/sentinel.toml"; then ok 'inherited HERDR_CONFIG_PATH is left untouched'
  else no 'inherited HERDR_CONFIG_PATH is left untouched'; fi
fi

exit "$fail"
