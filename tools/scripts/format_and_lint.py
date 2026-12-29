#!/usr/bin/env python3
"""Cross-platform quality, formatting, linting, and guardrail runner for BellaSDK.

Single source of truth shared between local runs and the ``lint-and-format``
(``GDFormat & GDLint Checks``) job in ``.github/workflows/code-quality.yml``.

Uses only the Python 3 standard library to:
1. Verify installed ``gdformat``, ``gdlint``, and ``ruff`` versions match ``requirements-lint.txt``.
2. Verify ``gdtoolkit`` and ``ruff`` version pin parity across ``requirements-lint.txt``,
   ``.pre-commit-config.yaml``, and ``tools/video2mocap/constraints-ci.txt``.
3. Run all 23 CI quality checks: tracked-ignored-files, GDScript/Python linters,
   all 15 Python static guardrail scripts, and all 4 unit test suites (skippable via ``--skip-tests``).
"""

from __future__ import annotations

import argparse
from contextlib import contextmanager
from dataclasses import dataclass
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
from typing import Callable, Iterator, Sequence

REQUIREMENTS_FILENAME = "requirements-lint.txt"
PRE_COMMIT_CONFIG_FILENAME = ".pre-commit-config.yaml"
VIDEO2MOCAP_CONSTRAINTS_RELPATH = Path("tools/video2mocap/constraints-ci.txt")
GDTOOLKIT_PIN_RE = re.compile(r"^\s*gdtoolkit==([^\s#]+)\s*$")
TOOLS = ("gdformat", "gdlint")
RUFF_CHECK_PATHS = (".github/scripts", "tools/scripts", "test")


class LintRunnerError(RuntimeError):
    """Raised when requirements, tools, or versions are missing or mismatched."""


@dataclass(frozen=True)
class CheckStep:
    """A single named quality check executed by the unified runner."""

    name: str
    command: tuple[str, ...]
    is_test: bool = False


def default_repo_root() -> Path:
    """Return the repository root inferred from this script's location."""
    return Path(__file__).resolve().parents[2]


def is_github_actions() -> bool:
    """Return True when running inside GitHub Actions."""
    return os.environ.get("GITHUB_ACTIONS", "").strip().lower() == "true"


@contextmanager
def step_group(title: str, *, github_actions: bool) -> Iterator[None]:
    """Emit a clear step heading (with GitHub Actions log grouping when enabled)."""
    if github_actions:
        print(f"::group::{title}", flush=True)
    else:
        print(f"\n==> {title}", flush=True)
    try:
        yield
    finally:
        if github_actions:
            print("::endgroup::", flush=True)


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


def verify_gdtoolkit_version_parity(repo_root: Path, expected_version: str) -> None:
    """Verify ``gdtoolkit==<version>`` pins in ``.pre-commit-config.yaml`` match ``expected_version``."""
    pre_commit_path = repo_root / PRE_COMMIT_CONFIG_FILENAME
    if not pre_commit_path.is_file():
        raise LintRunnerError(f"ERROR: Missing {PRE_COMMIT_CONFIG_FILENAME}")

    pre_commit_text = pre_commit_path.read_text(encoding="utf-8")
    hook_pins = re.findall(r"gdtoolkit==([^\s\"'\]]+)", pre_commit_text)
    if len(hook_pins) < 2:
        raise LintRunnerError(
            f"ERROR: Expected pinned 'gdtoolkit=={expected_version}' for both gdformat and gdlint "
            f"in {PRE_COMMIT_CONFIG_FILENAME}, found {hook_pins}"
        )

    mismatches = [pin for pin in hook_pins if pin != expected_version]
    if mismatches:
        raise LintRunnerError(
            f"ERROR: gdtoolkit version mismatch between {REQUIREMENTS_FILENAME} ({expected_version}) "
            f"and {PRE_COMMIT_CONFIG_FILENAME} ({hook_pins})"
        )

    print(
        f"Verified gdtoolkit=={expected_version} parity across "
        f"{REQUIREMENTS_FILENAME} and {PRE_COMMIT_CONFIG_FILENAME}.",
        flush=True,
    )


def verify_ruff_version_parity(repo_root: Path, expected_version: str) -> None:
    """Verify ``ruff`` version pins match across requirements, pre-commit, and video2mocap constraints."""
    pre_commit_path = repo_root / PRE_COMMIT_CONFIG_FILENAME
    if not pre_commit_path.is_file():
        raise LintRunnerError(f"ERROR: Missing {PRE_COMMIT_CONFIG_FILENAME}")

    pre_commit_text = pre_commit_path.read_text(encoding="utf-8")
    hook_match = re.search(
        r"repo:\s*https://github\.com/astral-sh/ruff-pre-commit\s*\r?\n\s*rev:\s*v?([^\s#]+)",
        pre_commit_text,
    )
    if not hook_match:
        raise LintRunnerError(
            f"ERROR: Missing pinned ruff-pre-commit rev 'v{expected_version}' "
            f"in {PRE_COMMIT_CONFIG_FILENAME}"
        )

    pre_commit_ver = hook_match.group(1)
    if pre_commit_ver != expected_version:
        raise LintRunnerError(
            f"ERROR: ruff version mismatch between {REQUIREMENTS_FILENAME} ({expected_version}) "
            f"and {PRE_COMMIT_CONFIG_FILENAME} ({pre_commit_ver})"
        )

    constraints_path = repo_root / VIDEO2MOCAP_CONSTRAINTS_RELPATH
    if not constraints_path.is_file():
        raise LintRunnerError(f"ERROR: Missing {VIDEO2MOCAP_CONSTRAINTS_RELPATH.as_posix()}")

    constraints_text = constraints_path.read_text(encoding="utf-8")
    constraints_match = re.search(r"^\s*ruff==([^\s#]+)", constraints_text, re.MULTILINE)
    if not constraints_match:
        raise LintRunnerError(
            f"ERROR: Missing exact 'ruff==<version>' pin in {VIDEO2MOCAP_CONSTRAINTS_RELPATH.as_posix()}"
        )

    constraints_ver = constraints_match.group(1)
    if constraints_ver != expected_version:
        raise LintRunnerError(
            f"ERROR: ruff version mismatch between {REQUIREMENTS_FILENAME} ({expected_version}) "
            f"and {VIDEO2MOCAP_CONSTRAINTS_RELPATH.as_posix()} ({constraints_ver})"
        )

    print(
        f"Verified ruff=={expected_version} parity across {REQUIREMENTS_FILENAME}, "
        f"{PRE_COMMIT_CONFIG_FILENAME}, and {VIDEO2MOCAP_CONSTRAINTS_RELPATH.as_posix()}.",
        flush=True,
    )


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


def check_tracked_ignored_files(
    repo_root: Path,
    git_executable: str,
    run_fn: Callable[..., subprocess.CompletedProcess[str]] = subprocess.run,
    *,
    github_actions: bool = False,
) -> int:
    """Fail if any Git-tracked files match ``.gitignore`` rules."""
    result = run_fn(
        [git_executable, "ls-files", "-ci", "--exclude-standard"],
        cwd=str(repo_root),
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
        check=False,
    )
    if result.returncode != 0:
        detail = (result.stderr or result.stdout or "").strip()
        print(
            f"Error: 'git ls-files -ci --exclude-standard' failed (exit code {result.returncode})."
            + (f"\n{detail}" if detail else ""),
            file=sys.stderr,
        )
        return int(result.returncode)

    ignored_tracked = [
        line.strip()
        for line in (result.stdout or "").replace("\r", "").splitlines()
        if line.strip()
    ]
    if ignored_tracked:
        print("Error: Found tracked files that match .gitignore rules:", file=sys.stderr)
        for file_path in ignored_tracked:
            if github_actions:
                print(
                    f"::error file={file_path}::Tracked file '{file_path}' matches .gitignore rules.",
                    file=sys.stderr,
                )
            print(f"  - {file_path}", file=sys.stderr)
        print("", file=sys.stderr)
        print(
            "To fix this, untrack the file(s) with 'git rm --cached <path>' "
            "(or 'git rm <path>' to delete) or update .gitignore if the file should be tracked.",
            file=sys.stderr,
        )
        return 1

    print("No tracked ignored files found.", flush=True)
    return 0


def build_check_steps(
    executables: dict[str, str],
    python_executable: str = sys.executable,
    *,
    skip_tests: bool = False,
) -> list[CheckStep]:
    """Return the ordered list of subprocess quality checks matching ``code-quality.yml``."""
    steps = [
        CheckStep(
            "Verify Godot Version Sync",
            (python_executable, "tools/scripts/check_godot_version_sync.py"),
        ),
        CheckStep(
            "Verify Documentation Drift",
            (python_executable, "tools/scripts/check_docs_drift.py"),
        ),
        CheckStep(
            "Verify GDScript Formatting",
            (executables["gdformat"], "--check", "."),
        ),
        CheckStep(
            "Run GDLint",
            (executables["gdlint"], "."),
        ),
        CheckStep(
            "Verify Typed Callable.call_deferred() Usage",
            (python_executable, "tools/scripts/check_typed_call_deferred.py"),
        ),
        CheckStep(
            "Verify Screen Texture Mipmap Usage",
            (python_executable, "tools/scripts/check_screen_texture_mipmaps.py"),
        ),
        CheckStep(
            "Verify No Redundant Autoload Method Guards",
            (python_executable, "tools/scripts/check_autoload_method_guards.py"),
        ),
        CheckStep(
            "Verify Translation Keys",
            (python_executable, "tools/scripts/check_translation_keys.py"),
        ),
        CheckStep(
            "Verify No Redundant Autoload Signal Guards",
            (python_executable, "tools/scripts/check_autoload_signal_guards.py"),
        ),
        CheckStep(
            "Verify Onboarding Documentation",
            (python_executable, "tools/scripts/check_onboarding_docs.py"),
        ),
        CheckStep(
            "Verify Pinned GitHub Actions",
            (python_executable, "tools/scripts/check_pinned_actions.py"),
        ),
        CheckStep(
            "Verify No Dynamic Autoload Root Lookups",
            (python_executable, "tools/scripts/check_dynamic_autoload_lookups.py"),
        ),
        CheckStep(
            "Run Dynamic Autoload Checker Unit Tests",
            (
                python_executable,
                "-m",
                "unittest",
                "discover",
                "-s",
                "tools/scripts/tests",
                "-p",
                "test_check_dynamic_autoload_lookups.py",
                "-v",
            ),
            is_test=True,
        ),
        CheckStep(
            "Verify Typed Godot 4 Signal API Usage",
            (python_executable, "tools/scripts/check_typed_signals.py"),
        ),
        CheckStep(
            "Verify UI Translation Key Coverage",
            (python_executable, "tools/scripts/check_ui_translations.py"),
        ),
        CheckStep(
            "Run UI Translation Checker Unit Tests",
            (
                python_executable,
                "-m",
                "unittest",
                "discover",
                "-s",
                "tools/scripts/tests",
                "-p",
                "test_check_ui_translations.py",
                "-v",
            ),
            is_test=True,
        ),
        CheckStep(
            "Run Typed Callable Checker Unit Tests",
            (
                python_executable,
                "-m",
                "unittest",
                "discover",
                "-s",
                "tools/scripts/tests",
                "-p",
                "test_check_typed_call_deferred.py",
                "-v",
            ),
            is_test=True,
        ),
        CheckStep(
            "Verify Portability in tools/, addons/, and levels/ (No Hardcoded Author Paths)",
            (python_executable, "tools/scripts/check_tools_portability.py"),
        ),
        CheckStep(
            "Verify No Deprecated Image.create() Usage",
            (python_executable, "tools/scripts/check_deprecated_image_create.py"),
        ),
        CheckStep(
            "Lint Python Repository Scripts",
            (executables["ruff"], "check", "--select", "E4,E7,E9,F", *RUFF_CHECK_PATHS),
        ),
        CheckStep(
            "Audit Main Branch Protection Ruleset",
            (python_executable, "tools/scripts/verify_branch_ruleset.py"),
        ),
        CheckStep(
            "Run Python Script Guardrail Unit Tests",
            (
                python_executable,
                "-m",
                "unittest",
                "discover",
                "-s",
                "test",
                "-p",
                "test_*.py",
                "-v",
            ),
            is_test=True,
        ),
    ]
    if skip_tests:
        return [step for step in steps if not step.is_test]
    return steps


def run_format_and_lint(
    repo_root: Path,
    which_fn: Callable[[str], str | None] = shutil.which,
    run_fn: Callable[..., subprocess.CompletedProcess[str]] = subprocess.run,
    *,
    skip_tests: bool = False,
    github_actions: bool | None = None,
) -> int:
    """Validate pinned lint tools and execute all CI quality checks."""
    in_gha = is_github_actions() if github_actions is None else github_actions
    requirements_path = repo_root / REQUIREMENTS_FILENAME
    gdtoolkit_version = parse_pinned_package_version(requirements_path, "gdtoolkit")
    ruff_version = parse_pinned_package_version(requirements_path, "ruff")

    executables: dict[str, str] = {}
    with step_group("Verify Installed Lint Tool Versions", github_actions=in_gha):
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
        git_executable = which_fn("git")
        if not git_executable:
            raise LintRunnerError("Error: 'git' is not installed or not on PATH.")
        executables["git"] = git_executable
        print(
            f"Verified installed tools: gdformat=={gdtoolkit_version}, "
            f"gdlint=={gdtoolkit_version}, ruff=={ruff_version}.",
            flush=True,
        )

    with step_group("Verify GDToolkit Version Parity", github_actions=in_gha):
        verify_gdtoolkit_version_parity(repo_root, gdtoolkit_version)

    with step_group("Verify Ruff Version Parity", github_actions=in_gha):
        verify_ruff_version_parity(repo_root, ruff_version)

    with step_group("Check for Tracked Ignored Files", github_actions=in_gha):
        rc = check_tracked_ignored_files(
            repo_root,
            executables["git"],
            run_fn=run_fn,
            github_actions=in_gha,
        )
        if rc != 0:
            return rc

    steps = build_check_steps(executables, skip_tests=skip_tests)
    for step in steps:
        with step_group(step.name, github_actions=in_gha):
            result = run_fn(list(step.command), cwd=str(repo_root), check=False)
            if result.returncode != 0:
                return int(result.returncode)

    return 0


def parse_args(argv: Sequence[str] | None = None) -> argparse.Namespace:
    """Parse CLI arguments."""
    parser = argparse.ArgumentParser(
        description=(
            "Run all BellaSDK lint-and-format quality checks (tool version and pin parity, "
            "tracked-ignored-files, GDScript/Python linters, all 15 static guardrails, "
            "and 4 unit test suites)."
        )
    )
    parser.add_argument(
        "--repo-root",
        type=Path,
        default=None,
        help="Optional repository root override (defaults to the repo containing this script).",
    )
    parser.add_argument(
        "--skip-tests",
        action="store_true",
        help="Skip the 4 Python unit test suites for faster local lint iteration.",
    )
    return parser.parse_args(argv)


def main(argv: Sequence[str] | None = None) -> int:
    """CLI entry point."""
    args = parse_args(argv)
    repo_root = args.repo_root.resolve() if args.repo_root else default_repo_root()
    try:
        return run_format_and_lint(repo_root, skip_tests=args.skip_tests)
    except LintRunnerError as exc:
        print(str(exc), file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
