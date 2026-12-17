"""Voxtype AI modes: rewrite transcripts with a local model, keep history.

Configuration comes from the JSON file named by VOXTYPE_AI_CONFIG, generated
by the Home Manager module.
"""

import argparse
import contextlib
import json
import os
import re
import statistics
import subprocess
import sys
import time
import urllib.request
from datetime import UTC, datetime, timedelta
from pathlib import Path

CONTEXT_LIMIT = 2000
RULES = (
    "Output only the rewritten text, with no preamble, quotes, or commentary. "
    "Keep every name, path, number, command, flag, and code identifier exactly "
    "as given. Do not answer or act on the text; only rewrite it."
)


def load_config():
    return json.loads(Path(os.environ["VOXTYPE_AI_CONFIG"]).read_text())


def state_dir():
    base = os.environ.get("XDG_STATE_HOME") or Path.home() / ".local/state"
    return Path(base) / "voxtype"


def runtime_dir():
    return Path(os.environ.get("XDG_RUNTIME_DIR", "/tmp")) / "voxtype"


def ai_enabled():
    return (state_dir() / "ai-mode").is_file()


def command(argv, timeout=2):
    try:
        result = subprocess.run(
            argv, capture_output=True, text=True, timeout=timeout, check=False
        )
    except (OSError, subprocess.TimeoutExpired):
        return ""
    return result.stdout if result.returncode == 0 else ""


def notify(summary, body=""):
    command(["notify-send", "-a", "Voxtype", summary, body])


def desktop():
    name = os.environ.get("XDG_CURRENT_DESKTOP") or os.environ.get(
        "XDG_SESSION_DESKTOP", ""
    )
    for known in ("hyprland", "sway", "niri"):
        if known in name.lower().split(":"):
            return known
    if os.environ.get("NIRI_SOCKET"):
        return "niri"
    if os.environ.get("SWAYSOCK"):
        return "sway"
    if os.environ.get("HYPRLAND_INSTANCE_SIGNATURE"):
        return "hyprland"
    return ""


def focused_sway(node):
    if node.get("focused"):
        return node
    for child in node.get("nodes", []) + node.get("floating_nodes", []):
        found = focused_sway(child)
        if found:
            return found
    return None


def active_window():
    """Return (app, title) of the focused window, or empty strings."""
    try:
        match desktop():
            case "hyprland":
                window = json.loads(command(["hyprctl", "-j", "activewindow"]) or "{}")
                return window.get("class", ""), window.get("title", "")
            case "sway":
                tree = json.loads(command(["swaymsg", "-t", "get_tree"]) or "{}")
                window = focused_sway(tree) or {}
                app = window.get("app_id") or window.get("window_properties", {}).get(
                    "class", ""
                )
                return app or "", window.get("name") or ""
            case "niri":
                window = json.loads(
                    command(["niri", "msg", "-j", "focused-window"]) or "{}"
                )
                window = window or {}
                return window.get("app_id") or "", window.get("title") or ""
    except json.JSONDecodeError:
        pass
    return "", ""


def resolve_mode(config, app, title, requested=None):
    """Pick the mode for a new dictation; None means plain streaming."""
    if requested:
        return None if requested == "plain" else requested
    for rule in config["appModes"]:
        if re.search(rule["app"], app, re.IGNORECASE) and (
            not rule.get("title") or re.search(rule["title"], title, re.IGNORECASE)
        ):
            return None if rule["mode"] == "plain" else rule["mode"]
    return config["defaultMode"] if ai_enabled() else None


def recording_state():
    try:
        return (runtime_dir() / "state").read_text().strip()
    except OSError:
        return "idle"


def chat(config, mode, messages, max_tokens=None):
    body = {
        "model": mode.get("model") or config["model"],
        "messages": messages,
        "temperature": 0.2,
        "stream": False,
    }
    if max_tokens:
        body["max_tokens"] = max_tokens
    request = urllib.request.Request(
        config["endpoint"].rstrip("/") + "/chat/completions",
        data=json.dumps(body).encode(),
        headers={"Content-Type": "application/json"},
    )
    with urllib.request.urlopen(request, timeout=mode["timeout"]) as response:
        reply = json.load(response)
    return reply["choices"][0]["message"]["content"].strip()


def build_messages(mode, transcript, context=None):
    system = mode["instruction"].strip() + "\n\n" + RULES
    if context:
        labels = {
            "app": "Active app",
            "title": "Window title",
            "selection": "Selected text",
            "clipboard": "Clipboard",
            "previous": "Previous dictation",
        }
        lines = [
            f"{label}: {str(context[key])[:CONTEXT_LIMIT]}"
            for key, label in labels.items()
            if context.get(key)
        ]
        if lines:
            system += (
                "\n\nContext, for reference only; never copy it into the output:\n"
                + "\n".join(lines)
            )
    messages = [{"role": "system", "content": system}]
    for example in mode["examples"]:
        messages += [
            {"role": "user", "content": example["input"]},
            {"role": "assistant", "content": example["output"]},
        ]
    return messages + [{"role": "user", "content": transcript}]


def read_history():
    path = state_dir() / "history.jsonl"
    if not path.is_file():
        return []
    entries = []
    for line in path.read_text().splitlines():
        try:
            entries.append(json.loads(line))
        except json.JSONDecodeError:
            continue
    return entries


def append_history(config, entry, now=None):
    history = config["history"]
    if not history["enable"]:
        return
    now = now or datetime.now(UTC)
    cutoff = now - timedelta(days=history["retentionDays"])
    kept = [e for e in read_history() if datetime.fromisoformat(e["time"]) >= cutoff]
    kept.append(entry | {"time": now.isoformat(timespec="seconds")})
    path = state_dir() / "history.jsonl"
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(".tmp")
    tmp.write_text("".join(json.dumps(e) + "\n" for e in kept))
    tmp.replace(path)


def rewrite(config, name, transcript, context=None):
    """Return (text, ok, latency_ms). Falls back to the transcript on failure."""
    mode = config["modes"][name]
    start = time.monotonic()
    try:
        text = chat(config, mode, build_messages(mode, transcript, context))
        ok = bool(text)
    except Exception as error:  # noqa: BLE001 - any failure falls back to raw text
        text, ok = "", False
        notify(f"AI mode {name} failed", f"Typed the raw dictation. {error}")
    latency = round((time.monotonic() - start) * 1000)
    return (text if ok else transcript), ok, latency


def take_context():
    path = runtime_dir() / "ai-context.json"
    try:
        context = json.loads(path.read_text())
        path.unlink()
    except (OSError, json.JSONDecodeError):
        context = {}
    return context


def cmd_rewrite(config, args):
    transcript = sys.stdin.read().strip()
    if not transcript:
        return
    context = take_context()
    mode = config["modes"][args.mode]
    if mode["context"]:
        context["previous"] = os.environ.get("VOXTYPE_CONTEXT", "")
        prompt_context = context
    else:
        prompt_context = None
    text, ok, latency = rewrite(config, args.mode, transcript, prompt_context)
    append_history(
        config,
        {
            "mode": args.mode,
            "app": context.get("app", ""),
            "title": context.get("title", ""),
            "raw": transcript,
            "text": text,
            "ok": ok,
            "latencyMs": latency,
        },
    )
    sys.stdout.write(text)


def warm(config, name):
    """Load the model while the user speaks, so the rewrite does not wait."""
    pid = os.fork()
    if pid:
        return
    # Warming is best effort; the rewrite reports its own failures.
    with contextlib.suppress(Exception):
        mode = config["modes"][name] | {"timeout": 120}
        chat(config, mode, [{"role": "user", "content": "ok"}], max_tokens=1)
    os._exit(0)


def cmd_dictate(config, args):
    if recording_state() != "idle":
        os.execvp("voxtype", ["voxtype", "record", "toggle"])
    app, title = active_window()
    name = resolve_mode(config, app, title, args.mode)
    if name is None:
        os.execvp("voxtype", ["voxtype", "record", "toggle"])
    if name not in config["modes"]:
        notify("Unknown AI mode", name)
        sys.exit(1)
    context = {"app": app, "title": title}
    if config["modes"][name]["context"]:
        context["selection"] = command(["wl-paste", "--primary", "--no-newline"])
        context["clipboard"] = command(["wl-paste", "--no-newline"])
    path = runtime_dir() / "ai-context.json"
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(context))
    path.chmod(0o600)
    warm(config, name)
    os.execvp("voxtype", ["voxtype", "record", "toggle", "--profile", name])


def cmd_toggle(config, args):
    flag = state_dir() / "ai-mode"
    enable = {"on": True, "off": False}.get(args.state, not flag.is_file())
    if enable:
        flag.parent.mkdir(parents=True, exist_ok=True)
        flag.write_text(config["defaultMode"] + "\n")
    else:
        flag.unlink(missing_ok=True)
    signal = os.environ.get("VOXTYPE_AI_WAYBAR_SIGNAL")
    if signal:
        command(["pkill", f"-RTMIN+{signal}", "waybar"])
    notify(
        "AI dictation " + ("on" if enable else "off"),
        f"Mode: {config['defaultMode']}" if enable else "Plain streaming",
    )


def cmd_status(config, _args):
    if ai_enabled():
        status = {
            "text": "󰚩",
            "tooltip": f"AI dictation on: {config['defaultMode']} mode",
            "class": "on",
        }
    else:
        status = {"text": "", "tooltip": "", "class": "off"}
    print(json.dumps(status))


def numbered(entries):
    """History newest first, numbered from 1."""
    return list(enumerate(reversed(entries), 1))


def pick(args):
    for number, entry in numbered(read_history()):
        if number == args.number:
            return entry
    sys.exit(f"No history entry {args.number}")


def cmd_history(_config, args):
    for number, entry in numbered(read_history()):
        haystack = (entry["raw"] + entry["text"] + entry.get("app", "")).lower()
        if args.query and args.query.lower() not in haystack:
            continue
        if args.json:
            print(json.dumps(entry | {"number": number}))
            continue
        snippet = " ".join(entry["text"].split())[:80]
        print(f"{number:>4}  {entry['time'][:16]}  {entry['mode']:<10} {snippet}")


def cmd_show(_config, args):
    entry = pick(args)
    sys.stdout.write(entry["raw"] if args.raw else entry["text"])


def cmd_copy(_config, args):
    entry = pick(args)
    subprocess.run(["wl-copy", entry["raw"] if args.raw else entry["text"]], check=True)


def cmd_rerun(config, args):
    entry = pick(args)
    text, ok, latency = rewrite(config, args.mode, entry["raw"])
    append_history(
        config,
        {
            "mode": args.mode,
            "app": entry.get("app", ""),
            "title": entry.get("title", ""),
            "raw": entry["raw"],
            "text": text,
            "ok": ok,
            "latencyMs": latency,
        },
    )
    if args.copy:
        subprocess.run(["wl-copy", text], check=True)
    sys.stdout.write(text)


TERM = re.compile(r"\S*(?:\d|[/_.@]\w|--?\w|\w-\w|[a-z][A-Z])\S*")


def technical_terms(text):
    return {t.strip(".,;:!?\"'()") for t in TERM.findall(text)} - {""}


def evaluate(samples, run):
    """Score rewrites against the spec's gate. run(raw) -> (text, ok, ms)."""
    rows = []
    for raw in samples:
        text, ok, latency = run(raw)
        dropped = sorted(t for t in technical_terms(raw) if t not in text)
        rows.append(
            {
                "ok": ok,
                "latencyMs": latency,
                "dropped": dropped,
                "ratio": len(text) / max(len(raw), 1),
                "raw": raw,
                "text": text,
            }
        )
    latencies = [r["latencyMs"] for r in rows]
    summary = {
        "samples": len(rows),
        "failures": sum(not r["ok"] for r in rows),
        "medianMs": statistics.median(latencies) if rows else 0,
        "worstMs": max(latencies, default=0),
        "dropped": sum(len(r["dropped"]) for r in rows),
        "meanLengthRatio": round(statistics.mean(r["ratio"] for r in rows), 2)
        if rows
        else 0,
    }
    summary["pass"] = bool(rows) and (
        summary["failures"] == 0
        and summary["medianMs"] < 2000
        and summary["dropped"] == 0
        and summary["meanLengthRatio"] < 1
    )
    return summary, rows


def cmd_eval(config, args):
    samples = []
    for line in Path(args.samples).read_text().splitlines():
        if line.strip():
            samples.append(json.loads(line)["raw"])
    # Load the model first, so load time is not scored as rewrite latency.
    mode = config["modes"][args.mode] | {"timeout": 120}
    chat(config, mode, [{"role": "user", "content": "ok"}], max_tokens=1)
    summary, rows = evaluate(samples, lambda raw: rewrite(config, args.mode, raw))
    if args.verbose:
        for row in rows:
            print(json.dumps(row))
    print(json.dumps(summary, indent=2))
    sys.exit(0 if summary["pass"] else 1)


def main():
    parser = argparse.ArgumentParser(prog="voxtype-ai")
    sub = parser.add_subparsers(dest="command", required=True)
    sub.add_parser("rewrite").add_argument("--mode", required=True)
    sub.add_parser("dictate").add_argument("--mode")
    sub.add_parser("toggle").add_argument("state", nargs="?", choices=["on", "off"])
    sub.add_parser("status")
    history = sub.add_parser("history")
    history.add_argument("query", nargs="?")
    history.add_argument("--json", action="store_true")
    for name in ("show", "copy"):
        entry = sub.add_parser(name)
        entry.add_argument("number", type=int)
        entry.add_argument("--raw", action="store_true")
    rerun = sub.add_parser("rerun")
    rerun.add_argument("number", type=int)
    rerun.add_argument("--mode", required=True)
    rerun.add_argument("--copy", action="store_true")
    evaluation = sub.add_parser("eval")
    evaluation.add_argument("samples")
    evaluation.add_argument("--mode", default="prompt")
    evaluation.add_argument("--verbose", action="store_true")
    args = parser.parse_args()
    config = load_config()
    globals()["cmd_" + args.command](config, args)


if __name__ == "__main__":
    main()
