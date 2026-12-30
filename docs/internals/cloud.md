# Cloud sessions, Projects and scheduled tasks

A cloud session starts on a fresh machine: nothing from the local `~/.claude`
is there. The environment's setup script puts the harness back.

## The environment

At claude.ai/code, add a cloud environment, keep network access on Limited
with package managers allowed, and set this setup script:

```bash
#!/bin/bash
dir=/opt/agent-harness
{ [ -d "$dir" ] || git clone --depth 1 https://github.com/pwnjack/agent-harness.git "$dir"; } \
  && bash "$dir/setup.sh" || echo 'agent-harness: not installed' >&2
exit 0
```

The script always exits zero, because a failing one can stop the session from
starting. The environment caches its result for about two days, so a harness
change arrives when the cache expires or the script is edited. A session that
is already open keeps its copy; update it from inside:

```bash
git -C ~/.claude/harness pull --ff-only && bash ~/.claude/harness/setup.sh
```

Install the project's own toolchain in the same script. Keys go in the
environment's network secrets, never in the script or its variables.

The cache keeps files, not running processes. A project that needs Docker says
in its `CLAUDE.md` to start `dockerd` in the background when `docker info`
fails.

## What reaches a cloud session

| Part | In the cloud |
|---|---|
| Repository `CLAUDE.md` | loaded at the start |
| Global instructions | on disk at `~/.claude/CLAUDE.md`; a project thread does not load them, so the project instructions below tell it to read them |
| Skills | on disk; the global instructions name their path when they are not listed |
| Hooks, status line | not to be relied on: Claude Code documents no user hooks there |
| Herdr panes | none; `delegate` uses the Agent tool |
| Codex | none; `review` uses a different Claude model and says so. Codex's own GitHub review puts the other family back |
| Brain | none; a project keeps its own memory |

Check a new project once, in its first thread, after pasting the project
instructions below. Expect `# Personal instructions`, all five skills and yes:

> Without changing anything: quote the first line of your personal
> instructions, list which of design, write-plan, build, review and learn you
> have as skills, and say whether `~/.claude/harness/setup.sh` exists.

## Project instructions

One project per product. Paste this into Project settings > General > Project
instructions and fill in the brackets:

```text
Before anything else, read ~/.claude/CLAUDE.md and follow it as my personal
instructions. If that file does not exist (as in the main project chat), read
https://raw.githubusercontent.com/pwnjack/agent-harness/main/claude/CLAUDE.global.md
instead and follow it the same way.

Goal: [the outcome this project exists for, with a number if there is one].
Repositories: [owner/repo]. Branch from [main].

My message is the goal, not the steps. Take it at full size: split it into
threads and deliver all of it, and say so if you must leave part out. Follow
the loop in your personal instructions. Bring me the key architectural
decisions, each with your pick, and otherwise keep going: settle a small open
detail the simplest way and name it in the pull request. When the goal has a
number, measure, change and measure again until it is met.

You may push your own branch and open one draft pull request per thread. Never
merge, force-push, deploy or change repository settings. Change CI only when the
task is about CI, and never by dropping a check.

Done means: the project's checks pass, the verify skill has run the change as
a user would, and the review skill has run. The pull request says, per
acceptance line, what was run and what it showed, which model reviewed it, and
what was not checked. For a new system or a change that is hard to follow,
link an interactive artifact that explains it. Mark it ready only then.

If something you need is missing (a secret, a service, access), say exactly
what and stop. Never mock it or guess.

Commit and push work in progress on long tasks. Do not run wrap-up or
handover here: the pull request is the record. Keep decisions that outlive the
thread in project memory.

Run at most [2] threads at a time.
```

Raise the thread limit once pull requests come back needing no rework.

## Each repository

- `CLAUDE.md`: the build, test and lint commands, and a line sending the
  reader to the three files below before a design or a review.
- `docs/PRODUCT.md` (who it is for, what it will not do), `docs/DESIGN.md`
  (interface rules) and `docs/SECURITY.md` (the threat model and the risks
  accepted), each a page at most.
- `.claude/skills/verify/SKILL.md`: how to start the app, drive it and try to
  break it. `/verify` records it from a real run; read it before committing it.
  In a monorepo, each package can have its own.
- A ruleset on the integration branch that requires a pull request and passing
  checks. Instructions are requests; the ruleset is the control.
- Optional, with a Codex subscription: Codex code review, turned on in Codex's
  settings with automatic reviews. It reviews a pull request once that is
  marked ready, and can read its description, so it is not fully blind.

A project thread loads a repository's `CLAUDE.md` and skills but not its
`.claude/settings.json` hooks and permissions, so a rule that must hold belongs
in CI or the ruleset.

## Connectors

Give Claude the context you use yourself: errors, logs, analytics, issues,
feedback. Connect each service once on the claude.ai account, read-only first;
a project thread ignores a repository's `.mcp.json`. When a thread makes a
wrong call, ask what context it lacked and add that before adding a rule.

## Scheduled tasks

Ask for them in the project conversation, as an outcome and a rhythm. Start with
one, and keep it only while its pull requests get merged:

- "Fix the root causes of all our flaky tests. Use the CI data to find them. Be
  exhaustive. Do it weekly."
- "Delete dead code every week."
- "Fuzz the app every week and fix the crashes you find."
- "Get 90th percentile CI time under [5] minutes and keep it there."
- "Keep the docs true to the code, weekly."
- "Watch [the feedback source]; reproduce, fix and verify each bug."
