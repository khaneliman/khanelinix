import json
import sys
import unittest
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import drift


class DriftTests(unittest.TestCase):
    def test_settings_only_disclose_managed_names(self):
        live = {"extra": "private", "old": "secret", "unknown": True}
        schema = {"old": {"deprecated": True, "default": "secret"}, "gone": {}}
        keys = ["old", "gone", "unknown"]
        report = drift.settings_report(keys, live, schema)
        self.assertEqual(
            report,
            {
                "missing_from_disk": ["gone"],
                "not_in_schema": ["unknown"],
                "deprecated": ["old"],
                "matches_default": ["old"],
            },
        )
        self.assertNotIn("secret", json.dumps(report))
        self.assertEqual(
            drift.settings_report(keys, None, {}),
            {
                "missing_from_disk": None,
                "schema_unavailable": True,
            },
        )

    def test_feature_transitions_need_a_baseline(self):
        with patch.object(
            drift,
            "command",
            return_value=(
                "old  deprecated  true\nnew  stable  false\n"
                "other  stable  true\nnext  under development  false\n"
            ),
        ):
            flags = drift.features()
        live = {"old": True, "next": False}
        args = (["next", "missing"], live, flags, flags)
        self.assertIsNone(drift.feature_report(*args, None)["newly_stable_disabled"])
        report = drift.feature_report(*args, ["other"])
        self.assertEqual(report["newly_stable_disabled"], ["new"])
        self.assertEqual(report["matches_default"], ["next"])
        self.assertEqual(report["retired"], ["old"])
        self.assertEqual(report["missing_from_disk"], ["missing"])
