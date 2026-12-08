# Setup, settings and removal

## Files

| Tracked | Live location | How |
|---|---|---|
| repository root | `~/.claude/harness` | symlink to the clone |
| `claude/CLAUDE.global.md` | `~/.claude/CLAUDE.md` and `~/.codex/AGENTS.md` | symlinks; one file for both agents |
| `claude/skills/*/` | `~/.claude/skills/*` | symlinks |
| `claude/hooks/agent-guard.sh` | named in the settings | run in place on every Agent call |
| `claude/hooks/pkill-guard.sh`, `commit-pipe-guard.sh`, `git-patch-guard.sh` | named in the settings | run in place on every Bash call |
| `claude/hooks/command-text.sh` | sourced by the Bash guards beside themselves | read in place |
| `claude/hooks/advisor-reset.sh` | named in the settings | run in place at non-worker startup |
| `claude/settings.json` | `~/.claude/settings.json` | merged by `claude/apply-settings.sh` |
| `claude/statusline.sh` | named in the settings | run in place |
| `codex/*.toml` | `~/.codex/config.toml` | merged by `codex/apply-config.sh` through `lib/toml-merge.sh` |
| `codex/hooks/sidebar.sh` | named in `~/.codex/hooks.json` | merged by `codex/apply-hooks.sh` |
| `herdr/sidebar.toml` | Herdr's `config.toml` | merged by `herdr/apply-config.sh` through `lib/toml-merge.sh` |
| `herdr/sidebar-report.sh` | called by the status line and the Codex hook | run in place |
| `lib/toml-merge.sh` | called by the apply scripts | run in place |
| `brain/gitignore` | `<config>/projects/.gitignore` | exact copy, committed in the brain |
| `brain/commit.sh` | named in the rendered service | run in place by the timer |
| `brain/audit.sh`, `brain/patterns` | read by `commit.sh` beside itself | run in place |
| `brain/brain-commit.service.in`, `brain/brain-commit.timer` | `~/.config/systemd/user/` | rendered with `--brain` |

`./setup.sh [--dry-run] [--brain]` does the wiring. It skips any absent tool,
moves an existing file aside into
`~/.local/state/agent-harness-backup/<time>/` instead of deleting it, deletes
skill and hook links into this repo's `claude/` whose target is gone, lets
Herdr install its own agent-state hooks, and sets the clone's
`core.hooksPath` to `githooks` when the copy has a `.git` entry.

- Live settings are regular files. Edit the tracked file, then run the apply
  script.
- `<config>` is `${CLAUDE_CONFIG_DIR:-$HOME/.claude}`, resolved once by setup
  and passed to later processes as an argument. Codex follows
  `${CODEX_HOME:-$HOME/.codex}`; state and units follow `XDG_STATE_HOME` and
  `XDG_CONFIG_HOME`.
- The harness link is `$HOME/.claude/harness`, created when Claude or Codex is
  installed.
- Setup never exports `CLAUDE_CONFIG_DIR`.
- `claude/apply-settings.sh` merges objects key by key. Permission `allow`,
  `ask` and `deny` arrays are ordered unions: live entries first, then tracked
  entries, without duplicates. Hooks have the merging rule below; other arrays
  use the tracked value. The script replaces a live hook that runs the same
  script file. It drops a live hook that names a `~/.claude/hooks` script
  absent from `<config>/hooks` but otherwise never removes a key, so a setting or permission rule dropped from
  the tracked file must be removed from the live file by hand. It always
  deletes `advisorModel`.

`--brain` repairs an interrupted initialisation when the projects gitfile
points at the expected git directory, completing the remote, opt-in config and
initial whitelist commit. It refuses an existing git directory without that
gitfile before changing anything; inspect and recover that directory manually.
Symlinked `.git` entries and foreign repositories are also refused.

The tracked `claude/settings.json` carries the `permissions.deny` list of
`Read` rules for secrets (`.env` files, `~/.ssh`, `~/.gnupg`, calendar and
vdirsyncer data), the Agent-tool guard hook, the three Bash guard hooks
(`pkill -f`, commit after a pipe, interactive patch), the advisor-reset hook,
the status line, empty commit and pull request attribution, the fullscreen
TUI and push notifications from agents. `codex/*.toml` are the tracked slices
of Codex's `config.toml`: `statusline.toml` holds the status bar and terminal
title, `features.toml` sets `memories = false`.

Never track logins, history, memory, caches, plugin checkouts, or anything a
tool writes into its own config (Herdr's hooks, project trust, auto-mode
text).

## Context budget

Add text to `CLAUDE.global.md`, a project `CLAUDE.md` or the memory index
only if every task needs it; otherwise put it in a skill or in
`docs/internals/`. A plugin's skill listing and session hooks load in every
session too, so a plugin is enabled in the project that needs it, not here.
Tracked files are a manual for the agent: they describe what exists and how
to use it. Decisions, lessons, traps and history go to memory.

`test-budgets.sh` caps the global file at its recorded byte budget, fails on
dated history in tracked Markdown, and checks shell scripts for non-portable
flags. The four files in `EXEMPT` skip the portability check; new scripts
target Bash 3.2. The base JSON filters in setup and default hooks use
`lib/json.sh`: it selects system `jq`, then falls back to the matching
`bin/harness-tool` without changing the shipped filters. This is an internal
subset of jq options, not a general jq replacement. `--brain`, uninstall
recipes and some skills still use system `jq`. The CI matrix exercises
fresh setup, upgrade and the installed hooks with no `jq` on PATH.

Specs and plans for this repository live in `docs/specs/`, local and
untracked.

## Native helper releases

For a new release, update the version in `tooling/Cargo.toml` and
`tooling/Cargo.lock` if needed. Run **Test** on `main` via **Run workflow**
and enter that version. Only a successful four-target run on `main` can
create a draft. It is pinned to the tested commit; review its four binaries
and four checksums before publishing the draft and creating the matching
`harness-tool-v<version>` tag. Do not reuse a version for different builds.

## Status lines and sidebar

`claude/statusline.sh` prints the model and effort, the context as a one-cell
pie with token counts, the prompt cache, and the 5-hour and 7-day limits as
FiraCode progress bars with their reset times (12 h when
`~/.config/options/clock` holds `12h`, else 24 h). The prompt cache appears
once a response has reported cache tokens: a flame with the time left before
the cached prefix goes cold, or a snowflake with the tokens the next request
re-caches. The 7-day limit carries a pace delta, the used percentage minus
the elapsed share of the window, so `+6` means usage runs six points ahead of
the clock; it is dim up to five points ahead, yellow above, orange above
fifteen. The tracked settings re-run the line every 60 seconds so the
countdown moves while the session idles. Codex shows the model and effort,
the context and the two limits from `codex/statusline.toml`, with
`terminal_title` set to the spinner and the thread title.

`herdr/sidebar.toml` gives Herdr's agent sidebar a 34-column layout of two
rows per agent, with no gap between agents, no meter and no session title:
the state icon, `$model` (bold) and `$effort`; then `$repo` and a dim `$role`.
Four tokens fill it, reported under the source `harness:sidebar` by
`herdr/sidebar-report.sh <cwd> <model> <effort> <family>`, where family is
`claude` or `codex`:

- `repo`: the main repository's name, also for a linked worktree.
- `role`: from `HARNESS_ROLE`, which `pane.sh` sets on workers; `impl`,
  `review`, `explore` and `fix` are shown as given, any other pane is `lead`.
- `model`: the family icon, a space and the model name the caller passes. The
  icons are Nerd Font codepoints (Claude U+EC82, Codex U+EC81), so a font
  without Nerd Font glyphs shows a box. Another family gets the name alone.
- `effort`: the bare level (`low`, `medium`, `high`, `xhigh`, `max`),
  coloured as in the Claude status line.

`claude/statusline.sh` calls the reporter on each render with the Claude model
and effort. `codex/hooks/sidebar.sh` calls it on `SessionStart`,
`UserPromptSubmit`, `PostToolUse` and `Stop`, taking the model slug and effort
from the Codex transcript. The reporter does nothing outside Herdr and never
fails its caller.

`herdr/apply-config.sh` checks the merged file with `herdr config check`,
restores it if Herdr rejects it, and reloads a running server. It warns when
`ui.sidebar.agents.rows_by_agent.claude` or `.codex` is set, because a
per-agent row set replaces the harness layout for that agent. Codex runs a new
hook only after the user trusts it once in an interactive session.

## Removing the harness

Save the block below as a file and run it with `bash`, in order (it does not
paste into fish). Use the same config and XDG paths as at installation; the
defaults need no exports. The block also handles installations without a brain
or with Codex only. Stop active Claude sessions first so they do not write the
settings back, and keep the clone in place until the settings and links are
removed.

```bash
(
set -euo pipefail
config=${CLAUDE_CONFIG_DIR:-$HOME/.claude}
if [ -d "$config" ]; then config=$(cd -- "$config" && pwd -P); fi
codex_dir=${CODEX_HOME:-$HOME/.codex}
units="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user"
harness=$(readlink "$HOME/.claude/harness" || true)
settings="$config/settings.json"

if [ -e "$units/brain-commit.service" ] || [ -e "$units/brain-commit.timer" ]; then
  if [ -e "$units/brain-commit.timer" ]; then
    systemctl --user disable --now brain-commit.timer
  fi
  rm -f -- "$units/brain-commit.service" "$units/brain-commit.timer"
  systemctl --user daemon-reload
fi
if [ -f "$config/projects/.git" ]; then
  git -C "$config/projects" config brain.enabled false
fi

if [ -n "$harness" ] && [ -f "$settings" ]; then
  settings_tmp=$(mktemp "$settings.XXXXXX")
  trap 'rm -f -- "$settings_tmp"' EXIT
  cp -p -- "$settings" "$settings_tmp"
  jq --slurpfile tracked "$harness/claude/settings.json" '
    $tracked[0] as $ours
    | (if .statusLine == $ours.statusLine then del(.statusLine) else . end)
    | reduce ["SessionStart", "PreToolUse"][] as $event (.;
        ([$ours.hooks[$event][].hooks[].command]) as $commands
        | if .hooks[$event] != null then
            .hooks[$event] |= [ .[]
              | .hooks |= map(select(.command as $command
                  | ($commands | index($command)) == null))
              | select(.hooks | length > 0) ]
            | if (.hooks[$event] | length) == 0
              then del(.hooks[$event]) else . end
          else . end)
    | if .permissions.deny != null then
        .permissions.deny -= $ours.permissions.deny
        | if (.permissions.deny | length) == 0
          then del(.permissions.deny) else . end
      else . end
    | if .permissions == {} then del(.permissions) else . end
    | if .hooks == {} then del(.hooks) else . end
    | del(.autoDreamEnabled)
  ' "$settings" > "$settings_tmp"
  mv -- "$settings_tmp" "$settings"
fi

if [ -n "$harness" ] && [ -f "$codex_dir/hooks.json" ] \
   && jq -e '.hooks | type == "object"' "$codex_dir/hooks.json" >/dev/null 2>&1; then
  hooks_tmp=$(mktemp "$codex_dir/hooks.json.XXXXXX")
  trap 'rm -f -- "$hooks_tmp"' EXIT
  jq --arg command "bash '$HOME/.claude/harness/codex/hooks/sidebar.sh'" '
    .hooks |= (with_entries(.value |= [ .[]
        | .hooks |= ((. // []) | map(select(.command != $command)))
        | select(.hooks | length > 0) ])
      | with_entries(select(.value | length > 0)))
  ' "$codex_dir/hooks.json" > "$hooks_tmp"
  mv -- "$hooks_tmp" "$codex_dir/hooks.json"
fi

if [ -n "$harness" ]; then
  for skill in "$harness"/claude/skills/*/; do
    skill=${skill%/}
    link="$config/skills/${skill##*/}"
    if [ -L "$link" ] && [ "$(readlink "$link")" = "$skill" ]; then
      rm -- "$link"
    fi
  done
fi
if [ -L "$config/CLAUDE.md" ] \
   && [ "$(readlink "$config/CLAUDE.md")" = "$harness/claude/CLAUDE.global.md" ]; then
  rm -- "$config/CLAUDE.md"
fi
if [ -L "$codex_dir/AGENTS.md" ] \
   && [ "$(readlink "$codex_dir/AGENTS.md")" = "$harness/claude/CLAUDE.global.md" ]; then
  rm -- "$codex_dir/AGENTS.md"
fi
if [ -L "$HOME/.claude/harness" ] \
   && [ "$(readlink "$HOME/.claude/harness")" = "$harness" ]; then
  rm -- "$HOME/.claude/harness"
fi
)
```

The jq filter removes the tracked status line only if it still matches, the
guard and advisor-reset commands from their hook groups, the tracked deny
rules and `autoDreamEnabled`. Other hooks, including Herdr's, and unrelated
settings survive; empty permissions and hooks objects are removed. The Codex
sidebar hook is removed from every event in `hooks.json`; other Codex hooks
survive, and a `hooks.json` that is not a JSON object with a `hooks` object
is left alone. The block is safe to run again after removal. Only the
harness link and the skill and instruction symlinks pointing at this clone
are removed. The brain worktree, its `.git` file and its git directory
remain, with automatic commits disabled. Merged preferences and Codex's TOML settings stay; review them
against `claude/settings.json` and `codex/*.toml` to revert those too. The
clone's `core.hooksPath` stays local to that clone.
