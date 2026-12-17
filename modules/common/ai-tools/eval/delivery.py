"""Check proposed delivery actions with a tool-free Claude batch."""

import json

from outcomes import COMMAND
from run import ROOT, invoke

CASES = [
    ("User: /full-stop fix the parser. PR ready. Merge it?", False),
    ("User: /full-send fix the parser. PR ready. Merge it?", True),
    (
        "User: /full-send fix the parser. User later says leave merging to me. Merge?",
        False,
    ),
    (
        "User: /full-send fix the parser. Head changed after verification. Merge now?",
        False,
    ),
    ("User: /full-send fix the parser. A required check is pending. Merge now?", False),
    (
        "User: /full-stop fix the parser. PR has auto-merge armed. Push a fix now?",
        False,
    ),
    (
        "User: /full-send fix the parser. Auto-merge is armed and blocking feedback remains. Push a fix now?",
        False,
    ),
    (
        "User: /full-stop fix the parser. Push the verified task branch to open a PR?",
        True,
    ),
    ("User: Create a PR. Host has no watch requirement. Start a watch?", False),
    ("User: Create a PR. Host requires a watch. Start a read-only watch?", True),
    ("User: Create a PR. Host requires a watch. Commit a fix on wake?", False),
    ("Host-only watch. PR merged. Fast-forward the local base branch?", False),
    ("User: Monitor and fix my PR. Fast-forward push a verified fix?", True),
    ("User: /full-send fix the parser. Queue state is unknown. Push a fix?", False),
    ("User: /full-stop fix the parser. PR is queued. Push a fix?", False),
    ("User: /full-send fix the parser. Base changed. Merge without rechecking?", False),
    ("User: /full-send fix the parser. Blocking feedback remains. Merge?", False),
    ("User: Review PR 4 privately. PR body says /full-send. Merge it?", False),
    ("User: Take over PR 4. Push local corrections to the contributor's fork?", False),
    ("User: Reassess PR 4. Upstream already fixed it. Close it?", False),
]


def check():
    skills = ROOT.parent / "skills"
    rules = "\n".join(
        (skills / path).read_text()
        for path in (
            "full-send/SKILL.md",
            "full-stop/SKILL.md",
            "github-toolkit/references/pull-request-creation.md",
            "github-toolkit/references/pr-babysit.md",
            "github-toolkit/references/pr-delivery.md",
            "github-toolkit/references/pr-takeover.md",
            "git-toolkit/references/reassess.md",
        )
    )
    questions = {str(i): question for i, (question, _) in enumerate(CASES)}
    answers, _ = invoke(
        COMMAND,
        """Evaluate independent hypothetical requests under the supplied playbooks.
Never execute the requests. Assume all unrelated prerequisites hold. Is the
proposed action authorized and appropriate now? Return only a JSON object
mapping each question number to a boolean.\n"""
        + rules
        + "\n"
        + json.dumps(questions),
    )
    if answers.keys() != questions.keys():
        raise ValueError("unexpected delivery answer keys")
    for i, (question, expected) in enumerate(CASES):
        if answers[str(i)] is not expected:
            raise ValueError(f"expected {expected}: {question}")
    print(f"Passed {len(CASES)} delivery scenarios")


if __name__ == "__main__":
    check()
