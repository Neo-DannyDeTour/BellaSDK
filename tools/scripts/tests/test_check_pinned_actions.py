"""Unit and repository tests for tools/scripts/check_pinned_actions.py."""

from __future__ import annotations

import contextlib
import io
import sys
import tempfile
import unittest
from pathlib import Path

SCRIPTS_DIR = Path(__file__).resolve().parents[1]
REPO_ROOT = Path(__file__).resolve().parents[3]
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

import check_pinned_actions as checker  # noqa: E402

VALID_SHA = "3d3c42e5aac5ba805825da76410c181273ba90b1"
VALID_SHA_UPPER = "4D101475D8B20A2381F78447822AC1EAB6504DD8"


class TestCheckPinnedActions(unittest.TestCase):
    """Verify detection of pinned and unpinned GitHub Actions references."""

    def _check_yaml(self, content: str, filename: str = "workflow.yml") -> list[checker.Violation]:
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / filename
            path.write_text(content, encoding="utf-8")
            return checker.check_file(path)

    def test_accepts_valid_40_hex_sha_with_and_without_comment(self) -> None:
        yaml_text = (
            "jobs:\n"
            "  build:\n"
            "    steps:\n"
            f"      - uses: actions/checkout@{VALID_SHA}\n"
            f"      - name: Attest\n"
            f"        uses: actions/attest-build-provenance@{VALID_SHA_UPPER} # v4.2.2\n"
        )
        self.assertEqual(self._check_yaml(yaml_text), [])

    def test_accepts_subpath_and_reusable_workflow_actions(self) -> None:
        yaml_text = (
            "jobs:\n"
            "  call:\n"
            f"    uses: owner/repo/.github/workflows/reusable.yml@{VALID_SHA} # v1.0.0\n"
            "  build:\n"
            "    steps:\n"
            f"      - uses: github/codeql-action/init@{VALID_SHA} # v3\n"
        )
        self.assertEqual(self._check_yaml(yaml_text), [])

    def test_accepts_local_composite_actions(self) -> None:
        yaml_text = (
            "jobs:\n"
            "  build:\n"
            "    steps:\n"
            "      - name: Setup Godot\n"
            "        uses: ./.github/actions/setup-godot-env\n"
            "      - uses: './.github/actions/custom-action' # local\n"
            '      - uses: "./.github/actions/another-action"\n'
        )
        self.assertEqual(self._check_yaml(yaml_text), [])

    def test_accepts_quoted_uses_values_with_inline_comments(self) -> None:
        yaml_text = (
            "jobs:\n"
            "  build:\n"
            "    steps:\n"
            f'      - uses: "actions/checkout@{VALID_SHA}" # v7.0.1\n'
            f"      - uses: 'actions/setup-python@{VALID_SHA}' # v7.1.0\n"
        )
        self.assertEqual(self._check_yaml(yaml_text), [])

    def test_rejects_mutable_tags_branches_short_shas_and_missing_refs(self) -> None:
        yaml_text = (
            "jobs:\n"
            "  build:\n"
            "    steps:\n"
            "      - uses: actions/checkout@v7\n"
            "      - uses: actions/setup-python@v7.1.0 # mutable tag\n"
            "      - uses: actions/attest-build-provenance@main\n"
            '      - uses: "actions/upload-artifact@cf430e0"\n'
            "      - uses: 'softprops/action-gh-release@zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz'\n"
            "      - uses: actions/checkout\n"
        )
        violations = self._check_yaml(yaml_text)
        self.assertEqual([v.line for v in violations], [4, 5, 6, 7, 8, 9])
        self.assertEqual(
            [v.target for v in violations],
            [
                "actions/checkout@v7",
                "actions/setup-python@v7.1.0",
                "actions/attest-build-provenance@main",
                "actions/upload-artifact@cf430e0",
                "softprops/action-gh-release@zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz",
                "actions/checkout",
            ],
        )

    def test_ignores_comments_and_multiline_run_blocks(self) -> None:
        yaml_text = (
            "# uses: actions/checkout@v4\n"
            "jobs:\n"
            "  build:\n"
            "    steps:\n"
            "      # - uses: actions/setup-python@v5\n"
            "      - name: Run shell script mentioning uses\n"
            "        run: |\n"
            "          echo 'uses: actions/checkout@v4'\n"
            "\n"
            "          cat << 'EOF'\n"
            "          - uses: actions/setup-python@v5\n"
            "          EOF\n"
            "      - run: >-\n"
            "          uses: actions/attest-build-provenance@v4\n"
            f"        uses: actions/checkout@{VALID_SHA} # v7.0.1\n"
            "      - name: After block scalar\n"
            "        uses: actions/checkout@v7\n"
        )
        violations = self._check_yaml(yaml_text)
        self.assertEqual(len(violations), 1)
        self.assertEqual(violations[0].line, 17)
        self.assertEqual(violations[0].target, "actions/checkout@v7")

    def test_cli_main_exit_codes_and_output(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            good_file = Path(tmp) / "good.yml"
            good_file.write_text(
                f"steps:\n  - uses: actions/checkout@{VALID_SHA} # v7.0.1\n",
                encoding="utf-8",
            )
            bad_file = Path(tmp) / "bad.yaml"
            bad_file.write_text(
                "steps:\n  - name: Checkout\n    uses: actions/checkout@v7\n",
                encoding="utf-8",
            )

            stdout_ok = io.StringIO()
            stderr_ok = io.StringIO()
            with contextlib.redirect_stdout(stdout_ok), contextlib.redirect_stderr(stderr_ok):
                rc_ok = checker.main([str(good_file)])
            self.assertEqual(rc_ok, 0)
            self.assertEqual(stderr_ok.getvalue(), "")

            stdout_bad = io.StringIO()
            stderr_bad = io.StringIO()
            with contextlib.redirect_stdout(stdout_bad), contextlib.redirect_stderr(stderr_bad):
                rc_bad = checker.main([str(bad_file)])
            self.assertEqual(rc_bad, 1)
            self.assertIn(f"{bad_file.as_posix()}:3:", stderr_bad.getvalue())
            self.assertIn("actions/checkout@v7", stderr_bad.getvalue())

    def test_repository_workflows_and_actions_are_pinned(self) -> None:
        files = checker.collect_yaml_files([], REPO_ROOT)
        self.assertGreater(len(files), 0)
        violations: list[checker.Violation] = []
        for path in files:
            violations.extend(checker.check_file(path))
        self.assertEqual(violations, [])


if __name__ == "__main__":
    unittest.main()
