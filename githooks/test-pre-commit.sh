#!/usr/bin/env bash
# Exercise the fast hook on the index, independent of the native helper and the worktree.
set -uo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd) || exit 1
tmp=$(mktemp -d) || exit 1
trap 'rm -rf -- "$tmp"' EXIT
export HOME="$tmp/home" GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE HARNESS_FULL_PRE_COMMIT
mkdir -p -- "$HOME" "$tmp/bin" || exit 1
tool="${HARNESS_TOOL:-$here/../bin/harness-tool}"
if [ ! -x "$tool" ]; then printf '%s\n' 'test-pre-commit: install harness-tool' >&2; exit 1; fi
export HARNESS_TOOL="$tmp/bin/missing-tool"

git init -q -- "$tmp/repo" || exit 1
cd -- "$tmp/repo" || exit 1
git config core.hooksPath "$here" || exit 1
git config user.name Tester || exit 1
git config user.email tester@example.invalid || exit 1

fail=0
ok() { printf 'ok   %s\n' "$1"; }
no() { printf 'FAIL %s\n' "$1"; fail=1; }
path=$'--script with space\nand newline.sh'
printf '#!/bin/sh\nprintf "ok\\n"\n' > "./$path"
git add -- "$path" || exit 1
printf '#!/bin/sh\nif\n' > "./$path"
if git commit -qm 'valid index' > "$tmp/output" 2>&1; then
  ok 'commit checks the valid staged blob, not the broken worktree'
else
  no 'valid index rejected'; cat -- "$tmp/output"
fi

git add -- "$path" || exit 1
printf '#!/bin/sh\nprintf "fixed\\n"\n' > "./$path"
if ! git commit -qm 'invalid index' > "$tmp/output" 2>&1 &&
   grep -q 'invalid shell syntax in staged file' "$tmp/output"; then
  ok 'commit rejects a broken staged blob even when the worktree is fixed'
else
  no 'broken staged script not rejected'; cat -- "$tmp/output"
fi

git rm -f -- "$path" || exit 1
ln -s -- 'not a script' 'link.sh' || exit 1
git add -- link.sh || exit 1
if git commit -qm 'delete and symlink' > "$tmp/output" 2>&1; then
  ok 'deletions and symlinks are not parsed as shell'
else
  no 'deletion or symlink rejected'; cat -- "$tmp/output"
fi

printf 'trailing space \n' > note.md
git add -- note.md || exit 1
if ! git commit -qm 'bad whitespace' > "$tmp/output" 2>&1 &&
   grep -q 'trailing whitespace' "$tmp/output"; then
  ok 'commit rejects staged whitespace errors'
else
  no 'whitespace error not rejected'; cat -- "$tmp/output"
fi
git reset -q -- note.md || exit 1
mkdir -p githooks || exit 1
cp -- "$here/snapshot.sh" githooks/snapshot.sh || exit 1
cat > test.sh <<'TEST'
#!/usr/bin/env bash
set -euo pipefail
git ls-files --error-unmatch -- test.sh >/dev/null
test "$(cat -- sample.txt)" = staged
TEST
printf 'staged\n' > sample.txt
git add -- test.sh sample.txt githooks/snapshot.sh || exit 1
printf 'unstaged\n' > sample.txt
if HARNESS_TOOL="$tool" HARNESS_FULL_PRE_COMMIT=1 git commit -qm 'full check uses staged tree' > "$tmp/output" 2>&1; then
  ok 'opt-in full check accepts the staged tree'
else
  no 'opt-in full check failed'; cat -- "$tmp/output"
fi
exit "$fail"
