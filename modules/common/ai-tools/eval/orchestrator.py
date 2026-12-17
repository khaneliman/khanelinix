"""Run 12 paid, isolated agy sessions. Print only aggregate JSON, never replies."""

import json
import os
import statistics
import subprocess
import tempfile
import time
from pathlib import Path

MODEL = "gemini-pro-orchestrator-neon"
ARMS = (
    None,
    ("gemini-4-neon-xhigh", "gemini-4-carbon-high"),
    ("gemini-4-neon-high", "gemini-4-hydrogen-high"),
    ("gemini-4-neon-high", "gemini-4-hydrogen-medium"),
)
CASES = (
    ("a 0 3\nb 1 4\nc 3 5\nd 4 7\ne 2 4\nf 6 8\n", "acf", 3),
    ("d 2 6\nb 3 5\na 0 2\nf 5 7\nc 2 4\ne 6 7\n", "abe", 3),
    ("e 4 8\nb 1 3\na 0 5\nd 3 4\nf 7 9\nc 4 7\n", "bdcf", 3),
)
PROMPT = (
    "Use only the file reader to read jobs.txt once. No other tools, files, "
    "delegation or edits. Rows: job start end (half-open). Return only JSON "
    '{"jobs":["id",...],"peak":number} with the maximum count nonoverlapping '
    "subset in chronological order (lexicographically smallest ID sequence "
    "breaks ties), and peak simultaneous jobs among ALL rows."
)


def command(arm):
    args = [
        "agy",
        "--model",
        MODEL,
        "--sandbox",
        "--mode",
        "plan",
        "--print-timeout",
        "60s",
        "--output-format",
        "stream-json",
    ]
    if arm:
        roles = {"planner": arm[0], "executor": arm[1]}
        args.extend(["--settings", json.dumps({"orchestrator": roles})])
    return [*args, "--print", PROMPT]


def score(stream, case, seconds):
    events = [json.loads(line) for line in stream.splitlines()]
    result = events[-1]["result"]
    if events[0]["init"]["model"] != MODEL or result["status"] != "SUCCESS":
        raise ValueError("unexpected model or failed session")
    try:
        reply = json.loads(result["response"])
    except json.JSONDecodeError:
        reply = None
    return {
        "correct": reply == {"jobs": list(case[1]), "peak": case[2]},
        "seconds": seconds,
        **{
            key: result["usage"][key]
            for key in (
                "input_tokens",
                "output_tokens",
                "cache_read_tokens",
                "thinking_tokens",
                "total_tokens",
            )
        },
    }


def trial(arm, case):
    # run.invoke expects tool-free JSON and inherits the caller's home.
    with tempfile.TemporaryDirectory(dir=os.environ["XDG_CACHE_HOME"]) as home:
        work = Path(home) / "work"
        work.mkdir()
        (work / "jobs.txt").write_text(case[0])
        start = time.monotonic()
        process = subprocess.run(
            command(arm),
            cwd=work,
            env={"HOME": home, "TMPDIR": home, "PATH": os.environ["PATH"]},
            stdin=subprocess.DEVNULL,
            capture_output=True,
            text=True,
            timeout=80,
            check=True,
        )
        return score(process.stdout, case, round(time.monotonic() - start, 2))


def summarize(rows):
    return {
        "trials": len(rows),
        "correct": sum(row["correct"] for row in rows),
        "medians": {
            key: statistics.median(row[key] for row in rows)
            for key in rows[0]
            if key != "correct"
        },
    }


if __name__ == "__main__":
    samples = {arm: [] for arm in ARMS}
    for index, case in enumerate(CASES):
        for arm in ARMS[index:] + ARMS[:index]:
            samples[arm].append(trial(arm, case))
    report = [{"requested": arm, **summarize(rows)} for arm, rows in samples.items()]
    print(json.dumps(report, indent=2))
