# The caller sets harness_json_repo to the checkout's absolute path.
# Keep the existing jq path for users without the optional binary.
harness_json() {
  if command -v jq >/dev/null 2>&1; then
    command jq "$@"
  else
    "${HARNESS_TOOL:-$harness_json_repo/bin/harness-tool}" json-filter "$@"
  fi
}

harness_json_available() {
  command -v jq >/dev/null 2>&1 ||
    harness_json -ne true >/dev/null 2>&1
}
