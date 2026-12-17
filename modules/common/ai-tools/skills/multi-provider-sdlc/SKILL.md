---
name: multi-provider-sdlc
description: Resolve a task type to a model, worker, and effort with a structured routing script. Use for model selection, provider constraints, or route retries. Caller owns lifecycle and final judgment.
---

Call `python3 <skill-root>/scripts/route-model.py` with JSON on stdin. Use
`--schema` for accepted values and constraints. Do not read routing tables.

Set `provider` from the current harness. Use `gateway: false` unless explicitly
routing through a gateway, even if one is running. Use `subscription` to pin a
plan and `state` to reuse task-local quota evidence. Never omit existing state
to bypass a blocked route.

Outside T3, use `ai-subscriptions --task "<need>"` or
`python3 <skill-root>/scripts/subscriptions.py` with the same arguments to
select a native CLI. Pass existing `--state` and `--task-id`. In T3, pass the
live `orchestrator_capabilities` result as `capabilities` with `gateway: false`.
Narrow provider instances to the intended accounts and match quota state to
them. Gateway routes require configured agents.

Claude, Codex and Gemini are equal $100/month plans. Rank by fit, then headroom:
`python3 <skill-root>/scripts/quota-advice.py --provider <codex|claude|antigravity>`.
Match its account to the route; `--user-requested` preserves telemetry. Missing
CodexBar never blocks dispatch. For a Google pool breakdown, run
`<skill-root>/scripts/check-google-quota.sh` when available. After confirmed
replenishment, consult
`python3 <skill-root>/scripts/route-capability.py reset-quota --help`.
Confirmation requires account-matched telemetry or a user report, not a
timestamp or an available credit. User requests override forecast conservation.

Follow `next_action`: complete `claim_argv` before stateful dispatch. For a T3
`target`, call `delegate_task` and retain its task ID. Follow the current host's
completion and cancellation rules; do not poll. For `argv_prefix`, run the CLI
directly. Otherwise dispatch `agent_type` without a model override and pass
supported non-null `reasoning_effort`. Record every claimed attempt through
`record_argv`; native attempts cannot report named-agent errors. Cancel claims
if no child started. After fixing a misrecorded caller rejection, consult
`route-capability.py reset-route --help`, never for provider or quota failures.
Preserve `semantic_role` and `write_policy` in packets. A catalog proves neither
quota nor inference. Selection grants no new authority. Isolate only
`workspace write` routes that cannot share a checkout. Worktrees outlive tasks;
`git-toolkit` owns cleanup.
