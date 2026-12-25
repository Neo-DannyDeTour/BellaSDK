"""Unit tests for tools/scripts/format_and_lint.py."""

from __future__ import annotations

from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

SCRIPTS_DIR = Path(__file__).resolve().parents[1]
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

import format_and_lint as runner  # noqa: E402


class TestFormatAndLintRunner(unittest.TestCase):
    """Verify requirements-lint.txt parsing, version checks, and command invocation."""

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

    def test_run_format_and_lint_executes_check_and_lint_in_order(self) -> None:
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
            (root / "requirements-lint.txt").write_text(
                "gdtoolkit==4.5.0\nruff==0.17.7\n",
                encoding="utf-8",
            )
            rc = runner.run_format_and_lint(
                root,
                which_fn=lambda name: f"/bin/{name}",
                run_fn=fake_run,
            )

        self.assertEqual(rc, 0)
        self.assertEqual(
            calls,
            [
                (["/bin/gdformat", "--version"], None),
                (["/bin/gdlint", "--version"], None),
                (["/bin/ruff", "--version"], None),
                (["/bin/gdformat", "--check", "."], str(root)),
                (["/bin/gdlint", "."], str(root)),
                ([sys.executable, "tools/scripts/check_typed_call_deferred.py"], str(root)),
                (
                    ["/bin/ruff", "check", "--select", "E4,E7,E9,F", ".github/scripts", "tools/scripts", "test"],
                    str(root),
                ),
            ],
        )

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
            (root / "requirements-lint.txt").write_text(
                "gdtoolkit==4.5.0\nruff==0.17.7\n",
                encoding="utf-8",
            )
            rc = runner.run_format_and_lint(
                root,
                which_fn=lambda name: f"/bin/{name}",
                run_fn=fake_run,
            )

        self.assertEqual(rc, 1)
        self.assertEqual(len(calls), 4)


if __name__ == "__main__":
    unittest.main()
