#!/usr/bin/env python3
"""Inspect local subscriptions or resolve a native CLI without launching a worker."""

import argparse
import concurrent.futures
import json
import os
import runpy
import subprocess
import sys
import tempfile
from pathlib import Path

router = runpy.run_path(str(Path(__file__).with_name("route-model.py")))
capability = router["capability"]


def command(*args, include_stderr=False):
    try:
        proc = subprocess.run(
            args,
            check=False,
            capture_output=True,
            text=True,
            timeout=20,
            stdin=subprocess.DEVNULL,
        )
    except (OSError, subprocess.TimeoutExpired):
        return ""
    if proc.returncode != 0:
        return ""
    return proc.stdout + proc.stderr if include_stderr else proc.stdout


def agy():
    if sys.platform == "linux" and (
        os.getenv("SSH_CLIENT") or os.getenv("SSH_CONNECTION")
    ):
        return [
            "systemd-run",
            "--user",
            "--quiet",
            "--wait",
            "--pipe",
            "--same-dir",
            "--expand-environment=no",
            "agy",
        ]
    return ["agy"]


def inspect(provider):
    if provider == "codex":
        if "Logged in using ChatGPT" not in command(
            "codex", "login", "status", include_stderr=True
        ):
            return None
        try:
            return {
                m["slug"]
                for m in json.loads(command("codex", "debug", "models"))["models"]
            }
        except (ValueError, TypeError, KeyError):
            return None
    if provider == "claude":
        try:
            data = json.loads(command("claude", "auth", "status", "--json"))
        except ValueError:
            return None
        if (
            isinstance(data, dict)
            and data.get("loggedIn")
            and data.get("authMethod") == "claude.ai"
            and data.get("apiProvider") == "firstParty"
        ):
            return set()  # No Claude model catalog; verify at inference.
        return None
    return {
        line.split()[0]
        for line in command(*agy(), "models").splitlines()
        if line.startswith(("gemini-", "claude-"))
    } or None


def inventory(registry):
    providers = ("codex", "claude", "antigravity")
    with concurrent.futures.ThreadPoolExecutor(3) as pool:
        catalogs = dict(zip(providers, pool.map(inspect, providers), strict=True))
    status = {}
    for name, model in registry["models"].items():
        provider = model["upstream_provider"]
        catalog = catalogs[provider]
        if model["upstream_model"].endswith("-tiered"):
            status[name] = "gateway-only"
        elif catalog is None:
            status[name] = "auth-or-cli-unavailable"
        elif provider == "claude":
            status[name] = "authenticated"
        elif model["upstream_model"] in catalog:
            status[name] = "listed"
        else:
            status[name] = "not-listed"
    return status


def select(registry, state, task, status, subscription=None):
    plan = capability.plan_from_state(state, registry, task, named_agent=False)
    for candidate in plan["candidates"]:
        name = candidate["model"]
        model = registry["models"][name]
        if subscription and model["subscription"] != subscription:
            continue
        if status[name] not in ("authenticated", "listed"):
            continue
        provider = model["upstream_provider"]
        argv = {
            "codex": ["codex", "-c", 'model_provider="openai"'],
            "claude": ["claude"],
            "antigravity": agy(),
        }[provider]
        return {
            "model_id": name,
            "subscription": model["subscription"],
            "preflight": status[name],
            "argv_prefix": [*argv, "--model", model["upstream_model"]],
            "write_policy": plan["writePolicy"],
            "semantic_role": plan["semanticRole"],
        }
    return None


def notify(status, path):
    # Never persist command output, credentials or account identifiers.
    issues = {
        k: v
        for k, v in status.items()
        if v not in ("listed", "authenticated", "gateway-only")
    }
    previous = json.loads(path.read_text()) if path.exists() else {}
    if issues == previous:
        return
    message = ", ".join(sorted(issues)) if issues else "Native catalogs recovered"
    subprocess.run(
        ["notify-send", "AI subscription preflight", message], check=True, timeout=10
    )
    path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(mode="w", dir=path.parent, delete=False) as f:
        json.dump(issues, f)
    os.replace(f.name, path)


def main():
    registry, digest = capability.load_registry_context()
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--notify", action="store_true")
    mode.add_argument(
        "--task", choices=[route["need"] for route in registry["task_routes"]]
    )
    parser.add_argument("--subscription", choices=registry["subscription_order"])
    parser.add_argument("--state", type=Path)
    parser.add_argument("--task-id")
    args = parser.parse_args()
    if bool(args.state) != bool(args.task_id) or (
        not args.task and (args.subscription or args.state)
    ):
        parser.error("--state and --task-id go together; selection requires --task")
    status = inventory(registry)
    if args.task:
        state = (
            capability.load_state(args.state, args.task_id, registry, digest)
            if args.state
            else capability.new_state("preflight", registry, digest)
        )
        state_request = (
            {"path": str(args.state), "task_id": args.task_id} if args.state else None
        )
        result = select(registry, state, args.task, status, args.subscription)
        if not result:
            print(
                json.dumps(
                    router["finalize_resolution"](
                        {"status": "blocked", "native": status},
                        state_request,
                        gateway=False,
                    )
                )
            )
            return 1
        result["status"] = "claim_required" if args.state else "ready"
        if state_request is not None:
            plan = capability.plan_from_state(
                state, registry, args.task, named_agent=False
            )
            result.update(
                router["claim_arguments"](
                    {"state": state_request},
                    plan,
                    result["model_id"],
                    named_agent=False,
                )
            )
        result = router["finalize_resolution"](result, state_request, gateway=False)
        print(json.dumps(result))
    elif args.notify:
        cache = Path(os.getenv("XDG_CACHE_HOME", Path.home() / ".cache"))
        notify(status, cache / "ai-subscriptions" / "issues.json")
    else:
        print(json.dumps({"native": status, "inference": "not-tested"}))
    return 0


if __name__ == "__main__":
    sys.exit(main())
