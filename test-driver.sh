#!/usr/bin/env bash
# Driver and pre-push failures must never silently skip checks.
set -uo pipefail
repo=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
tmp=$(mktemp -d); trap 'rm -rf -- "$tmp"' EXIT
fail=0
ok() { printf 'ok   %s\n' "$1"; }
no() { printf 'FAIL %s\n' "$1"; fail=1; }

# The driver itself must also be isolated when this suite runs directly.
export HOME="$tmp/home" CLAUDE_CONFIG_DIR="$tmp/claude" CODEX_HOME="$tmp/codex"
export XDG_STATE_HOME="$tmp/state" XDG_CONFIG_HOME="$tmp/config"
mkdir -p -- "$HOME" "$CLAUDE_CONFIG_DIR" "$CODEX_HOME" "$XDG_STATE_HOME" "$XDG_CONFIG_HOME"

mkdir -p -- "$tmp/clone"
cp -- "$repo/test.sh" "$tmp/clone/test.sh"
cat > "$tmp/clone/test-env.sh" <<'SH'
#!/usr/bin/env bash
env | grep -E '^(HERDR_CONFIG_PATH|HERDR_PANE_ID|HERDR_SOCKET_PATH|HARNESS_ROLE|HARNESS_SIDEBAR_SYNC)=' > "$TEST_DRIVER_ENV"
exit 0
SH
git -C "$tmp/clone" init -q && git -C "$tmp/clone" add test.sh test-env.sh || exit 1

TEST_DRIVER_ENV="$tmp/seen" HERDR_CONFIG_PATH="$tmp/sentinel.toml" HERDR_PANE_ID=w1:p1 \
  HERDR_SOCKET_PATH="$tmp/herdr.sock" HARNESS_ROLE=worker HARNESS_SIDEBAR_SYNC=1 \
  bash "$tmp/clone/test.sh" > "$tmp/output" 2>&1
if [ -f "$tmp/seen" ] && [ ! -s "$tmp/seen" ]; then ok 'suites see no inherited Herdr variables'
else no 'suites see no inherited Herdr variables'; cat -- "$tmp/seen" "$tmp/output" 2>/dev/null; fi

# Parallel suites: each owns its HOME, results keep suite order, a failure shows.
mkdir -p -- "$tmp/par"
cp -- "$repo/test.sh" "$tmp/par/test.sh"
# a and b each wait for the other's marker, so a serial driver fails them.
for pair in a:b b:a; do
  me=${pair%:*} other=${pair#*:}
  printf '#!/usr/bin/env bash\necho %s > "$HOME/who"; touch "$SYNC/%s"\nfor i in $(seq 50); do [ -e "$SYNC/%s" ] && break; sleep 0.1; done\n[ -e "$SYNC/%s" ] && [ "$(cat "$HOME/who")" = %s ]\n' \
    "$me" "$me" "$other" "$other" "$me" > "$tmp/par/test-$me.sh"
done
printf '#!/usr/bin/env bash\necho broken-output; exit 1\n' > "$tmp/par/test-c.sh"
git -C "$tmp/par" init -q && git -C "$tmp/par" add . || exit 1
mkdir -p -- "$tmp/sync"
SYNC="$tmp/sync" bash "$tmp/par/test.sh" > "$tmp/output" 2>&1; status=$?
printf 'ok   test-a.sh\nok   test-b.sh\nFAIL test-c.sh\nbroken-output\n' > "$tmp/expected"
if [ "$status" = 1 ] && cmp -s -- "$tmp/expected" "$tmp/output"; then
  ok 'parallel suites keep separate homes, suite order and failing output'
else no 'parallel suites: shared home, wrong order or lost output'; cat -- "$tmp/output"; fi

# An interrupted driver stops its running suites before deleting their homes.
mkdir -p -- "$tmp/stop"
cp -- "$repo/test.sh" "$tmp/stop/test.sh"
printf '#!/usr/bin/env bash\nsleep 2; touch "$MARK"\n' > "$tmp/stop/test-slow.sh"
git -C "$tmp/stop" init -q && git -C "$tmp/stop" add . || exit 1
MARK="$tmp/late" bash "$tmp/stop/test.sh" > /dev/null 2>&1 & driver=$!
sleep 1; kill -TERM "$driver"; wait "$driver"; sleep 2
if [ ! -e "$tmp/late" ]; then ok 'an interrupted driver stops its running suites'
else no 'a suite kept running after the driver was interrupted'; fi

# A git stub gives the driver a successful, empty tracked-file listing.
mkdir -p -- "$tmp/bin"
real_git=$(command -v git)
cat > "$tmp/bin/git" <<'SH'
#!/usr/bin/env bash
case "$*" in
  ls-files*) exit 0 ;;
  'rev-parse --show-toplevel') printf '%s\n' "$TEST_DRIVER_REPO" ;;
  'rev-parse --local-env-vars') printf 'GIT_DIR\n'; exit 1 ;;
  *) exec "$TEST_DRIVER_GIT" "$@" ;;
esac
SH
chmod +x "$tmp/bin/git"
for arg in '' --list; do
  if PATH="$tmp/bin:$PATH" bash "$tmp/clone/test.sh" ${arg:+"$arg"} > "$tmp/output" 2>&1; then
    no "empty suite list ($arg): driver must fail"
  elif grep -qF 'no test suites found' "$tmp/output"; then
    ok "empty suite list ($arg): driver fails with a diagnostic"
  else no "empty suite list ($arg): missing diagnostic"; fi
  cat -- "$tmp/output"
done

# pre-push tests each pushed commit, not the worktree, and stops a failing push.
src="$tmp/push"
git init -q -b main -- "$src" && git init -q --bare -- "$tmp/remote.git" || exit 1
git -C "$src" config core.hooksPath "$repo/githooks"
git -C "$src" config user.name Tester && git -C "$src" config user.email t@example.invalid || exit 1
printf '#!/usr/bin/env bash\ntest "$(cat sample)" = good\n' > "$src/test.sh"
printf 'good\n' > "$src/sample"
git -C "$src" add test.sh sample && git -C "$src" commit -qm good || exit 1
good=$(git -C "$src" rev-parse HEAD)
printf 'bad\n' > "$src/sample"
if git -C "$src" push -q "$tmp/remote.git" main main:old > "$tmp/output" 2>&1; then
  ok 'pre-push tests the pushed commit, not uncommitted work'
else no 'pre-push failed a good commit because of the worktree'; cat -- "$tmp/output"; fi
git -C "$src" commit -qam bad || exit 1
if git -C "$src" push -q "$tmp/remote.git" main > "$tmp/output" 2>&1; then
  no 'pre-push let a failing commit through'
elif grep -qF 'the full suite failed' "$tmp/output" \
     && [ "$(git -C "$tmp/remote.git" rev-parse main)" = "$good" ]; then
  ok 'pre-push refuses a commit whose suite fails'
else no 'pre-push failure: diagnostic missing or remote moved'; cat -- "$tmp/output"; fi
if git -C "$src" push -q "$tmp/remote.git" :old > "$tmp/output" 2>&1; then
  ok 'pre-push lets a branch deletion through without a tree to test'
else no 'pre-push blocked a branch deletion'; cat -- "$tmp/output"; fi

# A failed clone must stop the hook, never fall back to the real checkout,
# where a dirty passing file would hide the committed failure.
printf 'good\n' > "$src/sample"
mkdir -p -- "$tmp/noclone"
printf '#!/usr/bin/env bash\n[ "$1" = clone ] && exit 1\nexec "$TEST_DRIVER_GIT" "$@"\n' > "$tmp/noclone/git"
chmod +x "$tmp/noclone/git"
bad=$(git -C "$src" rev-parse HEAD)
if printf 'refs/heads/main %s refs/heads/main %s\n' "$bad" "$good" \
   | (cd "$src" && TEST_DRIVER_GIT="$real_git" PATH="$tmp/noclone:$PATH" bash "$repo/githooks/pre-push") > "$tmp/output" 2>&1; then
  no 'pre-push passed after a failed clone'
elif [ "$(git -C "$src" symbolic-ref -q HEAD)" = refs/heads/main ]; then
  ok 'pre-push stops on a failed clone and leaves the checkout alone'
else no 'pre-push moved the real checkout after a failed clone'; fi

# Exercise the real hook with a failing git read: no test may run.
if printf 'refs/heads/main %s refs/heads/main %s\n' "$good" "$good" \
   | (cd "$src" && TEST_DRIVER_REPO="$src" TEST_DRIVER_GIT="$real_git" PATH="$tmp/bin:$PATH" \
      bash "$repo/githooks/pre-push") > "$tmp/output" 2>&1; then
  no 'pre-push refuses a failed local-env-vars read'
elif grep -qF 'could not read local Git environment' "$tmp/output"; then
  ok 'pre-push refuses a failed local-env-vars read before running tests'
else no 'pre-push failed local-env-vars read: diagnostic missing'; cat -- "$tmp/output"; fi
exit "$fail"
