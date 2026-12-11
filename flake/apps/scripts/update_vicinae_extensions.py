#!/usr/bin/env python3

from __future__ import annotations

import argparse
import json
import re
import subprocess
import sys
from collections.abc import Sequence
from pathlib import Path

RAYCAST_REPO = "https://github.com/raycast/extensions.git"
MODULE_REL_PATH = Path("modules/home/programs/graphical/launchers/vicinae/default.nix")
REV_RE = re.compile(r'(^\s*raycastRev\s*=\s*")([0-9a-f]{40})(";\s*$)', re.MULTILINE)
ENTRY_RE = re.compile(
    r'(?P<prefix>\{\s*name = "(?P<name>[^"]+)";\s*sha256 = ")'
    r'(?P<hash>sha256-[^"]+)'
    r'(?P<middle>";\s*npmDepsHash = ")'
    r'(?P<npm_deps_hash>sha256-[^"]+)'
    r'(?P<suffix>";\s*\})',
    re.DOTALL,
)
GOT_HASH_RE = re.compile(r"got:\s*(sha256-[A-Za-z0-9+/=]+)")
GIT_IN_PROGRESS_MARKERS = (
    "MERGE_HEAD",
    "REBASE_HEAD",
    "CHERRY_PICK_HEAD",
    "REVERT_HEAD",
    "BISECT_LOG",
    "rebase-merge",
    "rebase-apply",
)


def parse_args(argv: Sequence[str] | None = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        prog="update-vicinae-extensions",
        description="Update pinned Vicinae Raycast extensions and commit the result.",
    )
    parser.add_argument(
        "--no-commit",
        action="store_true",
        help="update the Vicinae module without creating a Git commit",
    )
    return parser.parse_args(argv)


def run(
    command: list[str],
    *,
    cwd: Path | None = None,
    check: bool = True,
    capture_output: bool = True,
) -> subprocess.CompletedProcess[str]:
    result = subprocess.run(
        command,
        cwd=cwd,
        text=True,
        capture_output=capture_output,
        check=False,
    )
    if check and result.returncode != 0:
        if result.stdout:
            sys.stderr.write(result.stdout)
        if result.stderr:
            sys.stderr.write(result.stderr)
        raise SystemExit(result.returncode)
    return result


def get_repo_root() -> Path:
    print("Resolving repository root...", flush=True)
    result = run(["git", "rev-parse", "--show-toplevel"])
    return Path(result.stdout.removesuffix("\n"))


def git_in_progress(repo_root: Path) -> bool:
    git_dir = Path(
        run(
            ["git", "rev-parse", "--path-format=absolute", "--git-dir"],
            cwd=repo_root,
        ).stdout.removesuffix("\n")
    )
    return any((git_dir / marker).exists() for marker in GIT_IN_PROGRESS_MARKERS)


def resolve_target_branch(repo_root: Path) -> tuple[str, bool]:
    if git_in_progress(repo_root):
        raise SystemExit(
            "cannot commit while a Git operation is in progress "
            "(finish it first or pass --no-commit)"
        )

    symbolic = run(
        ["git", "symbolic-ref", "--quiet", "HEAD"], cwd=repo_root, check=False
    )
    if symbolic.returncode == 0:
        return symbolic.stdout.removesuffix("\n"), False

    # Colocated jj checkouts leave Git HEAD detached at the current bookmark.
    if (repo_root / ".jj").is_dir():
        branches = [
            line
            for line in run(
                [
                    "git",
                    "for-each-ref",
                    "--points-at=HEAD",
                    "--format=%(refname)",
                    "refs/heads/",
                ],
                cwd=repo_root,
            ).stdout.splitlines()
            if line
        ]
        if len(branches) == 1:
            return branches[0], True

    raise SystemExit(
        "update-vicinae-extensions requires a checked-out Git branch "
        "(switch to a branch or pass --no-commit)"
    )


def module_has_changes(repo_root: Path) -> bool:
    result = run(
        [
            "git",
            "--no-optional-locks",
            "--literal-pathspecs",
            "status",
            "--porcelain",
            "--untracked-files=all",
            "--",
            str(MODULE_REL_PATH),
        ],
        cwd=repo_root,
    )
    return bool(result.stdout.strip())


def get_current_rev(text: str) -> str:
    match = REV_RE.search(text)
    if match is None:
        raise SystemExit("failed to find raycastRev in Vicinae module")
    return match.group(2)


def get_committed_rev(repo_root: Path) -> str | None:
    result = run(
        ["git", "show", f"HEAD:{MODULE_REL_PATH.as_posix()}"],
        cwd=repo_root,
        check=False,
    )
    if result.returncode != 0:
        return None
    match = REV_RE.search(result.stdout)
    return match.group(2) if match is not None else None


def get_head_rev() -> str:
    print("Resolving latest raycast/extensions HEAD revision...", flush=True)
    result = run(["git", "ls-remote", RAYCAST_REPO, "HEAD"])
    return result.stdout.split()[0]


def get_extension_names(text: str) -> list[str]:
    return [match.group("name") for match in ENTRY_RE.finditer(text)]


def nixpkgs_bindings(repo_root: Path) -> str:
    flake_ref = json.dumps("git+" + repo_root.as_uri())
    return f"""  flake = builtins.getFlake {flake_ref};
  pkgs = import flake.inputs.nixpkgs {{ system = builtins.currentSystem; }};"""


def get_sparse_hash(repo_root: Path, name: str, rev: str) -> str:
    expr = f"""
let
{nixpkgs_bindings(repo_root)}
in
pkgs.fetchgit {{
  url = "https://github.com/raycast/extensions";
  rev = "{rev}";
  hash = pkgs.lib.fakeHash;
  sparseCheckout = [ "/extensions/{name}" ];
}}
"""
    result = run(["nix", "build", "--impure", "--no-link", "--expr", expr], check=False)
    output = f"{result.stdout}\n{result.stderr}"
    match = GOT_HASH_RE.search(output)
    if match is None:
        sys.stderr.write(output)
        raise SystemExit(f"failed to compute hash for {name}")
    return match.group(1)


def get_npm_deps_hash(repo_root: Path, name: str, rev: str, source_hash: str) -> str:
    expr = f"""
let
{nixpkgs_bindings(repo_root)}
  src = pkgs.fetchgit {{
    url = "https://github.com/raycast/extensions";
    rev = "{rev}";
    hash = "{source_hash}";
    sparseCheckout = [ "/extensions/{name}" ];
  }} + "/extensions/{name}";
in
pkgs.buildNpmPackage {{
  name = "{name}";
  inherit src;
  npmDepsHash = pkgs.lib.fakeHash;
  dontNpmBuild = true;
  installPhase = "mkdir -p $out";
}}
"""
    result = run(["nix", "build", "--impure", "--no-link", "--expr", expr], check=False)
    output = f"{result.stdout}\n{result.stderr}"
    match = GOT_HASH_RE.search(output)
    if match is None:
        sys.stderr.write(output)
        raise SystemExit(f"failed to compute npm deps hash for {name}")
    return match.group(1)


def replace_rev(text: str, rev: str) -> str:
    updated, count = REV_RE.subn(rf"\g<1>{rev}\g<3>", text, count=1)
    if count != 1:
        raise SystemExit("failed to update raycastRev in Vicinae module")
    return updated


def replace_hashes(
    text: str, source_hashes: dict[str, str], npm_deps_hashes: dict[str, str]
) -> str:
    seen: set[str] = set()

    def repl(match: re.Match[str]) -> str:
        name = match.group("name")
        source_hash = source_hashes.get(name)
        npm_deps_hash = npm_deps_hashes.get(name)
        if source_hash is None or npm_deps_hash is None:
            return match.group(0)
        seen.add(name)
        return (
            f"{match.group('prefix')}{source_hash}"
            f"{match.group('middle')}{npm_deps_hash}{match.group('suffix')}"
        )

    updated = ENTRY_RE.sub(repl, text)
    missing = [name for name in source_hashes if name not in seen]
    if missing:
        raise SystemExit(
            "failed to update inline Vicinae hashes for: " + ", ".join(sorted(missing))
        )
    return updated


def commit_message(old_rev: str, new_rev: str) -> tuple[str, str]:
    subject = "chore(vicinae): update extensions"
    if old_rev == new_rev:
        body = f"Refresh pinned Raycast extension hashes at {new_rev[:12]}."
    else:
        body = (
            f"Update pinned Raycast extensions from {old_rev[:12]} to {new_rev[:12]}."
        )
    return subject, body


def commit_module(
    repo_root: Path, branch: str, is_detached: bool, old_rev: str, new_rev: str
) -> str:
    head_before = ""
    if is_detached:
        head_before = run(["git", "rev-parse", "HEAD"], cwd=repo_root).stdout.strip()
        branch_rev = run(["git", "rev-parse", branch], cwd=repo_root).stdout.strip()
        if branch_rev != head_before:
            raise SystemExit(
                f"{branch} moved during the update; changes remain in the working tree"
            )

    subject, body = commit_message(old_rev, new_rev)
    print(f"Committing {MODULE_REL_PATH}...", flush=True)
    # Stream hook output and signing prompts directly to the terminal.
    result = run(
        [
            "git",
            "commit",
            "--only",
            "--quiet",
            "--message",
            subject,
            "--message",
            body,
            "--",
            str(MODULE_REL_PATH),
        ],
        cwd=repo_root,
        check=False,
        capture_output=False,
    )
    if result.returncode != 0:
        raise SystemExit(
            f"Updated {repo_root / MODULE_REL_PATH}, but git commit failed; "
            "changes remain in the working tree"
        )

    head_after = run(["git", "rev-parse", "HEAD"], cwd=repo_root).stdout.strip()
    if is_detached:
        advance = run(
            [
                "git",
                "update-ref",
                "-m",
                "update-vicinae-extensions",
                branch,
                head_after,
                head_before,
            ],
            cwd=repo_root,
            check=False,
        )
        if advance.returncode != 0:
            if advance.stdout:
                sys.stderr.write(advance.stdout)
            if advance.stderr:
                sys.stderr.write(advance.stderr)
            raise SystemExit(
                f"Created commit {head_after[:12]} on detached HEAD, "
                f"but failed to advance {branch}"
            )
    return head_after


def main(argv: Sequence[str] | None = None) -> None:
    args = parse_args(argv)
    repo_root = get_repo_root()
    module_path = repo_root / MODULE_REL_PATH
    print(f"Using module: {module_path}", flush=True)

    target_branch: tuple[str, bool] | None = None
    if not args.no_commit:
        target_branch = resolve_target_branch(repo_root)

    text = module_path.read_text()
    old_rev = get_current_rev(text)
    names = get_extension_names(text)
    if not names:
        raise SystemExit("no pinned extensions found in Vicinae module")
    print(f"Found {len(names)} pinned extensions in inline list", flush=True)
    rev = get_head_rev()

    print(f"Updating Vicinae Raycast extensions to {rev}", flush=True)
    source_hashes: dict[str, str] = {}
    npm_deps_hashes: dict[str, str] = {}
    for index, name in enumerate(names, start=1):
        print(
            f"[{index}/{len(names)}] Computing sparse fetch hash for extensions/{name}",
            flush=True,
        )
        source_hash = get_sparse_hash(repo_root, name, rev)
        print(
            f"[{index}/{len(names)}] Resolved source {name} -> {source_hash}",
            flush=True,
        )
        source_hashes[name] = source_hash

        print(
            f"[{index}/{len(names)}] Computing npm deps hash for extensions/{name}",
            flush=True,
        )
        npm_deps_hash = get_npm_deps_hash(repo_root, name, rev, source_hash)
        print(
            f"[{index}/{len(names)}] Resolved npm deps {name} -> {npm_deps_hash}",
            flush=True,
        )
        npm_deps_hashes[name] = npm_deps_hash

    updated = replace_hashes(replace_rev(text, rev), source_hashes, npm_deps_hashes)
    if updated == text and (target_branch is None or not module_has_changes(repo_root)):
        print(
            f"Vicinae Raycast extensions are already up to date ({rev[:12]})",
            flush=True,
        )
        return

    if module_path.read_text() != text:
        raise SystemExit(
            f"{MODULE_REL_PATH} changed during the update; aborting without overwriting"
        )
    if target_branch is not None and resolve_target_branch(repo_root) != target_branch:
        raise SystemExit(
            "checked-out branch changed during the update; aborting without committing"
        )

    if updated != text:
        print("Rewriting inline Raycast pins...", flush=True)
        module_path.write_text(updated)
        print(f"Updated {module_path}", flush=True)

    if target_branch is not None:
        if not module_has_changes(repo_root):
            print(
                f"Vicinae Raycast extensions match HEAD ({rev[:12]}); nothing to commit",
                flush=True,
            )
            return
        branch, is_detached = target_branch
        base_rev = get_committed_rev(repo_root) or old_rev
        commit_sha = commit_module(repo_root, branch, is_detached, base_rev, rev)
        branch_name = branch.removeprefix("refs/heads/")
        subject, _ = commit_message(base_rev, rev)
        print(f"Committed {commit_sha[:12]} on {branch_name}: {subject}", flush=True)


if __name__ == "__main__":
    main()
