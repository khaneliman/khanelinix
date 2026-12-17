import json
import os
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import orchestrator as bench


class OrchestratorTests(unittest.TestCase):
    def test_isolated_session_overrides(self):
        usage = {
            "input_tokens": 12,
            "output_tokens": 5,
            "cache_read_tokens": 4,
            "thinking_tokens": 2,
            "total_tokens": 17,
        }
        result = {
            "status": "SUCCESS",
            "usage": usage,
            "response": '{"jobs":["a","c","f"],"peak":3}',
        }
        init = json.dumps({"init": {"model": bench.MODEL}})
        stream = init + "\n" + json.dumps({"result": result})
        with (
            tempfile.TemporaryDirectory() as cache,
            patch.dict(os.environ, XDG_CACHE_HOME=cache),
            patch.object(bench.subprocess, "run") as run,
        ):
            run.return_value.stdout = stream
            for arm in bench.ARMS:
                self.assertTrue(bench.trial(arm, bench.CASES[0])["correct"])
                args = run.call_args.args[0]
                options = run.call_args.kwargs
                self.assertEqual(set(options["env"]), {"HOME", "PATH", "TMPDIR"})
                self.assertEqual(Path(options["env"]["HOME"]).parent, Path(cache))
                self.assertFalse(options["cwd"].exists())
                if arm:
                    settings = json.loads(args[args.index("--settings") + 1])
                    self.assertEqual(
                        settings["orchestrator"],
                        {"planner": arm[0], "executor": arm[1]},
                    )
                else:
                    self.assertNotIn("--settings", args)
        self.assertFalse(bench.score(stream, bench.CASES[1], 1)["correct"])
        with self.assertRaises(ValueError):
            bench.score(stream.replace(bench.MODEL, "other"), bench.CASES[0], 1)
