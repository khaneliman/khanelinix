# Routing evidence: December 11, 2026

GPT-6.3 Astra launched on December 11, 2026. This snapshot records the release
guidance, independent benchmark comparisons against GPT-6.2 Astra and GPT-6.2
Sol, and the local client requirements behind promoting GPT-6.3 Astra onto every
active Astra seat while leaving Sol's seats unchanged for now. It covers
launch-day published data and is not a local evaluation.

## Release and client requirements

- OpenAI's Codex catalog sets `minimal_client_version` for `gpt-6.3-astra` to
  `0.177.0`, with a 272K default Codex context window (up to 1.05M via tiered
  API pricing) and `low` as its default reasoning level. `gpt-6.2-sol` retains a
  500K default Codex context window.
- OpenAI reports roughly 3x the included ChatGPT/Codex usage allowance for
  GPT-6.3 Astra compared with GPT-6.2 Astra on standard speed, plus a beta
  Persistent reasoning mode (up to 24 hours) and native audio/video input.
- Local client readiness as of December 11, 2026: `t3code` 0.1.15 and
  `hermes-agent` include `gpt-6.3-astra`; `codex` requires 0.177.1 (pinned in
  `overlays/input-packages/default.nix` until `llm-agents` advances past
  0.175.0); `pi` added `gpt-6.3-astra` in 1.10.0 (upstream, pending
  `llm-agents`); `opencode` refreshes `models.dev` on start.

## Independent measurements

Figures from Artificial Analysis Intelligence Index v5.0.2, Vals AI, and OpenAI
launch evaluations:

| Model         | Effort | AA Index | Cost per task | Terminal-Bench 4.1 | API price (in/out per 1M) |
| ------------- | ------ | -------- | ------------- | ------------------ | ------------------------- |
| GPT-6.3 Astra | max    | 64       | ~$6.13        | 67.3% (71.7% MSA)  | $8 / $40 (<=272K)         |
| GPT-6.3 Astra | xhigh  | 62       | ~$2.74        | not reported       | $8 / $40 (<=272K)         |
| GPT-6.3 Astra | high   | 61       | not reported  | not reported       | $8 / $40 (<=272K)         |
| GPT-6.3 Astra | medium | 57       | ~$1.01        | not reported       | $8 / $40 (<=272K)         |
| GPT-6.3 Astra | low    | 43       | not reported  | not reported       | $8 / $40 (<=272K)         |
| GPT-6.2 Astra | max    | 62       | ~$4.69-$5.53  | 65.7% (MSA)        | $8 / $40 (<=272K)         |
| GPT-6.2 Sol   | max    | 57       | $1.01         | 58.1%-60.1%        | $2 / $10                  |

MSA denotes the Mini-SWE-agent harness reported by Vals AI.

- On professional and coding suites, GPT-6.3 Astra ranks #1 of 31 on the Vals
  Index (71.74%), scores 89.6% on Vals Code Migration v1.1, 48.4% on
  FrontierCode-AA 2.0, and 78.9%-83% on Terminal-Bench-Science 0.1.
- Output throughput is close: median ~79 tok/s for GPT-6.3 Astra versus ~85
  tok/s for GPT-6.2 Sol.
- Effort-curve tradeoff: GPT-6.3 Astra drops sharply at `low` (43) but ties
  GPT-6.2 Sol's `max` peak (57 at ~$1.01/task) already at `medium`, and pulls
  7-13 points ahead on Terminal-Bench 4.1 once raised to `high` through `max`.
- Launch reviews: CodeRabbit measured review precision of 31.5% (up from 12.2%
  for GPT-6.2 Astra) with 65.2%-72.5% recall; a four-task Codex trial by Flavio
  Copes passed all hidden tests on about half of GPT-6.2 Astra's reasoning
  tokens. Artificial Analysis places Codex with GPT-6.3 Astra fifth on its
  Coding Agent Index (55), behind Gemini 4 Neon and Claude Fable 5.2 harnesses.
- Regressions to watch: Artificial Analysis reports GPT-6.3 Astra's
  AA-Omniscience hallucination rate rising 5 points to 64% (fewer abstentions),
  and higher persistence can push past prompt boundaries in loosely scoped
  loops.

## Adoption and rollback

GPT-6.3 Astra replaces GPT-6.2 Astra on every active Astra seat: Codex default,
`plan or code review`, OpenAI deliberation, `reviewer` native/gateway roles,
Hermes default, T3 Code favorites, OpenCode, and Pi deep alias. Older Astra
entries remain published for explicit requests and session history.

Prefer GPT-6.3 Astra for `ambiguous diagnosis` and `routine code review`. Use
`medium` for Astra gateway reasoning, native Codex diagnosis, and the
interactive Codex, OpenCode, and Pi defaults (43 at `low` versus 57 at
`medium`); retain `high` for native Codex review. Keep Sol for write-capable
implementation and as the first fallback when only the Astra route is
unavailable.

The allowance comparison is against **6.2 Astra**, not **6.2 Sol**. Neither API
prices nor benchmark scores establish Pro quota per completed task. Compare
matched tasks at standard speed, including retries, review precision, scope
drift, and observed allowance use. Revert a route if quality or cost worsens.

Client support is independent: Hermes passed a high-effort text probe and a
medium-effort image probe, while Codex CLI 0.175.0 omitted the model from
`codex debug models` and rejected a read-only high-effort request. Recheck the
installed client after activation; the repository pin alone proves nothing about
the running binary.
