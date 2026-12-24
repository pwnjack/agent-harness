#!/usr/bin/env bash
# Runs the setup script printed in docs/internals/cloud.md in a temporary home:
# it installs the harness, runs again safely, and exits zero when the clone fails.
set -uo pipefail
repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd) || exit 1
unset HERDR_CONFIG_PATH HERDR_PANE_ID HERDR_SOCKET_PATH HARNESS_ROLE HARNESS_SIDEBAR_SYNC
tmp=$(mktemp -d) || exit 1
trap 'rm -rf -- "$tmp"' EXIT
export HOME="$tmp/home" CLAUDE_CONFIG_DIR="$tmp/home/.claude" CODEX_HOME="$tmp/codex"
export XDG_STATE_HOME="$tmp/state" XDG_CONFIG_HOME="$tmp/config"
mkdir -p -- "$CLAUDE_CONFIG_DIR" "$CODEX_HOME" "$tmp/bin" || exit 1
for command in claude codex systemctl uname gh ssh-add; do
  printf '#!/usr/bin/env bash\nexit 0\n' > "$tmp/bin/$command" || exit 1
done
printf '#!/usr/bin/env bash\nprintf "claude: current\\ncodex: current\\n"\n' > "$tmp/bin/herdr" || exit 1
# "git clone" copies this checkout instead of reaching the network.
cat > "$tmp/bin/git" <<'SH'
#!/usr/bin/env bash
[ "$1" = clone ] || exit 0
[ -z "${TEST_CLONE_FAILS:-}" ] || exit 128
for destination in "$@"; do :; done
cp -R -- "$TEST_REPO" "$destination"
SH
chmod +x -- "$tmp"/bin/* || exit 1
export PATH="$tmp/bin:$PATH" TEST_REPO="$repo"
fail=0
ok() { printf 'ok   %s\n' "$1"; }
no() { printf 'FAIL %s\n' "$1"; fail=1; }
check() { local what=$1; shift; if "$@" >/dev/null 2>&1; then ok "$what"; else no "$what"; fi; }

sed -n '/^#!\/bin\/bash$/,/^exit 0$/p' "$repo/docs/internals/cloud.md" |
  sed "s#^dir=.*#dir='$tmp/harness'#" > "$tmp/cloud.sh"
check "the guide holds a setup script" grep -q '^exit 0$' "$tmp/cloud.sh"
check "a failed clone still exits zero" env TEST_CLONE_FAILS=1 bash "$tmp/cloud.sh"
check "a failed clone installs nothing" test ! -e "$HOME/.claude/harness"
check "it runs" bash "$tmp/cloud.sh"
check "the global instructions are installed" \
  cmp -s "$HOME/.claude/CLAUDE.md" "$repo/claude/CLAUDE.global.md"
check "a skill is reachable at the path the global instructions name" \
  test -f "$HOME/.claude/harness/claude/skills/build/SKILL.md"
check "it runs again" bash "$tmp/cloud.sh"
exit "$fail"
