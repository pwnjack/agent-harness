#!/usr/bin/env bash
# Run every tracked test-*.sh suite; --list prints their paths without running.
set -uo pipefail

list=false
case "$#:${1:-}" in
  0:) ;;
  1:--list) list=true ;;
  *) echo 'usage: ./test.sh [--list]' >&2; exit 2 ;;
esac

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)" || exit 1
cd "$repo" || exit 1
tmp=$(mktemp -d) || exit 1
# Stop running suites before their homes go, on any exit or interrupt.
trap 'kill ${pids[@]+"${pids[@]}"} 2>/dev/null; wait; rm -rf -- "$tmp"' EXIT
git ls-files -z -- '*test-*.sh' > "$tmp/suites" || exit 1
if [ ! -s "$tmp/suites" ]; then
  echo 'no test suites found' >&2
  exit 1
fi
if "$list"; then
  while IFS= read -r -d '' suite; do
    printf '%s\n' "$suite"
  done < "$tmp/suites"
  exit 0
fi

# Keep every suite away from machine state, even if it calls setup.sh.
unset HERDR_CONFIG_PATH HERDR_PANE_ID HERDR_SOCKET_PATH HARNESS_ROLE HARNESS_SIDEBAR_SYNC
mkdir -p -- "$tmp/bin" || exit 1
for command in systemctl uname gh ssh-add; do
  printf '#!/usr/bin/env bash\nexit 0\n' > "$tmp/bin/$command" || exit 1
done
printf '#!/usr/bin/env bash\nprintf "claude: current\\ncodex: current\\n"\n' > "$tmp/bin/herdr" || exit 1
chmod +x "$tmp"/bin/* || exit 1
export PATH="$tmp/bin:$PATH"

fail=0
ok() { printf 'ok   %s\n' "$1"; }
no() { printf 'FAIL %s\n' "$1"; fail=1; }
# Suites run at once, each in its own home below, and report in suite order.
n=0 suites=() pids=()
while IFS= read -r -d '' suite; do
  n=$((n + 1)) suites+=("$suite")
  (
    home="$tmp/$n"
    export HOME="$home/home" CLAUDE_CONFIG_DIR="$home/claude" CODEX_HOME="$home/codex"
    export XDG_STATE_HOME="$home/state" XDG_CONFIG_HOME="$home/config"
    mkdir -p -- "$HOME" "$CLAUDE_CONFIG_DIR" "$CODEX_HOME" "$XDG_STATE_HOME" "$XDG_CONFIG_HOME" &&
      exec bash -- "$suite"
  ) > "$tmp/$n.out" 2>&1 &
  pids+=("$!")
done < "$tmp/suites"
for ((i = 0; i < n; i++)); do
  if wait "${pids[$i]}"; then
    ok "${suites[$i]}"
  else
    no "${suites[$i]}"
    cat -- "$tmp/$((i + 1)).out"
  fi
done
exit "$fail"
