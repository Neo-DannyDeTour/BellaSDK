#!/usr/bin/env python3
"""Validate structural onboarding invariants in BellaSDK root documentation.

Uses only the Python 3 standard library to verify:
1. Local repository file references in README.md, CONTRIBUTING.md, and
   THIRD_PARTY_LICENSES.md exist on disk.
2. README.md boot-flow documentation aligns with project.godot run/main_scene
   and does not claim F5 bypasses the configured main scene.
3. CONTRIBUTING.md references the canonical cross-platform runners
   (tools/scripts/format_and_lint.py and tools/scripts/run_gut_tests.py).
"""

from __future__ import annotations

import argparse
from dataclasses import dataclass
from pathlib import Path
import re
import sys
from typing import Sequence

ONBOARDING_DOCS = (
    "README.md",
    "CONTRIBUTING.md",
    "THIRD_PARTY_LICENSES.md",
)

EXTENDED_GUIDE_DOCS = (
    "docs/CREATOR_TOOLS_SETUP.md",
    "docs/CI_AND_DEV_GUIDE.md",
)

CANONICAL_CONTRIBUTING_RUNNERS = (
    "tools/scripts/format_and_lint.py",
    "tools/scripts/run_gut_tests.py",
)

# Optional, gitignored, or runtime-only paths intentionally absent on a clean clone.
OPTIONAL_OR_GENERATED_PATHS = frozenset(
    {
        ".venv",
        ".godot",
        "addons/gut",
        "addons/piper_tts_extension",
        "addons/humanizer",
        "assets/.bellasdk_stub_state.json",
        "assets/decals",
        "assets/models",
        "build",
        "gut_test_results.xml",
        "KNOWLEDGE_BASE.md",
        "prefabs/custom",
        "SHA256SUMS.txt",
    }
)

# File extensions considered repository file path candidates when backtick-quoted.
REPO_FILE_EXTENSIONS = frozenset(
    {
        ".md",
        ".txt",
        ".py",
        ".sh",
        ".bat",
        ".ps1",
        ".gd",
        ".tscn",
        ".scn",
        ".tres",
        ".res",
        ".json",
        ".yml",
        ".yaml",
        ".toml",
        ".cfg",
        ".svg",
        ".png",
        ".godot",
    }
)

ROOT_EXACT_FILENAMES = frozenset({"LICENSE"})

EXCLUDED_SCAN_DIRS = frozenset({".git", ".godot", ".venv", "addons", "build"})

MARKDOWN_LINK_RE = re.compile(r"!?\[[^\]]*\]\(([^)]+)\)")
HTML_ATTR_PATH_RE = re.compile(r"""(?:src|href)\s*=\s*["']([^"']+)["']""", re.IGNORECASE)
INLINE_CODE_RE = re.compile(r"`([^`\n]+)`")
HEADING_RE = re.compile(r"^(#{1,6})\s+(.*)$")
MAIN_SCENE_RE = re.compile(r'^\s*run/main_scene\s*=\s*"([^"]+)"', re.MULTILINE)
GD_SCENE_UID_RE = re.compile(r'\[gd_scene[^\]]*\buid="(uid://[^"]+)"')
DEBUG_FLAGS_BLOCK_RE = re.compile(
    r"const\s+DEBUG_AUTO_LAUNCH_FLAGS\s*:\s*PackedStringArray\s*=\s*\[(.*?)\]",
    re.DOTALL,
)
STRING_LITERAL_RE = re.compile(r'"([^"]+)"')
F5_DIRECT_TESTBED_RE = re.compile(
    r"press(?:ing)?[^.\n]*\bF5\b[^.\n]*(?:runs?|launches?|boots?|opens?)[^.\n]*levels/testbed_loader\.tscn",
    re.IGNORECASE,
)
F5_MENTION_RE = re.compile(r"\bF5\b")
SCENE_PATH_RE = re.compile(r"(?:res://)?([A-Za-z0-9_./-]+\.tscn)")
STALE_REPO_SLUG_RE = re.compile(r"UnrealDanny/BellaSDK", re.IGNORECASE)
DROP_TO_FLOOR_RE = re.compile(r"drop(?:\s+\w+){0,3}\s+to\s+(?:the\s+)?floor", re.IGNORECASE)
SHORTCUT_TOKEN_RE = re.compile(
    r"`((?:(?:Ctrl|Alt|Shift|Meta|Cmd)\+)+[^`\n]+)`",
    re.IGNORECASE,
)
DROP_TO_FLOOR_BLOCK_RE = re.compile(
    r'&"drop_to_floor"\s*:\s*\{(.*?)\}',
    re.DOTALL,
)
KEYCODE_RE = re.compile(r'"keycode"\s*:\s*int\(\s*KEY_([A-Za-z0-9_]+)\s*\)')
MODIFIER_BOOL_RE = re.compile(r'"(ctrl|shift|alt)"\s*:\s*(true|false)')


@dataclass(frozen=True)
class DocIssue:
    """A single onboarding documentation validation failure."""

    file: str
    line: int | None
    message: str

    def format(self) -> str:
        if self.line is not None:
            return f"{self.file}:{self.line}: {self.message}"
        return f"{self.file}: {self.message}"


def default_repo_root() -> Path:
    """Return the repository root inferred from this script's location."""
    return Path(__file__).resolve().parents[2]


def _is_external_or_anchor(target: str) -> bool:
    lowered = target.lower()
    return (
        not target
        or target.startswith("#")
        or target.startswith("~/")
        or lowered.startswith("http://")
        or lowered.startswith("https://")
        or lowered.startswith("mailto:")
        or lowered.startswith("uid://")
        or lowered.startswith("user://")
    )


def _resolve_link_path(repo_root: Path, doc_name: str, raw: str) -> str | None:
    """Resolve a Markdown/HTML link target relative to ``doc_name`` inside ``repo_root``."""
    cleaned = raw.strip()
    if not cleaned:
        return None

    if " " in cleaned:
        parts = cleaned.split(None, 1)
        if len(parts) == 2 and (parts[1].startswith('"') or parts[1].startswith("'")):
            cleaned = parts[0]

    cleaned = cleaned.split("#", 1)[0].strip()
    if _is_external_or_anchor(cleaned):
        return None

    if cleaned.startswith("res://"):
        return _normalize_repo_path(cleaned)

    cleaned = cleaned.replace("\\", "/")
    if cleaned.startswith("/"):
        return None

    repo_resolved = repo_root.resolve()
    doc_dir = (repo_resolved / doc_name).parent
    try:
        candidate = (doc_dir / cleaned).resolve()
        rel = candidate.relative_to(repo_resolved)
    except ValueError:
        return None

    rel_posix = rel.as_posix().rstrip("/")
    return rel_posix if rel_posix and rel_posix != "." else None


def _normalize_repo_path(raw: str) -> str | None:
    """Normalize a Markdown link target or inline path candidate to a POSIX-relative path."""
    cleaned = raw.strip()
    if not cleaned:
        return None

    # Strip optional Markdown link title: (path "title")
    if " " in cleaned:
        parts = cleaned.split(None, 1)
        if len(parts) == 2 and (parts[1].startswith('"') or parts[1].startswith("'")):
            cleaned = parts[0]

    # Drop URL fragment (#section)
    cleaned = cleaned.split("#", 1)[0].strip()
    if _is_external_or_anchor(cleaned):
        return None

    if cleaned.startswith("res://"):
        cleaned = cleaned[len("res://") :]

    # Convert Windows separators in relative repo paths (e.g. tools\scripts\update_assets.bat)
    cleaned = cleaned.replace("\\", "/")

    while cleaned.startswith("./"):
        cleaned = cleaned[2:]

    # Reject absolute paths or parent traversals
    if not cleaned or cleaned.startswith("/") or ".." in cleaned.split("/"):
        return None

    return cleaned.rstrip("/")


def _is_optional_or_generated(rel_path: str) -> bool:
    for prefix in OPTIONAL_OR_GENERATED_PATHS:
        if rel_path == prefix or rel_path.startswith(prefix + "/"):
            return True
    return False


def _looks_like_repo_path_candidate(token: str) -> bool:
    """Heuristically identify backtick-quoted local repository paths without matching prose."""
    stripped = token.strip()
    if not stripped or any(ch.isspace() for ch in stripped):
        return False

    if _is_external_or_anchor(stripped):
        return False

    # Exclude CLI flags, globs, placeholders, and Godot config keys like config/features
    if stripped.startswith("-"):
        return False
    if any(ch in stripped for ch in ("*", "?", "<", ">", "[", "]", "{", "}", "(", ")", "=", ":")):
        if not stripped.startswith("res://"):
            return False

    normalized = _normalize_repo_path(stripped)
    if not normalized:
        return False

    if normalized in ROOT_EXACT_FILENAMES:
        return True

    # Root dotfiles such as .gitmodules, .godot-version, .pre-commit-config.yaml
    if "/" not in normalized and normalized.startswith(".") and len(normalized) > 1:
        # Ignore bare version-like strings (none start with '.') and file extensions like .gd
        if normalized in REPO_FILE_EXTENSIONS:
            return False
        return True

    # Root files with known repo extensions (e.g. project.godot, requirements.txt)
    suffix = Path(normalized).suffix.lower()
    if "/" not in normalized and suffix in REPO_FILE_EXTENSIONS:
        return True

    # Relative paths containing '/'
    if "/" in normalized:
        # Exclude Godot project setting keys like `config/features` (no extension and not a dir)
        first_segment = normalized.split("/", 1)[0]
        if first_segment in {"config", "run", "application", "display", "rendering"}:
            return False
        # Require either a trailing slash on original token (directory), a known extension,
        # or a recognized multi-segment path.
        if stripped.endswith("/") or stripped.endswith("\\") or suffix in REPO_FILE_EXTENSIONS:
            return True
        if len(normalized.split("/")) >= 2 and suffix:
            return True

    return False


def _iter_non_fenced_lines(text: str) -> list[tuple[int, str, str]]:
    """Yield (line_number, line, current_heading) for lines outside fenced code blocks."""
    results: list[tuple[int, str, str]] = []
    in_fence = False
    current_heading = ""

    for line_no, raw_line in enumerate(text.splitlines(), start=1):
        stripped = raw_line.strip()
        if stripped.startswith("```") or stripped.startswith("~~~"):
            in_fence = not in_fence
            continue
        if in_fence:
            continue
        heading_match = HEADING_RE.match(stripped)
        if heading_match:
            current_heading = heading_match.group(2).strip()
        results.append((line_no, raw_line, current_heading))

    return results


def _is_historical_absent_context(doc_name: str, line: str, heading: str) -> bool:
    """Return True when THIRD_PARTY_LICENSES.md explicitly documents a removed/absent file."""
    if doc_name != "THIRD_PARTY_LICENSES.md":
        return False
    heading_lower = heading.lower()
    if "absent" in heading_lower or "removed" in heading_lower:
        return True
    if "no longer present in the repository" in line.lower():
        return True
    return False


def check_doc_file_references(repo_root: Path, doc_name: str) -> list[DocIssue]:
    """Check that local repository file references in ``doc_name`` exist on disk."""
    doc_path = repo_root / doc_name
    if not doc_path.is_file():
        return [DocIssue(doc_name, None, f"Required onboarding document '{doc_name}' is missing.")]

    text = doc_path.read_text(encoding="utf-8")
    issues: list[DocIssue] = []
    seen: set[tuple[int, str]] = set()
    verified_paths: set[str] = set()
    doc_full_paths = {
        candidate
        for candidate in re.findall(r"(?:res://)?([A-Za-z0-9_.-]+(?:/[A-Za-z0-9_.-]+)+)", text)
        if (repo_root / candidate).exists()
    }

    for line_no, line, heading in _iter_non_fenced_lines(text):
        # 1. Markdown links: [label](target)
        for match in MARKDOWN_LINK_RE.finditer(line):
            raw_target = match.group(1).strip()
            rel_path = _resolve_link_path(repo_root, doc_name, raw_target)
            if not rel_path or _is_optional_or_generated(rel_path):
                continue
            if (repo_root / rel_path).exists():
                verified_paths.add(rel_path)
            else:
                key = (line_no, rel_path)
                if key not in seen:
                    seen.add(key)
                    issues.append(
                        DocIssue(
                            doc_name,
                            line_no,
                            f"Broken local link target '{rel_path}' does not exist in repository.",
                        )
                    )

        # 2. HTML src="..." / href="..." attributes
        for match in HTML_ATTR_PATH_RE.finditer(line):
            raw_target = match.group(1).strip()
            rel_path = _resolve_link_path(repo_root, doc_name, raw_target)
            if not rel_path or _is_optional_or_generated(rel_path):
                continue
            if (repo_root / rel_path).exists():
                verified_paths.add(rel_path)
            else:
                key = (line_no, rel_path)
                if key not in seen:
                    seen.add(key)
                    issues.append(
                        DocIssue(
                            doc_name,
                            line_no,
                            f"Broken local HTML asset/link '{rel_path}' does not exist in repository.",
                        )
                    )

        # 3. Inline backtick-quoted repo paths (skip historical removed-script notes)
        if _is_historical_absent_context(doc_name, line, heading):
            continue

        for match in INLINE_CODE_RE.finditer(line):
            token = match.group(1).strip()
            if not _looks_like_repo_path_candidate(token):
                continue
            rel_path = _normalize_repo_path(token)
            if not rel_path or _is_optional_or_generated(rel_path):
                continue
            if (repo_root / rel_path).exists():
                verified_paths.add(rel_path)
                continue
            if (doc_path.parent / rel_path).exists():
                verified_paths.add((doc_path.parent / rel_path).relative_to(repo_root).as_posix())
                continue
            # Allow bare filename shorthand (e.g. `colab_asset_sync.py`) when its full
            # repo path (`tools/scripts/colab_asset_sync.py`) or parent directory was
            # already verified in this doc, or when referencing a workflow file.
            if "/" not in rel_path:
                if any(p.endswith("/" + rel_path) for p in verified_paths | doc_full_paths):
                    continue
                if any(
                    (repo_root / p).is_dir() and (repo_root / p / rel_path).exists()
                    for p in verified_paths
                ):
                    continue
                if (
                    Path(rel_path).suffix.lower() in {".yml", ".yaml"}
                    and (repo_root / ".github" / "workflows" / rel_path).is_file()
                ):
                    continue
            key = (line_no, rel_path)
            if key not in seen:
                seen.add(key)
                issues.append(
                    DocIssue(
                        doc_name,
                        line_no,
                        f"Referenced local path '{rel_path}' does not exist in repository.",
                    )
                )

    return issues


def resolve_main_scene(repo_root: Path) -> str | None:
    """Resolve ``run/main_scene`` from ``project.godot`` to a repo-relative scene path."""
    project_file = repo_root / "project.godot"
    if not project_file.is_file():
        return None

    project_text = project_file.read_text(encoding="utf-8")
    match = MAIN_SCENE_RE.search(project_text)
    if not match:
        return None

    raw_scene = match.group(1).strip()
    if raw_scene.startswith("res://"):
        return raw_scene[len("res://") :]

    if raw_scene.startswith("uid://"):
        # Search .tscn headers for matching uid="uid://..."
        for path in repo_root.rglob("*.tscn"):
            if any(part in EXCLUDED_SCAN_DIRS for part in path.relative_to(repo_root).parts):
                continue
            try:
                with path.open("r", encoding="utf-8", errors="ignore") as handle:
                    first_line = handle.readline()
            except OSError:
                continue
            uid_match = GD_SCENE_UID_RE.search(first_line)
            if uid_match and uid_match.group(1) == raw_scene:
                return path.relative_to(repo_root).as_posix()

        # Fallback: search *.tscn.uid sidecar files
        for uid_path in repo_root.rglob("*.tscn.uid"):
            if any(part in EXCLUDED_SCAN_DIRS for part in uid_path.relative_to(repo_root).parts):
                continue
            try:
                content = uid_path.read_text(encoding="utf-8", errors="ignore").strip()
            except OSError:
                continue
            if content == raw_scene:
                scene_rel = uid_path.relative_to(repo_root).as_posix()
                return scene_rel[: -len(".uid")]

    return None


def read_testbed_auto_launch_flags(repo_root: Path) -> list[str]:
    """Read ``DEBUG_AUTO_LAUNCH_FLAGS`` from ``levels/testbed_loader.gd`` if present."""
    loader_script = repo_root / "levels" / "testbed_loader.gd"
    if not loader_script.is_file():
        return []
    text = loader_script.read_text(encoding="utf-8")
    block_match = DEBUG_FLAGS_BLOCK_RE.search(text)
    if not block_match:
        return []
    return STRING_LITERAL_RE.findall(block_match.group(1))


def check_readme_boot_flow(repo_root: Path) -> list[DocIssue]:
    """Verify README.md boot-flow documentation matches project.godot run/main_scene."""
    readme_path = repo_root / "README.md"
    if not readme_path.is_file():
        return [DocIssue("README.md", None, "README.md is missing.")]

    main_scene = resolve_main_scene(repo_root)
    if not main_scene:
        return [
            DocIssue(
                "project.godot",
                None,
                "Could not resolve run/main_scene from project.godot to a repository scene file.",
            )
        ]

    readme_text = readme_path.read_text(encoding="utf-8")
    issues: list[DocIssue] = []

    if main_scene not in readme_text:
        issues.append(
            DocIssue(
                "README.md",
                None,
                f"README.md does not mention the configured project.godot main scene '{main_scene}'.",
            )
        )

    if main_scene != "levels/testbed_loader.tscn":
        for line_no, line, _heading in _iter_non_fenced_lines(readme_text):
            if F5_DIRECT_TESTBED_RE.search(line) and main_scene not in line:
                issues.append(
                    DocIssue(
                        "README.md",
                        line_no,
                        f"README.md claims F5 directly runs 'levels/testbed_loader.tscn', "
                        f"contradicting project.godot main scene '{main_scene}'.",
                    )
                )

        if "levels/testbed_loader.tscn" in readme_text:
            for flag in read_testbed_auto_launch_flags(repo_root):
                if flag not in readme_text:
                    issues.append(
                        DocIssue(
                            "README.md",
                            None,
                            f"README.md references 'levels/testbed_loader.tscn' without documenting "
                            f"the required debug auto-launch flag '{flag}'.",
                        )
                    )

    return issues


def check_contributing_runners(repo_root: Path) -> list[DocIssue]:
    """Verify CONTRIBUTING.md references canonical cross-platform lint and GUT runners."""
    contributing_path = repo_root / "CONTRIBUTING.md"
    if not contributing_path.is_file():
        return [DocIssue("CONTRIBUTING.md", None, "CONTRIBUTING.md is missing.")]

    text = contributing_path.read_text(encoding="utf-8")
    issues: list[DocIssue] = []

    for runner in CANONICAL_CONTRIBUTING_RUNNERS:
        if runner not in text:
            issues.append(
                DocIssue(
                    "CONTRIBUTING.md",
                    None,
                    f"CONTRIBUTING.md must reference canonical cross-platform runner '{runner}'.",
                )
            )
        elif not (repo_root / runner).is_file():
            issues.append(
                DocIssue(
                    "CONTRIBUTING.md",
                    None,
                    f"Canonical runner '{runner}' does not exist in repository.",
                )
            )

    if "/tmp/gut" in text:
        issues.append(
            DocIssue(
                "CONTRIBUTING.md",
                None,
                "CONTRIBUTING.md still references Unix-only '/tmp/gut' setup instead of "
                "'tools/scripts/run_gut_tests.py'.",
            )
        )

    return issues


def discover_scanned_docs(repo_root: Path) -> list[str]:
    """Return root onboarding docs plus extended creator/CI guides and addon READMEs."""
    docs: list[str] = list(ONBOARDING_DOCS)
    for rel in EXTENDED_GUIDE_DOCS:
        if (repo_root / rel).is_file() and rel not in docs:
            docs.append(rel)

    guides_dir = repo_root / "docs" / "guides"
    if guides_dir.is_dir():
        for path in sorted(guides_dir.glob("*.md")):
            if path.is_file():
                rel = path.relative_to(repo_root).as_posix()
                if rel not in docs:
                    docs.append(rel)

    addons_dir = repo_root / "addons"
    if addons_dir.is_dir():
        for path in sorted(addons_dir.glob("*/README.md")):
            if path.is_file():
                rel = path.relative_to(repo_root).as_posix()
                if rel not in docs:
                    docs.append(rel)

    return docs


def check_f5_boot_scene_claims(repo_root: Path, doc_names: Sequence[str]) -> list[DocIssue]:
    """Check that F5 boot-scene claims in extended guides match project.godot run/main_scene."""
    main_scene = resolve_main_scene(repo_root)
    if not main_scene:
        return []

    issues: list[DocIssue] = []
    for doc_name in doc_names:
        if doc_name == "README.md":
            continue
        doc_path = repo_root / doc_name
        if not doc_path.is_file():
            continue
        text = doc_path.read_text(encoding="utf-8")
        for line_no, line, _heading in _iter_non_fenced_lines(text):
            f5_match = F5_MENTION_RE.search(line)
            if not f5_match:
                continue
            tail = line[f5_match.start() :]
            scenes = SCENE_PATH_RE.findall(tail)
            if scenes and main_scene not in scenes:
                issues.append(
                    DocIssue(
                        doc_name,
                        line_no,
                        f"F5 boot-scene claim references {scenes} instead of configured "
                        f"project.godot main scene '{main_scene}'.",
                    )
                )
    return issues


def check_stale_release_and_repo_refs(
    repo_root: Path, doc_names: Sequence[str]
) -> list[DocIssue]:
    """Check scanned docs for stale publish_release.sh flags and UnrealDanny/BellaSDK slugs."""
    issues: list[DocIssue] = []
    for doc_name in doc_names:
        doc_path = repo_root / doc_name
        if not doc_path.is_file():
            continue
        text = doc_path.read_text(encoding="utf-8")
        mentions_publish_release = "publish_release.sh" in text
        for line_no, line in enumerate(text.splitlines(), start=1):
            if "BELLASDK_BUILD_DIR" in line:
                issues.append(
                    DocIssue(
                        doc_name,
                        line_no,
                        "Stale environment variable 'BELLASDK_BUILD_DIR' is ignored by "
                        "'tools/scripts/publish_release.sh'; use 'EXPORT_DIR' or pass a "
                        "positional <export-dir> argument.",
                    )
                )
            if "--build-dir" in line and (mentions_publish_release or "publish_release.sh" in line):
                issues.append(
                    DocIssue(
                        doc_name,
                        line_no,
                        "Stale flag '--build-dir' is rejected by 'tools/scripts/publish_release.sh'; "
                        "pass a positional <export-dir> argument or set 'EXPORT_DIR'.",
                    )
                )
            if STALE_REPO_SLUG_RE.search(line):
                issues.append(
                    DocIssue(
                        doc_name,
                        line_no,
                        "Stale repository slug 'UnrealDanny/BellaSDK'; update to "
                        "'Neo-DannyDeTour/BellaSDK'.",
                    )
                )
    return issues


def _format_godot_key_name(key_token: str) -> str:
    """Convert a Godot KEY_* suffix (e.g. D, KP_1) into human-readable shortcut label."""
    if key_token.startswith("KP_"):
        return f"Numpad {key_token[3:]}"
    return key_token


def read_molotok_drop_to_floor_shortcut(repo_root: Path) -> str | None:
    """Read the default Drop to Floor shortcut from addons/molotok/molotok_shortcuts.gd."""
    shortcuts_path = repo_root / "addons" / "molotok" / "molotok_shortcuts.gd"
    if not shortcuts_path.is_file():
        return None
    text = shortcuts_path.read_text(encoding="utf-8")
    block_match = DROP_TO_FLOOR_BLOCK_RE.search(text)
    if not block_match:
        return None
    block = block_match.group(1)
    key_match = KEYCODE_RE.search(block)
    if not key_match:
        return None

    modifiers = {"ctrl": False, "alt": False, "shift": False}
    for mod_name, mod_val in MODIFIER_BOOL_RE.findall(block):
        modifiers[mod_name] = mod_val == "true"

    parts: list[str] = []
    if modifiers["ctrl"]:
        parts.append("Ctrl")
    if modifiers["alt"]:
        parts.append("Alt")
    if modifiers["shift"]:
        parts.append("Shift")
    parts.append(_format_godot_key_name(key_match.group(1)))
    return "+".join(parts)


def check_molotok_drop_to_floor_shortcut(
    repo_root: Path, doc_names: Sequence[str]
) -> list[DocIssue]:
    """Verify Drop to Floor shortcut mentions match addons/molotok/molotok_shortcuts.gd."""
    expected = read_molotok_drop_to_floor_shortcut(repo_root)
    if not expected:
        return []

    issues: list[DocIssue] = []
    for doc_name in doc_names:
        doc_path = repo_root / doc_name
        if not doc_path.is_file():
            continue
        text = doc_path.read_text(encoding="utf-8")
        for line_no, line, _heading in _iter_non_fenced_lines(text):
            if not DROP_TO_FLOOR_RE.search(line):
                continue
            for match in SHORTCUT_TOKEN_RE.finditer(line):
                found = match.group(1).strip()
                if found.lower() != expected.lower():
                    issues.append(
                        DocIssue(
                            doc_name,
                            line_no,
                            f"Drop to Floor shortcut '{found}' does not match '{expected}' "
                            "defined in 'addons/molotok/molotok_shortcuts.gd'.",
                        )
                    )
    return issues


def validate_onboarding_docs(repo_root: Path) -> list[DocIssue]:
    """Run all onboarding documentation checks against ``repo_root``."""
    doc_names = discover_scanned_docs(repo_root)
    issues: list[DocIssue] = []
    for doc_name in doc_names:
        issues.extend(check_doc_file_references(repo_root, doc_name))
    issues.extend(check_readme_boot_flow(repo_root))
    issues.extend(check_f5_boot_scene_claims(repo_root, doc_names))
    issues.extend(check_contributing_runners(repo_root))
    issues.extend(check_stale_release_and_repo_refs(repo_root, doc_names))
    issues.extend(check_molotok_drop_to_floor_shortcut(repo_root, doc_names))
    return issues


def parse_args(argv: Sequence[str] | None = None) -> argparse.Namespace:
    """Parse CLI arguments."""
    parser = argparse.ArgumentParser(
        description="Verify BellaSDK root onboarding docs match repository files and boot config."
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
    issues = validate_onboarding_docs(repo_root)
    if issues:
        print("Onboarding documentation check failed:", file=sys.stderr)
        for issue in issues:
            print(f"  - {issue.format()}", file=sys.stderr)
        return 1

    print(
        "OK: Onboarding documentation references, boot flow, and canonical runners are aligned."
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
