---
name: build
description: Implement a decided change, an approved plan task by task or a small change straight from the request, directly or through workers, then review the whole change and fix what the review finds. Use for "build it", "implement the plan", "go", /build, after the write-plan skill, and for a small change or bug fix with no plan.
---

# Build

From a decided change to a reviewed branch. With a plan, follow it. With
none, the request is the plan when its scope fits in three lines: say them
(what changes, where, how it is checked) and start. They stand in for the
plan and for the spec's Acceptance below, and so do steps the user approved
in this conversation.

- A bug whose cause is not known: find the cause before the three lines.
- A detail the request leaves open: take the smallest reading and name it in
  those lines. Ask first only when a wrong guess cannot be undone.
- More than three lines and no approved steps: the `write-plan` skill first.
  More than one sound approach and real rework if you guess wrong: the
  `design` skill first.

## 1. Branch

A branch off the integration branch (`main` unless the project names
another); a worktree only when another session shares the checkout or tasks
run in parallel (each worker gets its own). Running this skill is the user's yes to commit there;
nothing is pushed or merged unasked.

## 2. Each task, in order

1. **Do it** yourself, or hand it off with the `delegate` skill when that
   pays: a self-contained task in a fresh context, or tasks the plan marks
   independent, run in parallel and merged in plan order. The brief names
   the plan file and task number (or the approved step and its check).
2. **Check it**: its Check passes, and the diff does the whole task and
   nothing else.
3. **Commit it**, chained to the check, one commit per task in the
   project's message style.

Don't pause between tasks to report or ask; stop only for a plan change, a
failure you cannot fix, or an approval (push, merge, an expensive model).

When the plan turns out wrong (a missing place, a Check that cannot pass),
or you would build a detail differently, stop and fix the plan with the
user. A mechanical slip that changes nothing
agreed (a wrong file path) you fix in the plan yourself, run the task's Check
and report it. Never improvise past it.

## 3. The whole change

1. Run the project's full checks, unless the last task already ran them on
   this same tree.
2. Show each Acceptance line true by running it (the project's `verify`
   skill, if any), not by the diff.
3. Run the `review` skill on the branch against the spec and plan, or your
   three lines or the approved steps.

## 4. Report

What was built, per Acceptance line; what the review found and fixed; what
the user must check by hand. Next: the user's merge decision, or the next
change. The `wrap-up` skill waits for the session's end.
