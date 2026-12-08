---
name: handover
description: Write the one note the next session, agent or person starts from. Use when work passes on (session end, context running low, switching machines, "write a handover" or "handoff", /handover) and when the wrap-up skill reaches its record step.
---

# Handover

One note the next session starts from without re-deriving anything: the
memory file `handoff.md` (`type: project`) in the project's memory
directory named in the session's memory instructions. Run it only as the
orchestrator in the main checkout; a leaf worker or a worktree session puts
the same five parts in its report instead.

One note per project, rewritten, not appended to: read it first, keep every
decision and pending item that still holds, replace what changed, delete
what is done. Nothing to pass on means no handover: say so and stop.

## The note

Five parts, in this order; an empty one says "none".

1. **State.** Branch and commit of each line that matters: local, origin and
   deployed. Open pull requests and issues. Worktrees, panes, servers or
   stacks still running, and why.
2. **Decisions.** What the user decided, in their words where the wording
   matters, and what they declined, so it is not proposed again.
3. **Next.** In the user's order. The first item is ready to start: which
   skill opens it, which files or memories to read first.
4. **Leftovers.** Known defects, deferred items and untested paths, each
   with the file, function or screen it lives in.
5. **Pending from the user.** Checks only they can do, approvals, open
   questions.

- Absolute dates (`YYYY-MM-DD`).
- A fact the next session can verify names the command or identifier that
  verifies it.
- Nothing the repository records: what shipped, git history, file layout,
  `CLAUDE.md`. Link related memories with `[[name]]`.
- Under 8192 bytes. A decision that outlives its work moves to its own
  memory.

When the user names a reader or a place (a file, a pull request body, a
message), write the same five parts there too, without personal details,
host names or secrets.

## The index

`MEMORY.md` has one **Start here** line pointing at `handoff.md`, with the
date and a one-line hook, and stays under 4096 bytes: one line per memory,
never its content. Then run `~/.claude/harness/brain/audit.sh --here` and
fix what it reports.

Next, at session end: the `learn` skill.
