"""Unit tests for tools/scripts/format_and_lint.py."""

from __future__ import annotations

from contextlib import redirect_stderr, redirect_stdout
import io
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

SCRIPTS_DIR = Path(__file__).resolve().parents[1]
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

import format_and_lint as runner  # noqa: E402


def _write_valid_pin_files(
    root: Path,
    *,
    gdtoolkit_version: str = "4.5.0",
    ruff_version: str = "0.17.7",
    pre_commit_gdtoolkit_pins: tuple[str, ...] | None = None,
    pre_commit_ruff_version: str | None = None,
    constraints_ruff_version: str | None = None,
) -> None:
    """Populate requirements-lint.txt, .pre-commit-config.yaml, and constraints-ci.txt."""
    (root / "requirements-lint.txt").write_text(
        f"gdtoolkit=={gdtoolkit_version}\nruff=={ruff_version}\n",
        encoding="utf-8",
    )

    gd_pins = pre_commit_gdtoolkit_pins or (gdtoolkit_version, gdtoolkit_version)
    ruff_rev = ruff_version if pre_commit_ruff_version is None else pre_commit_ruff_version
    hook_entries = "\n".join(
        f'      - id: hook-{idx}\n        additional_dependencies: ["gdtoolkit=={pin}"]'
        for idx, pin in enumerate(gd_pins)
    )
    (root / ".pre-commit-config.yaml").write_text(
        "repos:\n"
        "  - repo: local\n"
        "    hooks:\n"
        f"{hook_entries}\n"
        "  - repo: https://github.com/astral-sh/ruff-pre-commit\n"
        f"    rev: v{ruff_rev}\n",
        encoding="utf-8",
    )

    constraints_path = root / "tools" / "video2mocap" / "constraints-ci.txt"
    constraints_path.parent.mkdir(parents=True, exist_ok=True)
    constraints_ver = ruff_version if constraints_ruff_version is None else constraints_ruff_version
    constraints_path.write_text(
        f"pytest==9.2.0\nruff=={constraints_ver}\n",
        encoding="utf-8",
    )


class TestFormatAndLintRunner(unittest.TestCase):
    """Verify requirements parsing, pin parity, version checks, and unified command invocation."""

    def test_parse_pinned_gdtoolkit_version_handles_comments_and_crlf(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            req = Path(tmp) / "requirements-lint.txt"
            req.write_bytes(b"# comment\r\ngdtoolkit==4.5.0  # pinned\r\n")
            self.assertEqual(runner.parse_pinned_gdtoolkit_version(req), "4.5.0")

    def test_parse_pinned_gdtoolkit_version_raises_when_missing(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            req = Path(tmp) / "requirements-lint.txt"
            req.write_text("ruff==0.17.7\n", encoding="utf-8")
            with self.assertRaises(runner.LintRunnerError):
                runner.parse_pinned_gdtoolkit_version(req)

    def test_verify_tool_version_raises_when_not_on_path(self) -> None:
        with self.assertRaises(runner.LintRunnerError) as ctx:
            runner.verify_tool_version("gdformat", "4.5.0", which_fn=lambda _name: None)
        self.assertIn("not installed or not on PATH", str(ctx.exception))

    def test_verify_tool_version_raises_on_mismatch(self) -> None:
        def fake_run(cmd: list[str], **_kwargs: object) -> subprocess.CompletedProcess[str]:
            return subprocess.CompletedProcess(cmd, 0, stdout="gdformat 4.3.0\r\n", stderr="")

        with self.assertRaises(runner.LintRunnerError) as ctx:
            runner.verify_tool_version(
                "gdformat",
                "4.5.0",
                which_fn=lambda name: f"/fake/{name}",
                run_fn=fake_run,
            )
        self.assertIn("version mismatch", str(ctx.exception))
        self.assertIn("4.3.0", str(ctx.exception))
        self.assertIn("4.5.0", str(ctx.exception))

    def test_verify_gdtoolkit_version_parity_passes_and_catches_mismatch(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _write_valid_pin_files(root)
            with redirect_stdout(io.StringIO()):
                runner.verify_gdtoolkit_version_parity(root, "4.5.0")

            _write_valid_pin_files(root, pre_commit_gdtoolkit_pins=("4.5.0", "4.4.0"))
            with self.assertRaises(runner.LintRunnerError) as ctx:
                runner.verify_gdtoolkit_version_parity(root, "4.5.0")
            self.assertIn("gdtoolkit version mismatch", str(ctx.exception))

            _write_valid_pin_files(root, pre_commit_gdtoolkit_pins=("4.5.0",))
            with self.assertRaises(runner.LintRunnerError) as ctx:
                runner.verify_gdtoolkit_version_parity(root, "4.5.0")
            self.assertIn("both gdformat and gdlint", str(ctx.exception))

    def test_verify_ruff_version_parity_passes_and_catches_drift(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _write_valid_pin_files(root)
            with redirect_stdout(io.StringIO()):
                runner.verify_ruff_version_parity(root, "0.17.7")

            _write_valid_pin_files(root, pre_commit_ruff_version="0.17.6")
            with self.assertRaises(runner.LintRunnerError) as ctx:
                runner.verify_ruff_version_parity(root, "0.17.7")
            self.assertIn(".pre-commit-config.yaml", str(ctx.exception))

            _write_valid_pin_files(root, constraints_ruff_version="0.17.6")
            with self.assertRaises(runner.LintRunnerError) as ctx:
                runner.verify_ruff_version_parity(root, "0.17.7")
            self.assertIn("constraints-ci.txt", str(ctx.exception))

    def test_check_tracked_ignored_files_reports_violations_and_gha_annotations(self) -> None:
        def fake_run(cmd: list[str], **_kwargs: object) -> subprocess.CompletedProcess[str]:
            return subprocess.CompletedProcess(cmd, 0, stdout="build/leak.tmp\n.godot/cache\n", stderr="")

        stderr_buf = io.StringIO()
        with redirect_stderr(stderr_buf):
            rc = runner.check_tracked_ignored_files(
                Path("/fake/repo"),
                "/bin/git",
                run_fn=fake_run,
                github_actions=True,
            )

        self.assertEqual(rc, 1)
        output = stderr_buf.getvalue()
        self.assertIn("::error file=build/leak.tmp::", output)
        self.assertIn("::error file=.godot/cache::", output)

    def test_run_format_and_lint_executes_all_23_checks_in_order(self) -> None:
        calls: list[tuple[list[str], str | None]] = []

        def fake_run(cmd: list[str], **kwargs: object) -> subprocess.CompletedProcess[str]:
            cwd = kwargs.get("cwd")
            calls.append((list(cmd), str(cwd) if cwd is not None else None))
            if cmd[-1] == "--version":
                if "ruff" in cmd[0]:
                    return subprocess.CompletedProcess(cmd, 0, stdout="ruff 0.17.7\n", stderr="")
                return subprocess.CompletedProcess(cmd, 0, stdout="tool 4.5.0\n", stderr="")
            return subprocess.CompletedProcess(cmd, 0, stdout="", stderr="")

        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _write_valid_pin_files(root)
            stdout_buf = io.StringIO()
            with redirect_stdout(stdout_buf):
                rc = runner.run_format_and_lint(
                    root,
                    which_fn=lambda name: f"/bin/{name}",
                    run_fn=fake_run,
                    github_actions=False,
                )

        self.assertEqual(rc, 0)
        self.assertIn("==> Verify GDToolkit Version Parity", stdout_buf.getvalue())
        self.assertIn("==> Verify Ruff Version Parity", stdout_buf.getvalue())

        expected_calls = [
            (["/bin/gdformat", "--version"], None),
            (["/bin/gdlint", "--version"], None),
            (["/bin/ruff", "--version"], None),
            (["/bin/git", "ls-files", "-ci", "--exclude-standard"], str(root)),
            ([sys.executable, "tools/scripts/check_godot_version_sync.py"], str(root)),
            ([sys.executable, "tools/scripts/check_docs_drift.py"], str(root)),
            (["/bin/gdformat", "--check", "."], str(root)),
            (["/bin/gdlint", "."], str(root)),
            ([sys.executable, "tools/scripts/check_typed_call_deferred.py"], str(root)),
            ([sys.executable, "tools/scripts/check_screen_texture_mipmaps.py"], str(root)),
            ([sys.executable, "tools/scripts/check_autoload_method_guards.py"], str(root)),
            ([sys.executable, "tools/scripts/check_translation_keys.py"], str(root)),
            ([sys.executable, "tools/scripts/check_autoload_signal_guards.py"], str(root)),
            ([sys.executable, "tools/scripts/check_onboarding_docs.py"], str(root)),
            ([sys.executable, "tools/scripts/check_pinned_actions.py"], str(root)),
            ([sys.executable, "tools/scripts/check_dynamic_autoload_lookups.py"], str(root)),
            (
                [
                    sys.executable,
                    "-m",
                    "unittest",
                    "discover",
                    "-s",
                    "tools/scripts/tests",
                    "-p",
                    "test_check_dynamic_autoload_lookups.py",
                    "-v",
                ],
                str(root),
            ),
            ([sys.executable, "tools/scripts/check_typed_signals.py"], str(root)),
            ([sys.executable, "tools/scripts/check_ui_translations.py"], str(root)),
            (
                [
                    sys.executable,
                    "-m",
                    "unittest",
                    "discover",
                    "-s",
                    "tools/scripts/tests",
                    "-p",
                    "test_check_ui_translations.py",
                    "-v",
                ],
                str(root),
            ),
            (
                [
                    sys.executable,
                    "-m",
                    "unittest",
                    "discover",
                    "-s",
                    "tools/scripts/tests",
                    "-p",
                    "test_check_typed_call_deferred.py",
                    "-v",
                ],
                str(root),
            ),
            ([sys.executable, "tools/scripts/check_tools_portability.py"], str(root)),
            ([sys.executable, "tools/scripts/check_deprecated_image_create.py"], str(root)),
            (
                ["/bin/ruff", "check", "--select", "E4,E7,E9,F", ".github/scripts", "tools/scripts", "test"],
                str(root),
            ),
            ([sys.executable, "tools/scripts/verify_branch_ruleset.py"], str(root)),
            (
                [sys.executable, "-m", "unittest", "discover", "-s", "test", "-p", "test_*.py", "-v"],
                str(root),
            ),
        ]
        # 3 version probes + 23 quality checks = 26 subprocess calls
        self.assertEqual(len(calls), 26)
        self.assertEqual(calls, expected_calls)

    def test_run_format_and_lint_skip_tests_omits_four_unit_test_suites(self) -> None:
        calls: list[list[str]] = []

        def fake_run(cmd: list[str], **_kwargs: object) -> subprocess.CompletedProcess[str]:
            calls.append(list(cmd))
            if cmd[-1] == "--version":
                if "ruff" in cmd[0]:
                    return subprocess.CompletedProcess(cmd, 0, stdout="ruff 0.17.7\n", stderr="")
                return subprocess.CompletedProcess(cmd, 0, stdout="tool 4.5.0\n", stderr="")
            return subprocess.CompletedProcess(cmd, 0, stdout="", stderr="")

        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _write_valid_pin_files(root)
            with redirect_stdout(io.StringIO()):
                rc = runner.run_format_and_lint(
                    root,
                    which_fn=lambda name: f"/bin/{name}",
                    run_fn=fake_run,
                    skip_tests=True,
                    github_actions=False,
                )

        self.assertEqual(rc, 0)
        # 3 version probes + 19 non-test checks = 22 subprocess calls
        self.assertEqual(len(calls), 22)
        self.assertFalse(any("unittest" in cmd for cmd in calls))

    def test_run_format_and_lint_emits_github_actions_groups(self) -> None:
        def fake_run(cmd: list[str], **_kwargs: object) -> subprocess.CompletedProcess[str]:
            if cmd[-1] == "--version":
                if "ruff" in cmd[0]:
                    return subprocess.CompletedProcess(cmd, 0, stdout="ruff 0.17.7\n", stderr="")
                return subprocess.CompletedProcess(cmd, 0, stdout="tool 4.5.0\n", stderr="")
            return subprocess.CompletedProcess(cmd, 0, stdout="", stderr="")

        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _write_valid_pin_files(root)
            stdout_buf = io.StringIO()
            with redirect_stdout(stdout_buf):
                rc = runner.run_format_and_lint(
                    root,
                    which_fn=lambda name: f"/bin/{name}",
                    run_fn=fake_run,
                    skip_tests=True,
                    github_actions=True,
                )

        self.assertEqual(rc, 0)
        output = stdout_buf.getvalue()
        self.assertIn("::group::Verify GDScript Formatting", output)
        self.assertIn("::endgroup::", output)

    def test_run_format_and_lint_stops_if_gdformat_fails(self) -> None:
        calls: list[list[str]] = []

        def fake_run(cmd: list[str], **_kwargs: object) -> subprocess.CompletedProcess[str]:
            calls.append(list(cmd))
            if cmd[-1] == "--version":
                if "ruff" in cmd[0]:
                    return subprocess.CompletedProcess(cmd, 0, stdout="ruff 0.17.7\n", stderr="")
                return subprocess.CompletedProcess(cmd, 0, stdout="tool 4.5.0\n", stderr="")
            if "--check" in cmd:
                return subprocess.CompletedProcess(cmd, 1, stdout="", stderr="")
            return subprocess.CompletedProcess(cmd, 0, stdout="", stderr="")

        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _write_valid_pin_files(root)
            with redirect_stdout(io.StringIO()):
                rc = runner.run_format_and_lint(
                    root,
                    which_fn=lambda name: f"/bin/{name}",
                    run_fn=fake_run,
                    github_actions=False,
                )

        self.assertEqual(rc, 1)
        # 3 version probes + git ls-files + godot version sync + docs drift + gdformat = 7 calls
        self.assertEqual(len(calls), 7)

    def test_parse_args_supports_skip_tests(self) -> None:
        default_args = runner.parse_args([])
        self.assertFalse(default_args.skip_tests)
        skip_args = runner.parse_args(["--skip-tests"])
        self.assertTrue(skip_args.skip_tests)


if __name__ == "__main__":
    unittest.main()
