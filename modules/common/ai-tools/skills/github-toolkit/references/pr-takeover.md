# Pull Request Takeover

1. Resolve the PR from the supplied link, branch, or thread. Run
   `python "<path-to-skill>/scripts/pr_snapshot.py" --repo OWNER/REPO --pr NUMBER_OR_URL`.
   Record the author, fork, base and head SHAs, state, checks, and merge
   blockers. Expand incomplete file or commit coverage before relying on it.
2. Read the description, linked issue, commits, discussion, and any supplied
   handoff. Use [feedback inspection](pr-feedback.md) to include review replies
   and outdated threads. Reconstruct the intended outcome, later corrections,
   and rejected approaches. Check each outstanding request against the current
   diff: what landed, what still applies, and what needs a decision?
3. Pass that scope and the exact revisions to `git-toolkit` **reassess**. For a
   status or viability question, return the recommendation and evidence without
   editing. For a requested takeover, carry the remaining work through the
   caller's implementation workflow. Work on a local branch if the source
   belongs to another contributor. Do not revive a closed or merged PR by
   assuming the original gap still exists.
4. Recheck the remote head and base before reporting. Reconcile any new commits
   or feedback with the local result. Link the PR and relevant threads, give the
   disposition of each open request, and distinguish local verification from CI
   on the published head.

For an authorized replacement PR, link the original and credit contributors.
Preserve verified human author and co-author credit through squash merges.

Takeover alone authorizes no GitHub writes, including pending reviews, replies,
thread resolution, pushes, replacement PRs, or closure.
