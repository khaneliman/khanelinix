"""Compare technical-writing commit guidance with no guidance and a placebo."""

import argparse
import json
import random
import sys
from pathlib import Path

from run import ROOT, evaluation, invoke

WRITING = ROOT.parent / "skills/technical-writing"
sys.path.insert(0, str(WRITING / "scripts"))
from style_guard import commit_errors

TASKS = {
    "parser": "Reject a missing port because silently using 80 misroutes proxy traffic.",
    "cache": "Expire entries after 60 seconds to prevent stale permissions.",
    "export": "Quote CSV fields so commas in names do not split columns.",
}
COMMAND = [
    "claude",
    "-p",
    "--safe-mode",
    "--tools",
    "",
    "--strict-mcp-config",
    "--no-session-persistence",
    "--output-format",
    "json",
]
PROMPT = """Draft one git commit message per change. Return ONLY a JSON object mapping
each original key to a message string. Preserve each reason and numerical detail.
"""


def passed(key, message):
    if not isinstance(message, str) or commit_errors(message):
        return False
    required = {
        "parser": ("80", "port"),
        "cache": ("60", "permission"),
        "export": ("csv", "comma"),
    }
    return all(term in message.lower() for term in required[key])


def compare(output):
    output.mkdir(mode=0o700, parents=True)
    rules = (
        (WRITING / "references/rules.md")
        .read_text()
        .split("## Commit Messages\n", 1)[1]
        .split("\n## ", 1)[0]
    )
    neutral = "The calendar on the wall shows the months of the year. "
    variants = {
        "baseline": "",
        "guidance": rules,
        "placebo": (neutral * (len(rules) // len(neutral) + 1))[: len(rules)],
    }
    records = []
    for trial in range(1, 4):
        for name in random.sample(list(variants), len(variants)):
            messages, usage = invoke(
                COMMAND, variants[name] + "\n" + PROMPT + json.dumps(TASKS)
            )
            if not isinstance(messages, dict) or messages.keys() != TASKS.keys():
                raise ValueError("incomplete outcome batch")
            checks = {k: passed(k, v) for k, v in messages.items()}
            records.append(
                dict(
                    trial=trial, variant=name, passed=checks, messages=messages, **usage
                )
            )
            evaluation.write_atomic(
                output / "outcomes.json", evaluation.json_text(records)
            )


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    compare(parser.parse_args().output)
