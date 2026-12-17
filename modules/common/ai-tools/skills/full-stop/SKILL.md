---
name: full-stop
description: "Publish a verified PR and stop before merging. Use only when the user explicitly invokes full-stop for a specific task or PR."
disable-model-invocation: true
metadata:
  khanelinix-invocation-mode: user-only
---

# Full Stop

For a direct user request, use `github-toolkit` mode **pr-delivery** with
`full-stop` for the specified task or PR. Publish the task branch, open the PR
if needed, and monitor checks and reviews through verified fix pushes. Stop at
readiness. Never merge, enable auto-merge, or enter a merge queue. If the
delivery mode is unavailable, report the missing dependency rather than
improvising remote actions.
