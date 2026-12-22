---
name: engineering-workflow
description: Complete routine bug fixes, features, refactors, migrations, and configuration changes. Use for routine implementation, not standalone diagnosis, review, or large unattended work. When the user asks to design first and then implement, architect owns the task.
license: Complete terms in LICENSE
---

# Engineering Workflow

Carry one routine software change through working implementation, verification,
accepted corrections, and authorized delivery. A first patch is not completion.

## Scale the Work

For an obvious, reversible edit with no behavior, contract, or shared-state
change, make the edit and check the affected result directly.

For substantive changes, use [gates.md](references/gates.md) to scale
verification and review to the risk. Consult the relevant section of
[task-shapes.md](references/task-shapes.md) when the approach, evidence, or
completion criteria are unclear. For a legacy replacement, check the
[modernization scope](references/modernization.md) before editing.

- When delegating: [delegation.md](references/delegation.md).
- When handing off work or clarifying acceptance:
  [phase-handoff.md](references/phase-handoff.md).

## Scope and Authority

Architecture-only work belongs to `software-engineering`; large, cross-cutting,
or unattended work belongs to `figure-it-out`. Explanation goes to `how` or
`why`, and standalone diagnosis to `diagnosing-bugs`. A direct explanation,
diagnosis, or review request does not authorize implementation.

Honor local-commit authority from the current request or standing user policy.
Commit verified atomic slices when authorized; respect workspace-only requests.
Local authority implies no authority to push, merge, publish, deploy, open a
pull request, or perform another external write. Use existing authorization;
ask only for a missing decision or capability that blocks the requested result.
The parent retains architecture acceptance, integration, and final judgment.

## Completion

- Establish the intended behavior, affected boundary, and evidence that will
  demonstrate success.
- Implement the smallest complete change consistent with surrounding code.
- Verify the result. Add tests only for meaningful behavior.
- Resolve accepted blockers and rerun checks the corrections invalidated.
  Continue while making progress; stop for a concrete blocker, missing
  authority, or an explicit budget limit, not because the first patch or review
  finished.
- Complete authorized delivery and task-owned cleanup. Summarize the outcome,
  meaningful checks, and material gaps.

## Methods

Use a method when its trigger applies; resume this workflow after it returns and
do not repeat completed checks.

- Uncertain interfaces or state ownership: `architect`.
- Hard diagnosis: `diagnosing-bugs`. Historical rationale: `why`.
- Commit splitting, worktrees, and cleanup: `git-toolkit`. Coordinated slices:
  `engineering-principles`.
- Contested or high-stakes review: `interrogate`. Concrete provider routing:
  `multi-provider-sdlc`.
- Test-first work, only when requested: `tdd`.
- New or redesigned UI: use the installed `frontend-design` skill, including
  namespaced plugin variants. For UI changes, read
  [Frontend verification](references/frontend-verification.md) during Verify.
