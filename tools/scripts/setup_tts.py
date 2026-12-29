#!/usr/bin/env python3
"""Zero-compile neural TTS bootstrapper for BellaSDK.

Downloads official prebuilt ``sherpa-onnx-offline-tts`` runtime binaries and
default female voice packs (Kokoro-82M multilingual for EN/ES + Piper Irina
for RU) without requiring C++ toolchains or manual compilation.
"""

from __future__ import annotations

import argparse
import pathlib
import platform
import shutil
import stat
import sys
import tarfile
import tempfile
import urllib.request

DEFAULT_REPO_ROOT = pathlib.Path(__file__).resolve().parents[2]
SHERPA_VERSION = "v1.12.14"
SHERPA_RELEASE_BASE = (
    f"https://github.com/k2-fsa/sherpa-onnx/releases/download/{SHERPA_VERSION}/"
)
MODELS_RELEASE_BASE = (
    "https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/"
)

PLATFORM_ARCHIVES: dict[str, str] = {
    "linux": f"sherpa-onnx-{SHERPA_VERSION}-linux-x64-shared.tar.bz2",
    "windows": f"sherpa-onnx-{SHERPA_VERSION}-win-x64-shared-MT-Release.tar.bz2",
    "macos": f"sherpa-onnx-{SHERPA_VERSION}-osx-universal2-shared.tar.bz2",
}

MODEL_ARCHIVES: dict[str, tuple[str, str]] = {
    "kokoro": (
        "kokoro-int8-multi-lang-v1_0.tar.bz2",
        "kokoro-int8-multi-lang-v1_0",
    ),
    "ru": (
        "vits-piper-ru_RU-irina-medium.tar.bz2",
        "vits-piper-ru_RU-irina-medium",
    ),
}


def detect_platform() -> str:
    """Return normalized host platform key ('linux', 'windows', or 'macos')."""
    sys_name = platform.system().lower()
    if sys_name.startswith("linux"):
        return "linux"
    if sys_name.startswith("windows"):
        return "windows"
    if sys_name.startswith("darwin"):
        return "macos"
    raise RuntimeError(f"Unsupported host platform: {platform.system()}")


def download_file(url: str, dest: pathlib.Path) -> None:
    """Download ``url`` to ``dest`` atomically with simple progress logging."""
    print(f"Downloading {url} ...")
    dest.parent.mkdir(parents=True, exist_ok=True)
    tmp_path = dest.with_suffix(dest.suffix + ".part")
    req = urllib.request.Request(url, headers={"User-Agent": "BellaSDK-SetupTTS/1.0"})
    with urllib.request.urlopen(req, timeout=120) as resp, tmp_path.open("wb") as out:
        shutil.copyfileobj(resp, out, length=1024 * 256)
    tmp_path.replace(dest)


def safe_extract_tar(
    archive_path: pathlib.Path,
    dest_dir: pathlib.Path,
    strip_components: int = 0,
) -> None:
    """Safely extract a tar archive while guarding against path traversal."""
    dest_resolved = dest_dir.resolve()
    dest_dir.mkdir(parents=True, exist_ok=True)

    with tarfile.open(archive_path, "r:*") as tf:
        for member in tf.getmembers():
            parts = pathlib.PurePosixPath(member.name).parts
            if len(parts) <= strip_components:
                continue
            rel_parts = parts[strip_components:]
            if any(p in ("..", "/") or p.startswith("\\") for p in rel_parts):
                raise ValueError(f"Unsafe archive entry path: {member.name}")
            target = (dest_dir / pathlib.Path(*rel_parts)).resolve()
            if not str(target).startswith(str(dest_resolved)):
                raise ValueError(f"Archive path escapes destination: {member.name}")
            if member.isdir():
                target.mkdir(parents=True, exist_ok=True)
            elif member.isfile():
                target.parent.mkdir(parents=True, exist_ok=True)
                extracted = tf.extractfile(member)
                if extracted is None:
                    continue
                with extracted, target.open("wb") as out_fh:
                    shutil.copyfileobj(extracted, out_fh)
                if member.mode & 0o111:
                    target.chmod(target.stat().st_mode | stat.S_IXUSR | stat.S_IXGRP | stat.S_IXOTH)


def install_runtime(
    target_platform: str,
    runtime_dir: pathlib.Path,
    skip_existing: bool,
) -> pathlib.Path:
    """Download and extract prebuilt sherpa-onnx-offline-tts runtime."""
    exe_name = (
        "sherpa-onnx-offline-tts.exe"
        if target_platform == "windows"
        else "sherpa-onnx-offline-tts"
    )
    exe_path = runtime_dir / "bin" / exe_name
    if skip_existing and exe_path.is_file():
        print(f"Runtime already present: {exe_path}")
        return exe_path

    archive_name = PLATFORM_ARCHIVES[target_platform]
    with tempfile.TemporaryDirectory() as tmp_dir:
        archive_path = pathlib.Path(tmp_dir) / archive_name
        download_file(SHERPA_RELEASE_BASE + archive_name, archive_path)
        print(f"Extracting runtime to {runtime_dir} ...")
        safe_extract_tar(archive_path, runtime_dir, strip_components=1)

    if target_platform != "windows" and exe_path.is_file():
        exe_path.chmod(exe_path.stat().st_mode | stat.S_IXUSR | stat.S_IXGRP | stat.S_IXOTH)
    return exe_path


def install_models(
    models_dir: pathlib.Path,
    packs: list[str],
    skip_existing: bool,
) -> None:
    """Download and extract female neural TTS voice model packs."""
    models_dir.mkdir(parents=True, exist_ok=True)
    for pack_key in packs:
        archive_name, folder_name = MODEL_ARCHIVES[pack_key]
        target_folder = models_dir / folder_name
        if skip_existing and target_folder.is_dir():
            print(f"Model already present: {target_folder}")
            continue
        with tempfile.TemporaryDirectory() as tmp_dir:
            archive_path = pathlib.Path(tmp_dir) / archive_name
            download_file(MODELS_RELEASE_BASE + archive_name, archive_path)
            print(f"Extracting {folder_name} to {models_dir} ...")
            safe_extract_tar(archive_path, models_dir, strip_components=0)


def parse_args(argv: list[str]) -> argparse.Namespace:
    """Parse command-line options for setup_tts."""
    parser = argparse.ArgumentParser(
        description="Install prebuilt sherpa-onnx-offline-tts binary and female voice models."
    )
    parser.add_argument(
        "--platform",
        choices=("auto", "linux", "windows", "macos"),
        default="auto",
        help="Target OS runtime to download (default: auto).",
    )
    parser.add_argument(
        "--packs",
        default="kokoro,ru",
        help="Comma-separated model packs to install (kokoro,ru). Default: kokoro,ru.",
    )
    parser.add_argument(
        "--runtime-dir",
        type=pathlib.Path,
        default=DEFAULT_REPO_ROOT / "tools" / "tts" / "runtime",
        help="Destination directory for sherpa-onnx runtime.",
    )
    parser.add_argument(
        "--models-dir",
        type=pathlib.Path,
        default=DEFAULT_REPO_ROOT / "models",
        help="Destination directory for voice model folders.",
    )
    parser.add_argument(
        "--export-dir",
        type=pathlib.Path,
        default=None,
        help="Optional exported build directory to stage tts/runtime and models into.",
    )
    parser.add_argument(
        "--skip-existing",
        action="store_true",
        help="Skip downloading runtime or model packs already present on disk.",
    )
    return parser.parse_args(argv)


def main(argv: list[str] | None = None) -> int:
    """CLI entrypoint."""
    args = parse_args(sys.argv[1:] if argv is None else argv)
    target_platform = detect_platform() if args.platform == "auto" else args.platform
    packs = [p.strip() for p in args.packs.split(",") if p.strip()]
    for pack in packs:
        if pack not in MODEL_ARCHIVES:
            print(f"Error: Unknown model pack '{pack}'. Valid: {list(MODEL_ARCHIVES)}", file=sys.stderr)
            return 2

    runtime_dir = args.runtime_dir
    models_dir = args.models_dir
    if args.export_dir is not None:
        runtime_dir = args.export_dir / "tts" / "runtime"
        models_dir = args.export_dir / "models"

    exe_path = install_runtime(target_platform, runtime_dir, args.skip_existing)
    install_models(models_dir, packs, args.skip_existing)
    print(f"Neural TTS setup complete. Binary: {exe_path} | Models: {models_dir}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
