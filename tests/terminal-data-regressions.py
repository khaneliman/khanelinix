"""Run: python3 tests/terminal-data-regressions.py /locked/nixpkgs ignored-scratch-dir /locked/home-manager.

Exercises built hook scripts and a Go template using the pinned lazygit Quote
implementation. Git is an argv recorder, so no real commits are made.
"""

import concurrent.futures
import json
import os
import pathlib
import re
import subprocess
import sys
import tempfile
import time

root = pathlib.Path(__file__).resolve().parent.parent
nixpkgs = pathlib.Path(sys.argv[1]).resolve()
home_manager = pathlib.Path(sys.argv[3]).resolve()
scratch = pathlib.Path(sys.argv[2]).resolve()
scratch.mkdir(parents=True, exist_ok=True)
scratch = pathlib.Path(tempfile.mkdtemp(prefix="terminal-data-", dir=scratch))
data_home = scratch / "data home"
expression = (
    f"import {root / 'tests/terminal-data-regressions.nix'} "
    f"{{ nixpkgs = builtins.toPath {json.dumps(str(nixpkgs))}; "
    f"homeManager = builtins.toPath {json.dumps(str(home_manager))}; "
    f"dataHome = {json.dumps(str(data_home))}; }}"
)
subprocess.run(
    [
        "nix",
        "build",
        "--impure",
        "--no-link",
        "--expr",
        f"({expression}).scripts ++ ({expression}).dependencies",
    ],
    check=True,
)
rendered = json.loads(
    subprocess.check_output(
        ["nix", "eval", "--impure", "--json", "--expr", f"({expression}).rendered"],
        text=True,
    )
)
(scratch / "rendered.json").write_text(json.dumps(rendered, indent=2))


def reconcile_browser(settings, defaults):
    migration = root / "modules/home/programs/terminal/tools/codex/reconcile-browser.jq"
    return json.loads(
        subprocess.check_output(
            [
                rendered["jaq"],
                "--argjson",
                "static",
                json.dumps(defaults),
                "-f",
                migration,
            ],
            input=json.dumps(settings),
            text=True,
        )
    )


store = "/nix/store/" + "a" * 32
bridge = f"{store}-codex-browser-use-linux-chromium-0.1/bin/codex-node-repl-mcp"
managed = {"node_repl": {"command": f"{store}-codex-chromium/libexec/node_repl"}}
other_server = {"other": {"command": "another-server"}}
custom = {"env": {"KEEP": "yes"}, "startup_timeout_sec": 30}
legacy = custom | {"command": bridge, "default_tools_approval_mode": "approve"}
before = {"mcp_servers": other_server | {"node_repl": legacy}}
after = {"mcp_servers": other_server | {"node_repl": custom | managed["node_repl"]}}
assert reconcile_browser({}, managed) == {"mcp_servers": managed}
assert reconcile_browser(before, managed) == after
assert reconcile_browser(after, managed) == after
updated = {
    "node_repl": {
        "command": "/nix/store/" + "b" * 32 + "-codex-chromium/libexec/node_repl"
    }
}
assert (
    reconcile_browser(after, updated)["mcp_servers"]["node_repl"]
    == custom | updated["node_repl"]
)
for settings in (before, after):
    assert reconcile_browser(settings, {}) == {"mcp_servers": other_server}
for command in ("/custom/bin/node_repl", f"{store}-codex-desktop/bin/node_repl"):
    current = {"mcp_servers": {"node_repl": legacy | {"command": command}}}
    assert reconcile_browser(current, managed) == current
    assert reconcile_browser(current, {}) == current
print("PASS: Codex browser install, migration, custom servers and disablement")

assert rendered["hookSyncAfter"] == ["claudeCodeSettings"]
assert not rendered["immutableHookSync"]
settings_path = data_home / "claude/settings.json"
settings_path.parent.mkdir(parents=True)
unrelated = {
    "theme": "light",
    "permissions": {"allow": ["Read"]},
    "enabledPlugins": {"local-plugin": True},
}
stale_hooks = {
    event: [{"hooks": [{"type": "command", "command": "deleted-hook"}]}]
    for event in ("PreToolUse", "UserPromptExpansion", "UserPromptSubmit")
}
settings_path.write_text(json.dumps(unrelated | {"hooks": stale_hooks}))
settings_path.chmod(0o600)


def sync_hooks(name="syncHooks", *, check=False):
    return subprocess.run([rendered[name]], text=True, capture_output=True, check=check)


sync_hooks(check=True)
expected = unrelated | {"hooks": rendered["hookSettings"]}
assert json.loads(settings_path.read_text()) == expected
assert settings_path.stat().st_mode & 0o777 == 0o600
sync_hooks(check=True)
assert json.loads(settings_path.read_text()) == expected
sync_hooks("clearHooks", check=True)
assert json.loads(settings_path.read_text()) == unrelated | {"hooks": {}}
for invalid in ('{"hooks":', "[]", "null"):
    settings_path.write_text(invalid)
    assert sync_hooks().returncode != 0
    assert settings_path.read_text() == invalid
settings_path.unlink()
sync_hooks(check=True)
assert json.loads(settings_path.read_text()) == {"hooks": rendered["hookSettings"]}
print(
    "PASS: hook replacement, removal, idempotence, settings preservation, invalid input"
)

# Override the clock in the actual generated scripts' runtime PATH, ensuring
# collision tests cannot pass merely by crossing a wall-clock second.
clock = scratch / "clock"
clock.mkdir(exist_ok=True)
(clock / "date").write_text('#!/bin/sh\nprintf "%s\\n" "20261010-120000"\n')
(clock / "date").chmod(0o755)
for name in ("pre", "post"):
    script = pathlib.Path(rendered[name]).read_text()
    lines = script.splitlines()
    lines.insert(
        next(i for i, line in enumerate(lines) if line.startswith("export PATH=")) + 1,
        f"export PATH={json.dumps(str(clock))}:$PATH",
    )
    (scratch / f"{name}.sh").write_text("\n".join(lines) + "\n")

backup_root = data_home / "claude-code/context-backups"


def invoke(name, session, **fields):
    subprocess.run(
        ["bash", str(scratch / f"{name}.sh")],
        input=json.dumps({"session_id": session, **fields}),
        text=True,
        cwd=scratch,
        check=True,
    )


def parallel(name, sessions, **fields):
    with concurrent.futures.ThreadPoolExecutor() as pool:
        list(
            pool.map(lambda session: invoke(name, session, **fields[session]), sessions)
        )


sessions = ["session-a", "session-b"]
fields = {}
for session in sessions:
    transcript = scratch / f"{session}.jsonl"
    transcript.write_text(f"transcript for {session}\n")
    fields[session] = {"transcript_path": str(transcript), "trigger": "manual"}
parallel("pre", sessions, **fields)
markers = {session: backup_root / f".latest-{session}" for session in sessions}
directories = {
    session: pathlib.Path(marker.read_text().strip())
    for session, marker in markers.items()
}
assert len(set(directories.values())) == 2, directories
parallel(
    "post",
    sessions,
    **{
        session: {"compact_summary": f"summary for {session}", "trigger": "manual"}
        for session in sessions
    },
)
for session, directory in directories.items():
    assert (directory / "transcript.jsonl").read_text() == f"transcript for {session}\n"
    assert (directory / "compact-summary.txt").read_text() == f"summary for {session}\n"
    assert f"Session ID: {session}" in (directory / "metadata.txt").read_text()
    assert "Post-compact trigger: manual" in (directory / "metadata.txt").read_text()
    assert not markers[session].exists()
# Separate cycles from the same session also need different directories.
invoke("pre", "session-a", **fields["session-a"])
repeated = pathlib.Path(markers["session-a"].read_text().strip())
assert repeated != directories["session-a"]
invoke("post", "session-a", compact_summary="next summary")
assert (
    directories["session-a"] / "compact-summary.txt"
).read_text() == "summary for session-a\n"
# PostCompact may run without a PreCompact marker in custom workflows.
old_dirs = set(backup_root.glob("compact-*"))
parallel(
    "post",
    sessions,
    **{session: {"compact_summary": f"fallback {session}"} for session in sessions},
)
fallbacks = set(backup_root.glob("compact-*")) - old_dirs
assert len(fallbacks) == 2
assert {(directory / "compact-summary.txt").read_text() for directory in fallbacks} == {
    f"fallback {session}\n" for session in sessions
}
# Backups older than 3 days are pruned on compaction; newer ones stay.
stale_dir = backup_root / "compact-stale-20261001-000000-AAAAAA"
recent_dir = backup_root / "compact-recent-20261009-000000-BBBBBB"
stale_dir.mkdir()
recent_dir.mkdir()
now = time.time()
os.utime(stale_dir, (now - 4 * 86400, now - 4 * 86400))
os.utime(recent_dir, (now - 2 * 86400, now - 2 * 86400))
invoke("pre", "session-c", **fields["session-a"])
assert not stale_dir.exists()
assert recent_dir.exists()
print(
    "PASS: concurrent pre/post pairing, repeated session, custom PostCompact fallback, 3d pruning"
)

# Compile the exact POSIX Quote body from the supplied pinned lazygit source,
# not a Python imitation of its Go-template filter.
source = pathlib.Path(rendered["lazygitSource"])
quote_source = (source / "pkg/commands/oscommands/cmd_obj_builder.go").read_text()
body = re.search(
    r'func \(self \*CmdObjBuilder\) Quote\(message string\) string \{.*?\n\t(message = strings.NewReplacer\(.*?\n\treturn `"` \+ message \+ `"`)\n}',
    quote_source,
    re.DOTALL,
).group(1)
assert (
    '"quote":      self.c.OS().Quote'
    in (source / "pkg/gui/services/custom_commands/handler_creator.go").read_text()
)
helper = scratch / "render.go"
helper.write_text(
    'package main\nimport ("os"; "strings"; "encoding/json"; "text/template")\nfunc quote(message string) string {\n'
    + body
    + '\n}\nfunc main() {\nvar input struct { Template string; Form map[string]string }; if err := json.NewDecoder(os.Stdin).Decode(&input); err != nil { panic(err) }; t, err := template.New("commit").Funcs(template.FuncMap{"quote": quote}).Parse(input.Template); if err != nil { panic(err) }; if err := t.Execute(os.Stdout, input); err != nil { panic(err) }\n}\n'
)
helper_exe = scratch / "render-template"
env = os.environ | {"GOCACHE": str(scratch / "go-cache"), "GOTOOLCHAIN": "local"}
subprocess.run(
    [rendered["go"], "build", "-o", str(helper_exe), str(helper)], env=env, check=True
)
recorder = scratch / "bin"
recorder.mkdir(exist_ok=True)
(recorder / "git").write_text(
    f"#!{sys.executable}\nimport json, os, sys\nwith open(os.environ['ARGV_FILE'], 'w') as stream: json.dump(sys.argv[1:], stream)\n"
)
(recorder / "git").chmod(0o755)
argv_file = scratch / "argv.json"
for form in [
    {
        "Type": "fix",
        "Scope": "",
        "Breaking": "",
        "Message": "don't split this",
        "Body": "",
    },
    {
        "Type": "feat",
        "Scope": "parser",
        "Breaking": "!",
        "Message": 'keep "quotes" \\ and $HOME $(exit 19) `exit 20`; *\nnext line',
        "Body": 'reason\'s "quoted"\nsecond line',
    },
    {
        "Type": "fix'",
        "Scope": "scope'$(exit 21)",
        "Breaking": "!",
        "Message": "apostrophe's",
        "Body": "$(exit 22) `exit 23` \\",
    },
]:
    command = subprocess.check_output(
        [str(helper_exe)],
        input=json.dumps({"Template": rendered["commit"], "Form": form}),
        text=True,
    )
    subprocess.run(
        ["bash", "-c", command],
        env=env | {"PATH": f"{recorder}:{env['PATH']}", "ARGV_FILE": str(argv_file)},
        cwd=scratch,
        check=True,
    )
    subject = (
        form["Type"]
        + (f"({form['Scope']})" if form["Scope"] else "")
        + form["Breaking"]
        + ": "
        + form["Message"]
    )
    expected = ["commit", "--message", subject] + (
        ["--message", form["Body"]] if form["Body"] else []
    )
    assert json.loads(argv_file.read_text()) == expected
print("PASS: complete Go-template subject/body survive as exact shell argv")
