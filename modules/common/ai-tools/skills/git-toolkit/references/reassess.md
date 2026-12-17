# Reassess Stale Work

1. Inspect the worktree, index, branch ownership, tracking refs, and local-only
   commits. Preserve uncommitted work. Recover the goal and later corrections
   from the original thread, commit messages, and diff. Verify handoff claims
   against the checkout; identify unverified work and open decisions. For a PR,
   use the caller's discussion, open feedback, and pinned revisions. Return
   missing context to the caller rather than restarting takeover.
2. Identify the actual target branch, not necessarily the fork's default. Fetch
   its latest tip and record that SHA, the original topic tip, and their merge
   base. If upstream is unavailable, name the last verified revision and qualify
   the verdict. Compare both sides since the merge base. Check for equivalent
   fixes under other hashes, changed callers, and replaced APIs.
3. Test the original acceptance case on current upstream and compare it with the
   topic. Cite the revisions, check results, and remaining gap:
   - **Continue** if the need and approach still hold.
   - **Rework** if the need survives but upstream changed the contract. Keep
     only the parts that still solve it.
   - **Retire** if upstream already satisfies the case or a documented decision
     supersedes it. Recommend retirement, not deletion or closure. Age,
     conflicts, and failing checks alone prove none of these outcomes.
4. For authorized implementation, preserve inherited commits, authorship, and
   trailers. Put new fixes in separate commits. Follow
   [shared history rules](operating-rules.md#shared-history). Never rebase just
   to refresh a branch. If integration requires a rebase, retain the old tip,
   then run `git range-diff OLD_BASE..OLD_TIP NEW_BASE..NEW_TIP` using the
   original merge base and new target SHA. Explain changed or dropped patches,
   verify attribution, and rerun the acceptance case on the integrated result.

Report the decision and evidence even if no patch remains. Reassessment grants
no authority to rewrite shared history, push, delete branches, or close a PR.
