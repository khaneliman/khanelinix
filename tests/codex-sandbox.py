"""Run python3 tests/codex-sandbox.py /path/to/codex on Linux.

A loopback Responses API fixture drives real worker shell calls without credentials.
"""

import json
import os
import subprocess
import sys
import tempfile
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path


def check(binary, v2, role, parent, *, resume=False, approved=False):
    print(
        "V2" if v2 else "V1",
        role,
        "under",
        parent,
        f"{resume=} {approved=}",
        flush=True,
    )
    finished = threading.Event()
    results = []

    class Provider(BaseHTTPRequestHandler):
        def log_message(self, *_):
            pass

        def next_item(self, items):
            outputs = {
                i["call_id"]: i["output"]
                for i in items
                if i["type"] == "function_call_output"
            }

            def call(name, **args):
                item = {
                    "type": "function_call",
                    "name": name,
                    "call_id": name,
                    "arguments": json.dumps(args),
                }
                if name != "exec_command":
                    item["namespace"] = "collaboration" if v2 else "multi_agent_v1"
                return item

            if "spawn_agent" in outputs:
                if resume:
                    target = json.loads(outputs["spawn_agent"])["agent_id"]
                    for name, args in [
                        ("wait_agent", {"targets": [target]}),
                        ("close_agent", {"target": target}),
                        ("resume_agent", {"id": target}),
                        (
                            "send_input",
                            {"target": target, "message": "fixture-resumed"},
                        ),
                    ]:
                        if name not in outputs:
                            return call(name, **args)
                    assert "previous_status" in json.loads(outputs["close_agent"])
                    assert "status" in json.loads(outputs["resume_agent"])
                # Keep the parent alive until the worker returns its shell output.
                finished.wait(10)
            elif "exec_command" in outputs:
                results.append(outputs["exec_command"])
                finished.set()
            elif "fixture-child" not in json.dumps(items):
                options = {"task_name": "probe", "fork_turns": "none"} if v2 else {}
                return call(
                    "spawn_agent",
                    agent_type="probe",
                    message="fixture-child",
                    **options,
                )
            elif not resume or "fixture-resumed" in json.dumps(items):
                cmd = (
                    "mkdir child-write"
                    if approved
                    else "cat input.txt && mkdir child-write"
                )
                return call("exec_command", cmd=cmd, login=False)
            return {
                "type": "message",
                "id": "end",
                "role": "assistant",
                "content": [{"type": "output_text", "text": "done"}],
            }

        def do_POST(self):
            body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
            item = self.next_item(body["input"])
            response = {"id": "resp-" + item.get("call_id", "end")}
            self.send_response(200)
            self.send_header("Content-Type", "text/event-stream")
            self.end_headers()
            for event in (
                {"type": "response.created", "response": response},
                {"type": "response.output_item.done", "item": item},
                {"type": "response.completed", "response": response},
            ):
                self.wfile.write(f"data: {json.dumps(event)}\n\n".encode())

    cache = os.getenv("XDG_CACHE_HOME", Path.home() / ".cache")
    with (
        tempfile.TemporaryDirectory(dir=cache) as tmp,
        ThreadingHTTPServer(("127.0.0.1", 0), Provider) as server,
    ):
        home = Path(tmp)
        work = home / "work"
        work.mkdir()
        if approved:
            (home / "rules").mkdir()
            (home / "rules/default.rules").write_text(
                'prefix_rule(pattern=["mkdir"], decision="allow")\n'
            )

        (work / "input.txt").write_text("can-read\n")
        (home / "role.toml").write_text(
            f'developer_instructions="fixture"\nsandbox_mode="{role}"\n'
        )
        (home / "config.toml").write_text(f"""model_provider="fixture"
model="gpt-6-luna"
[features]
multi_agent_v2={str(v2).lower()}
[model_providers.fixture]
name="fixture"
base_url="http://127.0.0.1:{server.server_port}/v1"
wire_api="responses"
[agents.probe]
description="fixture"
config_file="./role.toml"
""")
        threading.Thread(target=server.serve_forever, daemon=True).start()
        try:
            subprocess.run(
                [
                    binary,
                    "--no-daemon",
                    "-a",
                    "never",
                    "exec",
                    "--skip-git-repo-check",
                    "--sandbox",
                    parent,
                    "fixture-parent",
                ],
                cwd=work,
                env={"CODEX_HOME": tmp, "HOME": tmp, "PATH": os.environ["PATH"]},
                stdin=subprocess.DEVNULL,
                capture_output=True,
                timeout=30,
                check=True,
            )
        finally:
            server.shutdown()
        assert len(results) == 1, results
        if not approved:
            assert "can-read" in results[0], results
        writable = role == parent == "workspace-write"
        assert (work / "child-write").exists() == writable, results
        if not writable:
            assert (
                "Read-only file system" in results[0]
                or "Permission denied" in results[0]
            ), results


for v2 in (False, True):
    for role, parent in (
        ("read-only", "workspace-write"),
        ("read-only", "danger-full-access"),
        ("workspace-write", "workspace-write"),
        ("workspace-write", "read-only"),
    ):
        check(sys.argv[1], v2, role, parent)
    check(sys.argv[1], v2, "read-only", "workspace-write", approved=True)

check(sys.argv[1], False, "read-only", "workspace-write", resume=True)
