---
name: wrap-up
description: Close a session - verify the final state, remove what the session created and no longer needs, hand over and learn. Use when the user ends a session in any words (finalize, wrap up, conclude, close the session, done for today, goodbye, clean everything up before we go) and for /wrap-up.
---

# Wrap-up

A wrap-up is a cleanup task that ends in a report, not a status report that
ends in suggestions. When it finishes, everything this session created and
no longer needs is gone where safe, and the report says whether the tree
is clean and synced. Run it only as the orchestrator in the main checkout;
a leaf worker or a worktree session reports what it would clean instead.
Nothing is pushed or merged that the user has not asked for.

## Steps, in order

A session that changed nothing and started nothing (no edit, commit, pane,
server, worktree or branch) skips steps 2 to 4. A resumed or compacted
session cannot know that, and skips none.

1. **Verify the final state.** `git status --short` shows what is
   uncommitted. Check the current branch and main against their live
   upstreams as described below, not against cached remote-tracking refs.
   Run required checks unless their results meet the `review` skill's
   verification rule; do not start a review. List unresolved failures,
   checks you could not run, and unmerged or unpushed work under pending.
   Never delete unmerged or unpushed work.
2. **Inventory what this session created**, by category, and look at each
   item before deciding:

   | Category | How to look |
   |---|---|
   | Worker panes | `herdr pane list`; only panes this session started (the names from `pane.sh`) |
   | Briefs and reports | `command ls /tmp/delegate`; only this session's files |
   | Scratchpad and mockup files | the session's scratchpad directory and any mockup directory it served |
   | Servers and local stacks | `ss -ltnp` for listeners; the launch output for PIDs |
   | Worktrees | `git worktree list` |
   | Branches | `git branch --merged <main>` for local candidates; only branches this session created; verify against live main as below |

3. **Clean up**, only what this session made:
   - Panes: `herdr pane close <pane>` for finished worker panes. Another
     session's pane is never yours, whatever its state.
   - Processes: find the PID first, then `kill <pid>` in its own call. Stop a
     local stack with its own stop command. Never `pkill -f` a pattern: it
     matches the shell running it and the rest of the command never runs.
   - Files: remove this session's briefs, reports, scratchpad files and
     mockup directories, in a call of their own: a refused removal takes the
     rest of its command with it.
   - Git, in this order: switch the main checkout to the main branch;
     inspect each worktree of this session with `git status --short
     --ignored` there (a copy of an environment file or any other file this
     session put there goes with the worktree; a unique uncommitted change
     stays and is listed under pending). Keep a detached worktree unless its
     HEAD is reachable from a branch or tag that will be kept, or from the
     verified live main tip. Remove only eligible worktrees, then use
     `git branch -d` on each merged branch it created only if the live main
     tip contains the checked branch tip and you have exclusive access to
     the repository for the check and deletion. Otherwise keep the branch.
     A branch still
     checked out in a worktree cannot be deleted, which is why the worktree
     goes first. Keep branches whose merge state cannot be proved. This
     check does not authorise remote deletion; even if separately authorised,
     keep the remote branch unless its live tip is proven merged and deletion
     is guarded against the tip changing. Unmerged branches, other people's
     branches and stashes you did not create stay.
   - An item that stays gets a reason in the report: a gitignored mockup a
     spec refers to, a worktree the user asked to keep, a stack with data.
4. **Confirm.** Check that the tree is clean and no worker pane or server of
   this session is left. Report whether the current branch and main matched
   their upstreams at the time checked. Reuse this session's live result for
   unchanged refs if cleanup didn't affect the comparison; check any newly
   needed or affected refs live. List outstanding work and unknowns under
   pending. Show the commands and their output; a claim without output is
   not confirmation.
5. **Record.** Run the `handover` skill; it writes nothing when nothing
   passes on.
6. **Learn.** Run the `learn` skill for every correction, defect or harness
   friction of this session that is not recorded yet. It is also where a
   harness improvement gets proposed.
7. **Report** in three parts: removed, kept and why, pending (for the user
   or the next session). Nothing in the pending part is a cleanup you could
   have done.

## Check live upstreams

For each local branch, use its configured upstream remote and full remote ref
(`branch.<name>.remote` and `branch.<name>.merge`), not an assumed `origin` or
a cached `refs/remotes/*` value. A detached HEAD, missing or ambiguous
upstream, or a local-only upstream (remote `.`) means unknown.

Query the configured remote with Git's normal credentials, grouping all refs
needed for that remote in one read-only call:

```bash
git ls-remote --refs -- "$remote" "$upstream_ref" # add other full refs as needed
```

Use only output rows whose tab-separated ref field exactly matches the
requested full ref. If the lookup fails or a ref is missing from the result,
report that branch's sync as unknown and say why. Never fall back to a
remote-tracking ref. The check does not fetch, push, merge or delete.

Compare the returned object ID with the local branch tip from
`git rev-parse --verify "refs/heads/$branch"`. Equal IDs mean matched at the
time of the check. Different IDs mean not synced; if both commits and the
history are available locally, use `git rev-list --left-right --count
"$local_oid...$remote_oid"` for ahead/behind counts. If the history is
unavailable or incomplete, do not claim a direction or count.

For branch cleanup, compare each tip you would remove against the live
upstream tip of main. Use raw ancestry for all cleanup decisions: run
`git --no-replace-objects merge-base --is-ancestor "$candidate_oid" "$kept_oid"`,
with the verified live main tip as `kept_oid` for a branch. If local grafts
alter history or you cannot prove ancestry, keep the item and say why. A
missing object, failed lookup or inconclusive result means keep it and report why.
