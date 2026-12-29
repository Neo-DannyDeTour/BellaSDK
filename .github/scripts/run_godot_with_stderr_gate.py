#!/usr/bin/env python3
"""Run a Godot headless command and fail on unallowlisted ERROR:/SCRIPT ERROR: stderr lines."""

from __future__ import annotations

import argparse
import os
import re
import subprocess
import sys
from collections.abc import Sequence

# Matches Godot engine and GDScript error prefixes on stderr.
ERROR_LINE_PATTERN = re.compile(r"^\s*(?:ERROR:|SCRIPT ERROR:)")

# Guardrail: patterns that must NEVER be suppressed by any allowlist entry.
NEVER_ALLOWLIST_PATTERNS: tuple[re.Pattern[str], ...] = (
    re.compile(r"SCRIPT ERROR:"),
    re.compile(r"Parse Error:"),
    re.compile(r"Compile Error:"),
    re.compile(r"Failed to load script"),
    re.compile(r"Failed loading resource:"),
    re.compile(r"Resource file not found:"),
    re.compile(r"referenced non-existent resource"),
    re.compile(r"Error importing"),
    re.compile(r"Failed to create an autoload"),
)

# Exact, documented Godot headless Linux environment noise patterns allowed on stderr.
# Kept intentionally empty by default; never add missing-resource or script-parse errors here.
DEFAULT_HEADLESS_ALLOWLIST: tuple[str, ...] = ()


def find_unallowlisted_errors(
    stderr_lines: Sequence[str],
    allowlist_patterns: Sequence[str] = DEFAULT_HEADLESS_ALLOWLIST,
) -> list[str]:
    """Return every ERROR:/SCRIPT ERROR: stderr line not matched by an explicit allowlist regex."""
    compiled_allowlist = [re.compile(pattern) for pattern in allowlist_patterns]
    violations: list[str] = []

    for raw_line in stderr_lines:
        line = raw_line.rstrip("\r\n")
        if not ERROR_LINE_PATTERN.search(line):
            continue

        is_forbidden = any(pattern.search(line) for pattern in NEVER_ALLOWLIST_PATTERNS)
        if not is_forbidden and any(pattern.search(line) for pattern in compiled_allowlist):
            continue

        violations.append(line)

    return violations


def run_with_stderr_gate(
    command: Sequence[str],
    allowlist_patterns: Sequence[str] = DEFAULT_HEADLESS_ALLOWLIST,
) -> tuple[int, list[str]]:
    """Execute ``command``, streaming output while gating stderr for unallowlisted errors."""
    completed = subprocess.run(
        list(command),
        stdout=None,
        stderr=subprocess.PIPE,
        text=True,
        encoding="utf-8",
        errors="replace",
        check=False,
    )
    stderr_text = completed.stderr or ""
    if stderr_text:
        sys.stderr.write(stderr_text)
        sys.stderr.flush()

    stderr_lines = stderr_text.splitlines()
    violations = find_unallowlisted_errors(stderr_lines, allowlist_patterns)
    return completed.returncode, violations


def build_parser() -> argparse.ArgumentParser:
    """Build the CLI argument parser."""
    parser = argparse.ArgumentParser(
        description=(
            "Run a Godot headless command and fail if it exits non-zero or emits any "
            "unallowlisted ERROR: or SCRIPT ERROR: line on stderr."
        )
    )
    parser.add_argument(
        "--allowlist-regex",
        action="append",
        default=[],
        help=(
            "Optional regex for exact, documented headless environment noise to allow. "
            "Never suppresses missing-resource or script-parse errors."
        ),
    )
    parser.add_argument(
        "command",
        nargs=argparse.REMAINDER,
        help="Command to execute (prefix with '--' to separate flags).",
    )
    return parser


def main(argv: Sequence[str] | None = None) -> int:
    """CLI entrypoint."""
    parser = build_parser()
    args = parser.parse_args(argv)

    command = list(args.command)
    if command and command[0] == "--":
        command = command[1:]
    if not command:
        parser.error("Missing command to execute. Pass '-- <command> [args...]'.")

    allowlist = list(DEFAULT_HEADLESS_ALLOWLIST) + list(args.allowlist_regex)
    exit_code, violations = run_with_stderr_gate(command, allowlist)

    in_gha = os.environ.get("GITHUB_ACTIONS", "").lower() == "true"
    if violations:
        summary = (
            f"Stderr gate failed: found {len(violations)} unallowlisted "
            "ERROR:/SCRIPT ERROR: line(s) in stderr."
        )
        if in_gha:
            print(f"::error::{summary}")
        print(f"ERROR: {summary}", file=sys.stderr)
        for line in violations[:20]:
            print(f"  -> {line}", file=sys.stderr)
        if len(violations) > 20:
            print(f"  ... and {len(violations) - 20} more.", file=sys.stderr)
        return 1

    if exit_code != 0:
        print(f"ERROR: Command exited with non-zero status {exit_code}.", file=sys.stderr)
        return exit_code

    print("Stderr gate passed: 0 unallowlisted ERROR:/SCRIPT ERROR: lines.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
