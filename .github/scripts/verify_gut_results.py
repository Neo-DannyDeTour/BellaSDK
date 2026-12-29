#!/usr/bin/env python3
"""Verify GUT JUnit XML results have zero failures, zero pending tests, and zero unloaded scripts."""

from __future__ import annotations

import argparse
from collections.abc import Sequence
import json
import os
import pathlib
import re
import sys
from typing import NamedTuple
import xml.etree.ElementTree as ET


class GutConfig(NamedTuple):
    """Subset of GUT JSON configuration relevant to test discovery."""

    dirs: list[pathlib.Path]
    include_subdirs: bool = True
    prefix: str = "test_"
    suffix: str = ".gd"


def _normalize_test_dir(raw: str | pathlib.Path) -> pathlib.Path:
    """Strip any ``res://`` prefix and trailing slashes from a configured test dir."""
    text = raw.as_posix() if isinstance(raw, pathlib.Path) else str(raw)
    cleaned = text.strip()
    if cleaned.startswith("res://"):
        cleaned = cleaned.removeprefix("res://")
    cleaned = cleaned.rstrip("/")
    if not cleaned:
        raise ValueError(f"Invalid empty test directory entry: {raw!r}")
    return pathlib.Path(cleaned)


def _deduplicate_dirs(dirs: Sequence[pathlib.Path]) -> list[pathlib.Path]:
    """Deduplicate normalized test directory paths while preserving order."""
    seen: set[str] = set()
    unique: list[pathlib.Path] = []
    for entry in dirs:
        normalized = _normalize_test_dir(entry)
        key = normalized.as_posix()
        if key not in seen:
            seen.add(key)
            unique.append(normalized)
    return unique


def load_gutconfig(config_path: pathlib.Path, root: pathlib.Path) -> GutConfig:
    """Load test discovery settings from a GUT JSON config file."""
    resolved_config = (
        config_path if config_path.is_absolute() else (root.resolve() / config_path)
    )
    if not resolved_config.is_file():
        raise ValueError(f"Missing GUT config file: {config_path}")

    try:
        raw_data = json.loads(resolved_config.read_text(encoding="utf-8"))
    except json.JSONDecodeError as exc:
        raise ValueError(f"Failed to parse GUT config {config_path}: {exc}") from exc

    if not isinstance(raw_data, dict):
        raise ValueError(f"GUT config {config_path} must contain a JSON object.")

    raw_dirs = raw_data.get("dirs")
    if raw_dirs is None or (isinstance(raw_dirs, list) and len(raw_dirs) == 0):
        raw_dirs = raw_data.get("configured_dirs")

    if not isinstance(raw_dirs, list) or len(raw_dirs) == 0:
        raise ValueError(
            f"GUT config {config_path} does not specify any test directories in 'dirs' or 'configured_dirs'."
        )

    parsed_dirs: list[pathlib.Path] = []
    for item in raw_dirs:
        if not isinstance(item, str) or not item.strip():
            raise ValueError(
                f"GUT config {config_path} contains an invalid directory entry: {item!r}"
            )
        parsed_dirs.append(_normalize_test_dir(item))

    include_subdirs = raw_data.get("include_subdirs", True)
    if not isinstance(include_subdirs, bool):
        raise ValueError(
            f"GUT config {config_path} field 'include_subdirs' must be a boolean."
        )

    prefix = raw_data.get("prefix", "test_")
    if not isinstance(prefix, str):
        raise ValueError(f"GUT config {config_path} field 'prefix' must be a string.")

    suffix = raw_data.get("suffix", ".gd")
    if not isinstance(suffix, str):
        raise ValueError(f"GUT config {config_path} field 'suffix' must be a string.")

    return GutConfig(
        dirs=_deduplicate_dirs(parsed_dirs),
        include_subdirs=include_subdirs,
        prefix=prefix,
        suffix=suffix,
    )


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


def verify_results(
    xml_path: pathlib.Path,
    test_dirs: pathlib.Path | Sequence[pathlib.Path],
    root: pathlib.Path,
    *,
    include_subdirs: bool = True,
    prefix: str = "test_",
    suffix: str = ".gd",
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
                fail_suffix = f" ({detail})" if detail else ""
                failed_cases.append(f"{rel_name}::{cname}{fail_suffix}")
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

    raw_dir_list: Sequence[pathlib.Path] = (
        [test_dirs] if isinstance(test_dirs, pathlib.Path) else list(test_dirs)
    )
    try:
        normalized_dirs = _deduplicate_dirs(raw_dir_list)
    except ValueError as exc:
        errors.append(str(exc))
        normalized_dirs = []

    if not normalized_dirs and not any("Invalid empty test directory" in e for e in errors):
        errors.append("No test directories configured for verification.")

    resolved_root = root.resolve()
    pattern = f"{prefix}*{suffix}"
    expected_scripts_set: set[str] = set()
    existing_dir_labels: list[str] = []

    for test_dir in normalized_dirs:
        resolved_test_dir = (
            test_dir.resolve()
            if test_dir.is_absolute()
            else (resolved_root / test_dir).resolve()
        )
        if not resolved_test_dir.is_dir():
            errors.append(f"Configured test directory does not exist: {test_dir.as_posix()}")
            continue
        existing_dir_labels.append(test_dir.as_posix())
        matches = (
            resolved_test_dir.rglob(pattern)
            if include_subdirs
            else resolved_test_dir.glob(pattern)
        )
        for path in matches:
            if path.is_file():
                expected_scripts_set.add(path.relative_to(resolved_root).as_posix())

    expected_scripts = sorted(expected_scripts_set)
    unloaded = [s for s in expected_scripts if s not in loaded_suites]
    if unloaded:
        dirs_display = ", ".join(existing_dir_labels)
        errors.append(
            f"{len(unloaded)} test script(s) under {dirs_display} failed to load: "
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


def _emit_errors(errors: Sequence[str]) -> None:
    in_gha = os.environ.get("GITHUB_ACTIONS", "").lower() == "true"
    for err in errors:
        if in_gha:
            print(f"::error::{err}")
        print(f"ERROR: {err}", file=sys.stderr)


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
        "--gutconfig",
        type=pathlib.Path,
        default=None,
        help="Optional GUT JSON config file (e.g. .gutconfig.json) providing dirs, include_subdirs, prefix, and suffix.",
    )
    parser.add_argument(
        "--test-dir",
        action="append",
        type=pathlib.Path,
        default=None,
        help="Relative directory of expected test scripts (repeatable; defaults to test/unit if neither --gutconfig nor --test-dir is given).",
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

    test_dirs: list[pathlib.Path] = []
    include_subdirs = True
    prefix = "test_"
    suffix = ".gd"

    if args.gutconfig is not None:
        try:
            config = load_gutconfig(args.gutconfig, args.root)
        except ValueError as exc:
            _emit_errors([str(exc)])
            return 1
        test_dirs.extend(config.dirs)
        include_subdirs = config.include_subdirs
        prefix = config.prefix
        suffix = config.suffix

    if args.test_dir:
        test_dirs.extend(args.test_dir)

    if not test_dirs:
        test_dirs = [pathlib.Path("test/unit")]

    errors = verify_results(
        args.xml,
        test_dirs,
        args.root,
        include_subdirs=include_subdirs,
        prefix=prefix,
        suffix=suffix,
        log_path=args.log,
        max_orphans=args.max_orphans,
    )
    if errors:
        _emit_errors(errors)
        return 1

    print(f"OK: GUT results in {args.xml} passed with 0 failures, 0 pending, and 0 unloaded scripts.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
