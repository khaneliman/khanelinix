# Local skill reports

The workstation's Home Manager configuration runs three user timers. After
activation, check `systemctl --user list-timers 'skill-*'`. Results are private
under `$XDG_STATE_HOME/skill-reports`. Do not publish the session archive.

- **Weekly health** reads the last 28 complete days in AgentsView, if present.
  See
  [metric limits](../skills/ai-session-audit/references/schema.md#skill-health).
  Review repeated corrections and unmatched loads before changing a trigger.
- **Monthly drift** compares managed top-level keys with local files and public
  schemas, and checks model names against CLI catalogs or Claude's recent cache.
  It counts Claude skill budget warnings in available debug logs, not actual
  omissions. No prompts are sent. Inspect `drift-*.json` after upgrades: null
  means missing evidence, including the first Codex stability baseline. Missing
  keys may indicate CLI rewrites. Schema gaps and matching defaults need review,
  not automatic deletion. To repeat, run
  `systemctl --user start skill-drift.service`.
- **Monthly routing** sends only the frozen synthetic requests to the installed
  CLIs using their normal authentication and startup context. This uses provider
  quota: three fresh batches each for Claude Code and Antigravity and six for
  Codex. No archive data goes into the tasks. The dates are UTC. A missing
  provider is skipped; a failed provider fails the job after the others run.
  Inspect `report.json` in each completed provider directory. A directory
  without that file is not a scored run.

After significant routing changes, repeat from the activated environment, using
a new private output directory each time:

```sh
cd modules/common/ai-tools/eval
export TMPDIR="${XDG_CACHE_HOME:-$HOME/.cache}"
out=$(mktemp -d "$TMPDIR/skill-eval.XXXXXXXX")
python3 -B run.py codex "$out/codex"
python3 -B run.py claude "$out/claude"
python3 -B run.py agy "$out/agy"
python3 -B outcomes.py "$out/writing"
```

## Reading results

The model predicts routes for a shuffled batch without seeing labels. These are
declared choices, **not observed invocation or task completion**. Batching can
prime neighboring answers. Recheck disputed prompts individually in fresh
sessions before changing defaults. Compare Codex with and without descriptions
within one run, not across providers. Batch tokens and wall time count once;
unavailable costs stay null. Check the recorded commands and CLI versions.

Local review targets: at least 95% primary owner accuracy, at most 5% of
requests with an extra skill, 100% selection of explicitly named skills and no
forbidden selections. Missing a method reduces exact accuracy but does not count
as an extra selection. Inspect failures by joining `results.jsonl` and
`answer-key.json` on `blind_id`. Do not use the results to automatically change
routing or infer that a provider cannot perform a task.

The optional writing comparison runs nine tool-free Claude batches in safe mode.
It compares the commit section of the writing skill with no guidance and an
equal-character neutral passage. Each message must pass the existing commit
guard and preserve task-specific terms. Check meaning manually; this measures
one procedure, not overall writing quality. For a promotion use
[the full evaluation protocol](../skills/ai-tools-architect/refs/workflow-evaluation.md).

Run `python3 -B modules/common/ai-tools/eval/delivery.py` from the repository
root to check delivery permissions against the current source in one tool-free
Claude batch. This tests decisions on synthetic requests, not live GitHub
permissions. It does not publish or merge anything.

## Provider experiments

When upgrading Codex, verify V2 named roles, model and effort, exact task
delivery, cancellation, completion and sandbox isolation. Upstream 0.177.3
ignores role sandbox settings. Before dropping the local read-only patch, run
`python3 tests/codex-sandbox.py /path/to/codex` from the repository root on
Linux against the replacement binary. The offline test checks actual writes
under V1 and V2, saved command approvals and V1 resume. It covers the Codex
shell sandbox, not permissions of external tools or connectors.

Native and direct sessions use V2. Verify exact task delivery before switching
the gateway and local model aliases from V1.

Run `python3 -B orchestrator.py` here for 12 paid Antigravity sessions with
temporary homes. Each planner and executor pair and the default get the same
three scheduling problems. Compare correctness before median time and tokens.
The CLI confirms the orchestrator, not which models served each role. Do not
promote a pair on timing alone.
