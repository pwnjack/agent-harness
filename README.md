# Agent harness

A personal setup for working with AI coding agents (Claude Code and Codex),
kept in one repository so a machine can be wired up, checked and unwired with
a script. It is shared as a reference: read it, borrow from it, adapt it. It
is not a framework and makes no promise of stability.

## What is in it

- **Global instructions** for both agents (`claude/CLAUDE.global.md`): write
  the least code that solves the whole problem, and the loop below.
- **Skills** (`claude/skills/`), each a command for the user and a step the
  agent takes on its own:
  - `design` brainstorms an idea, has `grill` challenge it, and writes a spec.
  - `write-plan` turns the spec into small, checkable tasks.
  - `build` implements them, directly or through workers (`delegate`). Workers
    use visible panes inside Herdr and an already permitted interface outside it.
  - `review` seeks a blind cross-family review and fixes what holds. Without
    an independent reviewer, it reports review as pending.
  - `wrap-up` cleans up at the end of a session, `handover` writes the note
    the next session starts from, and `learn` turns a correction into the
    narrowest lasting fix, in the harness itself when that is where it
    belongs.
- **Hooks** (`claude/hooks/`) that refuse a few commands known to go wrong:
  `pkill -f` matching its own shell, a `git commit` chained after a pipeline
  without `pipefail`, git's interactive patch mode, and the Agent tool where
  workers should run in panes.
- **A status line**, a sidebar layout and curated settings for Claude Code,
  Codex and Herdr.
- **Brain scripts** (`brain/`) that audit and commit a private memory
  repository. The memory itself is never tracked here.

Only what was written here is tracked. Logins, memory, caches and anything a
tool writes for itself stay out.

## Trying it

It needs Bash and Git. If you use Claude Code or Codex, install either
`jq` or the matching [native helper](#native-helper). With the helper, base
setup, Claude's default hooks and status line, and the Codex/Herdr sidebar
work without `jq`. The optional `--brain` integration and some skills still
require `jq`. There is no Python requirement. Setup skips Claude Code, Codex
and Herdr when they are not installed.

```sh
./setup.sh --dry-run   # show what would be linked and merged
./setup.sh             # do it
```

Setup links the skills and global instructions into the agents' config
directories and merges the tracked settings into the live ones. A file
already in the way is moved aside, never deleted. To undo it all, follow
"Removing the harness" in [`docs/internals/setup.md`](docs/internals/setup.md).

## Native helper

Codex delegation with an inherited model and the optional full staged check
use one executable, `bin/harness-tool`. The same executable can replace
`jq` during base setup and at runtime for the default integrations. If
`jq` is installed, those paths continue to use it. Ordinary commits do not
need either JSON backend.

Use a tagged checkout (`harness-tool-v<version>`) and download its binary and
matching `.sha256` file from [GitHub Releases](https://github.com/pwnjack/agent-harness/releases)
into the same directory. Assets are named
`harness-tool-v<version>-<system>-<arch>`, with `linux` or `macos` and
`x86_64` or `aarch64` (ARM64). From the checkout, run:

```sh
bash tooling/release.sh install ~/Downloads
./setup.sh
```

The installer verifies SHA-256 and the executable version before replacing
`bin/harness-tool`. It also works offline with downloaded files. To upgrade,
switch the same checkout to the new tag and repeat both commands. For an
untagged checkout, use the asset pair from the [Actions run](https://github.com/pwnjack/agent-harness/actions/workflows/test.yml)
for that exact commit, or build locally with
`cargo build --release --locked --manifest-path tooling/Cargo.toml` and put
`tooling/target/release/harness-tool` at `bin/harness-tool`. Individual
invocations can use an absolute `HARNESS_TOOL` override, but setup without
`jq` requires the checkout-local binary.

## Finding your way

- [`docs/internals/setup.md`](docs/internals/setup.md): wiring, settings,
  removal.
- [`docs/internals/delegation.md`](docs/internals/delegation.md): panes,
  models, advisor.
- [`docs/internals/session.md`](docs/internals/session.md): the loop,
  wrap-up and handover.
- [`docs/internals/brain.md`](docs/internals/brain.md): the memory repository
  and the learning skill.

`CLAUDE.md` and `AGENTS.md` at the root are the instructions agents read when
they work on this repository itself.

## Tests

```sh
./test.sh          # every suite, one line each
./test.sh --list   # list the suites
```

The full suite needs the native helper. Its suites run in a temporary home
directory and never touch real
configuration. The default pre-commit hook checks whitespace and shell
syntax from the Git index, including partially staged files, without Python.
GitHub Actions runs the full suite on pull requests and pushes to `main`.
To run the full suite against the staged tree before committing, use
`HARNESS_FULL_PRE_COMMIT=1 git commit`.
