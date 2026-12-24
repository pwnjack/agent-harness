---
name: design
description: Turn an idea into an approved spec - brainstorm it, grill the user on it, write it down. Use for "I have an idea", "brainstorm", "spec this", /design, and before a change that has more than one sound approach, would cost real rework if guessed wrong, and has no spec yet.
---

# Design

From an idea to a spec the user approved; nothing is implemented here. The
spec is `docs/specs/<slug>.md` unless the project names another place; the
plan is appended to it later. A change that is already decided needs no
spec: it starts at the `write-plan` skill, or at `build` when its scope fits
in three lines.

## 1. Brainstorm

- First read the code, docs and memory the idea touches, and whatever
  already does this job. Never ask what you can look up.
- Say the idea back in two lines: who it is for, what must be true when done.
- Ask only what changes the design, one question at a time, each with the
  answer you would pick.
- Offer two or three approaches, smallest first, each with what it reuses,
  skips and costs, and say which you would take. "Do nothing" and "delete
  something instead" count when they solve it.

## 2. Grill

While decisions are still open, run the `grill` skill on the approach the
user picked; its decision list becomes the spec's Decisions. An early yes ("build it") skips the questions
to the user, not the attack list: answer it from the code and put what stays
open in the spec.

## 3. Spec

Each part short but checkable, for implementers and reviewers with none of
this conversation; an empty one says "none".

1. **Goal.** What must be true when done, and for whom.
2. **Out of scope.** Every feature, option and flexibility skipped, by name.
3. **Decisions.** Each with the declined alternative and why.
4. **Design.** What changes where (data, interfaces, screens, copy), naming
   the existing code it reuses. A
   choice the user must see (a layout, a wording) is shown, not described.
5. **Risks.** Data it could destroy or expose, callers that could break, and
   what prevents each.
6. **Acceptance.** One statement a test or a person can check per line.

## 4. Approval

Ask for approval or changes, saying that a yes covers the plan and the build.
Commit it only if the project tracks its specs. Next: the `write-plan` skill.
