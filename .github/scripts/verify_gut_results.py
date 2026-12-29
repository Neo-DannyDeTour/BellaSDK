#!/usr/bin/env python3
"""Verify GUT JUnit XML results have zero failures, zero pending tests, and zero unloaded scripts."""

from __future__ import annotations

import argparse
import json
import os
import pathlib
import re
import sys
import xml.etree.ElementTree as ET
from typing import Sequence


def _failure_summary(case: ET.Element) -> str:
    """Extract a concise single-line summary from a testcase failure/error element."""
    for tag in ("failure", "error"):
        elem = case.find(tag)
        if elem is not None:
            body = (elem.text or "").strip()
            attr_msg = (elem.attrib.get("message") or "").strip()
            msg = body if body and attr_msg.lower() in ("", "failed", "fail") else (attr_msg or body)
            if msg:
                first_line = msg.splitlines()[0].strip()
                return first_line[:240]
    return ""


_ANSI_ESCAPE_RE: re.Pattern[str] = re.compile(r"\x1b\[[0-9;]*m")


def count_log_orphans(log_path: pathlib.Path) -> tuple[int, list[str]]:
    """Sum per-script '<N> orphans' lines from a captured GUT console log."""
    total: int = 0
    offenders: list[str] = []
    if not log_path.is_file():
        return total, offenders
    current_script: str = "<unknown>"
    text: str = log_path.read_text(encoding="utf-8", errors="replace")
    for raw_line in text.splitlines():
        line: str = _ANSI_ESCAPE_RE.sub("", raw_line).strip()
        if line.startswith("res://test/"):
            current_script = line
            continue
        match = re.match(r"^(\d+)\s+orphans$", line)
        if match:
            count: int = int(match.group(1))
            total += count
            if count > 0:
                offenders.append(f"{current_script}={count}")
    return total, offenders


def load_gutconfig_dirs(gutconfig_path: pathlib.Path) -> list[pathlib.Path]:
    """Read configured test directories from a GUT JSON config file."""
    if not gutconfig_path.is_file():
        return []
    data = json.loads(gutconfig_path.read_text(encoding="utf-8"))
    raw_dirs = data.get("dirs") or data.get("configured_dirs") or []
    result: list[pathlib.Path] = []
    seen: set[str] = set()
    for raw in raw_dirs:
        if not isinstance(raw, str):
            continue
        rel = raw.strip().removeprefix("res://").strip("/")
        if rel and rel not in seen:
            seen.add(rel)
            result.append(pathlib.Path(rel))
    return result


def verify_results(
    xml_path: pathlib.Path,
    test_dirs: pathlib.Path | Sequence[pathlib.Path],
    root: pathlib.Path,
    *,
    log_path: pathlib.Path | None = None,
    max_orphans: int | None = None,
) -> list[str]:
    """Validate JUnit XML output against expected test scripts under ``test_dirs``."""
    errors: list[str] = []

    if not xml_path.is_file():
        return [f"Missing GUT JUnit XML file: {xml_path}"]

    try:
        tree = ET.parse(xml_path)
    except ET.ParseError as exc:
        return [f"Failed to parse GUT JUnit XML {xml_path}: {exc}"]

    xroot = tree.getroot()
    loaded_suites: set[str] = set()
    total_tests = 0
    failed_cases: list[str] = []
    skipped_cases: list[str] = []

    for suite in xroot.findall("testsuite"):
        raw_name = suite.attrib.get("name", "")
        rel_name = raw_name.removeprefix("res://")
        if rel_name:
            loaded_suites.add(rel_name)
        for case in suite.findall("testcase"):
            total_tests += 1
            cname = case.attrib.get("name", "<unknown>")
            status = case.attrib.get("status", "")
            failure = case.find("failure")
            error = case.find("error")
            skipped = case.find("skipped")
            if failure is not None or error is not None or status == "fail":
                detail = _failure_summary(case)
                suffix = f" ({detail})" if detail else ""
                failed_cases.append(f"{rel_name}::{cname}{suffix}")
            if skipped is not None or status in ("pending", "risky"):
                skipped_cases.append(f"{rel_name}::{cname} ({status or 'skipped'})")

    if total_tests == 0:
        errors.append("GUT executed 0 test cases.")

    if failed_cases:
        errors.append(
            f"GUT reported {len(failed_cases)} failing test(s): "
            + ", ".join(failed_cases[:20])
        )

    if skipped_cases:
        errors.append(
            f"GUT reported {len(skipped_cases)} pending/risky/skipped test(s): "
            + ", ".join(skipped_cases[:20])
        )

    dir_list: list[pathlib.Path] = (
        [test_dirs] if isinstance(test_dirs, pathlib.Path) else list(test_dirs)
    )
    resolved_root = root.resolve()
    for test_dir in dir_list:
        resolved_test_dir = (resolved_root / test_dir).resolve()
        if not resolved_test_dir.is_dir():
            errors.append(f"Configured test directory not found: {test_dir.as_posix()}")
            continue
        expected_scripts = sorted(
            str(p.relative_to(resolved_root).as_posix())
            for p in resolved_test_dir.rglob("test_*.gd")
        )
        unloaded = [s for s in expected_scripts if s not in loaded_suites]
        if unloaded:
            errors.append(
                f"{len(unloaded)} test script(s) under {test_dir.as_posix()} failed to load: "
                + ", ".join(unloaded)
            )

    if max_orphans is not None:
        if log_path is None or not log_path.is_file():
            errors.append(
                f"Orphan enforcement enabled (--max-orphans={max_orphans}) "
                f"but GUT log file is missing: {log_path}"
            )
        else:
            orphan_total, orphan_offenders = count_log_orphans(log_path)
            if orphan_total > max_orphans:
                summary = ", ".join(orphan_offenders[:20])
                errors.append(
                    f"GUT reported {orphan_total} orphan node(s) "
                    f"(max allowed {max_orphans}): {summary}"
                )

    return errors


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Verify GUT JUnit XML results for zero failures, pending tests, and unloaded scripts."
    )
    parser.add_argument(
        "--xml",
        type=pathlib.Path,
        default=pathlib.Path("gut_test_results.xml"),
        help="Path to the GUT JUnit XML report.",
    )
    parser.add_argument(
        "--test-dir",
        action="append",
        type=pathlib.Path,
        default=None,
        help="Relative directory of expected test_*.gd scripts (repeatable; defaults to .gutconfig.json dirs).",
    )
    parser.add_argument(
        "--gutconfig",
        type=pathlib.Path,
        default=pathlib.Path(".gutconfig.json"),
        help="Path to GUT config JSON used when --test-dir is omitted.",
    )
    parser.add_argument(
        "--root",
        type=pathlib.Path,
        default=pathlib.Path("."),
        help="Repository root directory.",
    )
    parser.add_argument(
        "--log",
        type=pathlib.Path,
        default=None,
        help="Optional captured GUT stdout/stderr log path for orphan node enforcement.",
    )
    parser.add_argument(
        "--max-orphans",
        type=int,
        default=None,
        help="Optional maximum allowed total orphan nodes counted from --log.",
    )
    args = parser.parse_args(argv)

    test_dirs: list[pathlib.Path]
    if args.test_dir:
        test_dirs = list(args.test_dir)
    else:
        gutconfig_path = (
            args.gutconfig if args.gutconfig.is_absolute() else (args.root / args.gutconfig)
        )
        test_dirs = load_gutconfig_dirs(gutconfig_path) or [pathlib.Path("test/unit")]

    errors = verify_results(
        args.xml,
        test_dirs,
        args.root,
        log_path=args.log,
        max_orphans=args.max_orphans,
    )
    if errors:
        in_gha = os.environ.get("GITHUB_ACTIONS", "").lower() == "true"
        for err in errors:
            if in_gha:
                print(f"::error::{err}")
            print(f"ERROR: {err}", file=sys.stderr)
        return 1

    print(f"OK: GUT results in {args.xml} passed with 0 failures, 0 pending, and 0 unloaded scripts.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
