#!/usr/bin/env python3
"""Verify exported BellaSDK release artifacts and audit PCK manifests.

Shared pure-stdlib verifier used by both ``tools/scripts/publish_release.sh``
and ``.github/workflows/ci-build.yml``.

Supports two modes:
- Single platform export directory (``--platform-dir`` + ``--binary-name``)
- Full release root directory (``--release-dir``), checking both
  ``BellaSDK_Linux`` and ``BellaSDK_Windows``

Fails with exit code 1 when any required binary or ``BellaSDK.pck`` archive is
missing, unreadable, 0 bytes, malformed, empty, or contains forbidden
non-runtime entries detected by ``tools/scripts/audit_export_pck.py``.
"""

from __future__ import annotations

import argparse
import pathlib
import struct
import sys
from dataclasses import dataclass

SCRIPT_DIR = pathlib.Path(__file__).resolve().parent
if str(SCRIPT_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPT_DIR))

import audit_export_pck  # noqa: E402

DEFAULT_PCK_NAME = "BellaSDK.pck"


@dataclass(frozen=True)
class PlatformSpec:
    """Expected exported artifact layout for one release platform."""

    dir_name: str
    binary_name: str
    pck_name: str = DEFAULT_PCK_NAME


RELEASE_PLATFORMS: tuple[PlatformSpec, ...] = (
    PlatformSpec(dir_name="BellaSDK_Linux", binary_name="BellaSDK.x86_64"),
    PlatformSpec(dir_name="BellaSDK_Windows", binary_name="BellaSDK.exe"),
)


def _format_size(num_bytes: int) -> str:
    """Return a concise human-readable byte size string."""
    size = float(num_bytes)
    for unit in ("B", "KiB", "MiB", "GiB"):
        if size < 1024.0 or unit == "GiB":
            if unit == "B":
                return f"{int(size)} B"
            return f"{size:.1f} {unit}"
        size /= 1024.0
    return f"{num_bytes} B"


def _verify_non_empty_readable_file(path: pathlib.Path, label: str) -> tuple[int | None, str | None]:
    """Verify ``path`` exists, is a regular readable file, and is non-empty.

    Returns ``(size_bytes, None)`` on success or ``(None, error_message)`` on failure.
    """
    if not path.is_file():
        return None, f"Expected {label} '{path}' is missing or not a regular file."

    try:
        size = path.stat().st_size
    except OSError as exc:
        return None, f"Failed to stat {label} '{path}': {exc}"

    if size <= 0:
        return None, f"Expected {label} '{path}' is empty (0 bytes)."

    try:
        with path.open("rb") as handle:
            first_byte = handle.read(1)
    except OSError as exc:
        return None, f"Expected {label} '{path}' is unreadable: {exc}"

    if not first_byte:
        return None, f"Expected {label} '{path}' is empty (0 bytes)."

    return size, None


def verify_platform_dir(
    platform_dir: pathlib.Path,
    binary_name: str,
    pck_name: str = DEFAULT_PCK_NAME,
) -> list[str]:
    """Verify one exported platform directory and audit its PCK manifest.

    Returns a list of error messages (empty list means verification passed).
    """
    errors: list[str] = []

    if not platform_dir.is_dir():
        return [f"Export platform directory does not exist: '{platform_dir}'."]

    binary_path = platform_dir / binary_name
    pck_path = platform_dir / pck_name

    binary_size, binary_err = _verify_non_empty_readable_file(binary_path, "exported binary")
    if binary_err is not None:
        errors.append(binary_err)

    pck_size, pck_err = _verify_non_empty_readable_file(pck_path, "exported PCK archive")
    if pck_err is not None:
        errors.append(pck_err)
        return errors

    try:
        entries = audit_export_pck.read_pck_entries(pck_path)
    except (OSError, ValueError, struct.error) as exc:
        errors.append(f"Failed to parse PCK archive '{pck_path}': {exc}")
        return errors

    if not entries:
        errors.append(f"Exported PCK archive '{pck_path}' contains zero entries.")
        return errors

    violations = audit_export_pck.find_forbidden_entries(entries)
    if violations:
        preview = "\n".join(f"  - {item}" for item in violations[:50])
        suffix = f"\n  ... and {len(violations) - 50} more." if len(violations) > 50 else ""
        errors.append(
            f"PCK manifest audit failed for '{pck_path}': "
            f"found {len(violations)} forbidden non-runtime entry(ies):\n{preview}{suffix}"
        )
        return errors

    if errors:
        return errors

    assert binary_size is not None and pck_size is not None
    sunshine_count = sum(1 for e in entries if e.lower().startswith("addons/sunshineclouds2/"))
    print(
        f"OK: Verified '{platform_dir}' "
        f"({binary_name}: {_format_size(binary_size)}, "
        f"{pck_name}: {_format_size(pck_size)}, "
        f"{len(entries)} PCK entries, {sunshine_count} SunshineClouds2 runtime entries, "
        "0 forbidden non-runtime entries)."
    )
    return []


def verify_release_dir(release_dir: pathlib.Path) -> list[str]:
    """Verify both Linux and Windows platform directories under ``release_dir``."""
    if not release_dir.is_dir():
        return [f"Release export root directory does not exist: '{release_dir}'."]

    errors: list[str] = []
    for spec in RELEASE_PLATFORMS:
        errors.extend(
            verify_platform_dir(
                release_dir / spec.dir_name,
                binary_name=spec.binary_name,
                pck_name=spec.pck_name,
            )
        )
    return errors


def _build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        description=(
            "Verify exported BellaSDK binaries and audit BellaSDK.pck manifests "
            "for a single platform directory or a full release root."
        )
    )
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument(
        "--platform-dir",
        type=pathlib.Path,
        help="Path to a single platform export directory (e.g. build/BellaSDK_Linux).",
    )
    mode.add_argument(
        "--release-dir",
        type=pathlib.Path,
        help="Path to a release root containing BellaSDK_Linux and BellaSDK_Windows.",
    )
    parser.add_argument(
        "--binary-name",
        type=str,
        default=None,
        help="Expected binary filename inside --platform-dir (e.g. BellaSDK.x86_64 or BellaSDK.exe).",
    )
    parser.add_argument(
        "--pck-name",
        type=str,
        default=DEFAULT_PCK_NAME,
        help=f"Expected PCK filename inside --platform-dir (default: {DEFAULT_PCK_NAME}).",
    )
    return parser


def main(argv: list[str] | None = None) -> int:
    parser = _build_parser()
    args = parser.parse_args(argv)

    if args.platform_dir is not None:
        if not args.binary_name:
            parser.error("--binary-name is required when using --platform-dir.")
        errors = verify_platform_dir(
            args.platform_dir,
            binary_name=args.binary_name,
            pck_name=args.pck_name,
        )
    else:
        if args.binary_name is not None:
            parser.error("--binary-name cannot be used with --release-dir.")
        errors = verify_release_dir(args.release_dir)

    if errors:
        for err in errors:
            print(f"::error::{err}", file=sys.stderr)
        return 1

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
