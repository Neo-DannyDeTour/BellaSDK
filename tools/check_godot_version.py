#!/usr/bin/env python3
"""Verify that .godot-version aligns with config/features in project.godot."""

from __future__ import annotations

import argparse
import pathlib
import re
import sys

SEMVER_PATTERN = re.compile(
    r"^(\d+\.\d+)\.\d+(?:-[0-9A-Za-z.-]+)?(?:\+[0-9A-Za-z.-]+)?$"
)
FEATURES_LINE_PATTERN = re.compile(
    r"^\s*config/features\s*=\s*PackedStringArray\(([^)]*)\)\s*$",
    re.MULTILINE,
)
QUOTED_STRING_PATTERN = re.compile(r'"([^"]+)"')
MAJOR_MINOR_PATTERN = re.compile(r"^\d+\.\d+$")


def read_godot_version(version_file: pathlib.Path) -> tuple[str, str]:
    if not version_file.is_file():
        raise ValueError(f"Missing Godot version file: {version_file}")

    raw_version = version_file.read_text(encoding="utf-8").strip()
    if not raw_version:
        raise ValueError(f"Godot version file is empty: {version_file}")

    match = SEMVER_PATTERN.match(raw_version)
    if not match:
        raise ValueError(
            f"Invalid Godot version '{raw_version}' in {version_file}. "
            "Expected major.minor.patch format (for example, '4.8.0') "
            "required by chickensoft-games/setup-godot@v2."
        )

    return raw_version, match.group(1)


def read_project_feature_version(project_file: pathlib.Path) -> str:
    if not project_file.is_file():
        raise ValueError(f"Missing Godot project file: {project_file}")

    content = project_file.read_text(encoding="utf-8")
    features_match = FEATURES_LINE_PATTERN.search(content)
    if not features_match:
        raise ValueError(
            f"Could not find 'config/features=PackedStringArray(...)' in {project_file}"
        )

    features = QUOTED_STRING_PATTERN.findall(features_match.group(1))
    for feature in features:
        if MAJOR_MINOR_PATTERN.match(feature):
            return feature

    raise ValueError(
        f"Could not find a major.minor Godot version in config/features of {project_file}: "
        f"{features}"
    )


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Check parity between .godot-version and project.godot config/features."
    )
    parser.add_argument(
        "--version-file",
        type=pathlib.Path,
        default=pathlib.Path(".godot-version"),
        help="Path to the .godot-version file (default: .godot-version).",
    )
    parser.add_argument(
        "--project-file",
        type=pathlib.Path,
        default=pathlib.Path("project.godot"),
        help="Path to project.godot (default: project.godot).",
    )
    args = parser.parse_args(argv)

    try:
        pinned_version, pinned_major_minor = read_godot_version(args.version_file)
        project_major_minor = read_project_feature_version(args.project_file)
    except ValueError as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 1

    if pinned_major_minor != project_major_minor:
        print(
            f"ERROR: Godot version mismatch! "
            f"{args.version_file} pins '{pinned_version}' (major.minor '{pinned_major_minor}'), "
            f"but {args.project_file} config/features targets '{project_major_minor}'. "
            f"Update {args.version_file} or {args.project_file} so both target the same Godot release.",
            file=sys.stderr,
        )
        return 1

    print(
        f"Godot version parity OK: {args.version_file} ({pinned_version}) "
        f"matches {args.project_file} config/features ({project_major_minor})."
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
