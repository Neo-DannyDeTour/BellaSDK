#!/usr/bin/env python3
"""Verify Godot engine version parity across manifest, project config, docs, and CI workflows.

Checks that:
1. ``.godot-version`` at the repository root declares a valid
   ``<major>.<minor>[.<patch>]-<stable|rcN|betaN|devN>`` tag.
2. ``.godot-checksums`` at the repository root contains valid, non-duplicate
   SHA-512 digests for the pinned Linux binary and export templates archives.
3. ``project.godot`` ``config/features=PackedStringArray(...)`` matches the
   manifest's ``major.minor`` version.
4. ``README.md`` and ``AGENTS.md`` reference the same ``major.minor`` version
   (allowing optional patch suffixes such as ``4.8.1``).
5. No workflow under ``.github/workflows/`` hardcodes a conflicting
   ``godot-version`` input.
"""

from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

MANIFEST_RE = re.compile(
    r"^(?P<version>(?P<major_minor>\d+\.\d+)(?:\.\d+)?)-(?P<channel>stable|rc\d+|beta\d+|dev\d+)$"
)
RAW_VERSION_RE = re.compile(
    r"^(?P<version>(?P<major_minor>\d+\.\d+)(?:\.\d+)?)(?:-(?P<channel>stable|rc\d+|beta\d+|dev\d+))?$"
)
PROJECT_FEATURES_RE = re.compile(
    r"^config/features\s*=\s*PackedStringArray\(([^)]*)\)", re.MULTILINE
)
README_VERSION_PATTERNS = (
    re.compile(r"\bGodot\s+\*{0,2}(?P<major_minor>\d+\.\d+)(?:\.\d+)?\*{0,2}"),
    re.compile(r"badge/Godot-(?P<major_minor>\d+\.\d+)(?:\.\d+)?"),
)
AGENTS_VERSION_PATTERNS = (
    re.compile(r"\bGodot\s+\*{0,2}(?P<major_minor>\d+\.\d+)(?:\.\d+)?\*{0,2}"),
    re.compile(r'config/features[^\n]*"(?P<major_minor>\d+\.\d+)"'),
    re.compile(
        r"\.godot-version`?\s*\(`?(?P<major_minor>\d+\.\d+)(?:\.\d+)?(?:-[a-z0-9]+)?`?\)"
    ),
)
WORKFLOW_INPUT_RE = re.compile(r"^\s*godot-version\s*:\s*(?P<value>.+?)\s*$")
CHECKSUM_ENTRY_RE = re.compile(r"^([0-9a-fA-F]{128})\s+\*?(\S+)$")


def parse_manifest(repo_root: Path) -> tuple[str, str]:
    """Read and validate ``.godot-version``, returning ``(canonical_tag, major_minor)``."""
    manifest_path = repo_root / ".godot-version"
    if not manifest_path.is_file():
        raise ValueError(".godot-version manifest is missing at repository root.")

    raw = ""
    for line in manifest_path.read_text(encoding="utf-8").splitlines():
        stripped = line.strip()
        if not stripped or stripped.startswith("#"):
            continue
        raw = stripped
        break

    if not raw:
        raise ValueError(".godot-version manifest is empty.")

    match = MANIFEST_RE.fullmatch(raw)
    if not match:
        raise ValueError(
            f".godot-version value '{raw}' must match "
            "'<major>.<minor>[.<patch>]-<stable|rcN|betaN|devN>'."
        )

    return raw, match.group("major_minor")


def check_project_godot(repo_root: Path, expected_major_minor: str) -> list[str]:
    """Verify ``project.godot`` ``config/features`` matches ``expected_major_minor``."""
    project_path = repo_root / "project.godot"
    if not project_path.is_file():
        return ["project.godot is missing at repository root."]

    project_text = project_path.read_text(encoding="utf-8")
    feat_match = PROJECT_FEATURES_RE.search(project_text)
    if not feat_match:
        return ["Could not find config/features=PackedStringArray(...) in project.godot."]

    features = re.findall(r'"([^"]+)"', feat_match.group(1))
    project_versions = [f for f in features if re.fullmatch(r"\d+\.\d+", f)]
    if not project_versions:
        return [
            f"No major.minor Godot version found in project.godot config/features: {features}"
        ]

    if project_versions != [expected_major_minor]:
        return [
            f"project.godot config/features declares {project_versions}, "
            f"expected ['{expected_major_minor}']."
        ]

    return []


def check_doc_versions(
    repo_root: Path,
    rel_path: str,
    patterns: tuple[re.Pattern[str], ...],
    expected_major_minor: str,
) -> list[str]:
    """Verify Godot version references in a documentation file match ``expected_major_minor``."""
    doc_path = repo_root / rel_path
    if not doc_path.is_file():
        return [f"{rel_path} is missing at repository root."]

    found_versions: list[tuple[int, str]] = []
    for line_no, line in enumerate(
        doc_path.read_text(encoding="utf-8").splitlines(), start=1
    ):
        for pattern in patterns:
            for match in pattern.finditer(line):
                found_versions.append((line_no, match.group("major_minor")))

    if not found_versions:
        return [
            f"{rel_path} does not mention any Godot version (expected '{expected_major_minor}')."
        ]

    errors: list[str] = []
    seen: set[tuple[int, str]] = set()
    for line_no, found_major_minor in found_versions:
        if found_major_minor != expected_major_minor and (line_no, found_major_minor) not in seen:
            seen.add((line_no, found_major_minor))
            errors.append(
                f"{rel_path}:{line_no} references Godot '{found_major_minor}', "
                f"expected '{expected_major_minor}'."
            )
    return errors


def _strip_yaml_scalar(raw_value: str) -> str:
    """Strip surrounding quotes and trailing inline YAML comments from a scalar value."""
    value = raw_value.strip()
    if not value:
        return ""
    if value[0] in ("'", '"'):
        quote = value[0]
        end_idx = value.find(quote, 1)
        if end_idx != -1:
            return value[1:end_idx].strip()
        return value.strip(quote).strip()
    # Unquoted scalar: strip inline comment preceded by whitespace
    comment_idx = value.find(" #")
    if comment_idx != -1:
        value = value[:comment_idx].strip()
    return value


def check_workflows(
    repo_root: Path, canonical_tag: str, expected_major_minor: str
) -> list[str]:
    """Fail if any workflow under ``.github/workflows/`` hardcodes a conflicting ``godot-version``."""
    workflows_dir = repo_root / ".github" / "workflows"
    if not workflows_dir.is_dir():
        return []

    errors: list[str] = []
    workflow_files = sorted(
        p for p in workflows_dir.iterdir() if p.is_file() and p.suffix in {".yml", ".yaml"}
    )
    for wf_path in workflow_files:
        rel_path = wf_path.relative_to(repo_root).as_posix()
        for line_no, line in enumerate(
            wf_path.read_text(encoding="utf-8").splitlines(), start=1
        ):
            stripped = line.lstrip()
            if stripped.startswith("#"):
                continue
            match = WORKFLOW_INPUT_RE.match(line)
            if not match:
                continue

            value = _strip_yaml_scalar(match.group("value"))
            if not value or "${{" in value:
                continue

            parsed = RAW_VERSION_RE.fullmatch(value)
            if not parsed:
                errors.append(
                    f"{rel_path}:{line_no} hardcodes invalid godot-version '{value}' "
                    f"(expected '{canonical_tag}' or inherit from .godot-version)."
                )
                continue

            channel = parsed.group("channel") or "stable"
            normalized_tag = f"{parsed.group('version')}-{channel}"
            if (
                normalized_tag != canonical_tag
                or parsed.group("major_minor") != expected_major_minor
            ):
                errors.append(
                    f"{rel_path}:{line_no} hardcodes conflicting godot-version '{value}' "
                    f"(normalized '{normalized_tag}'), expected '{canonical_tag}' "
                    "(remove override to inherit from .godot-version)."
                )

    return errors


def check_godot_checksums(repo_root: Path, canonical_tag: str) -> list[str]:
    """Verify ``.godot-checksums`` contains valid SHA-512 entries for ``canonical_tag``."""
    checksums_path = repo_root / ".godot-checksums"
    if not checksums_path.is_file():
        return [".godot-checksums manifest is missing at repository root."]

    errors: list[str] = []
    checksums: dict[str, str] = {}
    for line_no, raw_line in enumerate(
        checksums_path.read_text(encoding="utf-8").splitlines(), start=1
    ):
        line = raw_line.strip()
        if not line or line.startswith("#"):
            continue
        entry_match = CHECKSUM_ENTRY_RE.fullmatch(line)
        if not entry_match:
            errors.append(
                f"Invalid SHA-512 entry at .godot-checksums:{line_no}: '{raw_line}'. "
                "Expected '<128-hex-sha512>  <archive-filename>'."
            )
            continue
        digest, filename = entry_match.group(1).lower(), entry_match.group(2)
        if filename in checksums:
            errors.append(
                f"Duplicate entry for '{filename}' at .godot-checksums:{line_no}."
            )
            continue
        checksums[filename] = digest

    required_archives = [
        f"Godot_v{canonical_tag}_linux.x86_64.zip",
        f"Godot_v{canonical_tag}_export_templates.tpz",
    ]
    missing_archives = [name for name in required_archives if name not in checksums]
    if missing_archives:
        errors.append(
            f".godot-checksums is missing SHA-512 entries for {missing_archives} "
            f"(required for .godot-version '{canonical_tag}')."
        )

    return errors


def validate_repo(repo_root: Path) -> tuple[str, str, list[str]]:
    """Run all Godot version parity checks against ``repo_root``."""
    canonical_tag, major_minor = parse_manifest(repo_root)
    errors: list[str] = []
    errors.extend(check_godot_checksums(repo_root, canonical_tag))
    errors.extend(check_project_godot(repo_root, major_minor))
    errors.extend(
        check_doc_versions(repo_root, "README.md", README_VERSION_PATTERNS, major_minor)
    )
    errors.extend(
        check_doc_versions(repo_root, "AGENTS.md", AGENTS_VERSION_PATTERNS, major_minor)
    )
    errors.extend(check_workflows(repo_root, canonical_tag, major_minor))
    return canonical_tag, major_minor, errors


def main(argv: list[str] | None = None) -> int:
    """CLI entry point."""
    parser = argparse.ArgumentParser(
        description="Verify Godot version parity across .godot-version, project.godot, docs, and CI workflows."
    )
    parser.add_argument(
        "--repo-root",
        type=Path,
        default=Path.cwd(),
        help="Repository root directory (defaults to current working directory).",
    )
    args = parser.parse_args(argv)

    try:
        canonical_tag, major_minor, errors = validate_repo(args.repo_root.resolve())
    except ValueError as exc:
        print(f"Error: {exc}", file=sys.stderr)
        return 1

    if errors:
        print("Error: Godot version parity check failed:", file=sys.stderr)
        for err in errors:
            print(f"  - {err}", file=sys.stderr)
        return 1

    print(
        f"OK: .godot-version ('{canonical_tag}', major.minor '{major_minor}') "
        "is in sync across .godot-checksums, project.godot, README.md, AGENTS.md, and .github/workflows/."
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
