#!/usr/bin/env python3
"""Validate Git LFS tracking attributes and index pointers for binary assets.

Reads all ``filter=lfs`` extension rules from ``.gitattributes``, checks every
tracked regular file matching those extensions case-insensitively, verifies
that Git resolves ``filter=lfs`` for each path, and validates that every
non-empty blob in the Git index is a valid Git LFS v1 pointer.
"""

from __future__ import annotations

import argparse
import fnmatch
import io
import os
import re
import subprocess
import sys
from dataclasses import dataclass
from pathlib import Path

REGULAR_FILE_MODES = frozenset({"100644", "100755"})
LFS_POINTER_VERSION = "version https://git-lfs.github.com/spec/v1"
LFS_POINTER_MAX_BYTES = 1024
LFS_OID_RE = re.compile(r"^oid sha256:[0-9a-f]{64}$")
LFS_SIZE_RE = re.compile(r"^size [0-9]+$")


@dataclass(frozen=True)
class TrackedEntry:
    """A tracked regular file entry from ``git ls-files --stage``."""

    path: str
    oid: str
    mode: str


@dataclass(frozen=True)
class ValidationError:
    """A single Git LFS validation failure for a repository path."""

    path: str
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


def parse_lfs_extensions(gitattributes_path: Path) -> set[str]:
    """Extract lowercase dotted extensions with ``filter=lfs`` from ``.gitattributes``."""
    if not gitattributes_path.is_file():
        raise FileNotFoundError(f"Missing .gitattributes at {gitattributes_path}")

    extensions: set[str] = set()
    for raw_line in gitattributes_path.read_text(encoding="utf-8").splitlines():
        line = raw_line.strip()
        if not line or line.startswith("#"):
            continue
        tokens = line.split()
        if len(tokens) < 2:
            continue
        pattern, attrs = tokens[0], tokens[1:]
        if "filter=lfs" not in attrs:
            continue
        if pattern.startswith("*.") and "/" not in pattern:
            ext = pattern[1:].lower()
            if len(ext) > 1:
                extensions.add(ext)
    return extensions


def parse_lfs_exempt_patterns(gitattributes_path: Path) -> set[str]:
    """Extract exact paths and directory-scoped globs exempted with ``-filter`` in root ``.gitattributes``.

    Bare root globs (e.g. ``*.png``) or patterns whose first path segment contains a wildcard
    are ignored so strict LFS enforcement cannot be bypassed globally.
    """
    if not gitattributes_path.is_file():
        return set()

    exempt_patterns: set[str] = set()
    for raw_line in gitattributes_path.read_text(encoding="utf-8").splitlines():
        line = raw_line.strip()
        if not line or line.startswith("#"):
            continue
        tokens = line.split()
        if len(tokens) < 2:
            continue
        pattern, attrs = tokens[0], tokens[1:]
        if "-filter" not in attrs and "!filter" not in attrs:
            continue
        normalized = pattern.lstrip("/")
        has_glob = any(ch in normalized for ch in "*?[")
        if has_glob:
            if "/" not in normalized or "**" in normalized:
                continue
            first_segment = normalized.split("/", 1)[0]
            if any(ch in first_segment for ch in "*?["):
                continue
        exempt_patterns.add(normalized)
    return exempt_patterns


def is_path_lfs_exempt(path: str, exempt_patterns: set[str]) -> bool:
    """Return True if ``path`` matches an exact path or directory-scoped glob exemption."""
    if path in exempt_patterns:
        return True
    path_parts = path.split("/")
    for pattern in exempt_patterns:
        if not any(ch in pattern for ch in "*?["):
            continue
        pattern_parts = pattern.split("/")
        if len(path_parts) != len(pattern_parts):
            continue
        if all(
            fnmatch.fnmatchcase(part, pat_part)
            for part, pat_part in zip(path_parts, pattern_parts)
        ):
            return True
    return False


def parse_lfs_exempt_paths(gitattributes_path: Path) -> set[str]:
    """Extract exact non-glob paths explicitly exempted with ``-filter`` in root ``.gitattributes``."""
    return {
        pattern
        for pattern in parse_lfs_exempt_patterns(gitattributes_path)
        if not any(ch in pattern for ch in "*?[")
    }


def list_tracked_binary_entries(
    repo_root: Path, lfs_extensions: set[str]
) -> list[TrackedEntry]:
    """Return tracked regular files whose extension matches ``lfs_extensions`` case-insensitively."""
    result = subprocess.run(
        ["git", "-C", str(repo_root), "ls-files", "-z", "--stage"],
        capture_output=True,
        check=True,
    )

    entries: list[TrackedEntry] = []
    for record in result.stdout.split(b"\x00"):
        if not record:
            continue
        meta_bytes, sep, path_bytes = record.partition(b"\t")
        if not sep:
            continue
        meta_parts = meta_bytes.decode("ascii").split(" ")
        if len(meta_parts) < 3:
            continue
        mode, oid = meta_parts[0], meta_parts[1]
        if mode not in REGULAR_FILE_MODES:
            continue

        path = path_bytes.decode("utf-8", errors="surrogateescape")
        ext = os.path.splitext(path)[1].lower()
        if ext in lfs_extensions:
            entries.append(TrackedEntry(path=path, oid=oid, mode=mode))

    return entries


def check_filter_attributes(
    repo_root: Path, paths: list[str]
) -> dict[str, str]:
    """Batch-check the Git ``filter`` attribute for ``paths`` using NUL-delimited I/O."""
    if not paths:
        return {}

    stdin_payload = b"".join(
        path.encode("utf-8", errors="surrogateescape") + b"\x00"
        for path in paths
    )
    result = subprocess.run(
        ["git", "-C", str(repo_root), "check-attr", "-z", "filter", "--stdin"],
        input=stdin_payload,
        capture_output=True,
        check=True,
    )

    tokens = result.stdout.split(b"\x00")
    # Remove trailing empty element produced by the final NUL terminator.
    if tokens and tokens[-1] == b"":
        tokens.pop()

    if len(tokens) % 3 != 0:
        raise RuntimeError(
            f"Unexpected git check-attr -z output token count: {len(tokens)}"
        )

    attrs: dict[str, str] = {}
    for idx in range(0, len(tokens), 3):
        path = tokens[idx].decode("utf-8", errors="surrogateescape")
        value = tokens[idx + 2].decode("utf-8", errors="replace")
        attrs[path] = value
    return attrs


def read_index_blobs(
    repo_root: Path, oids: list[str]
) -> dict[str, tuple[int, bytes] | None]:
    """Batch-read Git index blobs for ``oids`` via ``git cat-file --batch``."""
    unique_oids = list(dict.fromkeys(oids))
    if not unique_oids:
        return {}

    stdin_payload = ("\n".join(unique_oids) + "\n").encode("ascii")
    result = subprocess.run(
        ["git", "-C", str(repo_root), "cat-file", "--batch"],
        input=stdin_payload,
        capture_output=True,
        check=True,
    )

    blobs: dict[str, tuple[int, bytes] | None] = {}
    stream = io.BytesIO(result.stdout)
    for expected_oid in unique_oids:
        header_line = stream.readline()
        if not header_line:
            raise RuntimeError(
                f"Unexpected EOF from git cat-file --batch while reading {expected_oid}"
            )
        header = header_line.rstrip(b"\n").decode("ascii")
        parts = header.split(" ")
        if len(parts) == 2 and parts[1] == "missing":
            blobs[parts[0]] = None
            continue
        if len(parts) != 3:
            raise RuntimeError(
                f"Unexpected git cat-file --batch header: {header!r}"
            )
        oid, _obj_type, size_str = parts
        size = int(size_str)
        content = stream.read(size)
        trailing = stream.read(1)
        if len(content) != size or trailing != b"\n":
            raise RuntimeError(
                f"Corrupted git cat-file --batch payload for object {oid}"
            )
        blobs[oid] = (size, content)

    return blobs


def is_valid_lfs_pointer(content: bytes) -> bool:
    """Return True if ``content`` is a valid Git LFS v1 pointer payload."""
    if not content or len(content) > LFS_POINTER_MAX_BYTES:
        return False

    try:
        text = content.decode("utf-8")
    except UnicodeDecodeError:
        return False

    lines = text.splitlines()
    if not lines or lines[0] != LFS_POINTER_VERSION:
        return False

    has_oid = any(LFS_OID_RE.match(line) for line in lines[1:])
    has_size = any(LFS_SIZE_RE.match(line) for line in lines[1:])
    return has_oid and has_size


def validate_repository(repo_root: Path) -> tuple[int, list[ValidationError]]:
    """Validate all tracked LFS binary files in ``repo_root``.

    Returns ``(checked_count, errors)``.
    """
    gitattributes_path = repo_root / ".gitattributes"
    try:
        lfs_extensions = parse_lfs_extensions(gitattributes_path)
    except FileNotFoundError as exc:
        return 0, [ValidationError(path=".gitattributes", message=str(exc))]

    if not lfs_extensions:
        return 0, [
            ValidationError(
                path=".gitattributes",
                message="No filter=lfs extension rules found in .gitattributes.",
            )
        ]

    exempt_patterns = parse_lfs_exempt_patterns(gitattributes_path)
    entries = [
        entry
        for entry in list_tracked_binary_entries(repo_root, lfs_extensions)
        if not is_path_lfs_exempt(entry.path, exempt_patterns)
    ]
    if not entries:
        return 0, []

    paths = [entry.path for entry in entries]
    filter_attrs = check_filter_attributes(repo_root, paths)
    blobs = read_index_blobs(repo_root, [entry.oid for entry in entries])

    errors: list[ValidationError] = []
    for entry in entries:
        attr_value = filter_attrs.get(entry.path, "unspecified")
        if attr_value != "lfs":
            errors.append(
                ValidationError(
                    path=entry.path,
                    message=(
                        f"'{entry.path}' is not tracked by Git LFS "
                        f"(filter={attr_value}). Update .gitattributes."
                    ),
                )
            )

        blob_info = blobs.get(entry.oid)
        if blob_info is None:
            errors.append(
                ValidationError(
                    path=entry.path,
                    message=f"'{entry.path}' references missing Git object {entry.oid}.",
                )
            )
            continue

        blob_size, content = blob_info
        # Git LFS stores empty 0-byte files without pointer headers.
        if blob_size == 0:
            continue

        if not is_valid_lfs_pointer(content):
            errors.append(
                ValidationError(
                    path=entry.path,
                    message=(
                        f"'{entry.path}' is stored as a raw Git blob ({blob_size} bytes) "
                        "instead of a valid Git LFS pointer."
                    ),
                )
            )

    return len(entries), errors


def _escape_gha_data(value: str) -> str:
    return value.replace("%", "%25").replace("\r", "%0D").replace("\n", "%0A")


def _escape_gha_property(value: str) -> str:
    return (
        _escape_gha_data(value)
        .replace(":", "%3A")
        .replace(",", "%2C")
    )


def format_error(error: ValidationError, *, github_actions: bool) -> str:
    """Format a validation error for console or GitHub Actions output."""
    if github_actions:
        file_prop = _escape_gha_property(error.path)
        message = _escape_gha_data(error.message)
        return f"::error file={file_prop}::{message}"
    return f"ERROR: {error.path}: {error.message}"


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Validate Git LFS attributes and pointer blobs for tracked binary assets."
    )
    parser.add_argument(
        "--repo-root",
        type=Path,
        default=None,
        help="Path to the Git repository root (defaults to current repository).",
    )
    args = parser.parse_args(argv)

    repo_root = resolve_repo_root(args.repo_root)
    github_actions = os.environ.get("GITHUB_ACTIONS", "").lower() == "true"

    checked_count, errors = validate_repository(repo_root)
    if errors:
        for error in errors:
            print(format_error(error, github_actions=github_actions))
        print(
            f"Git LFS validation failed with {len(errors)} error(s) "
            f"across {checked_count} tracked binary file(s)."
        )
        return 1

    print(
        f"Git LFS validation passed: {checked_count} tracked binary file(s) "
        "have valid filter=lfs attributes and LFS pointers."
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
