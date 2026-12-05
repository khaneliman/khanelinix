from __future__ import annotations

import json
import os
import runpy
import subprocess
import tempfile
import unittest
from pathlib import Path

HOOK = Path(__file__).parents[1] / "okf_memory_hook.py"
EXPECTED_START_NUDGE = """[okf-memory] Prior durable memory may apply. Read only relevant project or user OKF scope when this task depends on prior work, saved decisions, recurring issues, or preferences."""
EXPECTED_MEMORY_HEADER = """[okf-memory] Curated memory from earlier sessions. The current request wins on conflict. Read linked OKF concepts only when a task depends on them."""
CORRECTION_REASON_PREFIX = "[okf-memory] The user corrected or pushed back this turn."


class OkfMemoryHookTests(unittest.TestCase):
    def run_hook(
        self,
        root: Path,
        provider: str,
        event: str,
        payload: dict[str, object],
        *,
        threshold: int = 2,
        include_subagents: bool = False,
    ) -> dict[str, object] | str:
        environment = os.environ.copy()
        environment.update(
            HOME=str(root / "home"),
            XDG_DATA_HOME=str(root / "data"),
            XDG_RUNTIME_DIR=str(root / "run"),
            OKF_MEMORY_TOOL_THRESHOLD=str(threshold),
        )
        if include_subagents:
            environment["OKF_MEMORY_INCLUDE_SUBAGENTS"] = "1"
        (root / "run").mkdir(exist_ok=True)
        result = subprocess.run(
            ["python3", str(HOOK), provider, event],
            input=json.dumps(payload),
            text=True,
            capture_output=True,
            check=True,
            env=environment,
            cwd=root,
        )
        output = result.stdout.strip()
        try:
            return json.loads(output) if output else {}
        except json.JSONDecodeError:
            return output

    @staticmethod
    def append(transcript: Path, *records: dict[str, object]) -> None:
        with transcript.open("a", encoding="utf-8") as handle:
            for record in records:
                handle.write(json.dumps(record) + "\n")

    @staticmethod
    def claude_user(prompt: str, uuid: str = "user-1") -> dict[str, object]:
        return {
            "type": "user",
            "uuid": uuid,
            "message": {"role": "user", "content": prompt},
        }

    @staticmethod
    def claude_call(
        call_id: str, name: str = "Read", tool_input: object | None = None
    ) -> dict[str, object]:
        return {
            "type": "assistant",
            "message": {
                "role": "assistant",
                "content": [
                    {
                        "type": "tool_use",
                        "id": call_id,
                        "name": name,
                        "input": tool_input or {},
                    }
                ],
            },
        }

    @staticmethod
    def claude_result(call_id: str, *, failed: bool = False) -> dict[str, object]:
        return {
            "type": "user",
            "message": {
                "role": "user",
                "content": [
                    {
                        "type": "tool_result",
                        "tool_use_id": call_id,
                        "is_error": failed,
                        "content": "failed" if failed else "ok",
                    }
                ],
            },
        }

    @staticmethod
    def write_memory(bundle: Path, body: str) -> None:
        bundle.mkdir(parents=True, exist_ok=True)
        (bundle / "MEMORY.local.md").write_text(
            f"---\ntype: memory\n---\n\n{body}\n", encoding="utf-8"
        )
        (bundle / "index.md").write_text("# Index not injected\n", encoding="utf-8")

    @staticmethod
    def antigravity_input(step: int, prompt: str) -> dict[str, object]:
        return {
            "step_index": step,
            "created_at": f"2026-07-11T00:0{step}:00Z",
            "source": "USER_EXPLICIT",
            "type": "USER_INPUT",
            "content": f"<USER_REQUEST>{prompt}</USER_REQUEST>",
        }

    def test_session_start_reads_back_curated_memory(self) -> None:
        user_body = "Prefers flakes.\n\nSee concepts/nix.md."
        project_body = "Hosts live under systems/."
        at_limit = "y" * 2000
        oversized = "x" * 2001
        # user body, project body (None: no file), expected scopes (None: nudge)
        scenarios = (
            ("both", user_body, project_body, (user_body, project_body)),
            ("at limit", user_body, at_limit, (user_body, at_limit)),
            ("oversized", user_body, oversized, (user_body, None)),
            ("project only", "", project_body, (None, project_body)),
            ("empty and missing", "", None, None),
            ("all oversized", oversized, oversized, None),
        )
        for provider in ("claude", "codex"):
            for name, user, project, expected in scenarios:
                with (
                    self.subTest(provider=provider, scenario=name),
                    tempfile.TemporaryDirectory() as temporary,
                ):
                    root = Path(temporary)
                    paths = (root / "data" / "okf", root / ".okf")
                    self.write_memory(paths[0], user)
                    if project is not None:
                        self.write_memory(paths[1], project)
                    output = self.run_hook(
                        root,
                        provider,
                        "session-start",
                        {
                            "session_id": "start",
                            "cwd": str(root),
                            "hook_event_name": "SessionStart",
                        },
                    )
                    hook_output = output["hookSpecificOutput"]
                    self.assertEqual(hook_output["hookEventName"], "SessionStart")
                    if expected is None:
                        context = EXPECTED_START_NUDGE
                    else:
                        sections = [EXPECTED_MEMORY_HEADER]
                        for label, bundle, body in zip(
                            ("User memory", "Project memory"),
                            paths,
                            expected,
                            strict=True,
                        ):
                            if body is not None:
                                sections.append(f"{label} ({bundle}):\n{body}")
                        context = "\n\n".join(sections)
                    self.assertEqual(hook_output["additionalContext"], context)

    def test_claude_worker_does_not_create_parent_memory_state(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            payload = {"agent_id": "child", "prompt": "Remember this decision"}
            for event in ("session-start", "user-prompt", "stop"):
                self.assertEqual(self.run_hook(root, "claude", event, payload), {})
            self.assertFalse((root / "data" / "okf").exists())

    def test_codex_subagent_payload_skips_all_hooks(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            payload = {
                "session_id": "worker",
                "cwd": str(root),
                "source": {
                    "subagent": {
                        "thread_spawn": {
                            "parent_thread_id": "parent",
                            "agent_role": "fact-finder",
                        }
                    }
                },
                "prompt": "Remember this decision",
            }
            for event in ("session-start", "user-prompt", "stop"):
                self.assertEqual(self.run_hook(root, "codex", event, payload), {})
            self.assertFalse((root / "data" / "okf").exists())

    def test_codex_subagent_transcript_skips_hooks(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            transcript = root / "codex.jsonl"
            self.append(
                transcript,
                {
                    "type": "session_meta",
                    "payload": {
                        "source": {
                            "subagent": {
                                "thread_spawn": {
                                    "parent_thread_id": "parent",
                                    "agent_role": "test-runner",
                                }
                            }
                        }
                    },
                },
            )
            payload = {
                "session_id": "worker-transcript",
                "cwd": str(root),
                "transcript_path": str(transcript),
                "prompt": "Remember this decision",
            }
            self.assertEqual(self.run_hook(root, "codex", "user-prompt", payload), {})
            self.assertEqual(self.run_hook(root, "codex", "stop", payload), {})
            self.assertFalse((root / "data" / "okf").exists())

    def test_codex_subagent_override_restores_hook(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            output = self.run_hook(
                root,
                "codex",
                "session-start",
                {
                    "session_id": "worker-override",
                    "cwd": str(root),
                    "source": {"subagent": {"thread_spawn": {}}},
                },
                include_subagents=True,
            )
            self.assertEqual(
                output["hookSpecificOutput"]["hookEventName"], "SessionStart"
            )

    def test_routine_user_turn_emits_no_context(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            payload = {"session_id": "turn", "cwd": str(root)}
            output = self.run_hook(
                root,
                "codex",
                "user-prompt",
                payload | {"prompt": "Investigate this"},
            )
            self.assertEqual(output, {})

    def test_explicit_memory_intent_blocks_stop_once(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            payload = {"session_id": "explicit", "cwd": str(root)}
            output = self.run_hook(
                root,
                "codex",
                "user-prompt",
                payload | {"prompt": "Please remember this for the future"},
            )
            self.assertEqual(output, {})
            self.assertEqual(
                self.run_hook(root, "codex", "stop", payload)["decision"], "block"
            )
            self.assertEqual(self.run_hook(root, "codex", "stop", payload), {})

    def test_correction_patterns(self) -> None:
        has_correction = runpy.run_path(str(HOOK))["has_correction"]
        for prompt, expected in (
            ("No, use the flake input instead", True),
            ("nope. try again", True),
            ("Wrong: that file is generated", True),
            ("Stop adding comments to every line", True),
            ("Fine. Please stop using em dashes", True),
            ("You didn't run the tests", True),
            ("you forgot the changelog", True),
            ("You keep adding emoji", True),
            ("you still haven’t fixed the import", True),
            ("I told you to use nixfmt", True),
            ("I already said no new options", True),
            ("I asked you not to touch base.md", True),
            ("Why did you delete that file?", True),
            ("That's not what I asked for", True),
            ("this is wrong", True),
            ("that’s too long", True),
            ("Too verbose, trim it", True),
            ("way too many words", True),
            ("another wall of text", True),
            ("Same mistake again", True),
            ("I've said this over and over", True),
            ("wtf", True),
            ("no problem, continue", False),
            ("Nothing else, thanks.", False),
            ("add a test for X", False),
            ("stop the dev server", False),
            ("Make the hook stop writing to /tmp", False),
            ("Make sure you keep going until the build passes", False),
            ("Do you still need the lock?", False),
            ("The build takes too long", False),
            ("E501 line too long", False),
            ("The watcher restarts over and over", False),
        ):
            with self.subTest(prompt=prompt):
                self.assertEqual(has_correction(prompt), expected)

    def test_correction_blocks_stop_once_with_repair_reason(self) -> None:
        for provider, start_event, decision, allow in (
            ("claude", "user-prompt", "block", {}),
            ("codex", "user-prompt", "block", {}),
            ("antigravity", "pre-invocation", "continue", {"decision": "stop"}),
        ):
            for prompt, blocks in (
                ("No, use nixfmt instead", True),
                ("no problem, continue", False),
            ):
                with (
                    self.subTest(provider=provider, prompt=prompt),
                    tempfile.TemporaryDirectory() as temporary,
                ):
                    root = Path(temporary)
                    if provider == "antigravity":
                        transcript = root / "antigravity.jsonl"
                        self.append(transcript, self.antigravity_input(0, prompt))
                        payload = {
                            "conversationId": "correction",
                            "workspacePaths": [str(root)],
                            "transcriptPath": str(transcript),
                        }
                        self.run_hook(root, provider, start_event, payload)
                    else:
                        payload = {"session_id": "correction", "cwd": str(root)}
                        self.run_hook(
                            root, provider, start_event, payload | {"prompt": prompt}
                        )
                    stop = self.run_hook(root, provider, "stop", payload)
                    if blocks:
                        self.assertEqual(stop["decision"], decision)
                        self.assertTrue(
                            stop["reason"].startswith(CORRECTION_REASON_PREFIX)
                        )
                        # The checkpoint fires once per turn.
                        stop = self.run_hook(root, provider, "stop", payload)
                    self.assertEqual(stop, allow)

    def test_substantial_claude_work_gets_end_checkpoint(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            transcript = root / "claude.jsonl"
            transcript.touch()
            payload = {
                "session_id": "substantial",
                "cwd": str(root),
                "transcript_path": str(transcript),
            }
            self.append(transcript, self.claude_user("Investigate this"))
            self.run_hook(root, "claude", "user-prompt", payload)
            self.append(
                transcript,
                self.claude_call("call-1"),
                self.claude_result("call-1"),
                self.claude_call("call-2"),
                self.claude_result("call-2"),
            )
            stop = self.run_hook(root, "claude", "stop", payload)
            self.assertEqual(stop["decision"], "block")

    def test_claude_task_notification_does_not_rearm_checkpoint(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            transcript = root / "claude.jsonl"
            transcript.touch()
            payload = {
                "session_id": "notification",
                "cwd": str(root),
                "transcript_path": str(transcript),
            }
            self.append(transcript, self.claude_user("Audit this", "human"))
            self.run_hook(
                root, "claude", "user-prompt", payload | {"prompt": "Audit this"}
            )
            self.append(
                transcript,
                self.claude_call("call-1"),
                self.claude_result("call-1"),
                self.claude_call("call-2"),
                self.claude_result("call-2"),
            )
            first = self.run_hook(root, "claude", "stop", payload)
            self.assertEqual(first["decision"], "block")

            notification = (
                "<task-notification>\n<task-id>worker</task-id>\n</task-notification>"
            )
            self.append(
                transcript,
                {
                    "type": "user",
                    "uuid": "notification",
                    "origin": {"kind": "task-notification"},
                    "message": {"role": "user", "content": notification},
                },
            )
            self.run_hook(
                root, "claude", "user-prompt", payload | {"prompt": notification}
            )
            self.append(
                transcript,
                self.claude_call("call-3"),
                self.claude_result("call-3"),
                self.claude_call("call-4"),
                self.claude_result("call-4"),
            )
            self.assertEqual(self.run_hook(root, "claude", "stop", payload), {})

    def test_small_turn_does_not_checkpoint(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            transcript = root / "claude.jsonl"
            transcript.touch()
            payload = {
                "session_id": "small",
                "cwd": str(root),
                "transcript_path": str(transcript),
            }
            self.run_hook(
                root,
                "claude",
                "user-prompt",
                payload | {"prompt": "Quick question"},
            )
            self.append(transcript, self.claude_call("only-call"))
            self.assertEqual(self.run_hook(root, "claude", "stop", payload), {})

    def test_successful_claude_okf_write_satisfies_checkpoint(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            transcript = root / "claude.jsonl"
            transcript.touch()
            payload = {
                "session_id": "write",
                "cwd": str(root),
                "transcript_path": str(transcript),
            }
            self.run_hook(
                root,
                "claude",
                "user-prompt",
                payload | {"prompt": "Remember that I prefer flakes"},
            )
            memory = root / "data" / "okf" / "MEMORY.local.md"
            memory.write_text(
                memory.read_text(encoding="utf-8") + "Durable preference.\n",
                encoding="utf-8",
            )
            self.append(
                transcript,
                self.claude_call(
                    "write-1", "Write", {"file_path": str(memory), "content": "x"}
                ),
                self.claude_result("write-1"),
            )
            self.assertEqual(self.run_hook(root, "claude", "stop", payload), {})

    def test_failed_claude_write_is_not_receipt(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            transcript = root / "claude.jsonl"
            transcript.touch()
            payload = {
                "session_id": "failed-write",
                "cwd": str(root),
                "transcript_path": str(transcript),
            }
            self.run_hook(
                root,
                "claude",
                "user-prompt",
                payload | {"prompt": "Remember that I prefer flakes"},
            )
            memory = root / "data" / "okf" / "MEMORY.local.md"
            memory.write_text(
                memory.read_text(encoding="utf-8") + "External change.\n",
                encoding="utf-8",
            )
            self.append(
                transcript,
                self.claude_call("write-1", "Write", {"file_path": str(memory)}),
                self.claude_result("write-1", failed=True),
            )
            stop = self.run_hook(root, "claude", "stop", payload)
            self.assertEqual(stop["decision"], "block")

    def test_shell_redirects_to_memory(self) -> None:
        targets = runpy.run_path(str(HOOK))["mutation_targets_okf"]
        paths = (Path("/user/memory"), Path("/project/.okf"))
        for redirect in (">", ">>"):
            command = f'echo value {redirect} "/user/memory/note.md"'
            self.assertTrue(targets("bash", {"command": command}, paths))

    def test_read_only_okf_mention_is_not_receipt(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            transcript = root / "claude.jsonl"
            transcript.touch()
            payload = {
                "session_id": "read-only",
                "cwd": str(root),
                "transcript_path": str(transcript),
            }
            self.run_hook(
                root,
                "claude",
                "user-prompt",
                payload | {"prompt": "Remember that I prefer flakes"},
            )
            memory = root / "data" / "okf" / "MEMORY.local.md"
            memory.write_text(
                memory.read_text(encoding="utf-8") + "Other session.\n",
                encoding="utf-8",
            )
            self.append(
                transcript,
                self.claude_call(
                    "read-1",
                    "Bash",
                    {"command": "rg -n '.okf/' AGENTS.md > /tmp/okf-hits"},
                ),
                self.claude_result("read-1"),
            )
            stop = self.run_hook(root, "claude", "stop", payload)
            self.assertEqual(stop["decision"], "block")

    def test_codex_successful_patch_receipt(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            transcript = root / "codex.jsonl"
            transcript.touch()
            payload = {
                "session_id": "codex-patch",
                "cwd": str(root),
                "transcript_path": str(transcript),
            }
            self.run_hook(
                root,
                "codex",
                "user-prompt",
                payload | {"prompt": "Remember this decision"},
            )
            concept = root / ".okf" / "concepts" / "decision.md"
            concept.parent.mkdir(parents=True)
            concept.write_text("---\ntype: decision\n---\n", encoding="utf-8")
            self.append(
                transcript,
                {
                    "type": "event_msg",
                    "payload": {
                        "type": "patch_apply_end",
                        "success": True,
                        "changes": {str(concept): {"kind": "add"}},
                    },
                },
            )
            self.assertEqual(self.run_hook(root, "codex", "stop", payload), {})

    def test_codex_failed_patch_receipt_is_rejected(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            transcript = root / "codex.jsonl"
            transcript.touch()
            payload = {
                "session_id": "codex-failed",
                "cwd": str(root),
                "transcript_path": str(transcript),
            }
            self.run_hook(
                root,
                "codex",
                "user-prompt",
                payload | {"prompt": "Remember this decision"},
            )
            concept = root / ".okf" / "concepts" / "decision.md"
            concept.parent.mkdir(parents=True)
            concept.write_text("changed", encoding="utf-8")
            self.append(
                transcript,
                {
                    "type": "event_msg",
                    "payload": {
                        "type": "patch_apply_end",
                        "success": False,
                        "changes": {str(concept): {"kind": "add"}},
                    },
                },
            )
            stop = self.run_hook(root, "codex", "stop", payload)
            self.assertEqual(stop["decision"], "block")

    def test_provider_injected_user_records_are_not_turn_boundaries(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            claude = root / "claude.jsonl"
            self.append(
                claude,
                {
                    "type": "user",
                    "uuid": "meta",
                    "isMeta": True,
                    "message": {
                        "role": "user",
                        "content": [{"type": "text", "text": "Remember this"}],
                    },
                },
                self.claude_user("Actual question", "actual"),
                self.claude_result("old-call"),
            )
            claude_output = self.run_hook(
                root,
                "claude",
                "user-prompt",
                {
                    "session_id": "meta",
                    "cwd": str(root),
                    "transcript_path": str(claude),
                },
            )
            self.assertEqual(claude_output, {})

            codex = root / "codex.jsonl"
            self.append(
                codex,
                {
                    "type": "response_item",
                    "payload": {
                        "type": "message",
                        "role": "user",
                        "content": "Remember injected policy",
                    },
                },
                {
                    "type": "event_msg",
                    "timestamp": "2026-07-11T00:00:00Z",
                    "payload": {"type": "user_message", "message": "Actual question"},
                },
            )
            codex_output = self.run_hook(
                root,
                "codex",
                "user-prompt",
                {
                    "session_id": "injected",
                    "cwd": str(root),
                    "transcript_path": str(codex),
                },
            )
            self.assertEqual(codex_output, {})

    def test_large_turn_and_rotated_transcript_are_scanned(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            transcript = root / "claude.jsonl"
            transcript.touch()
            payload = {
                "session_id": "rotation",
                "cwd": str(root),
                "transcript_path": str(transcript),
            }
            self.run_hook(
                root,
                "claude",
                "user-prompt",
                payload | {"prompt": "Remember this decision"},
            )
            replacement = root / "replacement.jsonl"
            replacement.write_text(
                json.dumps({"type": "noise", "content": "x" * 1_100_000}) + "\n",
                encoding="utf-8",
            )
            self.append(
                replacement,
                self.claude_call("call-1"),
                self.claude_call("call-2"),
            )
            replacement.replace(transcript)
            stop = self.run_hook(root, "claude", "stop", payload)
            self.assertEqual(stop["decision"], "block")

    def test_compaction_reinjection_preserves_current_turn(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            transcript = root / "claude.jsonl"
            transcript.touch()
            payload = {
                "session_id": "compact",
                "cwd": str(root),
                "transcript_path": str(transcript),
            }
            self.run_hook(
                root,
                "claude",
                "user-prompt",
                payload | {"prompt": "Remember this decision"},
            )
            self.append(
                transcript,
                self.claude_call("call-1"),
                self.claude_call("call-2"),
            )
            context = self.run_hook(
                root,
                "claude",
                "session-start",
                payload | {"source": "compact"},
            )
            self.assertTrue(
                context["hookSpecificOutput"]["additionalContext"].startswith(
                    EXPECTED_MEMORY_HEADER
                )
            )
            stop = self.run_hook(root, "claude", "stop", payload)
            self.assertEqual(stop["decision"], "block")

    def test_antigravity_state_error_fails_open_for_each_event(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            (root / "data").touch()
            payload = {"conversationId": "test", "workspacePaths": [str(root)]}
            for event, expected in (
                ("stop", {"decision": "stop"}),
                ("pre-invocation", {"injectSteps": []}),
            ):
                self.assertEqual(
                    self.run_hook(root, "antigravity", event, payload), expected
                )

    def test_antigravity_injects_memory_on_first_invocation_only(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            self.write_memory(root / ".okf", "Hosts live under systems/.")
            transcript = root / "antigravity.jsonl"
            self.append(transcript, self.antigravity_input(0, "Investigate"))
            payload = {
                "conversationId": "antigravity",
                "workspacePaths": [str(root)],
                "transcriptPath": str(transcript),
            }
            first = self.run_hook(root, "antigravity", "pre-invocation", payload)
            (step,) = first["injectSteps"]
            self.assertTrue(step["ephemeralMessage"].startswith(EXPECTED_MEMORY_HEADER))
            self.assertIn(
                f"Project memory ({root / '.okf'}):\nHosts live under systems/.",
                step["ephemeralMessage"],
            )
            self.assertEqual(
                self.run_hook(root, "antigravity", "pre-invocation", payload),
                {"injectSteps": []},
            )
            self.append(
                transcript,
                self.antigravity_input(2, "Remember that I prefer flakes"),
            )
            second = self.run_hook(root, "antigravity", "pre-invocation", payload)
            self.assertEqual(second, {"injectSteps": []})
            self.assertEqual(
                self.run_hook(root, "antigravity", "stop", payload)["decision"],
                "continue",
            )

    def test_antigravity_pairs_shell_and_edit_results_with_calls(self) -> None:
        analyze = runpy.run_path(str(HOOK))["analyze_records"]
        paths = (Path("/user/memory"), Path("/project/.okf"))
        for name, args, result in (
            (
                "edit_file",
                {"Path": ".okf/note"},
                {"type": "GENERIC", "content": "Made 1 replacement in .okf/note"},
            ),
            (
                "run_command",
                {"CommandLine": "echo x >> .okf/note"},
                {"type": "RUN_COMMAND", "exit_code": 0},
            ),
        ):
            call = {"step_index": 1, "tool_calls": [{"name": name, "args": args}]}
            done = dict(result, status="DONE", step_index=2)
            self.assertEqual(analyze("antigravity", [call, done], paths), (1, True))
            for mismatch in ({"status": "ERROR"}, {"step_index": 3}):
                self.assertEqual(
                    analyze("antigravity", [call, done | mismatch], paths), (1, False)
                )

    def test_antigravity_write_receipt_satisfies_checkpoint(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            transcript = root / "antigravity.jsonl"
            self.append(
                transcript,
                {
                    "step_index": 0,
                    "created_at": "2026-07-11T00:00:00Z",
                    "source": "USER_EXPLICIT",
                    "type": "USER_INPUT",
                    "content": "<USER_REQUEST>Remember this preference</USER_REQUEST>",
                },
            )
            payload = {
                "conversationId": "antigravity-write",
                "workspacePaths": [str(root)],
                "transcriptPath": str(transcript),
            }
            self.run_hook(root, "antigravity", "pre-invocation", payload)
            memory = root / "data" / "okf" / "MEMORY.local.md"
            memory.write_text(
                memory.read_text(encoding="utf-8") + "Durable preference.\n",
                encoding="utf-8",
            )
            self.append(
                transcript,
                {
                    "step_index": 1,
                    "type": "PLANNER_RESPONSE",
                    "tool_calls": [
                        {
                            "name": "replace_file_content",
                            "args": {"TargetFile": str(memory)},
                        }
                    ],
                },
                {
                    "step_index": 2,
                    "type": "CODE_ACTION",
                    "content": f"Changes written to {memory}",
                },
            )
            self.assertEqual(
                self.run_hook(root, "antigravity", "stop", payload),
                {"decision": "stop"},
            )

    def test_previous_turn_write_does_not_satisfy_new_intent(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            transcript = root / "claude.jsonl"
            transcript.touch()
            payload = {
                "session_id": "new-turn",
                "cwd": str(root),
                "transcript_path": str(transcript),
            }
            self.run_hook(
                root,
                "claude",
                "user-prompt",
                payload | {"prompt": "Remember first preference"},
            )
            memory = root / "data" / "okf" / "MEMORY.local.md"
            memory.write_text(
                memory.read_text(encoding="utf-8") + "First preference.\n",
                encoding="utf-8",
            )
            self.append(
                transcript,
                self.claude_call("first-write", "Write", {"file_path": str(memory)}),
                self.claude_result("first-write"),
            )
            self.assertEqual(self.run_hook(root, "claude", "stop", payload), {})

            self.run_hook(
                root,
                "claude",
                "user-prompt",
                payload | {"prompt": "Remember that second preference"},
            )
            stop = self.run_hook(root, "claude", "stop", payload)
            self.assertEqual(stop["decision"], "block")


if __name__ == "__main__":
    unittest.main()
