#!/usr/bin/env bash
# Export the staged tree into a private worktree using the native helper.
set -euo pipefail

here=$(cd -- "$(dirname "${BASH_SOURCE[0]}")" && pwd)
tool="${HARNESS_TOOL:-$here/../bin/harness-tool}"
if [ ! -x "$tool" ]; then
  printf '%s\n' 'snapshot: install bin/harness-tool (see README.md)' >&2
  exit 1
fi
exec "$tool" snapshot "$@"
