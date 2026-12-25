#!/usr/bin/env python3
"""Verify GUT JUnit XML results have zero failures, zero pending tests, and zero unloaded scripts."""

from __future__ import annotations

import argparse
import os
import pathlib
import sys
import xml.etree.ElementTree as ET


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


def verify_results(xml_path: pathlib.Path, test_dir: pathlib.Path, root: pathlib.Path) -> list[str]:
    """Validate JUnit XML output against expected test scripts under ``test_dir``."""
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

    resolved_root = root.resolve()
    resolved_test_dir = (resolved_root / test_dir).resolve()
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
        type=pathlib.Path,
        default=pathlib.Path("test/unit"),
        help="Relative directory of expected test_*.gd scripts.",
    )
    parser.add_argument(
        "--root",
        type=pathlib.Path,
        default=pathlib.Path("."),
        help="Repository root directory.",
    )
    args = parser.parse_args(argv)

    errors = verify_results(args.xml, args.test_dir, args.root)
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
