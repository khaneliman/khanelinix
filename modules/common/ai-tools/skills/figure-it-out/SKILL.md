---
name: figure-it-out
description: "Run large cross-cutting migrations or unattended runs with a hypothesis loop and decision trail. Use for /figure-it-out or explicit multi-session work; skip for routine features, audits, or domain-owned work. Plan repo-wide migrations with software-engineering."
---

# Figure It Out

Adapt an existing plan or design a sequence that tests hypotheses and leaves
a decision trail a human can audit after stepping away.

Route a focused single-unit task to its matching playbook instead. Use this
skill for the large or cross-cutting version: a migration across many call
sites, an ambitious multi-part change, or work the user reviews after stepping
away.

Track these phases in the existing plan or task list; create one only if needed.

## Phase A: Frame

Do not start the run until you can state:

- The definition of done as a checkable acceptance condition (the
  prove-it-works principle in `engineering-principles`). Reuse an adequate
  existing predicate; it need not be numerical.
- Scope and known blockers. Estimate units and effort when they inform
  sequencing or a decision; do not invent precision. Raise blockers before
  spending hours on work they prevent.
- The rigor level, biased high. Hard-to-reverse changes or changes affecting
  many paths earn more rigor. Reversible low-stakes steps earn less. Rigor means checks and
  reviewable evidence, not extra documents or "try harder".

Present the framing and tradeoffs before committing to a long run. Reversible
work proceeds within existing authority. Duration alone adds no approval gate;
honor requested checkpoints and surface material unresolved choices.

## Phase B: Design the workflow

Use independently landable units: verify and commit each separately.
Before writes, use `git-toolkit` to plan the stack and its rollback boundaries.
Sequence the riskiest unknown first. Reuse the acceptance summary from
`engineering-workflow`'s phase-handoff method when it helps transfer work.

- Choose existing checks or the narrowest missing verification surface. TDD is
  opt-in, not a requirement to scaffold a harness before every change.
- For repository-wide migrations, use `software-engineering` to plan changes
  to subsystem boundaries before splitting the work.
- Use `architect` as a design method when the shape has material uncertainty.
  It selects one sketch or competing candidates according to the decision risk.
  Skip design artifacts for mechanical work whose shape is already concrete.
- Parallelize independent units with disjoint write scopes. Isolate writers
  only when they cannot safely share a checkout. Before allocating a worktree,
  record ownership and the integration target with `git-toolkit` cleanup mode.
- Keep the plan visible for review. When the run spans sessions or risks
  compaction, persist the plan and findings in existing task notes; use
  `planning-with-files` when adequate durable notes are missing.

Update the task list with the concrete steps it does not already cover. Run each
step under the Phase C loop and update the Phase D trail as each step lands.

## Phase C: Run the loop

This skill owns the program lifecycle, hypotheses, and audit trail.
`verified-slice` stays a unit method and does not own program lifecycle,
architecture, or audit trail.

Reuse a valid hypothesis and predicate or state new ones. Run each planned unit
through the `verified-slice` method in `engineering-principles`. It handles baseline,
implementation, proportional verification, review, correction, and exact
candidate preparation. With `local-commit`, commit the candidate, then confirm
occurrence. Without commit authority, preserve an exact patch or isolated
worktree. Advance after verified evidence and a durable rollback boundary.
Confirm the commit contains the verified change; honor standing commit authority.

Inspect the real artifact, never a self-report. Apply the slice's proportional
review gate; do not add a judge for every worker on top of slice review. Use
VERIFIED, NOT_VERIFIED, or INCONCLUSIVE. An inconclusive result does not pass.

## Phase D: Keep the audit trail

Keep consequential decisions, hypotheses, results, and evidence links in
existing task notes. Record what changed the plan and why. Skip trivial edits.
Use `show-me-your-work` instead of a prose log only when the user requests
it by name. Preserve reproducible evidence needed to review the result with
the delivered artifact, within the caller's commit authority.

## Phase E: Verify and hand back

Complete `git-toolkit` cleanup mode after integrating worker results. Remove
integrated task-owned resources, stop workers, and account for every retained
path/ref with its reason and next action before claiming completion.

Check the whole against Phase A on the real product, not only the harness.
For recurring corrections, consider existing checks, lint, or scripts
(encode-lessons-in-structure in `engineering-principles`). Add enforcement only
when its reliability benefit justifies maintenance; clear guidance may be enough.

**Reply:** the playbook you designed, the rigor level and why, the
decision-trail path, what is verified against the predicate, and what is still
open.
