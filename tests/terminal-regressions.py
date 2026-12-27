"""Terminal regressions using isolated module renders and real Fish/Git execution.

Run from the repository on Linux with Nix, Python 3 and Git:
    python3 tests/terminal-regressions.py /path/to/effective/locked/nixpkgs
Use the source selected by the root flake.lock nixpkgs input, not another node.
--source-root selects a scratch source tree for pre-integration checks.
Temporary files stay under $XDG_CACHE_HOME (default: ~/.cache); no host or
whole-flake evaluation, desktop notification, activation or lock update occurs.
Codex/OpenCode/editor doubles record argv and status; Git check-ignore and cd
repository discovery use real Git in a temporary, uncommitted repository.
Git aliases use disposable repositories with file-only remotes or an argv
recorder with all protocols denied.
Darwin window settings are rendered on Linux, not tested on a Darwin runtime.
llm-gpu uses a fake curl binary that records requests without using the network.
"""

import argparse
import json
import os
import shlex
import subprocess
import sys
import tempfile
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("nixpkgs", type=Path, help="local effective locked nixpkgs source")
parser.add_argument("--source-root", type=Path, default=HERE.parent)
args = parser.parse_args()
REPO = args.source_root.resolve()
SOURCE = REPO / "modules/home/programs/terminal"
cache = (
    Path(os.environ.get("XDG_CACHE_HOME", Path.home() / ".cache"))
    / "khanelinix/terminal-regressions"
)
cache.mkdir(parents=True, exist_ok=True)


def run(args, **kwargs):
    return subprocess.run(
        args, text=True, capture_output=True, timeout=300, check=False, **kwargs
    )


def expression(gateway=False):
    paths = {"source": SOURCE, "repo": REPO, "nixpkgs": args.nixpkgs.resolve()}
    parameters = " ".join(
        f"{name} = builtins.toPath {json.dumps(str(path))};"
        for name, path in paths.items()
    )
    return f"import (builtins.toPath {json.dumps(str(HERE / 'terminal-regressions.nix'))}) {{ {parameters} gatewayEnabled = {str(gateway).lower()}; }}"


expr = expression()
build = run(["nix", "build", "--impure", "--no-link", "--expr", f"({expr}).packages"])
assert build.returncode == 0, build.stderr
r = run(
    [
        "nix",
        "eval",
        "--impure",
        "--json",
        "--expr",
        f'builtins.removeAttrs ({expr}) ["packages"]',
    ]
)
assert r.returncode == 0, r.stderr
render = json.loads(r.stdout)
build = run(["nix-store", "--realise", *render["notifyDrvs"]])
assert build.returncode == 0, build.stderr
fish = render["fish"]
checks = []
failures = []


def check(name, test):
    checks.append(name)
    try:
        test()
        print("PASS", name, flush=True)
    except (AssertionError, subprocess.CalledProcessError) as error:
        failures.append(name)
        print("FAIL", name, str(error), flush=True)


with tempfile.TemporaryDirectory(prefix="runtime-", dir=cache) as directory:
    work = Path(directory)

    def local_models():
        variants = render["localModels"]
        enabled = variants["enabled"]
        endpoint = "http://127.0.0.1:18090/v1"
        assert enabled["opencode"]["condition"]
        assert enabled["opencode"]["content"]["options"]["baseURL"] == endpoint
        assert enabled["opencode"]["content"]["models"] == {
            "fixture-stream": {"name": "fixture-stream"},
            "qwen3-coder-30b": {
                "name": "Fixture coder",
                "limit": {"context": 32768, "output": 4096},
            },
        }
        assert enabled["pi"]["baseUrl"] == endpoint
        assert enabled["pi"]["models"] == [
            {
                "id": "fixture-stream",
                "name": "fixture-stream",
                "contextWindow": 16384,
            },
            {
                "id": "qwen3-coder-30b",
                "name": "Fixture coder",
                "contextWindow": 32768,
                "maxTokens": 4096,
            },
        ]
        assert enabled["aliases"] == {
            "opencode-local-coder": "opencode --model llama-swap/qwen3-coder-30b"
        }
        for name in ("absent", "disabled", "swapDisabled", "empty"):
            assert not variants[name]["opencode"]["condition"], name
            assert variants[name]["pi"] is None, name
            assert variants[name]["aliases"] == {}, name

    def gpu_coordination():
        http_log = work / "gpu-http.jsonl"
        fixture = os.environ | {
            "HTTP_LOG": str(http_log),
            "SWAP_FIXTURE": '{"running":[{"model":"fixture-stream"}]}',
            "OLLAMA_FIXTURE": json.dumps(
                {"models": [{"name": "model:a"}, {"name": 'model with "quotes"'}]}
            ),
        }
        swap_status = "http://127.0.0.1:18090/running"
        ollama_status = "http://[::1]:11435/api/ps"
        swap_unload = "http://127.0.0.1:18090/api/models/unload"
        ollama_unload = "http://[::1]:11435/api/generate"

        def invoke(*args, expect=0, **overrides):
            http_log.write_text("")
            result = run([render["llmGpu"], *args], env=fixture | overrides)
            assert result.returncode == expect, (args, result.stderr)
            return [json.loads(line) for line in http_log.read_text().splitlines()]

        assert invoke("--help") == []
        assert invoke(expect=2) == []
        assert invoke("status", "--apply", expect=2) == []
        for mode in ("status", "llama-swap", "ollama", "desktop"):
            calls = invoke(mode)
            assert [argv[-1] for argv in calls] == [swap_status, ollama_status]
            assert all(
                "--request" not in argv and "--json" not in argv for argv in calls
            )

        for mode, expected in (
            ("llama-swap", [ollama_unload, ollama_unload]),
            ("ollama", [swap_unload]),
            ("desktop", [swap_unload, ollama_unload, ollama_unload]),
        ):
            calls = invoke(mode, "--apply")
            assert [argv[-1] for argv in calls] == [
                swap_status,
                ollama_status,
                *expected,
            ]
            for argv in calls[2:]:
                if argv[-1] == swap_unload:
                    assert argv[-3:-1] == ["--request", "POST"]
                else:
                    assert argv[-3] == "--json"
            assert [
                json.loads(argv[-2]) for argv in calls[2:] if argv[-1] == ollama_unload
            ] == (
                [
                    {"model": "model:a", "keep_alive": 0},
                    {"model": 'model with "quotes"', "keep_alive": 0},
                ]
                if mode != "ollama"
                else []
            )
        assert [
            argv[-1]
            for argv in invoke(
                "desktop",
                "--apply",
                SWAP_FIXTURE='{"running":[]}',
                OLLAMA_FIXTURE='{"models":[]}',
            )
        ] == [swap_status, ollama_status]
        assert [
            argv[-1]
            for argv in invoke("desktop", "--apply", OLLAMA_FIXTURE="{}", expect=5)
        ] == [swap_status, ollama_status]
        assert [
            argv[-1]
            for argv in invoke("desktop", "--apply", UNLOAD_STATUS="17", expect=17)
        ] == [swap_status, ollama_status, swap_unload]

    check(
        "llama-swap catalogs: model metadata, endpoint, and inactive cases",
        local_models,
    )
    check("llm-gpu modes: mocked HTTP requests only", gpu_coordination)

    env = os.environ | {
        "HOME": str(work / "home"),
        "XDG_CONFIG_HOME": str(work / "config"),
        "XDG_DATA_HOME": str(work / "data"),
    }
    Path(env["HOME"]).mkdir()
    bindir = work / "bin"
    bindir.mkdir()
    env["PATH"] = str(bindir) + ":" + env["PATH"]
    env["ARGS_FILE"] = str(work / "argv.json")
    env["COMMAND_FILE"] = str(work / "command")
    env["COMMAND_STATUS"] = "0"
    env["GIT_CEILING_DIRECTORIES"] = str(work)
    env["GIT_CONFIG_GLOBAL"] = os.devnull
    env["GIT_CONFIG_NOSYSTEM"] = "1"
    repository = work / "repository"
    result = run(
        ["git", "init", "-q", str(repository)],
        env=os.environ | {"GIT_CONFIG_GLOBAL": os.devnull, "GIT_CONFIG_NOSYSTEM": "1"},
    )
    assert result.returncode == 0, result.stderr
    (repository / "nested").mkdir()
    for command in ["codex", "opencode", "git", "code", "kitten", "ssh"]:
        path = bindir / command
        path.write_text(
            "#!"
            + sys.executable
            + '\nimport json,os,sys\nfrom pathlib import Path\nPath(os.environ["ARGS_FILE"]).write_text(json.dumps(sys.argv[1:]))\nPath(os.environ["COMMAND_FILE"]).write_text(Path(sys.argv[0]).name)\nsys.exit(int(os.environ["COMMAND_STATUS"]))\n'
        )
        path.chmod(0o755)
    (bindir / "code").write_text(
        "#!"
        + sys.executable
        + '\nimport os\nfrom pathlib import Path\nPath(os.environ["CODE_MARKER"]).touch()\n'
    )
    env["CODE_MARKER"] = str(work / "editor-invoked")

    def execute(body, test, external_git=False):
        Path(env["ARGS_FILE"]).unlink(missing_ok=True)
        Path(env["COMMAND_FILE"]).unlink(missing_ok=True)
        script = work / "test.fish"
        script.write_text("function onefetch\n return 0\nend\n" + body + "\n" + test)
        syntax = run([fish, "--no-config", "-n", str(script)])
        assert syntax.returncode == 0, syntax.stderr
        execution_env = dict(env)
        if external_git:
            execution_env["PATH"] = os.environ["PATH"]
        result = run(
            [fish, "--no-config", str(script)], env=execution_env, cwd=repository
        )
        assert result.returncode == 0, result.stderr + result.stdout
        return result

    def window():
        for platform, decoration in [("linux", "None"), ("darwin", "Buttonless")]:
            assert render["windows"][platform] == {
                "decorations": decoration,
                "dimensions": {"columns": 0, "lines": 0},
                "padding": {"x": 10, "y": 10},
                "dynamic_padding": True,
                "dynamic_title": True,
                "opacity": 0.98,
            }

    check("Alacritty window merge, Linux and Darwin value renders", window)

    def kitty_helpers():
        # kitten ssh exports KITTY_WINDOW_ID to the remote shell but not
        # KITTY_PID, and refuses to start without both. Other kittens work
        # over that forwarded terminal, so they only need the window ID.
        cases = [
            ({"KITTY_WINDOW_ID": "1", "KITTY_PID": "2"}, "ssh", "kitten"),
            ({"KITTY_WINDOW_ID": "1"}, "ssh", "ssh"),
            ({"KITTY_WINDOW_ID": "1"}, "clipboard", "kitten"),
        ]
        helpers = render["kittyHelpers"]
        for kitty_env, name, command in cases:
            case_env = (
                {
                    key: value
                    for key, value in env.items()
                    if not key.startswith("KITTY_")
                }
                | kitty_env
                | {"TERM": "xterm-kitty"}
            )
            fish_body = f"function {name}\n{helpers['fish'][name]}\nend\n"
            for shell in [
                [render["bash"], "--noprofile", "--norc", "-c", helpers["bash"]],
                [fish, "--no-config", "-c", fish_body],
            ]:
                Path(env["ARGS_FILE"]).unlink(missing_ok=True)
                Path(env["COMMAND_FILE"]).unlink(missing_ok=True)
                shell[-1] += f"\n{name} host 't3 auth'\n"
                result = run(shell, env=case_env)
                assert result.returncode == 0, result.stderr
                case = (shell[0], kitty_env, name)
                assert Path(env["COMMAND_FILE"]).read_text() == command, case
                expected = ([name] if command == "kitten" else []) + ["host", "t3 auth"]
                assert json.loads(Path(env["ARGS_FILE"]).read_text()) == expected, case

    check("Kitty helpers fall back to ssh in kitten ssh remote shells", kitty_helpers)

    def notification():
        program = Path(render["notify"][0])
        assert program.is_file() and os.access(program, os.X_OK)
        assert run([render["notifyExe"], "--version"]).returncode == 0
        assert run([str(program), '{"type":"other-event"}'], env=env).returncode == 0
        # Render the same module with only the desktop notifier replaced. This
        # exercises the generated executable without a desktop or D-Bus session.
        log = work / "notify-argv"
        notification_env = env | {"NOTIFY_LOG": str(log)}

        def notify(payload):
            result = run(
                [render["testNotify"], json.dumps(payload)], env=notification_env
            )
            assert result.returncode == 0, result.stderr

        turn = {
            "type": "agent-turn-complete",
            "client": "codex-tui",
            "cwd": "/project/space dir",
            "last-assistant-message": (
                "- Fixed **A & B** in [notify](/project/default.nix:1)\n\n"
                "- Kept `Vec<T>`\n"
                "  ```nix\n  x = 1;\n  ```"
            ),
        }
        notify(turn)
        # A bullet-led body must not be parsed as a notify-send option.
        assert log.read_text().splitlines() == [
            "--app-name=Codex",
            "--",
            "space dir",
            "- Fixed A &amp; B in notify",
            "- Kept Vec&lt;T&gt;",
            "x = 1;",
        ]
        log.unlink()
        notify({"type": "other-event"})
        notify(turn | {"client": "codex_exec"})
        for message in (
            '{"suggestions":[]}',
            '{"title":"Fix notifications","description":"Inspect the notify hook"}',
            "Turn complete",
        ):
            notify(
                turn | {"client": "Codex Desktop", "last-assistant-message": message}
            )
        assert not log.exists()

        # JSON can be a real terminal response; classify by client, not content.
        json_turn = turn | {"last-assistant-message": '{"suggestions":[]}'}
        for payload in (
            json_turn,
            {k: v for k, v in json_turn.items() if k != "client"},
        ):
            notify(payload)
            assert log.read_text().splitlines()[-1] == '{"suggestions":[]}'
            log.unlink()

    check(
        "Codex real notification helper build and executable resolution", notification
    )

    def claude_notification():
        git = render["git"]
        claude_repository = work / "claude-repository"
        worktree = work / "feature-branch"
        for command in [
            ["init", "-q", str(claude_repository)],
            ["-C", str(claude_repository), "-c", "user.name=Test"]
            + ["-c", "user.email=test@example.com"]
            + ["commit", "-q", "--allow-empty", "-m", "init"],
            ["-C", str(claude_repository), "worktree", "add", "-q", str(worktree)],
        ]:
            result = run([git, *command], env=env)
            assert result.returncode == 0, result.stderr
        log = work / "claude-notify-argv"
        notification_env = env | {"NOTIFY_LOG": str(log)}
        header = [
            "--app-name=Claude Code",
            "--icon=/home/test/.local/share/icons/claude.ico",
            "--",
        ]

        def notify(cwd, message):
            result = run(
                [render["testClaudeNotify"], cwd, message], env=notification_env
            )
            assert result.returncode == 0, result.stderr
            return log.read_text().splitlines()

        # A linked worktree is named after its branch, not its repository.
        assert notify(str(worktree), "Kept Vec<T> & B") == header + [
            "claude-repository",
            "Kept Vec&lt;T&gt; &amp; B",
        ]
        assert notify("/project/space dir", "- bullet") == header + [
            "space dir",
            "- bullet",
        ]
        log.unlink()

        def stop(payload):
            result = run(
                [render["testSubagentStop"]],
                env=notification_env,
                input=json.dumps(payload),
            )
            assert result.returncode == 0, result.stderr

        # Compaction and other internal agents report an empty agent type.
        stop(
            {
                "agent_type": "",
                "cwd": str(worktree),
                "last_assistant_message": "<analysis>",
            }
        )
        assert not log.exists()
        stop(
            {
                "agent_type": "reviewer",
                "cwd": str(worktree),
                "last_assistant_message": "\nNo findings.\nDetails",
            }
        )
        assert log.read_text().splitlines() == header + [
            "claude-repository",
            "reviewer: No findings.",
        ]

    check("Claude notifications name the repository", claude_notification)

    def claude_warmup():
        reset = work / "reset"
        deadline = int(time.time()) + 3600

        def warm(status, until, code=1):
            event = {
                "type": "rate_limit_event",
                "rate_limit_info": {"status": status, "resetsAt": until},
            }
            return run(
                [
                    render["claudeWarmup"],
                    render["bash"],
                    "-c",
                    'echo called >&2; echo "$EVENT"; exit "$STATUS"',
                ],
                env=os.environ
                | {
                    "CACHE_DIRECTORY": str(work),
                    "EVENT": json.dumps(event),
                    "STATUS": str(code),
                },
            )

        for status, until in (
            ("allowed_warning", deadline),
            ("rejected", None),
            ("rejected", 1),
        ):
            assert warm(status, until).returncode == 1 and not reset.exists()
        assert warm("rejected", deadline).returncode == 0
        assert int(reset.read_text()) == deadline
        skipped = warm("allowed", None, 42)
        assert skipped.returncode == 0 and "called" not in skipped.stderr
        reset.write_text("1")
        assert warm("allowed", None, 42).returncode == 42
        assert warm("allowed", None, 0).returncode == 0

    check("Claude warmup skips only a confirmed quota window", claude_warmup)

    def aliases():
        expected = {
            "gpfl": "git push --force-with-lease",
            "gpflo": "git push --force-with-lease origin",
            "gpoa": "git push origin --all",
            "gpu": "git push -u",
            "gpuo": "git push -u origin",
            "grba": "git rebase --abort",
            "grbc": "git rebase --continue",
            "grbi": "git rebase -i",
            "grbo": "git rebase --onto",
            "grbs": "git rebase --skip",
        }
        for name, command in expected.items():
            # Exercise the actual rendered alias through Fish and verify argv.
            execute(
                f"function {name}\n {render['gitAliases'][name]} $argv\nend",
                f'{name} "arg with spaces"',
            )
            assert json.loads(Path(env["ARGS_FILE"]).read_text()) == command.split()[
                1:
            ] + ["arg with spaces"], name

    check("ten Git aliases, rendered argv", aliases)

    def ignores():
        exclude = work / "ignore"
        exclude.write_text("\n".join(render["ignores"]) + "\n")
        result = run(
            [
                "git",
                "--git-dir",
                str(repository / ".git"),
                "--work-tree",
                str(work),
                "-c",
                f"core.excludesFile={exclude}",
                "check-ignore",
                "--no-index",
                "__pycache__/uncompiled.txt",
            ],
            cwd=repository,
        )
        assert result.returncode == 0, result.stderr

    check("Python cache directory, real Git check-ignore", ignores)

    def wrapped():
        assert set(render["wrapped"]) == {
            "codex-local",
            "codex-exo",
            "opencode-exo",
            "opencode-ollama",
        }
        args = [
            "model with spaces",
            "prompt with spaces",
            "",
            "single'quote",
            "$HOME; echo BAD",
            "line\nbreak",
        ]
        gateway_expr = expression(gateway=True)
        gateway_result = run(
            [
                "nix",
                "eval",
                "--impure",
                "--json",
                "--expr",
                f'builtins.removeAttrs ({gateway_expr}) ["packages"]',
            ]
        )
        assert gateway_result.returncode == 0, gateway_result.stderr
        gateway_render = json.loads(gateway_result.stdout)
        cases = [
            (variant, name)
            for variant in [render, gateway_render]
            for name in variant["wrapped"]
        ]
        for variant, name in cases:
            body = f"function {name}\n{variant['functions'][name]['body']}\nend\n"
            # Fish accepts this single-quote escaping. The literal arguments are
            # also compared against execution of the existing Bash bridge.
            invocation = name + " " + " ".join(shlex.quote(arg) for arg in args)
            execute(body, invocation)
            actual = json.loads(Path(env["ARGS_FILE"]).read_text())
            assert Path(env["COMMAND_FILE"]).read_text() == name.split("-")[0], name
            expected = run(
                [
                    variant["bashAliases"][name].split()[0],
                    "-c",
                    variant["bashAliases"][name] + ' "$@"',
                    "--",
                    *args,
                ],
                env=env,
            )
            assert expected.returncode == 0, expected.stderr
            assert actual == json.loads(Path(env["ARGS_FILE"]).read_text()), name
            assert actual[-len(args[1:]) :] == args[1:], (name, actual)
            if name.startswith("codex-"):
                assert actual[actual.index("-m") + 1] == args[0], (name, actual)
                assert "features.multi_agent_v2=false" in actual, (name, actual)
                provider = "llama-swap" if name == "codex-local" else "exo"
                assert "model_provider=" + json.dumps(provider) in actual, (
                    name,
                    actual,
                )
            else:
                provider = "exo" if name == "opencode-exo" else "ollama"
                assert actual[:2] == ["--model", provider + "/" + args[0]], (
                    name,
                    actual,
                )
            env["COMMAND_STATUS"] = "23"
            execute(body, invocation + "\nset -l result $status\ntest $result -eq 23")
            env["COMMAND_STATUS"] = "0"

    check("four actual Codex/OpenCode wrappers: Fish syntax, argv, status", wrapped)

    cd_body = (SOURCE / "shells/fish/functions/cd.fish").read_text()
    nested = work / "space dir"
    nested.mkdir()
    (nested / "file.txt").write_text("fixture")
    missing = work / "missing-directory"
    check(
        "Fish cd no arguments uses HOME",
        lambda: execute(
            cd_body,
            'cd\nset -l result $status\ntest $result -eq 0; and test "$PWD" = "$HOME"',
            external_git=True,
        ),
    )
    check(
        "Fish cd missing path preserves builtin failure and cwd",
        lambda: execute(
            cd_body,
            f'set -l start "$PWD"\nbuiltin cd "{missing}" 2>/dev/null\nset -l expected $status\ncd "{missing}" 2>/dev/null\nset -l actual $status\ntest $actual -eq $expected; and test "$PWD" = "$start"',
            external_git=True,
        ),
    )
    check(
        "Fish cd directory and file with spaces",
        lambda: execute(
            cd_body,
            f'cd "{nested}"\nset -l result $status\ntest $result -eq 0; and test "$PWD" = "{nested}"; or exit 1\ncd "{nested}/file.txt"\ntest "$PWD" = "{nested}"',
            external_git=True,
        ),
    )
    check(
        "Fish cd repository root and root while already there",
        lambda: execute(
            cd_body,
            f'function onefetch\nreturn 0\nend\nbuiltin cd "{repository}/nested"\ncd :/\ntest "$PWD" = "{repository}"; or exit 1\ncd :/\ntest "$PWD" = "{repository}"',
            external_git=True,
        ),
    )
    check(
        "Fish cd root outside repository fails without moving",
        lambda: execute(
            cd_body,
            'builtin cd "$HOME"\ncd :/ 2>/dev/null\nset -l result $status\ntest $result -ne 0; and test "$PWD" = "$HOME"',
            external_git=True,
        ),
    )

    git_body = (SOURCE / "shells/fish/functions/git.fish").read_text()

    def grep_status():
        native_env = env | {
            "PATH": str(Path(render["git"]).parent)
            + ":"
            + str(Path(render["perl"]).parent)
        }
        (repository / "grep fixture.txt").write_text("needle " + "x" * 700 + "\n")
        for arguments, expected in (
            (["grep", "--no-index", "needle", "--", "grep fixture.txt"], 0),
            (["grep", "--no-index", "absent", "--", "grep fixture.txt"], 1),
            (["grep", "--invalid-regression-option"], 129),
        ):
            native = run([render["git"], *arguments], env=native_env, cwd=repository)
            assert native.returncode == expected, native.stderr
            script = work / "grep.fish"
            script.write_text(
                git_body
                + "\ngit "
                + " ".join(map(shlex.quote, arguments))
                + "\nexit $status\n"
            )
            actual = run(
                [fish, "--no-config", str(script)], env=native_env, cwd=repository
            )
            assert actual.returncode == native.returncode, (
                arguments,
                actual.returncode,
                native.returncode,
            )
            if expected == 0:
                assert "...(truncated)" in actual.stdout
                assert len(actual.stdout) < len(native.stdout)

    check("Fish grep native match/no-match/error status and truncation", grep_status)

    # Newlines in caller arguments must remain data, not shell commands.
    multiline_arg = "topic with spaces\nsecond line"

    def command_aliases():
        # Git itself expands !aliases. Its nested git commands hit a recorder,
        # never a real fetch/reset/pull. All protocols are also denied.
        calls = work / "git-calls.jsonl"
        recorder = work / "git-recorder"
        recorder.mkdir()
        command = recorder / "git"
        command.write_text(
            "#!" + sys.executable + "\n"
            "import json, os, sys\n"
            "with open(os.environ['GIT_CALLS'], 'a') as log: log.write(json.dumps(sys.argv[1:]) + '\\n')\n"
            "if sys.argv[1:3] == ['remote', 'get-url']: print('https://example.invalid/repository')\n"
        )
        command.chmod(0o755)
        alias_env = env | {
            "PATH": str(recorder),
            "GIT_CALLS": str(calls),
            "GIT_ALLOW_PROTOCOL": "",
            "GIT_EXEC_PATH": str(recorder),
        }

        def invoke(name, arguments, expected):
            calls.unlink(missing_ok=True)
            result = run(
                [
                    render["git"],
                    "-c",
                    f"alias.{name}={render['commandAliases'][name]}",
                    name,
                    *arguments,
                ],
                cwd=repository,
                env=alias_env,
            )
            assert result.returncode == 0, (name, result.stderr)
            actual = [json.loads(line) for line in calls.read_text().splitlines()]
            assert actual == expected, (name, actual, expected)

        invoke("pullhead", ["topic"], [["pull", "origin", "topic"]])
        for remote, number in (
            ("origin", "42"),
            ("origin", ""),
            ("upstream", "731"),
            ("origin", multiline_arg),
        ):
            invoke(
                "fetch-pr",
                [remote] + ([number] if number else []),
                [
                    ["remote", "get-url", remote],
                    [
                        "fetch",
                        remote,
                        f"+refs/pull/{number or '*'}/head:refs/remotes/{remote}/pr/{number or '*'}",
                    ],
                ],
            )

    check(
        "Git native multiline !alias argv and inert fetch-pr refspec", command_aliases
    )

    def branch_aliases():
        remote = work / "origin"
        local = work / "checkout"
        git_env = {
            "HOME": env["HOME"],
            "PATH": str(Path(render["git"]).parent) + ":" + env["PATH"],
            "GIT_CONFIG_GLOBAL": os.devnull,
            "GIT_CONFIG_NOSYSTEM": "1",
            "GIT_ALLOW_PROTOCOL": "file",
            "GIT_TERMINAL_PROMPT": "0",
        }

        def git(*args, cwd=local, succeeds=True, answer="y"):
            result = run(
                [
                    render["git"],
                    "-c",
                    "core.hooksPath=/dev/null",
                    "-c",
                    "credential.helper=",
                    "-c",
                    "user.name=Test",
                    "-c",
                    "user.email=test@example.invalid",
                    *args,
                ],
                cwd=cwd,
                env=git_env,
                input=answer + "\n",
            )
            assert (result.returncode == 0) == succeeds, (args, result.stderr)
            return result.stdout.strip() if succeeds else result.returncode

        git("init", "-b", "main", str(remote), cwd=work)
        (remote / "file").write_text("initial\n")
        git("add", "file", cwd=remote)
        git("commit", "-m", "initial", cwd=remote)
        git("branch", "topic", cwd=remote)
        git("branch", "develop", cwd=remote)
        git("clone", remote.as_uri(), str(local), cwd=work)
        git("config", "fetch.prune", "true")
        git("config", "rebase.autoStash", "true")
        for name in [
            "default-branch",
            "pullf",
            "smash",
            "rbm",
            "rbd",
            "fix",
            "mergetest",
        ]:
            git("config", f"alias.{name}", render["commandAliases"][name])

        git("switch", "topic")
        file = local / "file"
        file.write_text("local\n")
        git("commit", "-am", "local")
        old = git("rev-parse", "HEAD")
        git("remote", "set-url", "origin", (work / "missing").as_uri())
        updates = ("pullf", "smash", "rbm", "rbd")
        fetch_error = git("fetch", "origin", succeeds=False)
        for name in updates:
            assert git(name, succeeds=False) == fetch_error
            assert git("branch", "--show-current") == "topic"
            assert git("rev-parse", "HEAD") == old
        git("remote", "set-url", "origin", remote.as_uri())
        git("pullf", multiline_arg, succeeds=False)
        git("mergetest", multiline_arg, succeeds=False)
        git("pullf", "main", succeeds=False)
        git("pullf", "topic", "main", succeeds=False)
        git("switch", "--detach")
        git("pullf", "topic", succeeds=False)
        assert not git("branch", "--show-current")
        git("switch", "topic")
        for name in updates:
            git(name, "-", succeeds=False)
            git(name, answer="n", succeeds=False)
            file.unlink()
            git(name, succeeds=False)
            assert not file.exists()
            file.write_text("staged\n")
            git("add", "file")
            git(name, succeeds=False)
            file.write_text("unstaged\n")
            git(name, succeeds=False)
            assert git("show", ":file") == "staged"
            assert file.read_text() == "unstaged\n"
            assert git("branch", "--show-current") == "topic"
            assert git("rev-parse", "topic") == old
            git("restore", "--staged", "--worktree", "file")

        (remote / "file").write_text("upstream\n")
        git("commit", "-am", "upstream", cwd=remote)
        git("fetch", "origin")
        git("mergetest", "main")
        git("mergetest", "missing", succeeds=False)
        git("merge", "origin/main", succeeds=False)
        file.write_text("resolved\n")
        git("add", "file")
        assert git("mergetest", "origin/main", succeeds=False) == 1
        assert git("rev-parse", "MERGE_HEAD") == git("rev-parse", "origin/main")
        assert git("show", ":file") == "resolved"
        assert file.read_text() == "resolved\n"
        git("merge", "--abort")

        git("branch", "-u", "origin/main")
        git("pullf")
        assert git("rev-parse", "topic") == git("rev-parse", "origin/topic")
        assert git("rev-parse", "--abbrev-ref", "@{u}") == "origin/main"
        git("fix")
        assert old in git("reflog", "show", "--format=%H", "topic")
        assert git("show", f"{old}:file") == "local"
        git("switch", "main")
        git("branch", "-m", "topic", "previous-topic")
        git("switch", "topic", cwd=remote)
        (remote / "work").write_text("feature\n")
        git("add", "work", cwd=remote)
        git("commit", "-m", "fresh", cwd=remote)
        restricted = work / "single-branch"
        git(
            "clone",
            "--single-branch",
            "-b",
            "develop",
            remote.as_uri(),
            str(restricted),
            cwd=work,
        )
        git("config", "alias.smash", render["commandAliases"]["smash"], cwd=restricted)
        git("smash", "topic", cwd=restricted)
        assert git("branch", "--show-current", cwd=restricted) == "topic"
        assert git("rev-parse", "HEAD", cwd=restricted) == git(
            "rev-parse", "HEAD", cwd=remote
        )
        assert not git("status", "--porcelain", cwd=restricted)

        git("smash", "topic")
        assert git("branch", "--show-current") == "topic"
        assert git("rev-parse", "--abbrev-ref", "@{u}") == "origin/topic"
        assert git("rev-parse", "HEAD") == git("rev-parse", "HEAD", cwd=remote)

        # Replay can overwrite ignored files even when neither tip tracks them.
        cache = local / "build cache"
        artifact = cache / "bin" / "result\nfile"
        (local / ".git/info/exclude").write_text("build cache\n")
        artifact.parent.mkdir(parents=True)
        artifact.write_text("temporary")
        git("add", "-f", cache.name)
        git("commit", "-m", "add build output")
        git("rm", "-r", cache.name)
        git("commit", "-m", "remove build output")
        destination = work / "output"
        (destination / "bin").mkdir(parents=True)
        for name, base in (("rbm", "main"), ("rbd", "develop")):
            git("switch", base, cwd=remote)
            git("commit", "--allow-empty", "-m", base, cwd=remote)
            git(name, "missing", succeeds=False)
            git("switch", "topic")
            tip = git("rev-parse", "HEAD")
            cache.symlink_to(destination)
            git(name, "topic", succeeds=False)
            assert git("rev-parse", "topic") == tip
            assert cache.readlink() == destination
            cache.unlink()
            for path in (cache, artifact, artifact / "local"):
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_text("private")
                git(name, "topic", succeeds=False)
                assert git("rev-parse", "topic") == tip
                assert path.read_text() == "private"
                path.unlink()
            artifact.rmdir()
            artifact.parent.rmdir()
            cache.rmdir()
            git(name, "topic")
            assert git("branch", "--show-current") == "topic"
            assert git("rev-parse", base) == git("rev-parse", base, cwd=remote)
            git("merge-base", "--is-ancestor", base, "topic")
            assert git("show", "topic:work") == "feature"
            tip = git("rev-parse", "topic")
            git("switch", base)
            git("commit", "--allow-empty", "-m", "local base")
            git("commit", "--allow-empty", "-m", "remote base", cwd=remote)
            git("switch", "topic")
            git(name, succeeds=False)
            assert git("rev-parse", "topic") == tip

    check("Git branch refresh, rebase, recovery and merge state", branch_aliases)

    def git_status():
        Path(env["ARGS_FILE"]).unlink(missing_ok=True)
        result = execute(
            git_body, "git commit\nset -l result $status\ntest $result -eq 0"
        )
        assert "Commit subject length:" in result.stdout, result.stderr
        assert json.loads(Path(env["ARGS_FILE"]).read_text()) == [
            "log",
            "-1",
            "--format=%s",
        ]
        env["COMMAND_STATUS"] = "23"
        result = execute(
            git_body, "git commit\nset -l result $status\ntest $result -eq 23"
        )
        assert "Commit subject length:" not in result.stdout
        assert json.loads(Path(env["ARGS_FILE"]).read_text()) == ["commit"]
        env["COMMAND_STATUS"] = "0"
        assert not Path(env["CODE_MARKER"]).exists(), (
            "git invoked the editor executable"
        )

    check("Fish git saved exit status, without invoking code", git_status)

print(
    f"{len(checks) - len(failures)}/{len(checks)} groups passed; failures: {failures}"
)
raise SystemExit(bool(failures))
