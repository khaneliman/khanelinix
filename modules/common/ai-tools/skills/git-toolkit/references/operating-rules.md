# Git Operating Rules

Use for safety boundaries across Git modes.

## Branch Names

- Follow repository documentation and existing branch history when they define a
  naming convention.
- When repository canon is silent, choose a concise semantic name. Do not add a
  provider-identity prefix such as `agent/`, `codex/`, or `claude/` merely
  because an AI agent created the branch.
- Use a provider or automation prefix only when the user, repository, or
  execution environment explicitly requires one.

## Shared History

- Call out destructive risk before commands touching shared history or remotes:
  force push, reset, remote branch deletion, rebase of pushed commits.
- If uncertain whether commit is shared, inspect remotes before rewrite.
- Require user authority before destructive operations; honor existing explicit
  authority without asking again. For owned open-PR follow-ups, follow
  [Local History Strategy](commit-discipline.md#local-history-strategy), not the
  genuinely shared-branch default. Rewrite authority does not grant push access.
- Verified task-owned local cleanup follows [cleanup.md](cleanup.md). Honor
  existing cleanup authority without asking again; do not classify removal of
  integrated temporary resources as a new destructive request.

### When the remote moved

A push rejected as `stale info` or `fetch first`, or a fetch reporting a
`forced update`, means another clone pushed or force-pushed. Rewritten history
wins: replay only the commits after the remote tip you last fetched.

If you did not rewrite pushed history, run `git pull --rebase`, or `git rebase`
with no upstream argument. Both use fork-point mode, which finds that old tip in
the remote-tracking reflog and skips the commits the remote replaced. Naming the
upstream (`git rebase origin/<branch>`) turns fork-point off and replays the
pre-rewrite copies; add `--fork-point` if you name it. jj fetches in a colocated
checkout write that reflog too.

If you rewrote pushed history, copy the remote's new commits onto your rewrite,
then push with a lease on the tip you integrated:

```bash
git fetch
old=$(git rev-parse 'origin/<branch>@{1}')  # tip before this fetch; see git reflog
git cherry-pick "$old..origin/<branch>"
git push --force-with-lease="<branch>:$(git rev-parse origin/<branch>)" \
  origin <branch>
```

Skip `--force-if-includes` here: the copies are new commits, so it rejects the
push. If both sides rewrote the same commits, stop and report.

## Shared Checkouts and Isolated Worktrees

- Parallel agents in one checkout share the index. Serialize staging and
  committing; keep workers workspace-only while others have edits in flight.
  Broad `git add` can stage another agent's files, and a plain commit can sweep
  up their staged changes. Inspect `git diff --cached` immediately before
  committing and use `git commit --only <paths>` for explicit owned paths. Path
  scoping does not isolate concurrent edits within the same file.
- Preserve unexplained changes. If work disappears, inspect `git stash list`
  before assuming loss. Recover with `git stash apply`, not `pop`, so the backup
  survives while you verify the result. Do not stash a shared dirty checkout
  while other writers are active.
- Commit hooks can temporarily hide unstaged changes, even from a read-only
  reviewer, and their restore can overwrite concurrent edits. Finish live-file
  review and pause writers before hooks, or review an immutable candidate. After
  overlap, wait for restoration and confirm the restored candidate; a
  disappearing diff is not proof of loss or a completed review.
- Automatically isolated worktrees may start at the checkout's current `HEAD`,
  not the task's named base. Pre-create each worktree at the intended base with
  `git worktree add -b <branch> <path> <base-sha>`, verify its tip, then pass
  the absolute path to the worker. Use [cleanup.md](cleanup.md) for ownership.

## Cross-Skill Boundaries

- Use `github-toolkit` for PR review comments, CI check triage, and issue
  creation.
- Keep Git logic here; keep GitHub workflow logic in GitHub toolkit.
