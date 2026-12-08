---
name: wrap-up
description: Close a session - verify the final state, remove what the session created and no longer needs, hand over and learn. Use when the user ends a session in any words (finalize, wrap up, conclude, close the session, done for today, goodbye, clean everything up before we go) and for /wrap-up.
---

# Wrap-up

A wrap-up is a cleanup task that ends in a report, not a status report that
ends in suggestions. When it finishes, everything this session created and
no longer needs is gone, the tree is clean and synced, and the next session
can start from memory alone. Run it only as the orchestrator in the main
checkout; a leaf worker or a worktree session reports what it would clean
instead. Nothing is pushed or merged that the user has not asked for.

## Steps, in order

A session that changed nothing and started nothing (no edit, commit, pane,
server, worktree or branch) skips steps 2 to 4. A resumed or compacted
session cannot know that, and skips none.

1. **Verify the final state.** `git fetch --prune` first, so every
   comparison below is against the live remote. `git status --short
   --branch` shows what is uncommitted and where the branch stands against
   its upstream (ahead, behind or gone).
   Re-run the project's checks only if the tree changed since they last
   passed in this session. Unmerged or unpushed work is never deleted: it
   goes under pending in the report.
2. **Inventory what this session created**, by category, and look at each
   item before deciding:

   | Category | How to look |
   |---|---|
   | Worker panes | `herdr pane list`; only panes this session started (the names from `pane.sh`) |
   | Briefs and reports | `command ls /tmp/delegate`; only this session's files |
   | Scratchpad and mockup files | the session's scratchpad directory and any mockup directory it served |
   | Servers and local stacks | `ss -ltnp` for listeners; the launch output for PIDs |
   | Worktrees | `git worktree list` |
   | Branches | `git branch --merged origin/<integration>` locally; `git branch -r --merged origin/<integration>` on origin; only branches this session created |

3. **Clean up**, only what this session made:
   - Panes: `herdr pane close <pane>` for finished worker panes. Another
     session's pane is never yours, whatever its state.
   - Processes: find the PID first, then `kill <pid>` in its own call. Stop a
     local stack with its own stop command. Never `pkill -f` a pattern: it
     matches the shell running it and the rest of the command never runs.
   - Files: remove this session's briefs, reports, scratchpad files and
     mockup directories, in a call of their own: a refused removal takes the
     rest of its command with it.
   - Git, in this order: switch the main checkout to the integration branch (`main` unless the
     project names another);
     inspect each worktree of this session with `git status --short
     --ignored` there (a copy of an environment file or any other file this
     session put there goes with the worktree; a unique uncommitted change
     stays, with the worktree, and is listed under pending; so does a
     detached worktree whose commit no branch holds, which `git for-each-ref
     --contains HEAD refs/heads refs/remotes` printing nothing there shows);
     `git worktree remove` it; then, for each merged branch it created, note
     its tip (`sha=$(git rev-parse <branch>)`), `git branch -d` it, and
     delete its remote copy only if that still points there: `git push
     --force-with-lease=<branch>:$sha origin --delete <branch>` refuses
     when someone pushed to it since. A branch still checked out in a
     worktree cannot be deleted, which is why the worktree goes first. Unmerged branches, other people's branches and
     stashes you did not create stay.
   - An item that stays gets a reason in the report: a gitignored mockup a
     spec refers to, a worktree the user asked to keep, a stack with data.
4. **Confirm.** The tree is clean, the current branch and the integration branch
   match their origin copies, apart from unpushed commits listed under
   pending, and no worker pane or server of this session is left. Show the
   commands and their output; a claim without output is not confirmation.
5. **Record.** Run the `handover` skill; it writes nothing when nothing
   passes on.
6. **Learn.** Run the `learn` skill for every correction, defect or harness
   friction of this session that is not recorded yet. It is also where a
   harness improvement gets proposed.
7. **Report** in three parts: removed, kept and why, pending (for the user
   or the next session). Nothing in the pending part is a cleanup you could
   have done.
