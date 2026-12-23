"""Native preflight must not bypass task-level evidence or subscription pins."""

import contextlib
import io
import json
import runpy
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

cli = runpy.run_path(str(Path(__file__).parents[1] / "scripts" / "subscriptions.py"))
cap = cli["capability"]


class SubscriptionTests(unittest.TestCase):
    def setUp(self):
        self.registry, digest = cap.load_registry_context()
        self.state = cap.new_state("native-test", self.registry, digest)
        self.status = {name: "listed" for name in self.registry["models"]}

    def route(self, task, subscription=None):
        return cli["select"](self.registry, self.state, task, self.status, subscription)

    def test_exhausted_pool_and_missing_cli(self):
        self.state["pools"]["openai"]["general"] = "open"
        self.assertIsNone(self.route("implementation", "openai"))
        result = self.route("implementation")
        self.assertEqual(
            result["argv_prefix"], ["claude", "--model", "claude-opus-5-6"]
        )
        self.status["opus-5-6"] = "not-listed"
        self.assertEqual(self.route("implementation")["model_id"], "gemini-4-neon")

    def test_unavailable_subscription_returns_none(self):
        self.assertEqual(
            self.route("focused validation", "anthropic")["model_id"], "haiku-5-5"
        )
        self.status["haiku-5-5"] = "auth-or-cli-unavailable"
        self.assertIsNone(self.route("focused validation", "anthropic"))

    def test_inspect_ignores_stderr_warnings_and_handles_failures(self):
        def fake_run(args, **_kwargs):
            if args[:3] == ("codex", "login", "status"):
                return subprocess.CompletedProcess(
                    args, 0, stdout="", stderr="Logged in using ChatGPT\n"
                )
            if args[:3] == ("codex", "debug", "models"):
                return subprocess.CompletedProcess(
                    args,
                    0,
                    stdout=json.dumps({"models": [{"slug": "gpt-6.3-astra"}]}),
                    stderr="warning: cache stale\n",
                )
            if args[:3] == ("claude", "auth", "status"):
                return subprocess.CompletedProcess(
                    args,
                    0,
                    stdout=json.dumps(
                        {
                            "loggedIn": True,
                            "authMethod": "claude.ai",
                            "apiProvider": "firstParty",
                        }
                    ),
                    stderr="warning: telemetry disabled\n",
                )
            raise AssertionError(f"unexpected command: {args}")

        with patch("subprocess.run", side_effect=fake_run):
            self.assertEqual(cli["inspect"]("claude"), set())
            self.assertEqual(cli["inspect"]("codex"), {"gpt-6.3-astra"})

        for result in (
            subprocess.CompletedProcess(["claude"], 0, stdout="not-json", stderr=""),
            subprocess.CompletedProcess(
                ["claude"],
                1,
                stdout='{"loggedIn": true, "authMethod": "claude.ai", "apiProvider": "firstParty"}',
                stderr="",
            ),
        ):
            with patch("subprocess.run", return_value=result):
                self.assertIsNone(cli["inspect"]("claude"))

        with patch(
            "subprocess.run", side_effect=subprocess.TimeoutExpired(["claude"], 20)
        ):
            self.assertIsNone(cli["inspect"]("claude"))
            self.assertIsNone(cli["inspect"]("codex"))

    def test_stateful_cli_returns_claim_and_record_contract(self):
        with tempfile.TemporaryDirectory() as directory:
            state_path = Path(directory) / "state.json"
            cap.initialize(state_path, "task-001")
            argv = [
                "subscriptions.py",
                "--task",
                "implementation",
                "--subscription",
                "openai",
                "--state",
                str(state_path),
                "--task-id",
                "task-001",
            ]
            stdout = io.StringIO()
            with (
                patch.dict(
                    cli["main"].__globals__,
                    {"inventory": lambda _registry: self.status},
                ),
                patch.object(sys, "argv", argv),
                contextlib.redirect_stdout(stdout),
            ):
                rc = cli["main"]()
            self.assertEqual(rc, 0)
            result = json.loads(stdout.getvalue())
            self.assertEqual(result["status"], "claim_required")
            self.assertEqual(
                result["next_action"], "run_claim_argv_then_dispatch_only_on_success"
            )
            self.assertIn("argv_prefix", result)
            self.assertIn("claim_argv", result)
            self.assertIn("record_argv", result)
            self.assertIn("outcomes", result)
            self.assertNotIn("agent-type-unavailable", result["outcomes"])
            self.assertNotIn("agent-type-available", result["outcomes"])

            subprocess.run(
                result["claim_argv"], check=True, capture_output=True, text=True
            )
            blocked_stdout = io.StringIO()
            with (
                patch.dict(
                    cli["main"].__globals__,
                    {"inventory": lambda _registry: self.status},
                ),
                patch.object(sys, "argv", argv),
                contextlib.redirect_stdout(blocked_stdout),
            ):
                blocked_rc = cli["main"]()
            self.assertEqual(blocked_rc, 1)
            blocked = json.loads(blocked_stdout.getvalue())
            self.assertEqual(blocked["status"], "blocked")
            self.assertEqual(blocked["next_action"], "do_not_dispatch")

    def test_ssh_preserves_prompt_literals(self):
        with (
            patch("sys.platform", "linux"),
            patch.dict("os.environ", {"SSH_CLIENT": "remote"}),
        ):
            argv = self.route("repository discovery")["argv_prefix"]
        self.assertIn("--expand-environment=no", argv)
        self.assertEqual(argv[-3:], ["agy", "--model", "gemini-4-neon-high"])

    def test_notify_only_changes(self):
        with (
            tempfile.TemporaryDirectory() as directory,
            patch("subprocess.run") as send,
        ):
            state = Path(directory) / "status.json"
            for status in [
                "gateway-only",
                "not-listed",
                "not-listed",
                "listed",
                "listed",
            ]:
                cli["notify"]({"route": status}, state)
            self.assertEqual(send.call_count, 2)
            self.assertEqual(state.read_text(), "{}")
