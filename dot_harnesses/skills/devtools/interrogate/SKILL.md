---
name: interrogate
description: 'Use for "interrogate", "adversarial review", "challenge this", "stress test this code", "find blind spots", or "tear this apart". Parallel adversaries try to break a change or design, and only findings proven by a run survive. Reports findings, applies no fixes.'
disable-model-invocation: true
---

# Interrogate

<!-- Port of cursor/plugins pstack/skills/interrogate (MIT, Lauren Tan / poteto).
     Upstream delegates fan-out to pstack's `arena` skill, which gives each
     runner its own git worktree and reads Cursor model rules. This copy is
     self-contained: no worktrees (banned in ~/.local/share/chezmoi), repros in
     per-adversary scratch dirs, runners chosen from the host harness. -->

Adversaries try to break a change or a design. A finding survives only when a run proves it. Report the findings. Do not apply fixes.

## Frame

The scope is what the user names. Otherwise it is the branch diff from its merge base with the base branch, plus uncommitted changes in the working tree.

Restate the intent in two or three sentences, from the user's message, the commits, and the PR description. Ask the user when the intent is unclear. Every adversary gets this restatement, so it is the contract.

## Fan out

Spawn 3 adversaries in one message, in the background. Default to the parent model for all of them. When the harness offers other models (Claude Code `model`: `opus` / `fable` / `sonnet`), mix at least two so blind spots differ, and say which ran.

Never create a git worktree, and never run `git switch` or `git checkout`. Give each adversary its own scratch directory outside the repository (`$TMPDIR/interrogate-<slug>/adv-<n>/`). Adversaries read the shared working tree read-only. A repro that must change tracked files copies the repository into its scratch dir first (`rsync -a --exclude .git`), or patches a copy of the one file it needs. Never `git stash` in the shared checkout.

Give each adversary the scope, the intent restatement, its scratch dir, a distinct angle (for example: inputs and edge cases; concurrency, ordering, and partial failure; callers, wire formats, config, and anything grep misses), and this brief:

> Break this change. Prove each finding with a run against the real code, such as a failing test, a repro script, or command output that shows the wrong behavior. For a design or plan, run a prototype or probe the current tree. Keep repros in your scratch dir and never modify the shared checkout. Report each finding with a title, the exact command, the output it printed, and the output the intent requires. Leave out anything you did not run. That covers style, naming, structure, and risks that need a future change to matter. No findings is a valid result.

If an adversary returns nothing, continue with the rest and note the dropout.

## Verify

Rerun each finding's command yourself. Keep a finding when the output shows the failure and the failure breaks the intent. Drop the rest. Merge findings that share a root cause.

Do not pick one adversary's list as the winner. Adversaries find different failures, so the verdict keeps every verified finding.

Delete the scratch dirs when done unless the user wants the repros.

## Output

- **Intent**: the restatement.
- **Findings**: for each verified finding, the command, its output, how it breaks the intent, and the adversaries that found it. Say "no verified findings" when none survive.
- **Dropped**: for each adversary, the count of dropped findings and why.
