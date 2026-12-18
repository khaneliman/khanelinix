import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import outcomes
import run


class LiveEvaluationTests(unittest.TestCase):
    def test_scoring_uses_blind_tasks_and_batch_costs(self):
        def predict(command, prompt):
            self.assertNotIn("must_not_select", prompt)
            tasks = json.loads(prompt.splitlines()[-1])
            return {key: ["how", [], []] for key in tasks}, {"input_tokens": 300}

        with (
            tempfile.TemporaryDirectory() as tmp,
            patch.object(run, "invoke", side_effect=predict),
            patch.object(subprocess, "check_output", return_value="fixture"),
        ):
            folder = Path(tmp) / "run"
            run.run("codex", folder, 3)
            report = json.loads((folder / "report.json").read_text())
            self.assertEqual(len(report["batches"]), 6)
            for candidate in report["candidates"]:
                self.assertIsNone(candidate["input_tokens"])
                self.assertEqual(candidate["records"], 3 * report["case_count"])
                self.assertGreater(candidate["unwanted_selection_rate"], 0)
                self.assertGreater(candidate["explicit_records"], 0)
                self.assertEqual(candidate["explicit_selection_rate"], 0)

    def test_provider_envelopes_and_stop_hook(self):
        answer = '{"1":["how",[],[]]}'
        usage = {"input_tokens": 5, "output_tokens": 3}
        fixtures = {
            "codex": "\n".join(
                json.dumps(event)
                for event in [
                    {
                        "type": "item.completed",
                        "item": {"type": "agent_message", "text": answer},
                    },
                    {
                        "type": "item.completed",
                        "item": {"type": "agent_message", "text": "{}"},
                    },
                    {"type": "turn.completed", "usage": usage},
                ]
            ),
            "claude": json.dumps(
                [
                    {
                        "type": "assistant",
                        "message": {"content": [{"type": "text", "text": answer}]},
                    },
                    {
                        "type": "result",
                        "subtype": "success",
                        "result": "",
                        "usage": usage,
                    },
                ]
            ),
            "agy": json.dumps(
                {
                    "status": "SUCCESS",
                    "num_turns": 1,
                    "response": answer + "\nDone",
                    "usage": usage,
                }
            ),
        }
        for provider, stdout in fixtures.items():
            with (
                self.subTest(provider=provider),
                patch.object(
                    subprocess,
                    "run",
                    return_value=subprocess.CompletedProcess([], 0, stdout),
                ),
            ):
                predictions, metrics = run.invoke([provider], "test")
                self.assertEqual(predictions, json.loads(answer))
                self.assertEqual(metrics["input_tokens"], 5)

    def test_antigravity_stop_replay_must_be_identical(self):
        answer = '{"1":["how",[],[]]}'
        for tail in (answer, '{"1":["why",[],[]]}', answer + "\n" + answer):
            data = {
                "status": "SUCCESS",
                "num_turns": 1,
                "response": answer + "\n" + tail,
                "usage": {"output_tokens": 5},
            }
            with (
                self.subTest(tail=tail),
                patch.object(
                    subprocess,
                    "run",
                    return_value=subprocess.CompletedProcess([], 0, json.dumps(data)),
                ),
            ):
                if tail == answer:
                    self.assertEqual(run.invoke(["agy"], "test")[0], json.loads(answer))
                else:
                    with self.assertRaisesRegex(ValueError, "ambiguous JSON"):
                        run.invoke(["agy"], "test")

    def test_rejects_partial_or_ambiguous_predictions(self):
        tasks = [{"prompt": "Explain this", "blind_id": "case-a"}]
        for response in ({}, {"1": ["how", ["how"], []]}, {"1": ["how"]}):
            with (
                patch.object(run, "invoke", return_value=(response, {})),
                self.assertRaises((ValueError, run.evaluation.EvaluationError)),
            ):
                run.classify(tasks, ["codex"])

    def test_task_requires_both_content_and_commit_format(self):
        message = "fix(cache): expire entries\n\nLimit stale permissions to 60 seconds."
        self.assertTrue(outcomes.passed("cache", message))
        self.assertFalse(outcomes.passed("cache", message.replace("60", "30")))
        self.assertFalse(
            outcomes.passed("cache", "Limit stale permissions to 60 seconds.")
        )
