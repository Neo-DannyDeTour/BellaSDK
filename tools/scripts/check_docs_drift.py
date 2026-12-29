#!/usr/bin/env python3
"""Validate architecture and CI documentation against the live repository.

Uses only Python 3 standard library modules and runs without launching Godot.

Checks performed:
1. ``docs/DIRECTORY_STRUCTURE.md``:
   - Every active (tracked or non-ignored) top-level directory is listed in
     ``## High-Level Layout``, and no listed directory is missing or gitignored.
   - Every active (tracked or non-ignored) ``assets/<subdir>/`` directory is
     documented in the tracked sections.
   - Every backticked repo-relative path outside ``## External / Gitignored*``
     sections exists on disk and is not gitignored.
2. ``docs/ci_audit_report.md``:
   - Every workflow file in ``.github/workflows/*.yml`` (or ``.yaml``) is
     documented.
   - Every backticked repo-relative path outside ``## External / Gitignored*``
     sections exists on disk and is not gitignored.
"""

from __future__ import annotations

import argparse
import ast
import os
import re
import subprocess
import sys
from dataclasses import dataclass
from pathlib import Path

DIRECTORY_DOC_REL = Path("docs/DIRECTORY_STRUCTURE.md")
CI_DOC_REL = Path("docs/ci_audit_report.md")
GENERATE_SFX_REL = Path("tools/generate_sfx.py")
REQUIREMENTS_AI_REL = Path("tools/requirements-ai.txt")

HEADING_RE = re.compile(r"^(#{1,6})\s+(.*)$")
FENCE_RE = re.compile(r"^\s*(```|~~~)")
TREE_DIR_RE = re.compile(r"[├└]──\s+([A-Za-z0-9_.-]+)/")
BACKTICK_RE = re.compile(r"`([^`\n]+)`")
LINE_SUFFIX_RE = re.compile(r":L\d+(?:-L?\d+)?$")
PLUGIN_CFG_NAME_RE = re.compile(r'^\s*name\s*=\s*"([^"]+)"', re.MULTILINE)
ADDONS_PAREN_RE = re.compile(r"\(([^)]+)\)")

REMOVED_PLUGIN_NAMES = frozenset({"HammerForge"})
IMPORT_TO_PIP_PACKAGE = {
    "dotenv": "python-dotenv",
    "cv2": "opencv-python",
    "pil": "pillow",
    "yaml": "pyyaml",
    "sklearn": "scikit-learn",
}

ROOT_CONFIG_FILES = frozenset(
    {
        "README.md",
        "AGENTS.md",
        "CHANGELOG.md",
        "LICENSE",
        "project.godot",
        "export_presets.cfg",
        "override.cfg",
        "requirements.txt",
        "requirements-lint.txt",
        "requirements-docs.txt",
        ".gitignore",
        ".gitattributes",
        ".godot-version",
        ".gutconfig.json",
        ".gitleaks.toml",
        ".pre-commit-config.yaml",
        ".gdformatrc",
        ".gdlintrc",
        ".editorconfig",
        ".gitmodules",
    }
)


@dataclass(frozen=True)
class DriftError:
    """A single documentation drift violation."""

    file_rel: str
    line: int
    message: str


def resolve_repo_root(repo_root: str | Path | None = None) -> Path:
    """Return the Git repository root path."""
    if repo_root is not None:
        return Path(repo_root).resolve()

    result = subprocess.run(
        ["git", "rev-parse", "--show-toplevel"],
        capture_output=True,
        text=True,
        check=False,
    )
    if result.returncode == 0 and result.stdout.strip():
        return Path(result.stdout.strip()).resolve()
    return Path.cwd().resolve()


def _git_ls_files(repo_root: Path) -> list[str]:
    result = subprocess.run(
        ["git", "-C", str(repo_root), "ls-files", "-z"],
        capture_output=True,
        check=True,
    )
    return [
        entry.decode("utf-8", errors="surrogateescape")
        for entry in result.stdout.split(b"\x00")
        if entry
    ]


def _check_ignored_paths(repo_root: Path, paths: set[str]) -> set[str]:
    """Return the subset of ``paths`` matched by ``.gitignore`` rules."""
    if not paths:
        return set()

    # Probe both the path as-is and with a trailing slash (for directory-only
    # .gitignore patterns such as ``assets/models/``).
    probe_to_orig: dict[str, set[str]] = {}
    for p in paths:
        probe_to_orig.setdefault(p, set()).add(p)
        if not p.endswith("/"):
            probe_to_orig.setdefault(f"{p}/", set()).add(p)

    payload = "\x00".join(probe_to_orig.keys()).encode("utf-8") + b"\x00"
    result = subprocess.run(
        ["git", "-C", str(repo_root), "check-ignore", "--no-index", "--stdin", "-z"],
        input=payload,
        capture_output=True,
        check=False,
    )
    # git check-ignore exits 0 if at least one path is ignored, 1 if none are.
    if result.returncode not in (0, 1):
        stderr = result.stderr.decode("utf-8", errors="replace").strip()
        raise RuntimeError(f"git check-ignore failed (exit {result.returncode}): {stderr}")

    ignored: set[str] = set()
    for token in result.stdout.split(b"\x00"):
        if not token:
            continue
        decoded = token.decode("utf-8", errors="surrogateescape")
        ignored.update(probe_to_orig.get(decoded, ()))
    return ignored


def _is_external_heading(title: str) -> bool:
    lowered = title.lower()
    return "external" in lowered or "gitignored" in lowered


def _parse_high_level_layout(doc_lines: list[str]) -> tuple[dict[str, int], int]:
    """Parse ``## High-Level Layout`` tree entries -> ``{dir_name: line_no}``."""
    in_section = False
    section_line = 1
    in_fence = False
    documented: dict[str, int] = {}

    for idx, line in enumerate(doc_lines, start=1):
        heading = HEADING_RE.match(line)
        if heading and not in_fence:
            level = len(heading.group(1))
            title = heading.group(2).strip().lower()
            if title == "high-level layout":
                in_section = True
                section_line = idx
                continue
            if in_section and level <= 2:
                break

        if not in_section:
            continue

        if FENCE_RE.match(line):
            in_fence = not in_fence
            continue

        if in_fence:
            match = TREE_DIR_RE.search(line)
            if match:
                documented[match.group(1)] = idx

    return documented, section_line


def _extract_tracked_path_refs(
    doc_lines: list[str],
    known_roots: set[str],
) -> list[tuple[int, str, str]]:
    """Extract ``(line_no, raw_token, normalized_rel_path)`` outside external sections."""
    refs: list[tuple[int, str, str]] = []
    in_fence = False
    external_level: int | None = None

    for idx, line in enumerate(doc_lines, start=1):
        if FENCE_RE.match(line):
            in_fence = not in_fence
            continue
        if in_fence:
            continue

        heading = HEADING_RE.match(line)
        if heading:
            level = len(heading.group(1))
            title = heading.group(2).strip()
            if external_level is not None and level <= external_level:
                external_level = None
            if _is_external_heading(title):
                external_level = level
            continue

        if external_level is not None:
            continue

        for match in BACKTICK_RE.finditer(line):
            raw = match.group(1).strip()
            normalized = _normalize_repo_path(raw, known_roots)
            if normalized is not None:
                refs.append((idx, raw, normalized))

    return refs


def _normalize_repo_path(token: str, known_roots: set[str]) -> str | None:
    """Return normalized repo-relative path if ``token`` looks like one, else ``None``."""
    if not token or any(ch.isspace() for ch in token):
        return None
    if any(ch in token for ch in ("*", "?", "<", ">", "{", "}", "|", '"', "'", "=")):
        return None
    if token.startswith("-"):
        return None
    if "://" in token:
        if token.startswith("res://"):
            token = token[len("res://") :]
        else:
            return None

    token = LINE_SUFFIX_RE.sub("", token)
    if not token or token.startswith("/"):
        return None

    if token in ROOT_CONFIG_FILES:
        return token

    if "/" in token:
        parts = [p for p in token.split("/") if p]
        if not parts:
            return None
        first = parts[0]
        if first in (".", ".."):
            return None
        if not all(re.fullmatch(r"[A-Za-z0-9_.-]+", part) for part in parts):
            return None
        # Distinguish repo paths from setting keys like `config/features` or
        # `3d/physics_engine`: require a trailing slash, a file extension on
        # the leaf segment, or a leading segment matching a repo top-level dir.
        last = parts[-1]
        has_extension = "." in last and not last.startswith(".")
        if token.endswith("/") or has_extension or first in known_roots:
            return token

    return None


def _active_top_level_dirs(repo_root: Path, tracked_files: list[str]) -> set[str]:
    """Return non-hidden top-level directories that are tracked or non-ignored on disk."""
    tracked_dirs = {
        p.split("/", 1)[0]
        for p in tracked_files
        if "/" in p and not p.startswith(".")
    }

    disk_dirs: set[str] = set()
    for entry in repo_root.iterdir():
        if entry.is_dir() and not entry.name.startswith("."):
            disk_dirs.add(entry.name)

    untracked_disk_dirs = disk_dirs - tracked_dirs
    if untracked_disk_dirs:
        ignored = _check_ignored_paths(repo_root, {f"{d}/" for d in untracked_disk_dirs})
        non_ignored_disk = {
            d for d in untracked_disk_dirs if f"{d}/" not in ignored
        }
    else:
        non_ignored_disk = set()

    return tracked_dirs | non_ignored_disk


def _active_assets_subdirs(repo_root: Path, tracked_files: list[str]) -> set[str]:
    """Return non-hidden ``assets/<subdir>`` directories that are tracked or non-ignored."""
    tracked_subdirs = {
        p.split("/", 2)[1]
        for p in tracked_files
        if p.startswith("assets/") and len(p.split("/")) > 2 and not p.split("/")[1].startswith(".")
    }

    assets_dir = repo_root / "assets"
    disk_subdirs: set[str] = set()
    if assets_dir.is_dir():
        for entry in assets_dir.iterdir():
            if entry.is_dir() and not entry.name.startswith("."):
                disk_subdirs.add(entry.name)

    untracked_disk = disk_subdirs - tracked_subdirs
    if untracked_disk:
        ignored = _check_ignored_paths(repo_root, {f"assets/{d}/" for d in untracked_disk})
        non_ignored_disk = {
            d for d in untracked_disk if f"assets/{d}/" not in ignored
        }
    else:
        non_ignored_disk = set()

    return tracked_subdirs | non_ignored_disk


def _active_workflows(repo_root: Path) -> set[str]:
    """Return workflow filenames under ``.github/workflows/``."""
    wf_dir = repo_root / ".github" / "workflows"
    if not wf_dir.is_dir():
        return set()
    return {
        entry.name
        for entry in wf_dir.iterdir()
        if entry.is_file() and entry.suffix in (".yml", ".yaml")
    }


def _tracked_dir_prefixes(tracked_files: list[str]) -> set[str]:
    """Return all repo-relative directory prefixes that contain at least one tracked file."""
    dirs: set[str] = set()
    for rel_path in tracked_files:
        parts = rel_path.split("/")
        for idx in range(1, len(parts)):
            dirs.add("/".join(parts[:idx]))
    return dirs


def _normalize_plugin_name(name: str) -> str:
    return re.sub(r"[^a-z0-9]+", "", name.lower())


def _normalize_pkg_name(name: str) -> str:
    return re.sub(r"[-_.]+", "-", name.strip().lower())


def _active_addon_names(repo_root: Path) -> set[str]:
    """Return normalized directory and plugin.cfg names of active addons under ``addons/``."""
    addons_dir = repo_root / "addons"
    if not addons_dir.is_dir():
        return set()

    names: set[str] = set()
    for entry in addons_dir.iterdir():
        if not entry.is_dir() or entry.name.startswith("."):
            continue
        names.add(_normalize_plugin_name(entry.name))
        cfg = entry / "plugin.cfg"
        if cfg.is_file():
            try:
                cfg_text = cfg.read_text(encoding="utf-8", errors="ignore")
            except OSError:
                continue
            match = PLUGIN_CFG_NAME_RE.search(cfg_text)
            if match:
                names.add(_normalize_plugin_name(match.group(1)))
    return names


def _check_directory_plugins(repo_root: Path, dir_lines: list[str]) -> list[DriftError]:
    """Flag removed or nonexistent plugin names referenced in docs/DIRECTORY_STRUCTURE.md."""
    active_names = _active_addon_names(repo_root)
    errors: list[DriftError] = []
    seen: set[tuple[int, str]] = set()

    in_layout = False
    in_fence = False
    external_level: int | None = None

    for idx, line in enumerate(dir_lines, start=1):
        heading = HEADING_RE.match(line)
        if heading and not in_fence:
            level = len(heading.group(1))
            title = heading.group(2).strip()
            title_lower = title.lower()
            if title_lower == "high-level layout":
                in_layout = True
            elif in_layout and level <= 2:
                in_layout = False

            if external_level is not None and level <= external_level:
                external_level = None
            if _is_external_heading(title):
                external_level = level
            continue

        if FENCE_RE.match(line):
            in_fence = not in_fence
            continue

        if external_level is not None:
            continue

        if in_layout and in_fence:
            tree_match = TREE_DIR_RE.search(line)
            if tree_match and tree_match.group(1) == "addons" and "#" in line:
                comment = line.split("#", 1)[1]
                paren_match = ADDONS_PAREN_RE.search(comment)
                if paren_match:
                    for raw_plugin in paren_match.group(1).split(","):
                        plugin = raw_plugin.strip()
                        if not plugin:
                            continue
                        norm = _normalize_plugin_name(plugin)
                        if norm and norm not in active_names:
                            key = (idx, norm)
                            if key not in seen:
                                seen.add(key)
                                errors.append(
                                    DriftError(
                                        DIRECTORY_DOC_REL.as_posix(),
                                        idx,
                                        f"Removed or missing plugin '{plugin}' is listed under "
                                        "'addons/' in '## High-Level Layout'.",
                                    )
                                )

        for removed_name in sorted(REMOVED_PLUGIN_NAMES):
            norm_removed = _normalize_plugin_name(removed_name)
            if norm_removed in active_names:
                continue
            if re.search(rf"\b{re.escape(removed_name)}\b", line, re.IGNORECASE):
                key = (idx, norm_removed)
                if key not in seen:
                    seen.add(key)
                    errors.append(
                        DriftError(
                            DIRECTORY_DOC_REL.as_posix(),
                            idx,
                            f"Removed plugin '{removed_name}' is still referenced in "
                            f"{DIRECTORY_DOC_REL.as_posix()}.",
                        )
                    )

    return errors


def _parse_requirements_packages(req_path: Path, seen: set[Path] | None = None) -> set[str]:
    """Parse pip package names from a requirements file, following ``-r`` includes."""
    resolved = req_path.resolve()
    visited = seen if seen is not None else set()
    if resolved in visited or not resolved.is_file():
        return set()
    visited.add(resolved)

    packages: set[str] = set()
    for raw_line in resolved.read_text(encoding="utf-8").splitlines():
        line = raw_line.split("#", 1)[0].strip()
        if not line:
            continue
        if line.startswith(("-r ", "--requirement ")):
            include_target = line.split(None, 1)[1].strip()
            packages.update(_parse_requirements_packages(resolved.parent / include_target, visited))
            continue
        if line.startswith("-"):
            continue
        # Strip environment markers, extras, and version specifiers
        req_part = line.split(";", 1)[0].strip()
        pkg_match = re.match(r"^([A-Za-z0-9_.-]+)", req_part)
        if pkg_match:
            packages.add(_normalize_pkg_name(pkg_match.group(1)))
    return packages


def _extract_third_party_imports(py_path: Path) -> list[tuple[int, str]]:
    """Return ``(lineno, top_level_module)`` for non-stdlib imports in ``py_path``."""
    tree = ast.parse(py_path.read_text(encoding="utf-8"), filename=str(py_path))
    stdlib = sys.stdlib_module_names | {"__future__"}
    found: list[tuple[int, str]] = []
    seen_mods: set[str] = set()

    for node in ast.walk(tree):
        if isinstance(node, ast.Import):
            for alias in node.names:
                top = alias.name.split(".", 1)[0]
                if top not in stdlib and top not in seen_mods:
                    seen_mods.add(top)
                    found.append((node.lineno, top))
        elif isinstance(node, ast.ImportFrom):
            if node.level == 0 and node.module:
                top = node.module.split(".", 1)[0]
                if top not in stdlib and top not in seen_mods:
                    seen_mods.add(top)
                    found.append((node.lineno, top))

    found.sort(key=lambda item: item[0])
    return found


def _check_ai_requirements(repo_root: Path) -> list[DriftError]:
    """Verify tools/requirements-ai.txt declares all local packages imported by tools/generate_sfx.py."""
    sfx_path = repo_root / GENERATE_SFX_REL
    if not sfx_path.is_file():
        return []

    req_path = repo_root / REQUIREMENTS_AI_REL
    if not req_path.is_file():
        return [
            DriftError(
                REQUIREMENTS_AI_REL.as_posix(),
                1,
                f"Missing '{REQUIREMENTS_AI_REL.as_posix()}' required by "
                f"'{GENERATE_SFX_REL.as_posix()}'.",
            )
        ]

    declared = _parse_requirements_packages(req_path)
    errors: list[DriftError] = []
    for lineno, mod_name in _extract_third_party_imports(sfx_path):
        expected_pkg = IMPORT_TO_PIP_PACKAGE.get(mod_name.lower(), mod_name.lower())
        if _normalize_pkg_name(expected_pkg) not in declared:
            errors.append(
                DriftError(
                    REQUIREMENTS_AI_REL.as_posix(),
                    1,
                    f"Package '{expected_pkg}' imported by '{GENERATE_SFX_REL.as_posix()}:{lineno}' "
                    f"is not declared in '{REQUIREMENTS_AI_REL.as_posix()}'.",
                )
            )
    return errors


def validate_docs_drift(repo_root: Path) -> tuple[list[DriftError], dict[str, int]]:
    """Run all architecture and CI documentation drift checks."""
    errors: list[DriftError] = []
    tracked_files = _git_ls_files(repo_root)
    tracked_dirs = _tracked_dir_prefixes(tracked_files)
    active_top = _active_top_level_dirs(repo_root, tracked_files)
    known_roots = active_top | {
        entry.name for entry in repo_root.iterdir() if entry.is_dir() and entry.name != ".git"
    }

    dir_doc_path = repo_root / DIRECTORY_DOC_REL
    ci_doc_path = repo_root / CI_DOC_REL

    stats = {
        "top_level_dirs": 0,
        "assets_subdirs": 0,
        "workflows": 0,
        "path_refs": 0,
    }

    # --- 1. Validate docs/DIRECTORY_STRUCTURE.md ---
    if not dir_doc_path.is_file():
        errors.append(
            DriftError(
                DIRECTORY_DOC_REL.as_posix(),
                1,
                f"Required architecture guide '{DIRECTORY_DOC_REL.as_posix()}' is missing.",
            )
        )
    else:
        dir_lines = dir_doc_path.read_text(encoding="utf-8").splitlines()
        stats["top_level_dirs"] = len(active_top)

        documented_top, layout_line = _parse_high_level_layout(dir_lines)
        for missing_dir in sorted(active_top - set(documented_top.keys())):
            errors.append(
                DriftError(
                    DIRECTORY_DOC_REL.as_posix(),
                    layout_line,
                    f"Top-level directory '{missing_dir}/' is not documented in '## High-Level Layout'.",
                )
            )

        extra_top = set(documented_top.keys()) - active_top
        if extra_top:
            ignored_extra = _check_ignored_paths(repo_root, {f"{d}/" for d in extra_top})
            for extra_dir in sorted(extra_top):
                line_no = documented_top[extra_dir]
                if f"{extra_dir}/" in ignored_extra:
                    errors.append(
                        DriftError(
                            DIRECTORY_DOC_REL.as_posix(),
                            line_no,
                            f"Gitignored top-level directory '{extra_dir}/' is listed in '## High-Level Layout'. Move it to '## External / Gitignored Paths'.",
                        )
                    )
                else:
                    errors.append(
                        DriftError(
                            DIRECTORY_DOC_REL.as_posix(),
                            line_no,
                            f"Documented top-level directory '{extra_dir}/' does not exist in the repository.",
                        )
                    )

        dir_refs = _extract_tracked_path_refs(dir_lines, known_roots)
        stats["path_refs"] += len(dir_refs)
        errors.extend(
            _validate_path_refs(repo_root, DIRECTORY_DOC_REL.as_posix(), dir_refs, tracked_dirs)
        )

        # Check all active assets/ subdirectories are mentioned in tracked sections
        active_assets = _active_assets_subdirs(repo_root, tracked_files)
        stats["assets_subdirs"] = len(active_assets)
        documented_assets = {
            norm.split("/", 2)[1]
            for _, _, norm in dir_refs
            if norm.startswith("assets/") and len(norm.split("/")) >= 2 and norm.split("/")[1]
        }
        for missing_asset in sorted(active_assets - documented_assets):
            errors.append(
                DriftError(
                    DIRECTORY_DOC_REL.as_posix(),
                    layout_line,
                    f"Active tracked asset directory 'assets/{missing_asset}/' is not documented in {DIRECTORY_DOC_REL.as_posix()}.",
                )
            )

        errors.extend(_check_directory_plugins(repo_root, dir_lines))

    # --- 2. Validate docs/ci_audit_report.md ---
    if not ci_doc_path.is_file():
        errors.append(
            DriftError(
                CI_DOC_REL.as_posix(),
                1,
                f"Required CI reference '{CI_DOC_REL.as_posix()}' is missing.",
            )
        )
    else:
        ci_lines = ci_doc_path.read_text(encoding="utf-8").splitlines()
        ci_refs = _extract_tracked_path_refs(ci_lines, known_roots)
        stats["path_refs"] += len(ci_refs)
        errors.extend(
            _validate_path_refs(repo_root, CI_DOC_REL.as_posix(), ci_refs, tracked_dirs)
        )

        active_wfs = _active_workflows(repo_root)
        stats["workflows"] = len(active_wfs)
        documented_wfs = {
            norm.split("/")[-1]
            for _, _, norm in ci_refs
            if norm.startswith(".github/workflows/")
        }
        for missing_wf in sorted(active_wfs - documented_wfs):
            errors.append(
                DriftError(
                    CI_DOC_REL.as_posix(),
                    1,
                    f"Workflow '.github/workflows/{missing_wf}' is not documented in {CI_DOC_REL.as_posix()}.",
                )
            )

    # --- 3. Validate tools/requirements-ai.txt against tools/generate_sfx.py ---
    errors.extend(_check_ai_requirements(repo_root))

    return errors, stats


def _validate_path_refs(
    repo_root: Path,
    doc_rel: str,
    refs: list[tuple[int, str, str]],
    tracked_dirs: set[str] | None = None,
) -> list[DriftError]:
    """Validate that every tracked-section path reference exists and is not gitignored."""
    if not refs:
        return []

    tracked_dir_set = tracked_dirs or set()
    unique_paths = {
        norm for _, _, norm in refs if norm.rstrip("/") not in tracked_dir_set
    }
    ignored_paths = _check_ignored_paths(repo_root, unique_paths)

    errors: list[DriftError] = []
    for line_no, raw, norm in refs:
        if norm in ignored_paths:
            errors.append(
                DriftError(
                    doc_rel,
                    line_no,
                    f"Gitignored path '{raw}' is referenced in a tracked section. Move it under '## External / Gitignored Paths'.",
                )
            )
            continue

        target = repo_root / norm.rstrip("/")
        if not target.exists():
            errors.append(
                DriftError(
                    doc_rel,
                    line_no,
                    f"Referenced tracked path '{raw}' does not exist in the repository.",
                )
            )

    return errors


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Verify BellaSDK architecture and CI documentation against the live repository."
    )
    parser.add_argument(
        "--repo-root",
        type=Path,
        default=None,
        help="Path to the Git repository root (defaults to current Git top-level).",
    )
    args = parser.parse_args(argv)

    repo_root = resolve_repo_root(args.repo_root)
    errors, stats = validate_docs_drift(repo_root)

    if errors:
        in_gha = os.environ.get("GITHUB_ACTIONS", "").lower() == "true"
        print(
            f"Documentation drift check failed with {len(errors)} error(s):",
            file=sys.stderr,
        )
        for err in errors:
            if in_gha:
                print(
                    f"::error file={err.file_rel},line={err.line}::{err.message}",
                    file=sys.stderr,
                )
            print(f"  {err.file_rel}:{err.line}: {err.message}", file=sys.stderr)
        return 1

    print(
        f"OK: Documentation drift check passed "
        f"({stats['top_level_dirs']} top-level dirs, "
        f"{stats['assets_subdirs']} assets subdirs, "
        f"{stats['workflows']} workflows, "
        f"{stats['path_refs']} tracked path refs verified)."
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
