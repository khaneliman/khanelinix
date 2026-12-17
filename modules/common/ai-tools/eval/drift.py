"""Compare managed CLI settings with installed state and public metadata."""

import argparse
import json
import os
import re
import runpy
import tempfile
import time
import tomllib
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
ROUTER = ROOT / "skills/multi-provider-sdlc"
subscriptions = runpy.run_path(str(ROUTER / "scripts/subscriptions.py"))
command = subscriptions["command"]
SCHEMAS = {
    "codex": "https://developers.openai.com/codex/config-schema.json",
    "claude": "https://json.schemastore.org/claude-code-settings.json",
    "agy": "https://antigravity.google/schemas/v1/settings.json",
}


def properties(provider):
    try:
        with urllib.request.urlopen(SCHEMAS[provider], timeout=15) as response:
            fields = json.load(response)["properties"]
            if isinstance(fields, dict) and all(
                isinstance(v, dict) for v in fields.values()
            ):
                return fields
    except (OSError, KeyError, TypeError, ValueError):
        pass
    return {}


def settings_report(managed, live, schema):
    keys = set(managed)
    report = {
        "missing_from_disk": sorted(keys - live.keys()) if live is not None else None
    }
    if not schema:
        report["schema_unavailable"] = True
        return report
    report["not_in_schema"] = sorted(keys - schema.keys())
    report["deprecated"] = sorted(
        k for k in keys & schema.keys() if schema[k].get("deprecated")
    )
    if live is not None:
        report["matches_default"] = sorted(
            k
            for k in keys & live.keys() & schema.keys()
            if "default" in schema[k] and schema[k]["default"] == live[k]
        )
    return report


def features(*prefix):
    flags = {}
    for line in command(*prefix, "codex", "features", "list").splitlines():
        match = re.fullmatch(r"(\S+)\s+(.+?)\s+(true|false)\s*", line)
        if match:
            flags[match[1]] = (match[2], match[3] == "true")
    return flags


def feature_report(managed, live, flags, defaults, previous):
    if not flags:
        return {"unavailable": True}
    stable = {k for k, (stage, _) in flags.items() if stage == "stable"}
    disabled = {k for k in stable if not flags[k][1]}
    return {
        "stable": sorted(stable),
        "newly_stable_disabled": sorted(disabled - set(previous))
        if previous is not None
        else None,
        "missing_from_disk": sorted(set(managed) - live.keys()),
        "retired": sorted(
            k
            for k in live
            if k not in flags or flags[k][0] in {"deprecated", "removed"}
        ),
        "matches_default": sorted(
            k
            for k in set(managed) & live.keys() & defaults.keys()
            if live[k] == defaults[k][1]
        )
        if defaults
        else None,
        "review_v1_gateway_requirement": "multi_agent_v2" in disabled
        and live.get("multi_agent_v2") is False,
    }


def catalog(provider, home):
    if provider == "codex":
        return subscriptions["inspect"]("codex")
    if provider == "agy":
        rows = command(*subscriptions["agy"](), "models").splitlines()
        return {name for row in rows if "\t" in row for name in row.split("\t", 1)}
    # Claude exposes no model-list command. Never report a missing model on a stale cache.
    files = (home / "cache/model-catalog").glob("*-cc.json")
    latest = max(files, key=lambda p: p.stat().st_mtime, default=None)
    if latest and latest.stat().st_mtime > time.time() - 30 * 86400:
        data = json.loads(latest.read_text())
        return {model["id"] for model in data["catalog"]["config"]["models"]}
    return None


def warning_count(directory):
    count = 0
    for path in directory.glob("*.txt"):
        if path.stat().st_mtime < time.time() - 30 * 86400:
            continue
        with path.open(errors="replace") as log:
            count += sum("[WARN] Skill listing over budget:" in line for line in log)
    return count


def audit(manifest, previous):
    home = Path.home()
    files = {
        "codex": Path(os.getenv("CODEX_HOME", home / ".codex")) / "config.toml",
        "claude": Path(os.getenv("CLAUDE_CONFIG_DIR", home / ".claude"))
        / "settings.json",
        "agy": home / ".gemini/antigravity-cli/settings.json",
    }
    registry = json.loads((ROUTER / "references/model-routing.json").read_text())[
        "models"
    ]
    reports = {}
    for provider, path in files.items():
        if provider not in manifest:
            continue
        try:
            raw = path.read_text()
            live = tomllib.loads(raw) if provider == "codex" else json.loads(raw)
        except (OSError, ValueError):
            live = None
        if not isinstance(live, dict):
            live = None
        requested = manifest[provider]
        result = settings_report(requested["keys"], live, properties(provider))
        reports[provider] = result
        result["version"] = command(provider, "--version").strip() or None
        try:
            models = catalog(provider, path.parent)
        except (OSError, ValueError, KeyError, TypeError):
            models = None
        upstream = "antigravity" if provider == "agy" else provider
        expected = {
            m["upstream_model"]
            for m in registry.values()
            if m["upstream_provider"] == upstream
            and not m["upstream_model"].endswith("-tiered")
        }
        expected.update(requested.get("models", []))
        result["not_listed"] = sorted(expected - models) if models else None
        if provider == "agy" and live is not None:
            result["legacy_model_configs"] = "modelConfigs" in live
        if provider == "claude":
            result["skill_budget_warnings_30d"] = warning_count(path.parent / "debug")
        if provider == "codex" and live is not None:
            with tempfile.TemporaryDirectory() as scratch:
                defaults = features("env", f"CODEX_HOME={scratch}")
            result["features"] = feature_report(
                requested["features"],
                live["features"] if isinstance(live.get("features"), dict) else {},
                features(),
                defaults,
                previous.get("codex", {}).get("features", {}).get("stable"),
            )
    return reports


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("manifest", type=Path)
    parser.add_argument("directory", type=Path)
    args = parser.parse_args()
    last = max(args.directory.glob("drift-*.json"), default=None)
    prior = json.loads(last.read_text()) if last else {}
    print(json.dumps(audit(json.loads(args.manifest.read_text()), prior), indent=2))
