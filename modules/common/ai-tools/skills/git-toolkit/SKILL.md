---
name: git-toolkit
description: Git workflows for commit planning, branch cleanup, fixup/autosquash, conflicts, bisect, single-reviewer diff review, and multi-commit stacks. Use for branch or agent thread handoffs, stale work reassessment, and local history repair or review.
---

# Git Toolkit

Route Git work to one mode and load only its reference.

## How I choose what to do (progressive disclosure)

When invoked, route to one mode:

1. **commit-discipline**: plan atomic commits, draft messages, or choose
   amend/fixup/autosquash. Read
   [commit-discipline.md](references/commit-discipline.md).
2. **hunk-history**: split, move, restore, amend, or squash selected hunks with
   `git-surgeon`. Read [git-surgeon.md](references/git-surgeon.md).
3. **regression-bisect**: locate a first bad commit. Read
   [bisect.md](references/bisect.md).
4. **change-stack**: shape or review multi-commit branches and PR stacks. Read
   [change-stack.md](references/change-stack.md).
5. **adversarial-review**: independently review a commit, branch, or diff
   against falsifiable design premises and repository-wide constraints. Read
   [adversarial-review.md](references/adversarial-review.md).
6. **cleanup**: before creating task branches/worktrees (disk budget), when each
   worker's slice resolves, after integrating parallel work, or after a PR
   merges. Read [cleanup.md](references/cleanup.md).
7. **routine-workflow**: branch creation, naming, merge/rebase choice, conflict
   resolution, or standard Git operations. Git mechanics are model-known; read
   [operating-rules.md](references/operating-rules.md) when naming a branch,
   when shared-history risk or GitHub boundaries matter, or when the remote
   moved under local work.
8. **github-toolkit**: issues, pull requests, review feedback, and CI state.
   Invoke `$github-toolkit`; do not depend on a sibling filesystem path.
9. **reassess**: resume an inherited branch or decide whether stale work still
   applies to current upstream. Read [reassess.md](references/reassess.md).

If intent is unclear, ask for the mode before applying changes.

Read [scripts.md](references/scripts.md) when deterministic stack collection or
an isolated automated bisect can replace manual Git command assembly.

MIT attribution for `git-surgeon`:
[LICENSE-git-surgeon](references/LICENSE-git-surgeon).

Repository contributor docs and existing history remain authoritative. This
skill supplies workflow defaults where repository canon is silent.
