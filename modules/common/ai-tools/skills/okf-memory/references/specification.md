# OKF Memory Reference

## Provider Behavior

Main sessions start with curated memory. Claude Code and Codex inject it at
session start, including resume, clear, and compaction. Antigravity injects it
once, as an ephemeral message on the first invocation of a conversation. The
block holds only each scope's `MEMORY.local.md` body with frontmatter stripped,
labeled as user or project memory with its bundle path. The hook never injects
`index.md` or concept files. It skips a missing or empty body, and skips rather
than truncates a body over the 2000-character limit. When no scope has a body,
the hook injects a one-line nudge to read relevant OKF scope instead.

Claude Code workers and Codex subagents skip all OKF lifecycle processing before
bundle reads or state writes; set `OKF_MEMORY_INCLUDE_SUBAGENTS=1` only for
diagnostics.

Routine user turns stay silent for every provider, and linked concepts stay
on-demand through scoped bundle reads. A Stop checkpoint runs at most once per
user turn after an explicit memory request, substantial tool work, or feedback
that identifies a recurring problem. Only the last case prompts a review of the
responsible guidance. A question, disagreement, or isolated correction does not
by itself justify a lasting change. Background task notifications continue the
current turn and do not re-arm the checkpoint.

Memory written during a running session is already visible to that agent. Read
the relevant bundle explicitly when an immediate refresh matters.

Planning-with-files optionally owns transient task/session state when persistent
continuity is useful. OKF owns durable user or project knowledge. Do not mirror
it into provider-native memory.

## Conformance

The bundle follows
[OKF v0.1](https://github.com/GoogleCloudPlatform/knowledge-catalog/blob/main/okf/SPEC.md):

- Every file except `index.md` and `log.md` has non-empty `type:` frontmatter.
- Unrecognized frontmatter keys are valid.
- Links may be bundle-relative absolute paths or relative Markdown links.
- Link meaning comes from surrounding prose.
- Broken links are tolerated.
- No runtime or SDK is required.

## Hermes Boundary

Hermes Agent's frozen snapshots use KV-cache pinning inside its own runtime.
This skill adopts only the curation discipline: bounded local memory that forces
synthesis. Markdown injection does not provide prompt-cache, latency, or
token-cost guarantees.
