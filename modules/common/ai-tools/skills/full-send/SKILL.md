---
name: full-send
description: "Publish a verified PR and merge the reviewed head once ready. Use only when the user explicitly invokes full-send for a specific task or PR."
disable-model-invocation: true
metadata:
  khanelinix-invocation-mode: user-only
---

# Full Send

For a direct user request, use `github-toolkit` mode **pr-delivery** with
`full-send` for the specified task or PR. Publish the branch and verified fixes,
open the PR if needed, and monitor it until ready. Merge only the verified head
after all readiness checks pass and verify the landing. A user restriction such
as "do not merge" overrides this mode. If the delivery mode is unavailable,
report the missing dependency rather than improvising remote actions.
