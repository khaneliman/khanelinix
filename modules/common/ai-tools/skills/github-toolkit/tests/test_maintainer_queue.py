"""Contract tests for the GitHub maintainer queue mode."""

from __future__ import annotations

import json
import re
import unittest
from pathlib import Path

SKILL_ROOT = Path(__file__).resolve().parents[1]
SKILL_MD = SKILL_ROOT / "SKILL.md"
REFERENCE = SKILL_ROOT / "references" / "maintainer-queue.md"
PR_REVIEW_REFERENCE = SKILL_ROOT / "references" / "pr-review.md"
BASE_MD = SKILL_ROOT.parents[1] / "base.md"
CATALOG = SKILL_ROOT.parents[1] / "marketplace" / "catalog.json"


def read(path: Path) -> str:
    return path.read_text(encoding="utf-8")


def compact(content: str) -> str:
    return " ".join(content.split())


class MaintainerQueueRoutingContract(unittest.TestCase):
    def test_description_names_maintainer_queue_without_budget_growth(self) -> None:
        description = re.search(
            r"^description:\s*(.+)$", read(SKILL_MD), re.MULTILINE
        ).group(1)
        self.assertIn("GitHub maintainer queues", description)
        self.assertLessEqual(len(description), 249)

    def test_root_routes_queue_to_one_reference(self) -> None:
        text = read(SKILL_MD)
        self.assertIn("**maintainer-queue**", text)
        self.assertIn("[maintainer-queue.md](references/maintainer-queue.md)", text)
        self.assertTrue(REFERENCE.is_file())

    def test_base_names_queue_owner(self) -> None:
        if not BASE_MD.is_file():
            self.skipTest("repository base routing is not installed")
        self.assertIn("`github-toolkit`", compact(read(BASE_MD)))

    def test_marketplace_description_names_queue(self) -> None:
        if not CATALOG.is_file():
            self.skipTest("marketplace catalog is not installed")
        plugins = json.loads(read(CATALOG))["plugins"]
        entry = next(plugin for plugin in plugins if plugin["name"] == "github-toolkit")
        self.assertIn("GitHub queues", entry["description"])


class MaintainerQueueMethodContract(unittest.TestCase):
    def setUp(self) -> None:
        self.content = read(REFERENCE)
        self.text = compact(self.content).lower()

    def section(self, name: str, next_name: str) -> str:
        return self.content.split(name, maxsplit=1)[1].split(next_name, maxsplit=1)[0]

    def test_bounds_live_snapshot_and_reports_sampling(self) -> None:
        collect = compact(self.section("## Collect", "## Normalize")).lower()
        self.assertIn("issue_scan.py", collect)
        self.assertIn('--query "is:open"', collect)
        self.assertIn("gh pr list", collect)
        self.assertIn("is:pr is:open", collect)
        self.assertIn("incomplete_results: .incomplete_results", collect)
        self.assertIn("bounded", collect)
        self.assertIn("sampling and api limits", collect)
        self.assertIn("`total: unknown`", collect)
        self.assertRegex(
            collect,
            r"for either collector, if its request fails or "
            r"`incomplete_results` is true, report `total: unknown`",
        )
        self.assertIn("security.md", collect)

    def test_collects_policy_targeted_blockers_outside_recent_sample(self) -> None:
        collect = compact(self.section("## Collect", "## Normalize")).lower()
        self.assertIn("policy-targeted", collect)
        self.assertIn("release blockers", collect)
        self.assertIn("supported-branch breakage", collect)
        self.assertIn("deduplicate", collect)
        self.assertIn("exact policy labels", collect)
        self.assertIn("limited to the recent maintainer sample", collect)

    def test_normalizes_actionable_queue_records(self) -> None:
        normalize = self.section("## Normalize", "## Prioritize").lower()
        for field in (
            "kind",
            "number",
            "url",
            "status",
            "evidence",
            "next_action",
            "blocked_by",
            "write_authority",
        ):
            self.assertRegex(normalize, rf"(?m)^{field}$")

    def test_priority_follows_policy_and_evidence(self) -> None:
        prioritize = compact(self.section("## Prioritize", "## Route")).lower()
        self.assertIn("repository policy first", prioritize)
        self.assertIn("release blocker", prioritize)
        self.assertIn("confirmed regression", prioritize)
        self.assertIn("maintainer commitment", prioritize)
        self.assertIn("comment count is not priority", prioritize)

    def test_routes_actions_without_stealing_lifecycle(self) -> None:
        route = compact(self.section("## Route", "## Authority")).lower()
        for mode in ("issue-triage", "pr-review", "pr-feedback", "ci-fix"):
            self.assertIn(f"`{mode}`", route)
        self.assertIn("`engineering-workflow`", route)
        self.assertIn("`figure-it-out`", route)
        self.assertIn("does not own source mutation", route)
        self.assertIn("[agent-brief.md](agent-brief.md)", route)
        self.assertLess(
            route.index("`issue-triage`"), route.index("`engineering-workflow`")
        )

    def test_queue_is_read_only_and_writes_are_item_scoped(self) -> None:
        authority = compact(self.section("## Authority", "## Output")).lower()
        self.assertIn("queue mode is read-only", authority)
        self.assertIn("preview the exact write", authority)
        self.assertIn("one selected item", authority)
        self.assertIn("does not grant another", authority)

    def test_output_separates_now_waiting_and_limits(self) -> None:
        output = self.content.split("## Output", maxsplit=1)[1].lower()
        for term in (
            "act now",
            "waiting",
            "implementation-ready",
            "draft github writes",
            "sampling and api limits",
        ):
            self.assertIn(term, output)
        self.assertIn("live external state", output)
        self.assertIn("durable memory", output)


class PullRequestReviewContract(unittest.TestCase):
    def setUp(self) -> None:
        self.text = compact(read(PR_REVIEW_REFERENCE)).lower()

    def test_findings_are_current_head_and_implementation_ready(self) -> None:
        for requirement in (
            "each changed language or domain",
            "missing skill does not block review",
            "only when missing evidence or capability prevents a reliable verdict",
            "revalidate each finding against the current pr head",
            "pinned commit and exact lines",
        ):
            self.assertIn(requirement, self.text)

    def test_review_request_authorizes_pending_delivery_not_submission(self) -> None:
        root = compact(read(SKILL_MD)).lower()
        for requirement in (
            "a pr review request authorizes creating or updating",
            "pending review, not submitting it",
            "explicit chat-only, read-only, or no-post",
        ):
            self.assertIn(requirement, root)
        for requirement in (
            "without another permission question",
            "apply them under the review request's authority",
            "preserve the user's existing draft",
            "preview is an internal check, not a user approval checkpoint",
            "chat-only and read-only requests end with findings in chat and no writes",
            "deletion and published-content changes require separate authority",
        ):
            self.assertIn(requirement, self.text)
        self.assertNotIn("return draft findings by default", self.text)
        self.assertNotIn("only when user explicitly requests it", self.text)

    def test_delivery_requires_github_readback_and_ui_handoff(self) -> None:
        for requirement in (
            "read back the review and comments from github",
            "`pending` state",
            "null `submitted_at`",
            "link the pr's files changed page",
            "report the pending review id and comment count",
            "successful preview alone is not delivery",
            "report that concrete blocker and retain the prepared draft",
            "no-issues pending summary",
            "blank approval",
            "lgtm",
        ):
            self.assertIn(requirement, self.text)
        self.assertNotIn("```markdown\nno issues found.\n```", self.text)

    def test_existing_drafts_can_receive_new_findings_without_replacement(self) -> None:
        for requirement in (
            "the helper's `update` edits existing bodies",
            "`addpullrequestreviewthread`",
            "exact owned pending `pullrequestreviewid`",
            "`startline` and `startside: right`",
            "read back the new comment's id, body, and range",
            "do not create a second review or publish a standalone comment",
            "the parent owns draft delivery and readback",
        ):
            self.assertIn(requirement, self.text)

    def test_pending_mutations_are_previewed_owned_and_never_submitted(self) -> None:
        for requirement in (
            "inspect the exact review and comment ids again",
            "confirm the review is pending and owned by the current actor",
            "preview every planned mutation",
            '`expected_head_sha` and `expected_review_state: "pending"`',
            "validates both during preview and again immediately before mutation",
            "select only the exact review owned by the current actor",
            "never submit it",
        ):
            self.assertIn(requirement, self.text)

    def test_public_examples_end_with_the_applicable_suggestion(self) -> None:
        examples = dict(
            re.findall(r"(?ms)^````(\w+)\n(.*?)\n````$", read(PR_REVIEW_REFERENCE))
        )
        payload = json.loads(examples["json"])
        for body in (payload["comments"][0]["body"], examples["markdown"]):
            with self.subTest(body=body):
                intro, replacement = body.split("\n```suggestion\n")
                _, footer = replacement.split("\n```")
                self.assertTrue(intro.strip())
                self.assertFalse(footer.strip())

    def test_suggestion_blocks_are_minimal_and_preflighted(self) -> None:
        for requirement in (
            "native github `suggestion` block",
            "required, not an optional template",
            "fenced `diff` blocks, and prose-only instructions are not substitutes",
            "current head's `right` side",
            "a plain `suggestion` fence replaces that selected range",
            "no diff headers, hunk markers, or added `+`/`-` prefixes",
            "smallest contiguous diff range",
            "does not authorize replacing a surrounding",
            "do not duplicate unchanged context",
            "compare the selected lines with the proposed replacement",
            "every selected line is intentionally replaced",
            "coordinated edits that cannot be expressed in the same minimal range",
            "each in its own correctly anchored comment, including across files",
            "if github cannot anchor a required edit",
            "validate the combined change",
        ):
            self.assertIn(requirement, self.text)
        self.assertNotIn("provide a small fenced diff with file paths", self.text)


if __name__ == "__main__":
    unittest.main()
