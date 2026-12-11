#!/usr/bin/env python3
"""Update current-system local flake packages in independent commits."""

from __future__ import annotations

import argparse
import json
import os
import re
import subprocess
import sys
import tempfile
import textwrap
from collections.abc import Sequence
from dataclasses import dataclass, replace
from pathlib import Path

BRANCH_PACKAGES = {
    "codexbar-waybar",
    "codex-browser-use-linux-chromium",
    "colibri",
    "jj-hunk-tool",
    "lumen",
}

SKIP_PACKAGES = {
    "adv360-firmware": "source is managed by the adv360-zmk flake input",
    "avrogen": "nix-update cannot update buildDotnetGlobalTool version bindings",
    "bevy-brp-mcp": "the source update requires porting a local upstream patch",
    "cliproxyapi": "the source update also requires commit and build-date ldflags",
    "codexbar-cli": "four platform-specific release hashes require a custom updater",
    "playwright-cli": "the CLI update requires matching Chromium revision pins",
}

NIX_UPDATE_SUBJECT = re.compile(r"^(?P<package>[^:]+): (?P<old>.+) -> (?P<new>.+)$")
SOURCE_REVISION = re.compile(r'^\s*rev = "([0-9a-f]{40})";', re.MULTILINE)


@dataclass(frozen=True)
class UpdateResult:
    package: str
    status: str
    detail: str
    log_path: Path | None = None


def run(
    command: Sequence[str],
    *,
    cwd: Path,
    env: dict[str, str] | None = None,
    check: bool = False,
) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        command,
        cwd=cwd,
        env=env,
        check=check,
        capture_output=True,
        text=True,
    )


def git(
    repo: Path, *args: str, check: bool = True, env: dict[str, str] | None = None
) -> subprocess.CompletedProcess[str]:
    return run(("git", *args), cwd=repo, check=check, env=env)


def repository_root() -> Path:
    result = run(("git", "rev-parse", "--show-toplevel"), cwd=Path.cwd())
    if result.returncode != 0:
        raise RuntimeError("update-packages must run inside a Git repository")
    return Path(result.stdout.strip()).resolve()


def require_branch(repo: Path) -> str:
    branch = git(repo, "symbolic-ref", "--quiet", "HEAD", check=False)
    if branch.returncode != 0:
        raise RuntimeError("update-packages requires a checked-out branch")
    return branch.stdout.strip()


def current_system(repo: Path) -> str:
    result = run(
        ("nix", "eval", "--raw", "--impure", "--expr", "builtins.currentSystem"),
        cwd=repo,
        check=True,
    )
    return result.stdout.strip()


UPDATABLE_PACKAGES_FILTER = (
    "packages: builtins.filter"
    " (name: (packages.${name}.updateScript or true) != null)"
    " (builtins.attrNames packages)"
)


def flake_packages(repo: Path, system: str) -> list[str]:
    """List flake packages that do not opt out with a null updateScript."""
    result = run(
        (
            "nix",
            "eval",
            "--json",
            "--no-write-lock-file",
            f".#packages.{system}",
            "--apply",
            UPDATABLE_PACKAGES_FILTER,
        ),
        cwd=repo,
        check=True,
    )
    packages = json.loads(result.stdout)
    if not isinstance(packages, list) or not all(
        isinstance(item, str) for item in packages
    ):
        raise RuntimeError("flake package evaluation returned an unexpected value")
    return sorted(
        package
        for package in packages
        if (repo / "packages" / package / "package.nix").is_file()
    )


def package_path(repo: Path, package: str) -> Path:
    target = (repo / "packages" / package).resolve()
    packages_root = (repo / "packages").resolve()
    if target.parent != packages_root or not (target / "package.nix").is_file():
        raise RuntimeError(
            f"cannot map flake package {package!r} to packages/{package}"
        )
    return target


def target_changed(
    repo: Path, target: Path, *, env: dict[str, str] | None = None
) -> bool:
    relative_target = str(target.relative_to(repo))
    status = git(
        repo,
        "--no-optional-locks",
        "--literal-pathspecs",
        "status",
        "--porcelain",
        "--untracked-files=all",
        "--",
        relative_target,
        env=env,
    ).stdout
    return bool(status)


def commit_paths(
    repo: Path,
    *revs: str,
    diff_filter: str | None = None,
    env: dict[str, str] | None = None,
) -> list[str]:
    args = ["diff-tree", "--no-commit-id", "--no-renames", "--name-only", "-r", "-z"]
    if diff_filter is not None:
        args.append(f"--diff-filter={diff_filter}")
    args.extend(revs)
    paths = git(repo, *args, env=env).stdout.split("\0")
    return [path for path in paths if path]


def has_untracked_collision(
    repo: Path, target: Path, before: str, committed: str
) -> bool:
    added = commit_paths(repo, before, committed, diff_filter="A")
    if not added:
        return False
    deleted = set(commit_paths(repo, before, committed, diff_filter="D"))
    for raw in added:
        candidate = repo / raw
        if candidate.is_symlink() or candidate.exists():
            return True
        current = candidate.parent
        while current != target and target in current.parents:
            rel = current.relative_to(repo).as_posix()
            if rel not in deleted and (
                current.is_symlink() or (current.exists() and not current.is_dir())
            ):
                return True
            current = current.parent
    return False


def find_pre_commit_config(repo: Path) -> Path | None:
    candidates = [repo / ".pre-commit-config.yaml"]
    common_dir_result = git(
        repo,
        "rev-parse",
        "--path-format=absolute",
        "--git-common-dir",
        check=False,
    )
    if common_dir_result.returncode == 0:
        common_dir = Path(common_dir_result.stdout.strip())
        if common_dir.name == ".git":
            candidates.append(common_dir.parent / ".pre-commit-config.yaml")
    for candidate in candidates:
        if candidate.exists():
            return candidate.resolve()
    return None


def advance_checkout(
    repo: Path, target: Path, branch: str, before: str, committed: str, log_path: Path
) -> str | None:
    # Prepare locks HEAD and its branch and checks the base before read-tree can
    # write anything. Closing stdin without committing releases both locks.
    with (
        log_path.open("a") as log,
        subprocess.Popen(
            ("git", "update-ref", "-m", "update-packages", "--stdin"),
            cwd=repo,
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=log,
            text=True,
        ) as transaction,
    ):
        assert transaction.stdin is not None and transaction.stdout is not None
        transaction.stdin.write(f"start\nupdate HEAD {committed} {before}\nprepare\n")
        transaction.stdin.flush()
        transaction.stdout.readline()  # start acknowledgement
        if transaction.stdout.readline() != "prepare: ok\n":
            return "could not lock caller at the expected base"

        if (
            git(repo, "symbolic-ref", "--quiet", "HEAD", check=False).stdout.strip()
            != branch
        ):
            return "checked-out branch changed during the update"
        if target_changed(repo, target):
            return "package directory changed during the update"
        if has_untracked_collision(repo, target, before, committed):
            return "package directory has conflicting ignored files"

        # The two-tree merge carries forward unrelated index and worktree edits
        # and refuses to overwrite conflicting local or untracked files.
        checkout = git(repo, "read-tree", "-m", "-u", before, committed, check=False)
        if checkout.returncode:
            return f"could not apply the scoped update: {checkout.stderr.strip()}"

        transaction.communicate("commit\n")
        if transaction.returncode:
            raise RuntimeError(
                "could not advance HEAD after applying the package update; "
                f"the index and worktree may contain the scoped update (see {log_path})"
            )
    return None


def parse_nix_update_subject(subject: str) -> tuple[str, str] | None:
    match = NIX_UPDATE_SUBJECT.fullmatch(subject)
    if not match:
        return None
    return match.group("old"), match.group("new")


def commit_is_scoped_to(
    repo: Path, commit: str, target: Path, *, env: dict[str, str]
) -> bool:
    relative_target = str(target.relative_to(repo))
    paths = commit_paths(repo, commit, env=env)
    prefix = f"{relative_target}/"
    return all(path == relative_target or path.startswith(prefix) for path in paths)


def source_revision_unchanged(
    repo: Path, before: str, after: str, target: Path, *, env: dict[str, str]
) -> bool:
    package_file = str((target / "package.nix").relative_to(repo))
    revisions = []
    for commit in (before, after):
        source = git(repo, "show", f"{commit}:{package_file}", env=env).stdout
        match = SOURCE_REVISION.search(source)
        if not match:
            return False
        revisions.append(match.group(1))
    return revisions[0] == revisions[1]


def commit_message(package: str, original_subject: str) -> tuple[str, str]:
    versions = parse_nix_update_subject(original_subject)
    if versions:
        old_version, new_version = versions
        candidate = f"chore({package}): update to {new_version}"
        subject = (
            candidate if len(candidate) <= 50 else f"chore(package): update {package}"
        )
        if len(subject) > 50:
            subject = "chore(packages): update local package"
        body = textwrap.fill(
            f"Update {package} from {old_version} to {new_version}.", width=72
        )
    else:
        subject = f"chore({package}): update package"
        if len(subject) > 50:
            subject = "chore(packages): update local package"
        body = f"Refresh {package} from its configured upstream."
    return subject, body


def nix_update_environment(env: dict[str, str]) -> dict[str, str]:
    env = env.copy()
    skipped_hooks = [item for item in env.get("SKIP", "").split(",") if item]
    if "technical-writing-commit-message" not in skipped_hooks:
        skipped_hooks.append("technical-writing-commit-message")
    env["SKIP"] = ",".join(skipped_hooks)
    return env


def update_package(repo: Path, package: str, log_dir: Path) -> UpdateResult:
    if reason := SKIP_PACKAGES.get(package):
        return UpdateResult(package, "skipped", reason)

    target = package_path(repo, package)
    if target_changed(repo, target):
        return UpdateResult(
            package, "skipped", "package directory has existing changes"
        )

    branch = require_branch(repo)
    before = git(repo, "rev-parse", branch).stdout.strip()
    local_vars = git(repo, "rev-parse", "--local-env-vars").stdout.splitlines()
    env = {name: value for name, value in os.environ.items() if name not in local_vars}
    hooks = git(
        repo, "rev-parse", "--path-format=absolute", "--git-path", "hooks"
    ).stdout.strip()
    checkout_env = {
        **env,
        "GIT_CONFIG_COUNT": "1",
        "GIT_CONFIG_KEY_0": "core.hooksPath",
        "GIT_CONFIG_VALUE_0": hooks,
    }
    pre_commit_config = find_pre_commit_config(repo)
    log_path = log_dir / f"{package}.log"
    with tempfile.TemporaryDirectory(prefix="checkout-", dir=log_dir) as scratch:
        checkout = Path(scratch).resolve() / "tree"
        git(repo, "worktree", "add", "--detach", str(checkout), before, env=env)
        try:
            checkout_config = checkout / ".pre-commit-config.yaml"
            if (
                pre_commit_config is not None
                and not checkout_config.exists()
                and not checkout_config.is_symlink()
            ):
                checkout_config.symlink_to(pre_commit_config)
            outcome = prepare_update(checkout, package, before, log_path, checkout_env)
        finally:
            git(repo, "worktree", "remove", "--force", str(checkout), env=env)

    if outcome.status != "updated":
        return outcome
    committed = outcome.detail
    if error := advance_checkout(repo, target, branch, before, committed, log_path):
        return replace(outcome, status="failed", detail=error)
    return replace(outcome, detail=committed[:12])


def prepare_update(
    repo: Path, package: str, before: str, log_path: Path, env: dict[str, str]
) -> UpdateResult:
    target = package_path(repo, package)
    command = ["nix-update", "--flake", "--build", "--commit"]
    if package in BRANCH_PACKAGES:
        command.extend(("--version", "branch"))
    elif package == "blender-mcp":
        command.extend(
            ("--version", "stable", "--version-regex", r"^v([0-9]+\.[0-9]+\.[0-9]+)$")
        )
    elif package == "swarmui":
        command.extend(("--version", "unstable"))
    command.append(package)

    result = run(command, cwd=repo, env=nix_update_environment(env))
    log_path.write_text(result.stdout + result.stderr)

    if result.returncode != 0:
        return UpdateResult(
            package,
            "failed",
            f"nix-update exited with status {result.returncode}",
            log_path,
        )

    after = git(repo, "rev-parse", "HEAD", env=env).stdout.strip()
    if after == before:
        if target_changed(repo, target, env=env):
            return UpdateResult(
                package,
                "failed",
                "nix-update returned success without committing its changes",
                log_path,
            )
        return UpdateResult(package, "current", "no update available", log_path)

    parents = git(repo, "show", "-s", "--format=%P", after, env=env).stdout.split()
    if parents != [before]:
        return UpdateResult(package, "failed", "unexpected commit sequence", log_path)
    if not commit_is_scoped_to(repo, after, target, env=env):
        return UpdateResult(
            package,
            "failed",
            "nix-update committed changes outside the package directory",
            log_path,
        )

    if package in BRANCH_PACKAGES and source_revision_unchanged(
        repo, before, after, target, env=env
    ):
        return UpdateResult(
            package, "current", "upstream revision is unchanged", log_path
        )

    original_subject = git(
        repo, "show", "-s", "--format=%s", after, env=env
    ).stdout.strip()
    subject, body = commit_message(package, original_subject)
    amend = run(
        ("git", "commit", "--amend", "--only", "--message", subject, "--message", body),
        cwd=repo,
        env=env,
    )
    if amend.returncode != 0:
        log_path.write_text(
            log_path.read_text()
            + "\n--- commit amend ---\n"
            + amend.stdout
            + amend.stderr
        )
        return UpdateResult(
            package,
            "failed",
            "commit message amend failed",
            log_path,
        )

    committed, parents, tree = git(
        repo, "show", "-s", "--format=%H%n%P%n%T", "HEAD", env=env
    ).stdout.splitlines()
    expected_tree = git(repo, "rev-parse", f"{after}^{{tree}}", env=env).stdout.strip()
    if parents != before or tree != expected_tree:
        return UpdateResult(
            package, "failed", "amend changed the verified commit", log_path
        )
    return UpdateResult(package, "updated", committed, log_path)


def parse_args(argv: Sequence[str]) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Update current-system local flake packages in separate commits."
    )
    parser.add_argument(
        "packages", nargs="*", help="optional package attributes to update"
    )
    parser.add_argument(
        "--dry-run", action="store_true", help="list packages without updating"
    )
    return parser.parse_args(argv)


def print_summary(results: Sequence[UpdateResult], log_dir: Path) -> None:
    print("\nPackage update summary")
    print("=" * 22)
    for result in results:
        suffix = (
            f" ({result.log_path})"
            if result.log_path and result.status == "failed"
            else ""
        )
        print(f"{result.status:8} {result.package}: {result.detail}{suffix}")
    print(f"\nLogs: {log_dir}")


def main(argv: Sequence[str] | None = None) -> int:
    args = parse_args(argv if argv is not None else sys.argv[1:])
    try:
        repo = repository_root()
        require_branch(repo)
        system = current_system(repo)
        available = flake_packages(repo, system)
        requested = args.packages or available
        unknown = sorted(set(requested) - set(available))
        if unknown:
            raise RuntimeError(
                f"packages unavailable on {system}: {', '.join(unknown)}"
            )

        print(f"System: {system}")
        print(f"Packages: {len(requested)}")
        if args.dry_run:
            for package in requested:
                reason = SKIP_PACKAGES.get(package)
                print(f"{package}{f' (skip: {reason})' if reason else ''}")
            return 0

        cache_dir = Path(os.environ.get("XDG_CACHE_HOME") or Path.home() / ".cache")
        cache_dir.mkdir(parents=True, exist_ok=True)
        log_dir = Path(tempfile.mkdtemp(prefix="update-packages-", dir=cache_dir))
        results: list[UpdateResult] = []
        for index, package in enumerate(requested, start=1):
            print(f"[{index}/{len(requested)}] {package}")
            results.append(update_package(repo, package, log_dir))

        print_summary(results, log_dir)
        return 1 if any(result.status == "failed" for result in results) else 0
    except (RuntimeError, subprocess.CalledProcessError) as error:
        print(f"update-packages: {error}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    raise SystemExit(main())
