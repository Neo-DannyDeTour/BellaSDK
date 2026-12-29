"""Unit tests for tools/scripts/verify_branch_ruleset.py."""

from __future__ import annotations

import contextlib
import copy
import io
import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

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
        self.assertNotIn("Audit Live Main Branch Ruleset", pr_checks)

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

    def test_compare_effective_branch_rules_match_and_drift(self) -> None:
        manifest_path = REPO_ROOT / ".github" / "rulesets" / "main-branch-protection.json"
        manifest = json.loads(manifest_path.read_text(encoding="utf-8"))

        effective_rules = [
            {
                **copy.deepcopy(rule),
                "ruleset_source_type": "Repository",
                "ruleset_source": "Neo-DannyDeTour/BellaSDK",
                "ruleset_id": 18296356,
            }
            for rule in manifest["rules"]
        ]
        self.assertEqual(
            vbr.compare_effective_branch_rules(manifest, effective_rules, branch="main"),
            [],
        )

        # Empty effective branch rules (e.g. ruleset exists but has no active rules).
        empty_diffs = vbr.compare_effective_branch_rules(manifest, [], branch="main")
        self.assertEqual(len(empty_diffs), 3)
        self.assertTrue(any("deletion" in d for d in empty_diffs))
        self.assertTrue(any("non_fast_forward" in d for d in empty_diffs))
        self.assertTrue(any("required_status_checks" in d for d in empty_diffs))

        # Missing one required status check from effective rules.
        partial_rules = copy.deepcopy(effective_rules)
        for rule in partial_rules:
            if rule["type"] == "required_status_checks":
                rule["parameters"]["required_status_checks"] = [
                    c
                    for c in rule["parameters"]["required_status_checks"]
                    if c["context"] != "Export (windows)"
                ]
        partial_diffs = vbr.compare_effective_branch_rules(
            manifest, partial_rules, branch="main"
        )
        self.assertEqual(len(partial_diffs), 1)
        self.assertIn("Export (windows)", partial_diffs[0])

    def test_cli_effective_rules_json_match_and_empty_drift(self) -> None:
        manifest_path = REPO_ROOT / ".github" / "rulesets" / "main-branch-protection.json"
        manifest = json.loads(manifest_path.read_text(encoding="utf-8"))

        with tempfile.TemporaryDirectory() as tmpdir:
            matching_eff = Path(tmpdir) / "effective_match.json"
            matching_eff.write_text(json.dumps(manifest["rules"]), encoding="utf-8")
            self.assertEqual(
                vbr.main(
                    [
                        "--repo-root",
                        str(REPO_ROOT),
                        "--effective-rules-json",
                        str(matching_eff),
                    ]
                ),
                0,
            )

            empty_eff = Path(tmpdir) / "effective_empty.json"
            empty_eff.write_text("[]", encoding="utf-8")
            stderr_buf = io.StringIO()
            with contextlib.redirect_stderr(stderr_buf):
                exit_code = vbr.main(
                    [
                        "--repo-root",
                        str(REPO_ROOT),
                        "--effective-rules-json",
                        str(empty_eff),
                    ]
                )
            self.assertEqual(exit_code, 1)
            self.assertIn("DRIFT:", stderr_buf.getvalue())
            self.assertIn("Effective branch rules for 'main'", stderr_buf.getvalue())

    def test_cli_check_live_verifies_ruleset_and_effective_branch_rules(self) -> None:
        manifest_path = REPO_ROOT / ".github" / "rulesets" / "main-branch-protection.json"
        manifest = json.loads(manifest_path.read_text(encoding="utf-8"))

        def fake_gh_success(cmd: list[str], **_kwargs: object) -> subprocess.CompletedProcess[str]:
            endpoint = cmd[-1]
            if endpoint == "repos/Neo-DannyDeTour/BellaSDK/rulesets/18296356":
                return subprocess.CompletedProcess(cmd, 0, stdout=json.dumps(manifest), stderr="")
            if endpoint == "repos/Neo-DannyDeTour/BellaSDK/rules/branches/main":
                return subprocess.CompletedProcess(
                    cmd, 0, stdout=json.dumps(manifest["rules"]), stderr=""
                )
            raise AssertionError(f"Unexpected endpoint: {endpoint}")

        with (
            mock.patch.dict("os.environ", {"GITHUB_ACTIONS": "true", "GH_TOKEN": "fake-token"}, clear=False),
            mock.patch.object(vbr.subprocess, "run", side_effect=fake_gh_success) as mocked_run,
        ):
            exit_code = vbr.main(["--repo-root", str(REPO_ROOT), "--check-live"])
            self.assertEqual(exit_code, 0)
            called_endpoints = [call.args[0][-1] for call in mocked_run.call_args_list]
            self.assertEqual(
                called_endpoints,
                [
                    "repos/Neo-DannyDeTour/BellaSDK/rulesets/18296356",
                    "repos/Neo-DannyDeTour/BellaSDK/rules/branches/main",
                ],
            )

        def fake_gh_empty_effective(
            cmd: list[str], **_kwargs: object
        ) -> subprocess.CompletedProcess[str]:
            endpoint = cmd[-1]
            if endpoint == "repos/Neo-DannyDeTour/BellaSDK/rulesets/18296356":
                return subprocess.CompletedProcess(cmd, 0, stdout=json.dumps(manifest), stderr="")
            if endpoint == "repos/Neo-DannyDeTour/BellaSDK/rules/branches/main":
                return subprocess.CompletedProcess(cmd, 0, stdout="[]", stderr="")
            raise AssertionError(f"Unexpected endpoint: {endpoint}")

        stderr_buf = io.StringIO()
        with (
            mock.patch.dict("os.environ", {"GITHUB_ACTIONS": "true", "GH_TOKEN": "fake-token"}, clear=False),
            mock.patch.object(vbr.subprocess, "run", side_effect=fake_gh_empty_effective),
            contextlib.redirect_stderr(stderr_buf),
        ):
            exit_code = vbr.main(["--repo-root", str(REPO_ROOT), "--check-live"])
            self.assertEqual(exit_code, 1)
            self.assertIn("DRIFT: Effective branch rules for 'main'", stderr_buf.getvalue())

    def test_cli_check_live_fails_clearly_on_missing_token_or_insufficient_permissions(
        self,
    ) -> None:
        # 1. Missing token in CI fails fast with actionable message before calling gh.
        stderr_buf = io.StringIO()
        with (
            mock.patch.dict(
                "os.environ",
                {"GITHUB_ACTIONS": "true", "GH_TOKEN": "", "GITHUB_TOKEN": ""},
                clear=False,
            ),
            mock.patch.object(vbr.subprocess, "run") as mocked_run,
            contextlib.redirect_stderr(stderr_buf),
        ):
            exit_code = vbr.main(["--repo-root", str(REPO_ROOT), "--check-live"])
            self.assertEqual(exit_code, 1)
            mocked_run.assert_not_called()
            self.assertIn("Missing GitHub read token", stderr_buf.getvalue())
            self.assertIn("RULESET_AUDIT_TOKEN", stderr_buf.getvalue())

        # 2. HTTP 403 / insufficient permissions yields actionable Administration: Read guidance.
        stderr_buf = io.StringIO()
        forbidden = subprocess.CompletedProcess(
            ["gh", "api"],
            1,
            stdout="",
            stderr="gh: Resource not accessible by integration (HTTP 403)",
        )
        with (
            mock.patch.dict("os.environ", {"GITHUB_ACTIONS": "true", "GH_TOKEN": "fake-token"}, clear=False),
            mock.patch.object(vbr.subprocess, "run", return_value=forbidden),
            contextlib.redirect_stderr(stderr_buf),
        ):
            exit_code = vbr.main(["--repo-root", str(REPO_ROOT), "--check-live"])
            self.assertEqual(exit_code, 1)
            self.assertIn("lacks permission", stderr_buf.getvalue())
            self.assertIn("Administration: Read", stderr_buf.getvalue())

        # 3. HTTP 401 / unauthenticated yields clear auth guidance.
        stderr_buf = io.StringIO()
        unauth = subprocess.CompletedProcess(
            ["gh", "api"],
            1,
            stdout="",
            stderr="To get started with GitHub CLI, please run:  gh auth login",
        )
        with (
            mock.patch.dict("os.environ", {"GITHUB_ACTIONS": "", "GH_TOKEN": ""}, clear=False),
            mock.patch.object(vbr.subprocess, "run", return_value=unauth),
            contextlib.redirect_stderr(stderr_buf),
        ):
            exit_code = vbr.main(["--repo-root", str(REPO_ROOT), "--check-live"])
            self.assertEqual(exit_code, 1)
            self.assertIn("authentication missing or invalid", stderr_buf.getvalue().lower())


if __name__ == "__main__":
    unittest.main()
