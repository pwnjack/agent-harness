---
name: write-plan
description: Turn an approved spec, or a decided change too big for three lines, into an ordered list of small checkable tasks. Use for "write the plan", "plan this", "break this down", /write-plan, and after the design skill's spec is approved.
---

# Write plan

From a decided change to tasks someone with none of this conversation could
carry out, appended to the spec's file under `## Plan` so the reviewer reads
one file. No spec, because nothing was left to design: write the plan alone
in `docs/specs/<slug>.md`, or where the project keeps its specs, under a
two-line goal that stands in for the spec. A scope that fits in three
lines, or steps the user approved, needs no plan: the `build` skill.

## 1. Scope

Read the code the spec touches and list every place the change must reach:
callers, tests, fixtures, config, exports, migrations, docs, copy. Anything
the spec did not foresee goes back to the user before the plan is written.

## 2. Tasks

The fewest tasks that cover the scope, ordered so the project's checks pass
after each; one commit each:

```
### <n>. <what is true when it is done>
Files:  <exact paths: create, change, delete>
Reuses: <the existing helper, component or pattern, with its path>
Check:  <the command to run and what it must show>
Risky:  <only for a data migration, auth or access rules, money, or deleting
        user data: what could go wrong, for the reviewer to check>
```

- Exact names: paths, functions, tables, routes, the copy a screen shows.
- No code, except a signature or schema two tasks share.
- Non-trivial logic names its test in Check.
- Mark independent tasks; those may run in parallel.
- Delete and reuse before adding. A task with no check
  folds into one that needs it.

## 3. Done when

Every Acceptance line is covered by a task's Check (say which), and no task
does what Out of scope names.

## 4. Approval

Asked for the plan alone: stop here. An approved spec covers its plan: go on.
The user approves first when there is no spec, a task is Risky, or the scope
outgrew the spec. Next: the `build` skill.
