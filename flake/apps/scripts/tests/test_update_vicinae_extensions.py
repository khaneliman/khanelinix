import stat
import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import update_vicinae_extensions as updater

OLD_REV = "a" * 40
NEW_REV = "b" * 40
SAMPLE_MODULE = f"""{{ ... }}:
let
  raycastRev = "{OLD_REV}";
in
{{
  programs.vicinae.extensions = [
    {{
      name = "demo";
      sha256 = "sha256-OLDHASH=";
      npmDepsHash = "sha256-OLDNPM=";
    }}
  ];
}}
"""


class UpdateVicinaeExtensionsTests(unittest.TestCase):
    def init_repository(self, root: Path) -> Path:
        subprocess.run(("git", "init", "--quiet", "-b", "main"), cwd=root, check=True)
        subprocess.run(
            ("git", "config", "user.name", "Updater Test"), cwd=root, check=True
        )
        subprocess.run(
            ("git", "config", "user.email", "updater@example.invalid"),
            cwd=root,
            check=True,
        )
        subprocess.run(
            ("git", "config", "commit.gpgsign", "false"), cwd=root, check=True
        )
        module_path = root / updater.MODULE_REL_PATH
        module_path.parent.mkdir(parents=True)
        module_path.write_text(SAMPLE_MODULE)
        (root / "unrelated.txt").write_text("before\n")
        subprocess.run(("git", "add", ":/"), cwd=root, check=True)
        subprocess.run(
            ("git", "commit", "--quiet", "-m", "test: baseline"),
            cwd=root,
            check=True,
        )
        return module_path

    def git_output(self, repo: Path, *args: str) -> str:
        return subprocess.run(
            ("git", *args),
            cwd=repo,
            check=True,
            capture_output=True,
            text=True,
        ).stdout

    def test_repo_root_keeps_trailing_space(self):
        result = subprocess.CompletedProcess([], 0, "/checkout with space \n", "")
        with patch.object(updater, "run", return_value=result):
            self.assertEqual(updater.get_repo_root(), Path("/checkout with space "))

    def test_hash_probes_use_same_input_and_quote_checkout(self):
        checkout = Path('/checkout with space/${literal}"#')
        rev = "a" * 40
        source_hash = "sha256-AAAA="
        npm_deps_hash = "sha256-BBBB="
        results = [
            subprocess.CompletedProcess([], 1, "", f"got: {hash_value}")
            for hash_value in (source_hash, npm_deps_hash)
        ]
        with patch.object(updater, "run", side_effect=results) as run:
            self.assertEqual(
                updater.get_sparse_hash(checkout, "demo", rev), source_hash
            )
            self.assertEqual(
                updater.get_npm_deps_hash(checkout, "demo", rev, source_hash),
                npm_deps_hash,
            )

        sparse_expr, npm_expr = [call.args[0][-1] for call in run.call_args_list]
        for expr in (sparse_expr, npm_expr):
            self.assertIn(
                'builtins.getFlake "git+file:///checkout%20with%20space/%24%7Bliteral%7D%22%23"',
                expr,
            )
            self.assertIn("import flake.inputs.nixpkgs {", expr)
        self.assertIn(f'hash = "{source_hash}";', npm_expr)

    def test_commit_message_format(self):
        for old_rev, new_rev, expected_fragment in (
            (OLD_REV, NEW_REV, f"from {OLD_REV[:12]} to {NEW_REV[:12]}"),
            (NEW_REV, NEW_REV, f"at {NEW_REV[:12]}"),
        ):
            with self.subTest(old_rev=old_rev, new_rev=new_rev):
                subject, body = updater.commit_message(old_rev, new_rev)
                self.assertEqual(subject, "chore(vicinae): update extensions")
                self.assertLessEqual(len(subject), 50)
                self.assertIn(expected_fragment, body)
                self.assertTrue(all(len(line) <= 72 for line in body.splitlines()))

    def test_main_commits_only_vicinae_module_and_preserves_unrelated_work(self):
        with tempfile.TemporaryDirectory() as temp_dir:
            repo = Path(temp_dir)
            module_path = self.init_repository(repo)
            before = self.git_output(repo, "rev-parse", "HEAD").strip()

            unrelated = repo / "unrelated.txt"
            unrelated.write_text("staged\n")
            subprocess.run(("git", "add", "unrelated.txt"), cwd=repo, check=True)
            unrelated.write_text("unstaged\n")

            with (
                patch.object(updater, "get_repo_root", return_value=repo),
                patch.object(updater, "get_head_rev", return_value=NEW_REV),
                patch.object(
                    updater, "get_sparse_hash", return_value="sha256-NEWHASH="
                ),
                patch.object(
                    updater, "get_npm_deps_hash", return_value="sha256-NEWNPM="
                ),
            ):
                updater.main([])

            after = self.git_output(repo, "rev-parse", "HEAD").strip()
            self.assertNotEqual(before, after)
            self.assertEqual(
                after, self.git_output(repo, "rev-parse", "refs/heads/main").strip()
            )
            self.assertEqual(
                "chore(vicinae): update extensions\n",
                self.git_output(repo, "show", "-s", "--format=%s", "HEAD"),
            )
            self.assertIn(
                f"from {OLD_REV[:12]} to {NEW_REV[:12]}",
                self.git_output(repo, "show", "-s", "--format=%b", "HEAD"),
            )
            self.assertEqual(
                [str(updater.MODULE_REL_PATH)],
                self.git_output(
                    repo, "diff-tree", "--no-commit-id", "--name-only", "-r", "HEAD"
                ).splitlines(),
            )
            self.assertIn(f'raycastRev = "{NEW_REV}";', module_path.read_text())
            self.assertFalse(updater.module_has_changes(repo))
            self.assertEqual("unstaged\n", unrelated.read_text())
            self.assertEqual(
                "staged\n", self.git_output(repo, "show", ":unrelated.txt")
            )

    def test_main_advances_single_branch_in_colocated_jj_repo(self):
        with tempfile.TemporaryDirectory() as temp_dir:
            repo = Path(temp_dir)
            self.init_repository(repo)
            (repo / ".jj").mkdir()
            before = self.git_output(repo, "rev-parse", "HEAD").strip()
            subprocess.run(
                ("git", "checkout", "--quiet", "--detach", before),
                cwd=repo,
                check=True,
            )

            with (
                patch.object(updater, "get_repo_root", return_value=repo),
                patch.object(updater, "get_head_rev", return_value=NEW_REV),
                patch.object(
                    updater, "get_sparse_hash", return_value="sha256-NEWHASH="
                ),
                patch.object(
                    updater, "get_npm_deps_hash", return_value="sha256-NEWNPM="
                ),
            ):
                updater.main([])

            after = self.git_output(repo, "rev-parse", "HEAD").strip()
            self.assertNotEqual(before, after)
            self.assertEqual(
                after, self.git_output(repo, "rev-parse", "refs/heads/main").strip()
            )
            self.assertEqual(
                before, self.git_output(repo, "rev-parse", "HEAD~1").strip()
            )

    def test_main_refuses_invalid_git_states_before_hashing(self):
        for case in (
            "detached-git",
            "ambiguous-jj",
            "in-progress-merge",
        ):
            with self.subTest(case=case), tempfile.TemporaryDirectory() as temp_dir:
                repo = Path(temp_dir)
                self.init_repository(repo)
                head = self.git_output(repo, "rev-parse", "HEAD").strip()
                if case == "detached-git":
                    subprocess.run(
                        ("git", "checkout", "--quiet", "--detach", head),
                        cwd=repo,
                        check=True,
                    )
                elif case == "ambiguous-jj":
                    (repo / ".jj").mkdir()
                    subprocess.run(("git", "branch", "other"), cwd=repo, check=True)
                    subprocess.run(
                        ("git", "checkout", "--quiet", "--detach", head),
                        cwd=repo,
                        check=True,
                    )
                elif case == "in-progress-merge":
                    (repo / ".git" / "MERGE_HEAD").write_text(f"{head}\n")

                with (
                    patch.object(updater, "get_repo_root", return_value=repo),
                    patch.object(updater, "get_head_rev") as get_head_rev,
                ):
                    with self.assertRaises(SystemExit):
                        updater.main([])
                    get_head_rev.assert_not_called()

    def test_main_commits_preexisting_module_changes(self):
        for pre_updated in (False, True):
            with (
                self.subTest(pre_updated=pre_updated),
                tempfile.TemporaryDirectory() as temp_dir,
            ):
                repo = Path(temp_dir)
                module_path = self.init_repository(repo)
                before = self.git_output(repo, "rev-parse", "HEAD").strip()
                if pre_updated:
                    module_path.write_text(
                        SAMPLE_MODULE.replace(OLD_REV, NEW_REV)
                        .replace("sha256-OLDHASH=", "sha256-NEWHASH=")
                        .replace("sha256-OLDNPM=", "sha256-NEWNPM=")
                    )
                else:
                    module_path.write_text(SAMPLE_MODULE + "# local note\n")

                with (
                    patch.object(updater, "get_repo_root", return_value=repo),
                    patch.object(updater, "get_head_rev", return_value=NEW_REV),
                    patch.object(
                        updater, "get_sparse_hash", return_value="sha256-NEWHASH="
                    ),
                    patch.object(
                        updater, "get_npm_deps_hash", return_value="sha256-NEWNPM="
                    ),
                ):
                    updater.main([])

                after = self.git_output(repo, "rev-parse", "HEAD").strip()
                self.assertNotEqual(before, after)
                self.assertFalse(updater.module_has_changes(repo))
                self.assertIn(
                    f"from {OLD_REV[:12]} to {NEW_REV[:12]}",
                    self.git_output(repo, "show", "-s", "--format=%b", "HEAD"),
                )
                self.assertEqual(
                    [str(updater.MODULE_REL_PATH)],
                    self.git_output(
                        repo,
                        "diff-tree",
                        "--no-commit-id",
                        "--name-only",
                        "-r",
                        "HEAD",
                    ).splitlines(),
                )

    def test_main_no_commit_updates_file_without_committing(self):
        with tempfile.TemporaryDirectory() as temp_dir:
            repo = Path(temp_dir)
            module_path = self.init_repository(repo)
            before = self.git_output(repo, "rev-parse", "HEAD").strip()
            subprocess.run(
                ("git", "checkout", "--quiet", "--detach", before),
                cwd=repo,
                check=True,
            )

            with (
                patch.object(updater, "get_repo_root", return_value=repo),
                patch.object(updater, "get_head_rev", return_value=NEW_REV),
                patch.object(
                    updater, "get_sparse_hash", return_value="sha256-NEWHASH="
                ),
                patch.object(
                    updater, "get_npm_deps_hash", return_value="sha256-NEWNPM="
                ),
            ):
                updater.main(["--no-commit"])

            self.assertEqual(before, self.git_output(repo, "rev-parse", "HEAD").strip())
            self.assertIn(f'raycastRev = "{NEW_REV}";', module_path.read_text())

    def test_main_skips_commit_when_already_up_to_date(self):
        with tempfile.TemporaryDirectory() as temp_dir:
            repo = Path(temp_dir)
            self.init_repository(repo)
            before = self.git_output(repo, "rev-parse", "HEAD").strip()

            with (
                patch.object(updater, "get_repo_root", return_value=repo),
                patch.object(updater, "get_head_rev", return_value=OLD_REV),
                patch.object(
                    updater, "get_sparse_hash", return_value="sha256-OLDHASH="
                ),
                patch.object(
                    updater, "get_npm_deps_hash", return_value="sha256-OLDNPM="
                ),
            ):
                updater.main([])

            self.assertEqual(before, self.git_output(repo, "rev-parse", "HEAD").strip())
            self.assertFalse(updater.module_has_changes(repo))

    def test_main_keeps_updated_file_when_git_commit_fails(self):
        with tempfile.TemporaryDirectory() as temp_dir:
            repo = Path(temp_dir)
            module_path = self.init_repository(repo)
            before = self.git_output(repo, "rev-parse", "HEAD").strip()

            hook = repo / ".git" / "hooks" / "pre-commit"
            hook.write_text("#!/bin/sh\nexit 1\n")
            hook.chmod(hook.stat().st_mode | stat.S_IXUSR)

            with (
                patch.object(updater, "get_repo_root", return_value=repo),
                patch.object(updater, "get_head_rev", return_value=NEW_REV),
                patch.object(
                    updater, "get_sparse_hash", return_value="sha256-NEWHASH="
                ),
                patch.object(
                    updater, "get_npm_deps_hash", return_value="sha256-NEWNPM="
                ),
                self.assertRaises(SystemExit) as ctx,
            ):
                updater.main([])

            self.assertIn("git commit failed", str(ctx.exception))
            self.assertEqual(before, self.git_output(repo, "rev-parse", "HEAD").strip())
            self.assertIn(f'raycastRev = "{NEW_REV}";', module_path.read_text())

    def test_main_aborts_if_module_changes_during_update(self):
        with tempfile.TemporaryDirectory() as temp_dir:
            repo = Path(temp_dir)
            module_path = self.init_repository(repo)
            before = self.git_output(repo, "rev-parse", "HEAD").strip()

            def mutate_during_probe(_repo: Path, _name: str, _rev: str) -> str:
                module_path.write_text(SAMPLE_MODULE + "# concurrent edit\n")
                return "sha256-NEWHASH="

            with (
                patch.object(updater, "get_repo_root", return_value=repo),
                patch.object(updater, "get_head_rev", return_value=NEW_REV),
                patch.object(
                    updater, "get_sparse_hash", side_effect=mutate_during_probe
                ),
                patch.object(
                    updater, "get_npm_deps_hash", return_value="sha256-NEWNPM="
                ),
                self.assertRaises(SystemExit) as ctx,
            ):
                updater.main([])

            self.assertIn("changed during the update", str(ctx.exception))
            self.assertEqual(before, self.git_output(repo, "rev-parse", "HEAD").strip())
            self.assertIn("# concurrent edit", module_path.read_text())


if __name__ == "__main__":
    unittest.main()
