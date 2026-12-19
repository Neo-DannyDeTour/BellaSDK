#!/usr/bin/env python3
"""Generate minimal format-valid stub assets for excluded files in CI/headless runs.

Scans tracked Godot scenes (``.tscn``), resources (``.tres``), and scripts
(``.gd``) for quote-delimited ``res://`` references as well as GDScript
``const`` path concatenations (such as ``ICON_BASE_PATH + "keyboard_a.png"``),
skips format-string templates and protected directories, and writes minimal
format-valid placeholder payloads for missing assets without ever overwriting
existing files.
"""

from __future__ import annotations

import argparse
import base64
import re
import struct
import subprocess
import sys
from dataclasses import dataclass
from pathlib import Path

SCAN_GLOBS: tuple[str, ...] = ("*.tscn", "*.tres", "*.gd")
SKIP_SCAN_DIRS: frozenset[str] = frozenset(
    {"addons", ".godot", ".git", ".agents", "test"}
)
FORBIDDEN_TARGET_DIRS: frozenset[str] = frozenset({"addons", ".godot", ".git"})

# Match quote-delimited res:// paths so embedded spaces are preserved intact.
QUOTED_RES_RE = re.compile(r"""(["'])res://([^"'\r\n]+)\1""")

# Match GDScript string constant declarations initialized to a res:// path.
GDSCRIPT_CONST_RES_RE = re.compile(
    r"""^\s*const\s+([A-Za-z_][A-Za-z0-9_]*)\s*(?::\s*String\s*)?=\s*(["'])res://([^"'\r\n]+)\2""",
    re.MULTILINE,
)

# Valid 1x1 PNG (RGBA/grayscale).
DUMMY_PNG: bytes = base64.b64decode(
    "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII="
)

# Valid 1x1 baseline DCT JPEG.
DUMMY_JPG: bytes = base64.b64decode(
    "/9j/4AAQSkZJRgABAQAAAQABAAD/2wBDABALDA4MChAODQ4SERATGCgaGBYWGDEjJR0oOjM9PDkzODdASFxOQERXRTc4UG1RV19iZ2hnPk1xeXBkeFxlZ2P/wAALCAABAAEBAREA/8QAFAABAAAAAAAAAAAAAAAAAAAAB//EABQQAQAAAAAAAAAAAAAAAAAAAAD/2gAIAQEAAD8AP3//2Q=="
)

# Valid 1x1 Radiance RGBE HDR image.
DUMMY_HDR: bytes = (
    b"#?RADIANCE\n"
    b"FORMAT=32-bit_rle_rgbe\n"
    b"\n"
    b"-Y 1 +X 1\n"
    b"\x00\x00\x00\x00"
)

# Valid 1x1 uncompressed 32-bit RGBA TGA image (18-byte header + 4-byte BGRA pixel).
DUMMY_TGA: bytes = (
    struct.pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0, 1, 1, 32, 8)
    + b"\x00\x00\x00\xff"
)


def _build_silent_wav(sample_rate: int = 44100, num_frames: int = 4) -> bytes:
    """Build a valid 16-bit PCM mono WAV with ``num_frames`` silent sample frames."""
    channels = 1
    bits_per_sample = 16
    block_align = channels * (bits_per_sample // 8)
    byte_rate = sample_rate * block_align
    data = b"\x00" * (num_frames * block_align)
    riff_size = 36 + len(data)
    return (
        struct.pack("<4sI4s", b"RIFF", riff_size, b"WAVE")
        + struct.pack(
            "<4sIHHIIHH",
            b"fmt ",
            16,
            1,  # PCM
            channels,
            sample_rate,
            byte_rate,
            block_align,
            bits_per_sample,
        )
        + struct.pack("<4sI", b"data", len(data))
        + data
    )


# Valid 16-bit PCM mono 44100 Hz WAV containing 4 silent sample frames (non-empty data chunk).
DUMMY_WAV: bytes = _build_silent_wav()

# Valid silent MPEG-1 Layer III (32 kbps, 44100 Hz, mono, 104-byte frame).
DUMMY_MP3: bytes = base64.b64decode(
    "//sQxAADwAABpAAAACAAADSAAAAETEFNRTMuMTAwVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVU="
)

# Valid silent Ogg Vorbis stream (44100 Hz mono, 64 silent PCM samples, valid Ogg CRC32 pages).
DUMMY_OGG: bytes = base64.b64decode(
    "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"
)


def _build_minimal_glb() -> bytes:
    """Build a valid minimal glTF 2.0 binary container."""
    json_chunk = b'{"asset":{"version":"2.0"},"scene":0,"scenes":[{"nodes":[]}]}'
    json_chunk += b" " * ((4 - len(json_chunk) % 4) % 4)
    return (
        struct.pack("<III", 0x46546C67, 2, 12 + 8 + len(json_chunk))
        + struct.pack("<II", len(json_chunk), 0x4E4F534A)
        + json_chunk
    )


DUMMY_GLB: bytes = _build_minimal_glb()
DUMMY_OBJ: bytes = b"v 0 0 0\nv 1 0 0\nv 0 1 0\nf 1 2 3\n"
DUMMY_TRES: bytes = b'[gd_resource type="StandardMaterial3D" format=3]\n[resource]\n'
DUMMY_TSCN: bytes = b'[gd_scene format=3]\n[node name="DummySubScene" type="Node3D"]\n'
DUMMY_GD: bytes = b"extends Node\n"

SETTINGS_LEVEL_TSCN: bytes = (
    b'[gd_scene format=3]\n[node name="SettingsLevel" type="Node3D"]\n'
)

STUB_PAYLOADS: dict[str, bytes] = {
    ".png": DUMMY_PNG,
    ".jpg": DUMMY_JPG,
    ".jpeg": DUMMY_JPG,
    ".hdr": DUMMY_HDR,
    ".tga": DUMMY_TGA,
    ".wav": DUMMY_WAV,
    ".mp3": DUMMY_MP3,
    ".ogg": DUMMY_OGG,
    ".glb": DUMMY_GLB,
    ".obj": DUMMY_OBJ,
    ".tres": DUMMY_TRES,
    ".tscn": DUMMY_TSCN,
    ".gd": DUMMY_GD,
}


@dataclass(frozen=True)
class StubGenerationResult:
    """Summary of stub generation execution."""

    created_paths: tuple[Path, ...]
    skipped_existing: int
    skipped_unsupported: int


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


def _normalize_rel_path(rel_path: str) -> str:
    """Collapse repeated forward slashes in a relative ``res://`` path."""
    return re.sub(r"/{2,}", "/", rel_path)


def extract_res_references(text: str, *, is_gdscript: bool = False) -> set[str]:
    """Extract relative ``res://`` paths from Godot scene/resource/script text.

    Preserves spaces inside quoted ``res://`` strings and, for GDScript files,
    resolves ``const NAME = "res://..."`` prefix concatenations such as
    ``preload(ICON_BASE_PATH + "keyboard_a.png")``.
    """
    refs: set[str] = set()
    for match in QUOTED_RES_RE.finditer(text):
        refs.add(_normalize_rel_path(match.group(2)))

    if is_gdscript:
        const_paths: dict[str, str] = {}
        for const_match in GDSCRIPT_CONST_RES_RE.finditer(text):
            const_paths[const_match.group(1)] = const_match.group(3)

        for const_name, base_path in const_paths.items():
            concat_re = re.compile(
                rf"""\b{re.escape(const_name)}\s*\+\s*(["'])([^"'\r\n]+)\1"""
            )
            for concat_match in concat_re.finditer(text):
                joined = _normalize_rel_path(base_path + concat_match.group(2))
                refs.add(joined)

    return refs


def is_valid_stub_relative_path(rel_path: str) -> bool:
    """Return True if ``rel_path`` is a safe, concrete repository-relative file path."""
    if not rel_path:
        return False
    if rel_path != rel_path.strip():
        return False
    if rel_path.startswith("/") or "\\" in rel_path:
        return False
    # Skip format-string templates (e.g. chunk_%d_%d.scn or {name}).
    if any(ch in rel_path for ch in ("%", "{", "}")):
        return False

    parts = Path(rel_path).parts
    if not parts or ".." in parts:
        return False
    if parts[0] in FORBIDDEN_TARGET_DIRS:
        return False

    return True


def collect_referenced_paths(repo_root: Path) -> set[str]:
    """Scan ``repo_root`` for all referenced relative ``res://`` paths."""
    refs: set[str] = set()
    for pattern in SCAN_GLOBS:
        is_gdscript = pattern == "*.gd"
        for file_path in repo_root.rglob(pattern):
            rel_parts = file_path.relative_to(repo_root).parts
            if any(part in SKIP_SCAN_DIRS for part in rel_parts):
                continue
            if not file_path.is_file():
                continue
            text = file_path.read_text(encoding="utf-8", errors="ignore")
            refs.update(extract_res_references(text, is_gdscript=is_gdscript))
    return refs


def generate_stubs(
    repo_root: Path, *, dry_run: bool = False
) -> StubGenerationResult:
    """Create minimal format-valid stub files for missing referenced assets."""
    resolved_root = repo_root.resolve()
    refs = collect_referenced_paths(resolved_root)

    created: list[Path] = []
    skipped_existing = 0
    skipped_unsupported = 0

    for rel_path in sorted(refs):
        if not is_valid_stub_relative_path(rel_path):
            continue

        target = (resolved_root / rel_path).resolve()
        try:
            target.relative_to(resolved_root)
        except ValueError:
            continue

        if target.exists():
            skipped_existing += 1
            continue

        ext = target.suffix.lower()
        payload = STUB_PAYLOADS.get(ext)
        if payload is None:
            skipped_unsupported += 1
            continue

        if not dry_run:
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(payload)
        created.append(target)

    settings_level = resolved_root / "player" / "settings_level.tscn"
    if not settings_level.exists():
        if not dry_run:
            settings_level.parent.mkdir(parents=True, exist_ok=True)
            settings_level.write_bytes(SETTINGS_LEVEL_TSCN)
        created.append(settings_level)

    return StubGenerationResult(
        created_paths=tuple(created),
        skipped_existing=skipped_existing,
        skipped_unsupported=skipped_unsupported,
    )


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Generate minimal format-valid stub assets for excluded files."
    )
    parser.add_argument(
        "--repo-root",
        type=Path,
        default=None,
        help="Path to the repository root (defaults to current Git repository).",
    )
    parser.add_argument(
        "--dry-run",
        action="store_true",
        help="Report how many stub files would be created without writing files.",
    )
    args = parser.parse_args(argv)

    repo_root = resolve_repo_root(args.repo_root)
    result = generate_stubs(repo_root, dry_run=args.dry_run)
    action = "Would create" if args.dry_run else "Created"
    print(f"{action} {len(result.created_paths)} stub files.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
