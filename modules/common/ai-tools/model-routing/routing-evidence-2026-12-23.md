# Routing evidence: December 23, 2026

Claude Opus 5.6 and Sonnet 5.6 launched on December 21 and Gemini Helium on
December 18. This snapshot records why Opus 5.6 replaces Opus 5.5 and Helium
replaces Hydrogen. It compares published data and is not a local evaluation.

## Independent measurements

Artificial Analysis Intelligence Index v5.1. Do not compare these scores with
the v5.0.2 figures in earlier snapshots.

| Model           | Effort | Index | Cost per task | Time per task | Output speed |
| --------------- | ------ | ----- | ------------- | ------------- | ------------ |
| Claude Opus 5.6 | max    | 65    | $11.56        | 25.7 min      | 129 tok/s    |
| Claude Opus 5.6 | high   | 61    | $2.20         | 5.8 min       | 130 tok/s    |
| Claude Opus 5.6 | medium | 59    | $1.62         | 4.5 min       | 126 tok/s    |
| Fable 5.2       | max    | 62    | $32.63        | 51.0 min      | 109 tok/s    |
| GPT-6.3 Astra   | max    | 61    | $8.06         | 16.4 min      | 53 tok/s     |
| GPT-6.3 Astra   | medium | 54    | $1.20         | 3.0 min       | 54 tok/s     |
| Gemini 4 Neon   | xhigh  | 59    | $7.52         | 19.8 min      | 133 tok/s    |
| Gemini 4 Neon   | high   | 57    | $4.39         | 13.3 min      | 128 tok/s    |
| Gemini 4 Carbon | high   | 55    | $8.80         | 23.9 min      | 93 tok/s     |
| Gemini Helium   | xhigh  | 55    | $3.80         | 11.8 min      | 234 tok/s    |
| Gemini Helium   | high   | 50    | $2.28         | 6.8 min       | 236 tok/s    |
| Gemini Hydrogen | xhigh  | 50    | $3.61         | 12.5 min      | not recorded |
| Sonnet 5.6      | high   | 54    | $1.40         | 5.8 min       | 162 tok/s    |
| GPT-6.2 Sol     | medium | 48    | $0.47         | 4.1 min       | 68 tok/s     |
| GPT-6 Luna      | medium | 16    | $0.05         | 3.1 min       | 128 tok/s    |

Sources: the
[Opus and Astra](https://artificialanalysis.ai/models/comparisons/claude-opus-5-6-vs-gpt-6-3-astra),
[Astra and Sol](https://artificialanalysis.ai/models/comparisons/gpt-6-3-astra-vs-gpt-6-2-sol),
[Helium and Hydrogen](https://artificialanalysis.ai/models/comparisons/gemini-helium-vs-gemini-4-hydrogen),
[Neon and Helium](https://artificialanalysis.ai/models/comparisons/gemini-4-neon-vs-gemini-helium)
and
[Luna and Haiku](https://artificialanalysis.ai/models/comparisons/gpt-6-luna-vs-claude-haiku-5-5)
comparisons, plus the per-model pages.

[Anthropic's launch table](https://www.anthropic.com/claude-opus-5-6-and-sonnet-5-6)
reports Opus 5.6 at 57.6% on FrontierCode 2.0 and 73.0% on Terminal-Bench 4.1.
Astra scores 44.1% and 67.3%, and Neon 46.2% and 65.2%. A customer quoted there
found more known vulnerabilities than with Opus 5.5, but also more false
positives.

## Decisions

- **Opus 5.6** takes every Opus 5.5 seat at the same token price, and moves
  ahead of Neon as the first implementation fallback. Astra keeps routine
  implementation, diagnosis and routine review so one subscription does not
  carry all the work. The evidence favors Opus there too; revisit after a local
  trial.
- **Sonnet 5.6** replaces Sonnet 5.5 and stays explicit-only: Opus 5.6 at medium
  scores 5 points higher for $0.22 more per task.
- **Fable 5.2** stays a review fallback. Opus 5.6 beats it at max for about a
  third of the cost, so start with Opus.
- **Gemini Helium** takes every Hydrogen seat at `high`, which matches Hydrogen
  at `xhigh` for 37% less cost and about half the time. Antigravity also made it
  the [default Orchestrator executor](https://antigravity.google/docs/models/).
- **GPT-6.1 Terra** replaces GPT-5.6 Terra, which
  [Codex switches automatically](https://learn.chatgpt.com/docs/models) from
  December 23.
- **Copilot** roles use Haiku 5.5 and Sonnet 5.6. The account rejected Opus 4.6,
  Sonnet 4.6 and Opus 5.6 on December 23.

## Client limits

- CLIProxyAPI 7 lacked Antigravity Helium because it read a static catalog.
  Version 8.1.35 lists the account's live models and serves it. Hydrogen stays
  published as the next noisy-validation fallback.
- Claude Code requests to Google models through the gateway returned 429 on
  December 23 with quota available. Dispatch those through T3 or `agy`.
- Antigravity still serves Claude at 5.5, so the `google-*` workers are
  unchanged.
