"""Unit tests for tools/scripts/verify_branch_ruleset.py."""

from __future__ import annotations

import copy
import json
import sys
import tempfile
import unittest
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[1]
SCRIPTS_DIR = REPO_ROOT / "tools" / "scripts"
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

import verify_branch_ruleset as vbr  # noqa: E402


EXPECTED_ELEVEN_CHECKS = [
    "GDFormat & GDLint Checks",
    "Fresh-Clone Headless Boot Check",
    "GUT Headless Unit Tests",
    "Godot Asset & Leak Validation",
    "Python Video2Mocap Lint & Tests",
    "API Docs Generator Tests & MkDocs Build",
    "check-lfs",
    "Gitleaks Secret Scan",
    "Headless CPU Simulation Gate",
    "Export (linux)",
    "Export (windows)",
]


class VerifyBranchRulesetTests(unittest.TestCase):
    def test_repo_manifest_and_workflows_pass(self) -> None:
        manifest_path = REPO_ROOT / ".github" / "rulesets" / "main-branch-protection.json"
        workflows_dir = REPO_ROOT / ".github" / "workflows"

        manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
        pr_checks = vbr.discover_pr_workflow_checks(workflows_dir)
        resolved, errors = vbr.validate_ruleset_manifest(manifest, pr_checks)

        self.assertEqual(errors, [])
        self.assertEqual(resolved, EXPECTED_ELEVEN_CHECKS)
        self.assertEqual(len(resolved), 11)

        # Ensure non-PR workflows and tag-only jobs are NOT treated as PR checks.
        self.assertNotIn("build-and-deploy-docs", pr_checks)
        self.assertNotIn("Publish GitHub Release", pr_checks)
        self.assertNotIn("🧪 Run Headless GUT Test Suite", pr_checks)

        # Fork-skipped non-gating utility jobs are discovered but explicitly excluded.
        self.assertIn("label", pr_checks)
        self.assertIn("label", vbr.EXCLUDED_NON_GATING_CHECKS)
        self.assertNotIn("label", resolved)

    def test_rejects_omitted_active_pr_check(self) -> None:
        manifest_path = REPO_ROOT / ".github" / "rulesets" / "main-branch-protection.json"
        manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
        status_rule = next(
            r for r in manifest["rules"] if r["type"] == "required_status_checks"
        )
        status_rule["parameters"]["required_status_checks"] = [
            c
            for c in status_rule["parameters"]["required_status_checks"]
            if c["context"] != "GUT Headless Unit Tests"
        ]

        pr_checks = vbr.discover_pr_workflow_checks(REPO_ROOT / ".github" / "workflows")
        _resolved, errors = vbr.validate_ruleset_manifest(manifest, pr_checks)
        self.assertEqual(len(errors), 1)
        self.assertIn("GUT Headless Unit Tests", errors[0])
        self.assertIn("missing from required_status_checks", errors[0])

    def test_cli_fails_when_active_pr_check_is_omitted(self) -> None:
        manifest_path = REPO_ROOT / ".github" / "rulesets" / "main-branch-protection.json"
        manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
        status_rule = next(
            r for r in manifest["rules"] if r["type"] == "required_status_checks"
        )
        status_rule["parameters"]["required_status_checks"] = [
            c
            for c in status_rule["parameters"]["required_status_checks"]
            if c["context"] != "API Docs Generator Tests & MkDocs Build"
        ]

        with tempfile.TemporaryDirectory() as tmpdir:
            omitted_path = Path(tmpdir) / "omitted.json"
            omitted_path.write_text(json.dumps(manifest), encoding="utf-8")
            exit_code = vbr.main(
                ["--repo-root", str(REPO_ROOT), "--ruleset-file", str(omitted_path)]
            )
            self.assertEqual(exit_code, 1)

    def test_rejects_unmanifested_new_workflow_pr_check(self) -> None:
        manifest_path = REPO_ROOT / ".github" / "rulesets" / "main-branch-protection.json"
        manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
        pr_checks = vbr.discover_pr_workflow_checks(REPO_ROOT / ".github" / "workflows")
        pr_checks["New Quality Gate"] = [
            vbr.WorkflowCheck(
                context="New Quality Gate",
                workflow_file="new-gate.yml",
                job_id="quality-gate",
            )
        ]

        _resolved, errors = vbr.validate_ruleset_manifest(manifest, pr_checks)
        self.assertEqual(len(errors), 1)
        self.assertIn("New Quality Gate", errors[0])
        self.assertIn("new-gate.yml:quality-gate", errors[0])

    def test_excluded_utility_job_passes_omission_and_rejected_if_required(self) -> None:
        manifest_path = REPO_ROOT / ".github" / "rulesets" / "main-branch-protection.json"
        manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
        pr_checks = vbr.discover_pr_workflow_checks(REPO_ROOT / ".github" / "workflows")

        # Excluded utility job passes when omitted from required_status_checks.
        pr_checks["custom-helper"] = [
            vbr.WorkflowCheck(
                context="custom-helper",
                workflow_file="helper.yml",
                job_id="custom-helper",
            )
        ]
        custom_exclusions = {
            **vbr.EXCLUDED_NON_GATING_CHECKS,
            "custom-helper": "Non-gating helper workflow.",
        }
        resolved, errors = vbr.validate_ruleset_manifest(
            manifest, pr_checks, excluded_checks=custom_exclusions
        )
        self.assertEqual(errors, [])
        self.assertEqual(resolved, EXPECTED_ELEVEN_CHECKS)

        # Adding an excluded utility job (e.g., fork-skipped `label`) to required checks fails.
        status_rule = next(
            r for r in manifest["rules"] if r["type"] == "required_status_checks"
        )
        status_rule["parameters"]["required_status_checks"].append(
            {"context": "label", "integration_id": 15368}
        )
        _resolved, errors = vbr.validate_ruleset_manifest(manifest, pr_checks)
        self.assertTrue(any("label" in e and "excluded" in e for e in errors))

    def test_cli_succeeds_against_repository(self) -> None:
        exit_code = vbr.main(["--repo-root", str(REPO_ROOT)])
        self.assertEqual(exit_code, 0)

    def test_rejects_non_pr_workflow_check(self) -> None:
        manifest_path = REPO_ROOT / ".github" / "rulesets" / "main-branch-protection.json"
        manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
        status_rule = next(
            r for r in manifest["rules"] if r["type"] == "required_status_checks"
        )
        status_rule["parameters"]["required_status_checks"].append(
            {"context": "build-and-deploy-docs", "integration_id": 15368}
        )

        pr_checks = vbr.discover_pr_workflow_checks(REPO_ROOT / ".github" / "workflows")
        _resolved, errors = vbr.validate_ruleset_manifest(manifest, pr_checks)
        self.assertEqual(len(errors), 1)
        self.assertIn("build-and-deploy-docs", errors[0])

    def test_rejects_tag_only_job_check(self) -> None:
        manifest_path = REPO_ROOT / ".github" / "rulesets" / "main-branch-protection.json"
        manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
        status_rule = next(
            r for r in manifest["rules"] if r["type"] == "required_status_checks"
        )
        status_rule["parameters"]["required_status_checks"].append(
            {"context": "Publish GitHub Release", "integration_id": 15368}
        )

        pr_checks = vbr.discover_pr_workflow_checks(REPO_ROOT / ".github" / "workflows")
        _resolved, errors = vbr.validate_ruleset_manifest(manifest, pr_checks)
        self.assertEqual(len(errors), 1)
        self.assertIn("Publish GitHub Release", errors[0])

    def test_rejects_missing_rules_and_wrong_integration_id(self) -> None:
        manifest_path = REPO_ROOT / ".github" / "rulesets" / "main-branch-protection.json"
        manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
        manifest["enforcement"] = "disabled"
        manifest["rules"] = [
            r for r in manifest["rules"] if r["type"] != "non_fast_forward"
        ]
        status_rule = next(
            r for r in manifest["rules"] if r["type"] == "required_status_checks"
        )
        status_rule["parameters"]["required_status_checks"][0]["integration_id"] = 99999

        pr_checks = vbr.discover_pr_workflow_checks(REPO_ROOT / ".github" / "workflows")
        _resolved, errors = vbr.validate_ruleset_manifest(manifest, pr_checks)
        self.assertTrue(any("enforcement" in e for e in errors))
        self.assertTrue(any("non_fast_forward" in e for e in errors))
        self.assertTrue(any("integration_id=15368" in e for e in errors))

    def test_compare_rulesets_ignores_api_metadata_and_ordering(self) -> None:
        manifest_path = REPO_ROOT / ".github" / "rulesets" / "main-branch-protection.json"
        manifest = json.loads(manifest_path.read_text(encoding="utf-8"))

        live = copy.deepcopy(manifest)
        live["id"] = 18296356
        live["node_id"] = "RRS_example"
        live["source_type"] = "Repository"
        live["source"] = "Neo-DannyDeTour/BellaSDK"
        live["created_at"] = "2026-08-29T12:58:50.847Z"
        live["updated_at"] = "2026-12-22T00:00:00.000Z"
        live["rules"] = list(reversed(live["rules"]))
        for rule in live["rules"]:
            if rule["type"] == "required_status_checks":
                rule["parameters"]["required_status_checks"] = list(
                    reversed(rule["parameters"]["required_status_checks"])
                )

        self.assertEqual(vbr.compare_rulesets(manifest, live), [])

    def test_compare_rulesets_detects_empty_live_rules_drift(self) -> None:
        manifest_path = REPO_ROOT / ".github" / "rulesets" / "main-branch-protection.json"
        manifest = json.loads(manifest_path.read_text(encoding="utf-8"))

        live = {
            "id": 18296356,
            "name": "Main Branch Protection",
            "target": "branch",
            "enforcement": "active",
            "bypass_actors": [],
            "conditions": {
                "ref_name": {
                    "include": ["refs/heads/main"],
                    "exclude": [],
                }
            },
            "rules": [],
        }

        diffs = vbr.compare_rulesets(manifest, live)
        self.assertEqual(len(diffs), 3)
        self.assertTrue(any("deletion" in d for d in diffs))
        self.assertTrue(any("non_fast_forward" in d for d in diffs))
        self.assertTrue(any("required_status_checks" in d for d in diffs))

    def test_cli_live_json_drift_and_match(self) -> None:
        manifest_path = REPO_ROOT / ".github" / "rulesets" / "main-branch-protection.json"
        manifest = json.loads(manifest_path.read_text(encoding="utf-8"))

        with tempfile.TemporaryDirectory() as tmpdir:
            matching_path = Path(tmpdir) / "live_match.json"
            matching_path.write_text(json.dumps(manifest), encoding="utf-8")
            self.assertEqual(
                vbr.main(["--repo-root", str(REPO_ROOT), "--live-json", str(matching_path)]),
                0,
            )

            drifted = copy.deepcopy(manifest)
            drifted["rules"] = []
            drifted_path = Path(tmpdir) / "live_drift.json"
            drifted_path.write_text(json.dumps(drifted), encoding="utf-8")
            self.assertEqual(
                vbr.main(["--repo-root", str(REPO_ROOT), "--live-json", str(drifted_path)]),
                1,
            )


if __name__ == "__main__":
    unittest.main()
