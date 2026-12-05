# Routing evidence: December 4, 2026

Gemini 4 Carbon launched on November 10 and reached Google AI Ultra that day.
Gemini 4 Neon followed on November 18;
[its model card](https://deepmind.google/models/model-cards/gemini-4-neon/)
describes it as adapted from Carbon. This snapshot records why Neon replaces
Carbon on every automatic route. It compares published measurements and is not a
local evaluation.

## Release guidance

- The Neon model card says Carbon "tackles your hardest, long-horizon projects"
  while Neon "balances depth and efficiency".
  [Google's Antigravity launch post](https://antigravity.google/blog/gemini-4-neon-in-google-antigravity)
  likewise keeps Carbon for "your deepest long-horizon projects".
- [Antigravity's model guide](https://antigravity.google/docs/models/) makes
  Neon the default model for new conversations and the default Orchestrator
  planner. It recommends single-model Neon or Carbon only when every step needs
  maximum reasoning depth.

## Independent measurements

Figures from the
[Artificial Analysis comparison](https://artificialanalysis.ai/models/comparisons/gemini-4-neon-vs-gemini-4-carbon)
and its
[Neon launch article](https://artificialanalysis.ai/articles/gemini-4-neon-intelligence-gain):

| Model           | Effort | Index | Coding Agent Index | Cost per task | Time per task | Output speed |
| --------------- | ------ | ----- | ------------------ | ------------- | ------------- | ------------ |
| Gemini 4 Neon   | xhigh  | 62    | 59                 | $6.44         | 27.5 min      | 86 tok/s     |
| Gemini 4 Neon   | high   | 60    | not reported       | $3.74         | 16.1 min      | 93 tok/s     |
| Gemini 4 Carbon | high   | 60    | 55                 | $7.76         | 40.1 min      | 51 tok/s     |

- At the same named thinking level, Carbon uses about 1.7 to 3 times Neon's
  tokens. Across levels the gap narrows: the launch article reports Neon at
  `xhigh` using about 15% more output tokens than Carbon at `high`, with the
  cost gap coming from Neon's 25% lower token prices.
- Arena's agentic coding leaderboard ranks
  [Neon at `xhigh`](https://arena.ai/leaderboard/agent/code/models/gemini-4-neon-xhigh-m0ck)
  third (1,317) and
  [Carbon at `high`](https://arena.ai/leaderboard/agent/code/models/gemini-4-carbon-high-pzpi)
  seventh (1,296).

## Where Carbon leads

Carbon's wins are narrow. In the Artificial Analysis comparison it leads CritPt
by 8.5 points and Terminal-Bench 4.1 by 1.0 to 2.6 points.
[Google's Carbon model card](https://deepmind.google/models/model-cards/gemini-4-carbon/)
reports leads of about 1 to 1.6 points on long context and Agents' Last Exam.

## Adoption and rollback

Neon takes every automatic Google seat Carbon held: the co-preferred review
seat, the diagnosis and routine review fallbacks, the difficult implementation
fallback, and deliberation, with Hydrogen as the deliberation fallback. Carbon's
narrow leads do not justify about twice the cost and time per task on the shared
Gemini quota, so it stays callable by name for long-horizon or maximum-depth
work. Return a seat to Carbon if a local review or diagnosis trial shows it
catching what Neon misses.
