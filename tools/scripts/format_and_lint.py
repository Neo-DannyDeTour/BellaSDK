#!/usr/bin/env python3
"""Cross-platform GDScript formatting and linting runner for BellaSDK.

Uses only the Python 3 standard library to:
1. Parse the pinned ``gdtoolkit==<version>`` requirement from ``requirements-lint.txt``.
2. Verify that ``gdformat`` and ``gdlint`` are installed on PATH and match that exact version.
3. Run ``gdformat --check .`` and ``gdlint .`` from the repository root.
"""

from __future__ import annotations

import argparse
from pathlib import Path
import re
import shutil
import subprocess
import sys
from typing import Callable, Sequence

REQUIREMENTS_FILENAME = "requirements-lint.txt"
GDTOOLKIT_PIN_RE = re.compile(r"^\s*gdtoolkit==([^\s#]+)\s*$")
TOOLS = ("gdformat", "gdlint")
RUFF_CHECK_PATHS = (".github/scripts", "tools/scripts", "test")


class LintRunnerError(RuntimeError):
    """Raised when requirements, tools, or versions are missing or mismatched."""


def default_repo_root() -> Path:
    """Return the repository root inferred from this script's location."""
    return Path(__file__).resolve().parents[2]


def parse_pinned_package_version(requirements_path: Path, package_name: str) -> str:
    """Extract a pinned ``<package_name>==<version>`` value from ``requirements-lint.txt``."""
    if not requirements_path.is_file():
        raise LintRunnerError(f"Error: {requirements_path} not found.")

    pin_re = re.compile(rf"^\s*{re.escape(package_name)}==([^\s#]+)\s*$")
    raw_text = requirements_path.read_text(encoding="utf-8")
    for raw_line in raw_text.replace("\r", "").splitlines():
        line = raw_line.split("#", 1)[0].strip()
        if not line:
            continue
        match = pin_re.match(line)
        if match:
            return match.group(1)

    raise LintRunnerError(
        f"Error: Could not find a pinned '{package_name}==<version>' entry in {requirements_path}."
    )


def parse_pinned_gdtoolkit_version(requirements_path: Path) -> str:
    """Extract the pinned ``gdtoolkit==<version>`` value from ``requirements-lint.txt``."""
    return parse_pinned_package_version(requirements_path, "gdtoolkit")


def extract_tool_version(version_output: str) -> str:
    """Return the trailing version token from ``<tool> --version`` output."""
    cleaned = version_output.replace("\r", "").strip()
    if not cleaned:
        return ""
    tokens = cleaned.split()
    return tokens[-1] if tokens else ""


def verify_tool_version(
    tool_name: str,
    expected_version: str,
    which_fn: Callable[[str], str | None] = shutil.which,
    run_fn: Callable[..., subprocess.CompletedProcess[str]] = subprocess.run,
) -> str:
    """Verify ``tool_name`` exists on PATH and matches ``expected_version``."""
    executable = which_fn(tool_name)
    if not executable:
        raise LintRunnerError(
            f"Error: '{tool_name}' is not installed or not on PATH.\n"
            "Install the pinned lint tools with: pip install -r requirements-lint.txt\n"
            "See CONTRIBUTING.md or AGENTS.md for full local setup instructions."
        )

    result = run_fn(
        [executable, "--version"],
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        check=False,
    )
    if result.returncode != 0:
        detail = (result.stdout or "").strip()
        raise LintRunnerError(
            f"Error: Failed to query '{tool_name} --version' (exit code {result.returncode})."
            + (f"\n{detail}" if detail else "")
        )

    installed_version = extract_tool_version(result.stdout or "")
    if installed_version != expected_version:
        raise LintRunnerError(
            f"Error: '{tool_name}' version mismatch (found '{installed_version}', "
            f"expected '{expected_version}' from {REQUIREMENTS_FILENAME}).\n"
            "Align your environment with: pip install -r requirements-lint.txt\n"
            "See CONTRIBUTING.md or AGENTS.md for full local setup instructions."
        )

    return executable


def run_format_and_lint(
    repo_root: Path,
    which_fn: Callable[[str], str | None] = shutil.which,
    run_fn: Callable[..., subprocess.CompletedProcess[str]] = subprocess.run,
) -> int:
    """Validate pinned lint tool versions and execute GDScript and Python repository lint checks."""
    requirements_path = repo_root / REQUIREMENTS_FILENAME
    gdtoolkit_version = parse_pinned_package_version(requirements_path, "gdtoolkit")
    ruff_version = parse_pinned_package_version(requirements_path, "ruff")

    executables: dict[str, str] = {}
    for tool_name in TOOLS:
        executables[tool_name] = verify_tool_version(
            tool_name,
            gdtoolkit_version,
            which_fn=which_fn,
            run_fn=run_fn,
        )
    executables["ruff"] = verify_tool_version(
        "ruff",
        ruff_version,
        which_fn=which_fn,
        run_fn=run_fn,
    )

    commands = (
        [executables["gdformat"], "--check", "."],
        [executables["gdlint"], "."],
        [sys.executable, "tools/scripts/check_typed_call_deferred.py"],
        [executables["ruff"], "check", "--select", "E4,E7,E9,F", *RUFF_CHECK_PATHS],
    )
    for command in commands:
        result = run_fn(command, cwd=str(repo_root), check=False)
        if result.returncode != 0:
            return int(result.returncode)

    return 0


def parse_args(argv: Sequence[str] | None = None) -> argparse.Namespace:
    """Parse CLI arguments."""
    parser = argparse.ArgumentParser(
        description=(
            "Verify installed gdformat/gdlint match requirements-lint.txt, "
            "then run 'gdformat --check .' and 'gdlint .'."
        )
    )
    parser.add_argument(
        "--repo-root",
        type=Path,
        default=None,
        help="Optional repository root override (defaults to the repo containing this script).",
    )
    return parser.parse_args(argv)


def main(argv: Sequence[str] | None = None) -> int:
    """CLI entry point."""
    args = parse_args(argv)
    repo_root = args.repo_root.resolve() if args.repo_root else default_repo_root()
    try:
        return run_format_and_lint(repo_root)
    except LintRunnerError as exc:
        print(str(exc), file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
