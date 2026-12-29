#!/usr/bin/env python3
"""Discover and run all clean-clone-safe test/unit/test_*.gd GUT suites without asset stubs."""

from __future__ import annotations

import argparse
import json
import os
import pathlib
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET
from typing import Mapping, Sequence

# Explicit, documented exclusion list for unit tests that require gitignored production assets
# or synthetic asset stubs. Keep this list minimal; every entry must exist on disk.
ASSET_DEPENDENT_UNIT_TESTS: dict[str, str] = {
    "test/unit/test_asset_zoo.gd": "Requires levels/asset_zoo.tscn and gitignored raw models.",
    "test/unit/test_boot_chapters_escape_guard.gd": (
        "Loads ghost_girl_face_preview.tscn which references gitignored assets."
    ),
    "test/unit/test_dev_hologram_tool.gd": (
        "Preloads dev_cylinder.tscn and dev_arrow.tscn referencing gitignored dev_meshes."
    ),
    "test/unit/test_event_sequencer_hardening.gd": (
        "Preloads double_sliding_doors.tscn referencing gitignored assets."
    ),
    "test/unit/test_fire_shader_optimization.gd": (
        "Loads burning_train scene referencing gitignored assets."
    ),
    "test/unit/test_health_dispenser.gd": (
        "Instantiates health_dispenser.tscn with gitignored textures and materials."
    ),
    "test/unit/test_imp_enemy.gd": (
        "Instantiates imp.tscn with gitignored meshes and materials."
    ),
    "test/unit/test_ladder.gd": (
        "Loads ladder_4m.tscn referencing gitignored assets."
    ),
    "test/unit/test_molotok.gd": (
        "Loads wall_3m.tscn referencing gitignored assets."
    ),
    "test/unit/test_physics_cable.gd": (
        "Instantiates plug.tscn referencing gitignored industrial_plug.glb and material."
    ),
    "test/unit/test_pickable_paint_can.gd": (
        "Preloads paint_can scene referencing gitignored assets."
    ),
    "test/unit/test_pickable_tin_can.gd": (
        "Preloads tin_can scene referencing gitignored assets."
    ),
    "test/unit/test_prefabs_integrity.gd": (
        "Validates prefab scenes that reference gitignored production assets."
    ),
    "test/unit/test_rotatable_control_interactable.gd": (
        "Preloads rotatable control scene referencing gitignored assets."
    ),
    "test/unit/test_tunnel_seq_scene_integrity.gd": (
        "Requires gitignored levels/game_test.tscn."
    ),
    "test/unit/test_wall_support_graph.gd": (
        "Requires gitignored HeavyPickableBox in destructible wall test level."
    ),
    "test/unit/test_wave7_characterization.gd": (
        "Preloads interactable scenes referencing gitignored assets."
    ),
    "test/unit/test_wave8_characterization.gd": (
        "Preloads interactable scenes referencing gitignored assets."
    ),
    "test/unit/test_wave9_characterization.gd": (
        "Preloads interactable scenes referencing gitignored assets."
    ),
    "test/unit/test_wave10_characterization.gd": (
        "Preloads interactable scenes referencing gitignored assets."
    ),
    "test/unit/test_wave11_characterization.gd": (
        "Preloads interactable scenes referencing gitignored assets."
    ),
    "test/unit/test_wave12_characterization.gd": (
        "Preloads interactable scenes referencing gitignored assets."
    ),
    "test/unit/test_wave16_characterization.gd": (
        "Preloads interactable scenes referencing gitignored assets."
    ),
}


def discover_clean_clone_tests(
    root: pathlib.Path,
    test_dir: pathlib.Path = pathlib.Path("test/unit"),
    exclusions: Mapping[str, str] = ASSET_DEPENDENT_UNIT_TESTS,
) -> tuple[list[str], list[str], list[str]]:
    """Return ``(selected_tests, excluded_tests, stale_exclusions)`` relative POSIX paths."""
    resolved_root = root.resolve()
    resolved_test_dir = (resolved_root / test_dir).resolve()
    if not resolved_test_dir.is_dir():
        raise FileNotFoundError(f"Test directory not found: {resolved_test_dir}")

    all_tests = sorted(
        p.relative_to(resolved_root).as_posix()
        for p in resolved_test_dir.rglob("test_*.gd")
    )
    all_set = set(all_tests)

    stale_exclusions = sorted(path for path in exclusions if path not in all_set)
    excluded_tests = sorted(path for path in all_tests if path in exclusions)
    selected_tests = [path for path in all_tests if path not in exclusions]
    return selected_tests, excluded_tests, stale_exclusions


def build_temp_gut_config(
    base_config_path: pathlib.Path,
    selected_tests: Sequence[str],
    junit_xml_path: pathlib.Path,
) -> dict[str, object]:
    """Create a GUT config dictionary targeting only ``selected_tests``."""
    if base_config_path.is_file():
        config = json.loads(base_config_path.read_text(encoding="utf-8"))
    else:
        config = {}

    config["dirs"] = []
    config["configured_dirs"] = []
    config["include_subdirs"] = False
    config["tests"] = [f"res://{rel_path}" for rel_path in selected_tests]
    config["junit_xml_file"] = str(junit_xml_path)
    config["junit_xml_timestamp"] = False
    config["should_exit"] = True
    config["should_exit_on_success"] = True
    return config


def _failure_summary(case: ET.Element) -> str:
    """Extract a concise single-line summary from a testcase failure/error element."""
    for tag in ("failure", "error"):
        elem = case.find(tag)
        if elem is not None:
            body = (elem.text or "").strip()
            attr_msg = (elem.attrib.get("message") or "").strip()
            msg = body if body and attr_msg.lower() in ("", "failed", "fail") else (attr_msg or body)
            if msg:
                return msg.splitlines()[0].strip()[:240]
    return ""


def verify_junit_xml(
    xml_path: pathlib.Path,
    expected_scripts: Sequence[str],
) -> tuple[list[str], int, int]:
    """Validate GUT JUnit XML against ``expected_scripts``.

    Returns ``(errors, loaded_suite_count, total_test_cases)``.
    """
    errors: list[str] = []
    if not xml_path.is_file():
        return [f"Missing GUT JUnit XML file: {xml_path}"], 0, 0

    try:
        tree = ET.parse(xml_path)
    except ET.ParseError as exc:
        return [f"Failed to parse GUT JUnit XML {xml_path}: {exc}"], 0, 0

    xroot = tree.getroot()
    loaded_suites: set[str] = set()
    total_tests = 0
    failed_cases: list[str] = []
    skipped_cases: list[str] = []

    for suite in xroot.findall("testsuite"):
        rel_name = suite.attrib.get("name", "").removeprefix("res://")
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

    unloaded = [s for s in expected_scripts if s not in loaded_suites]
    if unloaded:
        errors.append(
            f"{len(unloaded)} clean-clone test script(s) failed to load: "
            + ", ".join(unloaded[:20])
        )

    return errors, len(loaded_suites), total_tests


def build_parser() -> argparse.ArgumentParser:
    """Build the CLI argument parser."""
    parser = argparse.ArgumentParser(
        description=(
            "Discover and execute all clean-clone-safe test/unit/test_*.gd GUT suites "
            "without synthetic asset stubs."
        )
    )
    parser.add_argument(
        "--godot",
        default="godot",
        help="Path or executable name for Godot (default: 'godot').",
    )
    parser.add_argument(
        "--root",
        type=pathlib.Path,
        default=pathlib.Path("."),
        help="Repository root directory (default: '.').",
    )
    parser.add_argument(
        "--test-dir",
        type=pathlib.Path,
        default=pathlib.Path("test/unit"),
        help="Relative directory of unit tests to discover (default: 'test/unit').",
    )
    return parser


def main(argv: Sequence[str] | None = None) -> int:
    """CLI entrypoint."""
    parser = build_parser()
    args = parser.parse_args(argv)
    in_gha = os.environ.get("GITHUB_ACTIONS", "").lower() == "true"

    selected, excluded, stale = discover_clean_clone_tests(args.root, args.test_dir)
    if stale:
        msg = (
            f"Found {len(stale)} stale exclusion(s) in ASSET_DEPENDENT_UNIT_TESTS "
            f"that do not exist under {args.test_dir.as_posix()}: {', '.join(stale)}"
        )
        if in_gha:
            print(f"::error::{msg}")
        print(f"ERROR: {msg}", file=sys.stderr)
        return 1

    if not selected:
        print("ERROR: No clean-clone unit tests discovered.", file=sys.stderr)
        return 1

    print(
        f"Discovered {len(selected)} clean-clone unit test script(s) under "
        f"{args.test_dir.as_posix()} ({len(excluded)} asset-dependent script(s) excluded)."
    )

    tmp_dir = pathlib.Path(tempfile.mkdtemp(prefix="bellasdk-fresh-gut-"))
    try:
        xml_path = tmp_dir / "fresh_clone_gut_results.xml"
        cfg_path = tmp_dir / "fresh_clone_gutconfig.json"
        cfg = build_temp_gut_config(args.root / ".gutconfig.json", selected, xml_path)
        cfg_path.write_text(json.dumps(cfg, indent=2) + "\n", encoding="utf-8")

        cmd = [
            args.godot,
            "--headless",
            "-s",
            "res://addons/gut/gut_cmdln.gd",
            f"-gconfig={cfg_path}",
            "-gexit",
            "-gignore_pause",
        ]
        completed = subprocess.run(cmd, cwd=str(args.root), check=False)
        errors, loaded_count, total_cases = verify_junit_xml(xml_path, selected)

        if errors:
            for err in errors:
                if in_gha:
                    print(f"::error::{err}")
                print(f"ERROR: {err}", file=sys.stderr)
            return 1

        if completed.returncode != 0:
            print(
                f"ERROR: GUT exited with non-zero status {completed.returncode}.",
                file=sys.stderr,
            )
            return completed.returncode

        print(
            f"OK: Clean-clone GUT suite passed ({loaded_count}/{len(selected)} scripts, "
            f"{total_cases} test cases, 0 failures, 0 pending, 0 unloaded)."
        )
        return 0
    finally:
        for child in tmp_dir.glob("*"):
            try:
                child.unlink()
            except OSError:
                pass
        try:
            tmp_dir.rmdir()
        except OSError:
            pass


if __name__ == "__main__":
    sys.exit(main())
