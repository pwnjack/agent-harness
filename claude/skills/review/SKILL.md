---
name: review
description: One blind cross-family review against the spec or plan. Use for "review this", "review the branch", "get codex to review", "lean review", /review, the build review step, and before calling non-trivial work done. Standalone reviews report; build reviews fix in scope.
---

# Review

One review per change, by a model that did not write it and has not seen
what the writer said about it. A change you would have made directly (a line,
a rename, a config tweak) needs none.

## What

Review the whole change once, within the requested scope:

- A PR, or a branch with a matching open PR: use the PR's actual base and
  head commits from its metadata, not the default branch. For a stacked PR
  this leaves its parent's changes out of the diff.
- A branch without a PR: use the base named by the user or plan; otherwise
  use the project's integration branch for ordinary, unstacked work.
- The whole stack: compare its tip to the integration branch only when the
  request covers the whole stack.
- Uncommitted work: `git diff HEAD`, plus `git status --short` for new files.
- A commit: `git show <sha>`.

For a branch or PR, pin both commit IDs in the brief and use
`git diff <base-sha>...<head-sha> --` with its spec or plan file. If the stack
base is unknown or a named commit cannot be resolved, clarify the scope
or report it as not checked; do not silently fall back to the default branch.

Review a single task before the rest only when the plan marks it risky (a
data migration, auth or access rules, money, deleting user data).

## Who

The other family, model and effort from the `delegate` skill's table for
this diff: Claude's work (yours included) goes to Codex, Codex's to Claude.
If Codex cannot review Claude's work, use a different Claude model (`opus`
for Sonnet's work, `sonnet` for yours or Opus's); say it was same-family. Never
use a reviewer that saw the implementation conversation.

If no independent reviewer is available, run the checks and inspect the
diff yourself. Report independent review as pending, not passed, and do not
log it. Leave existing PR status unchanged; if authorised to open a PR,
open it as a draft.

## The brief

The goal, the acceptance criteria (the spec or plan path; with no file, the
three scope lines from the `build` skill, written out), what to review as
above, the checks the reviewer may run, and the instructions below. Never
the implementer's report or test claims.

> Read `~/.claude/harness/claude/skills/review/rubric.md` and follow it.
> Report findings only; do not edit any file or post, approve or modify a PR.
> This applies even when the caller is authorised to fix findings.
> Run only checks known to leave the user's files and PR unchanged.

Run it as role `review` through the `delegate` skill.

## Then

A finding is not approval to change the agreed plan or extend the scope.
Apply the `build` skill's plan correction and approval rule before fixing it.

1. Check every finding against the code yourself and drop what does not hold.
2. A standalone review (including `/review`) reports only: no edits, commits,
   pushes or PR changes. Fix only what the user explicitly asks you to fix.
   For a review called by `build`, fix every `must` that holds and every gap
   against the spec or plan within approved scope. A fix follows the lazy
   rules: root cause, smallest change, its test.
3. In report-only work, use only checks that leave the user's files and PR
   unchanged. Run checks that write files in a permitted disposable copy,
   or report them as not checked. This also applies without a reviewer.
   For each required check, reuse the latest applicable result only if it
   passed: you must have run the same command yourself on the same resulting
   tree, with unchanged test inputs and environment, and no fresh run
   required. Otherwise, run the check again. Investigate unresolved failures
   and rerun the affected checks; never hide a failure behind an older pass.
   Worker claims do not count; required CI still runs. A fix that changed
   the design goes back to the same reviewer once; anything smaller does not.
4. Tell the user once: what was found, what held, what you fixed (if any),
   and the remaining findings with the rubric's numbers, so they can pick
   ("fix 2 and 5"). Posting a PR review, approving or merging requires
   explicit authorisation.
5. Log the yield only when authorised to fix findings. Report-only reviews
   do not write a log. Use one line:

   ```bash
   state=${XDG_STATE_HOME:-$HOME/.local/state}; mkdir -p "$state"
   printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$(date +%F)" "$(basename "$PWD")" <model>-<effort> <found> <held> <fixed> \
     >> "$state/harness-reviews.tsv"
   ```

## Lean review

When the user asks for a lean or simplify review of existing code, send the
same rubric as task `lean` or `lean-<area>`, name the files or folders and
"lean review" in the brief, and fix nothing until the user picks.

Next: back to `build` for what the user picked, else the user's merge
decision or the next change. At the session's end: the `wrap-up` skill.
