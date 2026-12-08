#!/usr/bin/env bash
# Package a native helper or install a verified local release asset.
set -euo pipefail

fail() { printf 'harness-tool: %s\n' "$*" >&2; exit 1; }
root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
version=$(sed -n 's/^version = "\([0-9][0-9]*\.[0-9][0-9]*\.[0-9][0-9]*\)"$/\1/p' "$root/tooling/Cargo.toml")
[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail 'cannot read the checkout version'

case "$(uname -s)" in
  Linux) system=linux ;;
  Darwin) system=macos ;;
  *) fail 'unsupported operating system' ;;
esac
case "$(uname -m)" in
  x86_64) arch=x86_64 ;;
  arm64|aarch64) arch=aarch64 ;;
  *) fail 'unsupported architecture' ;;
esac
name="harness-tool-v$version-$system-$arch"

digest() {
  local sum
  if command -v sha256sum >/dev/null 2>&1; then
    sum=$(sha256sum < "$1")
  elif command -v shasum >/dev/null 2>&1; then
    sum=$(shasum -a 256 < "$1")
  else
    fail 'need sha256sum or shasum to verify the binary'
  fi
  sum=${sum%% *}
  [[ $sum =~ ^[0-9a-f]{64}$ ]] || fail 'could not calculate SHA-256'
  printf '%s\n' "$sum"
}

check_version() {
  local reported
  reported=$("$1" --version) && [ "$reported" = "harness-tool $version" ] ||
    fail "binary does not run as harness-tool $version"
}

case "$#:${1:-}" in
  3:package)
    mkdir -p -- "$3"
    out=$(cd -- "$3" && pwd)
    binary="$out/$name"
    source=$2
    [[ $source = /* ]] || source="$PWD/$source"
    install -m 755 "$source" "$binary"
    check_version "$binary"
    sum=$(digest "$binary")
    printf '%s  %s\n' "$sum" "$name" > "$binary.sha256"
    ;;
  2:install)
    assets=$(cd -- "$2" && pwd)
    binary="$assets/$name"
    [ -f "$binary" ] && [ -f "$binary.sha256" ] ||
      fail "need $name and $name.sha256"
    expected=$(cat -- "$binary.sha256")
    dest="$root/bin/harness-tool"
    [ ! -d "$dest" ] || fail "$dest is a directory"
    mkdir -p -- "$root/bin"
    tmp=$(mktemp -d "$root/bin/.harness-tool.XXXXXX")
    trap 'rm -rf -- "$tmp"' EXIT
    # Check the copied bytes, then replace the live executable atomically.
    install -m 755 "$binary" "$tmp/harness-tool"
    sum=$(digest "$tmp/harness-tool")
    [ "$expected" = "$sum  $name" ] || fail "checksum mismatch for $name"
    check_version "$tmp/harness-tool"
    mv -f -- "$tmp/harness-tool" "$dest"
    printf 'Installed %s at %s\n' "$name" "$dest"
    ;;
  *) fail 'usage: bash tooling/release.sh install ASSET_DIRECTORY' ;;
esac
