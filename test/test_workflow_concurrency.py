"""Guardrail unit tests for GitHub Actions workflow concurrency settings.

Ensures workflows triggered on ``push`` to ``main`` never cancel in-progress
``main`` runs, while core CI workflows still cancel superseded ``pull_request``
runs and assign unique per-run concurrency groups to non-PR events.
"""

from __future__ import annotations

import re
import sys
import unittest
from pathlib import Path
from typing import Any

REPO_ROOT = Path(__file__).resolve().parents[1]
WORKFLOWS_DIR = REPO_ROOT / ".github" / "workflows"
SCRIPTS_DIR = REPO_ROOT / "tools" / "scripts"
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

import verify_branch_ruleset as vbr  # noqa: E402

CORE_MAIN_WORKFLOWS = ("code-quality.yml", "ci-build.yml")
EXPECTED_CORE_GROUP = (
    "${{ github.workflow }}-${{ github.event.pull_request.number || github.run_id }}"
)
EXPECTED_CORE_CANCEL = "${{ github.event_name == 'pull_request' }}"

# Expressions proven to evaluate to false on `push` events targeting `refs/heads/main`.
SAFE_MAIN_PUSH_CANCEL_PATTERNS = (
    re.compile(
        r"^\$\{\{\s*github\.event_name\s*==\s*['\"]pull_request['\"]\s*\}\}$"
    ),
    re.compile(
        r"^\$\{\{\s*github\.ref\s*!=\s*['\"]refs/heads/main['\"]\s*\}\}$"
    ),
    re.compile(
        r"^\$\{\{\s*github\.ref_name\s*!=\s*['\"]main['\"]\s*\}\}$"
    ),
)


def workflow_targets_push_branch(
    workflow: dict[str, Any], target_branch: str = "main"
) -> bool:
    """Return True if a parsed workflow triggers on ``push`` to ``target_branch``."""
    triggers = workflow.get("on")
    if isinstance(triggers, str):
        return triggers == "push"
    if isinstance(triggers, list):
        return "push" in triggers
    if not isinstance(triggers, dict) or "push" not in triggers:
        return False

    push_config = triggers["push"]
    if push_config is None or not isinstance(push_config, dict):
        return True

    branches = push_config.get("branches")
    branches_ignore = push_config.get("branches-ignore")
    tags = push_config.get("tags")
    tags_ignore = push_config.get("tags-ignore")

    # In GitHub Actions, a push trigger that specifies only tags/tags-ignore
    # does not trigger on branch pushes.
    if (
        branches is None
        and branches_ignore is None
        and (tags is not None or tags_ignore is not None)
    ):
        return False

    if isinstance(branches, str):
        branches = [branches]
    if isinstance(branches, list) and branches:
        if not vbr._branch_matches_patterns(target_branch, [str(b) for b in branches]):
            return False

    if isinstance(branches_ignore, str):
        branches_ignore = [branches_ignore]
    if isinstance(branches_ignore, list) and branches_ignore:
        if vbr._branch_matches_patterns(
            target_branch, [str(b) for b in branches_ignore]
        ):
            return False

    return True


def is_safe_cancel_in_progress_for_main_push(value: Any) -> bool:
    """Return True if ``cancel-in-progress`` cannot cancel a ``push`` to ``main``."""
    if value is None or value is False:
        return True
    if value is True:
        return False
    if not isinstance(value, str):
        return False

    normalized = value.strip()
    if normalized.lower() == "false":
        return True
    if normalized.lower() == "true":
        return False

    return any(pattern.match(normalized) for pattern in SAFE_MAIN_PUSH_CANCEL_PATTERNS)


def validate_workflow_concurrency(
    workflow_name: str, workflow: dict[str, Any]
) -> list[str]:
    """Return guardrail error messages for a parsed workflow dictionary."""
    if not workflow_targets_push_branch(workflow, "main"):
        return []

    concurrency = workflow.get("concurrency")
    if not isinstance(concurrency, dict):
        return []

    cancel_in_progress = concurrency.get("cancel-in-progress")
    if not is_safe_cancel_in_progress_for_main_push(cancel_in_progress):
        return [
            f"{workflow_name}: workflow triggers on push to 'main' but sets "
            f"unsafe concurrency.cancel-in-progress={cancel_in_progress!r}; "
            "use false or `${{ github.event_name == 'pull_request' }}` so main "
            "pushes are never cancelled."
        ]

    return []


def simulate_core_concurrency(
    concurrency: dict[str, Any],
    *,
    workflow_name: str,
    event_name: str,
    run_id: int,
    pr_number: int | None = None,
) -> tuple[str, bool]:
    """Evaluate the core workflow concurrency expressions for a simulated event."""
    group_expr = str(concurrency.get("group", "")).strip()
    cancel_expr = str(concurrency.get("cancel-in-progress", "")).strip()

    if group_expr != EXPECTED_CORE_GROUP:
        raise AssertionError(
            f"Unexpected core concurrency.group expression: {group_expr!r}"
        )
    if cancel_expr != EXPECTED_CORE_CANCEL:
        raise AssertionError(
            f"Unexpected core concurrency.cancel-in-progress expression: {cancel_expr!r}"
        )

    suffix = str(pr_number) if pr_number is not None else str(run_id)
    group = f"{workflow_name}-{suffix}"
    cancel_in_progress = event_name == "pull_request"
    return group, cancel_in_progress


class WorkflowConcurrencyTests(unittest.TestCase):
    def test_no_main_push_workflow_cancels_main_pushes(self) -> None:
        workflow_files = sorted(
            path
            for path in WORKFLOWS_DIR.iterdir()
            if path.is_file() and path.suffix in {".yml", ".yaml"}
        )
        self.assertGreater(len(workflow_files), 0)

        violations: list[str] = []
        checked_main_workflows: list[str] = []
        for path in workflow_files:
            parsed = vbr.parse_workflow_yaml(path.read_text(encoding="utf-8"))
            self.assertIsInstance(parsed, dict, f"Failed to parse {path.name}")
            self.assertIn("on", parsed, f"Missing 'on' trigger in {path.name}")
            if workflow_targets_push_branch(parsed, "main"):
                checked_main_workflows.append(path.name)
            violations.extend(validate_workflow_concurrency(path.name, parsed))

        for core_file in CORE_MAIN_WORKFLOWS:
            self.assertIn(core_file, checked_main_workflows)
        self.assertEqual(violations, [], "\n".join(violations))

    def test_core_workflows_pin_per_run_groups_and_pr_only_cancellation(self) -> None:
        for filename in CORE_MAIN_WORKFLOWS:
            path = WORKFLOWS_DIR / filename
            parsed = vbr.parse_workflow_yaml(path.read_text(encoding="utf-8"))
            concurrency = parsed.get("concurrency")
            self.assertIsInstance(
                concurrency, dict, f"{filename} must define a concurrency mapping"
            )
            assert isinstance(concurrency, dict)
            self.assertEqual(concurrency.get("group"), EXPECTED_CORE_GROUP, filename)
            self.assertEqual(
                concurrency.get("cancel-in-progress"), EXPECTED_CORE_CANCEL, filename
            )

            workflow_name = str(parsed.get("name", filename))

            # Rapid consecutive pushes to main + a release tag push must get unique
            # concurrency groups and never cancel earlier runs.
            main_runs = [
                simulate_core_concurrency(
                    concurrency,
                    workflow_name=workflow_name,
                    event_name="push",
                    run_id=run_id,
                )
                for run_id in (1001, 1002, 1003, 1004)
            ]
            main_groups = [group for group, _cancel in main_runs]
            self.assertEqual(len(set(main_groups)), 4)
            self.assertTrue(all(cancel is False for _group, cancel in main_runs))

            # Iterative pushes to the same pull request share a group and cancel older runs.
            pr_run_1 = simulate_core_concurrency(
                concurrency,
                workflow_name=workflow_name,
                event_name="pull_request",
                run_id=2001,
                pr_number=42,
            )
            pr_run_2 = simulate_core_concurrency(
                concurrency,
                workflow_name=workflow_name,
                event_name="pull_request",
                run_id=2002,
                pr_number=42,
            )
            self.assertEqual(pr_run_1[0], pr_run_2[0])
            self.assertEqual(pr_run_1[0], f"{workflow_name}-42")
            self.assertTrue(pr_run_1[1])
            self.assertTrue(pr_run_2[1])

    def test_guardrail_rejects_unconditional_and_tag_only_cancellation(self) -> None:
        unconditional_yaml = """
name: Unconditional Cancel
on:
  push:
    branches: [main]
  pull_request:
    branches: [main]
concurrency:
  group: ${{ github.workflow }}-${{ github.head_ref || github.ref }}
  cancel-in-progress: true
"""
        errors = validate_workflow_concurrency(
            "bad-unconditional.yml", vbr.parse_workflow_yaml(unconditional_yaml)
        )
        self.assertEqual(len(errors), 1)
        self.assertIn("bad-unconditional.yml", errors[0])

        tag_only_guard_yaml = """
name: Tag Only Guard
on:
  push:
    branches:
      - main
    tags:
      - "v*.*.*"
concurrency:
  group: ${{ github.workflow }}-${{ github.head_ref || github.ref }}
  cancel-in-progress: ${{ !startsWith(github.ref, 'refs/tags/') }}
"""
        errors = validate_workflow_concurrency(
            "bad-tag-only.yml", vbr.parse_workflow_yaml(tag_only_guard_yaml)
        )
        self.assertEqual(len(errors), 1)
        self.assertIn("bad-tag-only.yml", errors[0])

    def test_guardrail_allows_pr_only_and_dispatch_workflows(self) -> None:
        pr_only_yaml = """
name: PR Only
on:
  pull_request:
    branches: [main]
concurrency:
  group: ${{ github.workflow }}-${{ github.event.pull_request.number || github.ref }}
  cancel-in-progress: true
"""
        self.assertEqual(
            validate_workflow_concurrency(
                "pr-only.yml", vbr.parse_workflow_yaml(pr_only_yaml)
            ),
            [],
        )

        dispatch_only_yaml = """
name: Manual Dispatch
on:
  workflow_dispatch:
concurrency:
  group: ${{ github.workflow }}-${{ github.ref }}
  cancel-in-progress: true
"""
        self.assertEqual(
            validate_workflow_concurrency(
                "dispatch.yml", vbr.parse_workflow_yaml(dispatch_only_yaml)
            ),
            [],
        )

        safe_false_yaml = """
name: Pages Deploy
on:
  push:
    branches: ["main"]
concurrency:
  group: "pages"
  cancel-in-progress: false
"""
        self.assertEqual(
            validate_workflow_concurrency(
                "pages.yml", vbr.parse_workflow_yaml(safe_false_yaml)
            ),
            [],
        )


if __name__ == "__main__":
    unittest.main()
