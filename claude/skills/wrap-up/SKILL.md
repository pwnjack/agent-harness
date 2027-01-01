---
name: wrap-up
description: Close a session - verify the final state, remove what the session created and no longer needs, hand over and learn. Use when the user ends a session in any words (finalize, wrap up, conclude, close the session, done for today, goodbye, clean everything up before we go) and for /wrap-up.
---

# Wrap-up

When it finishes, everything this session created and no longer needs is
gone, the tree is clean and synced, and the next session can start from
memory. Run it only as the orchestrator in the main checkout; a leaf
worker or a worktree session reports what it would clean instead. Nothing is
pushed or merged unasked.

## Steps, in order

A session that changed nothing and started nothing (no edit, commit, pane,
server, background command, worktree or branch) skips steps 2 to 4. A
resumed or compacted session cannot know that, and skips none.

1. **Verify.** `git fetch --prune` first, so every comparison below is
   against the live remote. `git status --short --branch` shows what is
   uncommitted and where the branch stands against its upstream (ahead,
   behind or gone). Re-run the project's checks only if the tree changed
   since they last passed in this session. Unmerged or unpushed work is
   never deleted: it goes under pending.
2. **Inventory** what this session created, looking at each item:

   | What | How to look |
   |---|---|
   | Worker panes | `herdr pane list`, by the names `pane.sh` gave |
   | Briefs and reports | `command ls /tmp/delegate` |
   | Scratchpad and mockup files | the session's scratchpad and mockup directories |
   | Servers, stacks, background commands | the session's task handles; `ps -axo pid,etime,command`, its own PIDs only |
   | Worktrees | `git worktree list` |
   | Branches | `git branch --merged origin/<integration>`, with `-r` for origin; only branches this session created |

3. **Clean up**, only what this session made:
   - Panes: `herdr pane close <pane>` for finished worker panes, never
     another session's.
   - Processes: a task handle's own stop, the stack's stop command, or
     `kill <pid>` in its own call. Never `pkill -f` a pattern: it kills the shell running it.
   - Files: remove this session's briefs, reports, scratchpad files and
     mockup directories in a call of their own, so a refused removal takes
     nothing else with it.
   - Git, in this order: switch the main checkout to the integration branch
     (`main` unless the project names another) and `git merge --ff-only
     origin/<integration>`, so `-d` works. In each worktree of this
     session run `git status --short --ignored`: files this session put
     there go with it; a unique uncommitted change stays, with the worktree,
     under pending; so does a detached worktree whose commit no branch
     holds, which `git for-each-ref --contains HEAD refs/heads refs/remotes`
     printing nothing there shows. `git worktree remove` the rest, then for
     each merged branch it created: `sha=$(git rev-parse <branch>)`, `git
     branch -d <branch>`, and delete its remote copy only if that still
     points there: `git push --force-with-lease=<branch>:$sha origin
     --delete <branch>` refuses when someone pushed to it since. Unmerged
     branches, other people's branches and stashes you did not create stay.
4. **Confirm** with commands and their output: the tree is clean, the
   current and integration branches match origin apart from unpushed commits
   under pending, and nothing this session started is left.
5. **Record.** Run the `handover` skill.
6. **Learn.** Run the `learn` skill for every correction, defect or harness
   friction of this session not recorded yet.
7. **Report** in three parts: removed, kept and why, pending. Nothing
   pending is a cleanup you could have done.
