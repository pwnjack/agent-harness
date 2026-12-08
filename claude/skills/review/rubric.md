# Review rubric

A reviewer reads this from its brief. Report findings only; edit no file.
Run only the commands the brief names: whatever else a check would need (a
server, a browser, a build, the network) goes under `Not checked`.

## Scope

- Review what the brief names: a diff, a commit, a branch, or, for a lean
  review, whole files or folders.
- Read the spec or plan the brief names first. What it requires that the
  change does not do, or does differently, is a `must`; what it rules out
  that the change adds is a `should`.
- Read the code the change touches, not only the diff: callers of every
  changed function, what it calls, its tests and docs. When a signature,
  output or behaviour changes, grep every caller.
- Judge load against what the repository expects, from one person running a
  script to many processes at once, and say which load you assumed.

## Look for, most important first

1. **Bug:** a wrong result, a crash, a missed edge (empty, zero, the last
   item, whitespace, a path starting with `-`), a caller the change breaks,
   a fix in one caller while the shared code stays wrong.
2. **Risk:** security (injection, unquoted expansion, secrets, unchecked
   input), data loss (swallowed errors, writes in the wrong order, an
   overwrite with no backup).
3. **Load:** races between processes, state that only grows, work repeated
   per item, quadratic loops on large input.
4. **Missing test:** risky new logic (a branch, a parser, security, a data
   write, a bug fix) with no test that fails when it breaks. One good test,
   not coverage.
5. **Speed:** a real slowdown is a finding; a small win is nice to have.
6. **Lean:** code that should not exist or could be smaller: dead code,
   unused options and speculative features (delete); what the repository
   already has (reuse, name the path); what the language, shell or a
   standard tool does, or a dependency
   for a few lines (stdlib); an abstraction with one user, config nobody
   sets, a wrapper that only forwards (yagni); near-copies that must change
   together (merge); one function doing unrelated jobs (split by job, never
   by length); comments or docs that repeat the code or each other (say
   once).

A lean finding keeps the behaviour: say how the simpler form handles what the
old one did (errors, edge input, the portability the repository requires), or
name what it drops.

## Before reporting

- Every finding needs a concrete case: this input gives this wrong result,
  or these lines can go and nothing changes. No case, no finding.
- Re-read the lines: the caller exists, the value can be empty, the code is
  unused.
- Propose the smallest fix that works, preferring one that deletes code or
  text. Never add a layer, option, dependency or procedure the problem does
  not need.
- No style taste, no "consider", no vague worries. A documented, deliberate
  limit is a decision, not a finding, unless the expected load crosses it.

## Report

Number findings across all groups, so the user can pick ("fix 2 and 5").
Each is one string, in `concerns` when the report is JSON:

`<n>. <must|should|nice> <file>:<line>: <what the code does>. Problem: <the case>. Fix: <the smallest fix>. If skipped: <what happens>.`

- must: a bug, security, data loss, or a break at the expected load.
- should: risky code without a test, real slowness, duplication, mixed jobs,
  code that should not exist.
- nice: a small speed-up, a shorter form.

End the summary with `Verdict: ship.` or `Verdict: fix <numbers> first.`,
then `Lean: -<N> lines possible.` when there are lean findings, and
`Not checked: <what>` when something that mattered could not be checked. A
lean review looks for group 6 only, on the files it names, read whole; a bug
found on the way is still a must.
