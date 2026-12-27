"""Select a Sesh project or linked checkout without duplicating tool windows."""

import argparse
import hashlib
import json
import os
import re
import subprocess
from pathlib import Path


def session_name(path):
    # Branches change and different repositories can have identically named checkouts.
    suffix = hashlib.sha256(os.fsencode(path)).hexdigest()[:10]
    stem = re.sub(r"[^\w-]", "_", path.name).lstrip("-")[:32] or "project"
    return f"{stem}-{suffix}"


def checkouts(root, sessions):
    paths = {}
    for item in sessions:
        if not item["Path"]:
            continue
        path = Path(item["Path"]).expanduser().resolve()
        if path.is_dir():
            paths.setdefault(
                path, item["Name"] if item["Src"] == "config" else path.name
            )

    candidates = {p.parent.parent for p in root.glob("*/.git/worktrees")}
    candidates.update(p for p in paths if (p / ".git/worktrees").is_dir())
    candidates.update(
        Path(s["Path"])
        for s in sessions
        if s["Src"] == "config" and (Path(s["Path"]) / ".git").exists()
    )
    candidates.add(Path.cwd())
    seen = set()
    for repo in sorted(candidates):
        if repo in seen:
            continue
        result = subprocess.run(
            ["git", "-C", repo, "worktree", "list", "--porcelain", "-z"],
            capture_output=True,
            check=False,
        )
        for record in result.stdout.split(b"\0\0"):
            fields = dict(
                line.partition(" ")[::2] for line in os.fsdecode(record).split("\0")
            )
            if "worktree" not in fields or "bare" in fields or "prunable" in fields:
                continue
            path = Path(fields["worktree"]).resolve()
            if path in seen or not path.is_dir():
                continue
            seen.add(path)
            branch = fields.get("branch", "").removeprefix("refs/heads/")
            project = paths.get(path, path.name)
            paths[path] = f"{project}  /  {branch or fields['HEAD'][:10]}"
    return paths


def pick(paths, sessions):
    choices = [(path, None, label) for path, label in paths.items()]
    for item in sessions:
        if item["Src"] == "tmux" and item["Path"]:
            path = Path(item["Path"]).resolve()
            name = item["Name"]
            if name != session_name(path):
                choices.append((path, name, f"tmux  /  {name}"))
    rows = [f"{i}\t{label}\t{path}" for i, (path, _, label) in enumerate(choices)]
    result = subprocess.run(
        [
            "fzf",
            "--no-multi",
            "--delimiter=\t",
            "--with-nth=2",
            "--read0",
            "--preview=printf '%s\\n' {3}",
            "--preview-window=down,2",
        ],
        input="\0".join(rows),
        text=True,
        stdout=subprocess.PIPE,
        check=False,
    )
    if result.returncode in (1, 130):
        raise SystemExit(0)
    result.check_returncode()
    return choices[int(result.stdout.split("\t", 1)[0])][:2]


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("root", type=Path)
    parser.add_argument("--zellij", action="store_true")
    parser.add_argument("path", nargs="?", type=Path)
    args = parser.parse_intermixed_args()
    if args.path:
        path = args.path.resolve(strict=True)
    else:
        sessions = json.loads(
            subprocess.check_output(["sesh", "list", "--no-cache", "--json"])
        )
        path, active = pick(checkouts(args.root, sessions), sessions)
        if active:
            os.execlp("sesh", "sesh", "connect", "--", active)
    if not args.zellij:
        os.execlp("sesh", "sesh", "connect", "--", str(path))

    name = session_name(path)
    target = "=" + name
    if subprocess.run(
        ["tmux", "has-session", "-t", target], stderr=subprocess.DEVNULL, check=False
    ).returncode:
        # Only the managed pane should disappear when Zellij detaches.
        subprocess.run(
            [
                "tmux",
                "new-session",
                "-d",
                "-s",
                name,
                "-c",
                path,
                "zellij",
                "--layout",
                "dev",
                "attach",
                "--create",
                name,
                ";",
                "set-option",
                "-p",
                "-t",
                target + ":",
                "remain-on-exit",
                "off",
            ],
            check=True,
        )
    action = "switch-client" if os.getenv("TMUX") else "attach-session"
    os.execlp("tmux", "tmux", action, "-t", target)


if __name__ == "__main__":
    main()
