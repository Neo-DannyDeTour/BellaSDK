#!/usr/bin/env python3
"""Cross-platform GUT addon bootstrapper and headless unit test runner for BellaSDK.

Installs the pinned GUT release from `.gut-version` into gitignored `addons/gut/`
using only the Python 3 standard library, optionally generates excluded asset stubs,
imports the Godot project headlessly, and executes the GUT unit test suite.
"""

from __future__ import annotations

import argparse
import os
import pathlib
import shutil
import stat
import subprocess
import sys
import tempfile
from collections.abc import Callable, Sequence

DEFAULT_GUT_REPO_URL = "https://github.com/bitwes/Gut.git"
GUT_VERSION_FILENAME = ".gut-version"
GUT_MARKER_FILENAME = ".gut-installed-version"
GUT_ENTRY_SCRIPT = "gut_cmdln.gd"
STUBS_SCRIPT_REL = pathlib.Path(".github") / "scripts" / "create_excluded_asset_stubs.py"
GUT_CONFIG_REL = pathlib.Path(".gutconfig.json")


class BootstrapError(RuntimeError):
    """Raised when a prerequisite, version manifest, or command fails."""


def default_repo_root() -> pathlib.Path:
    """Return the repository root inferred from this script's location."""
    return pathlib.Path(__file__).resolve().parents[2]


def read_gut_version(repo_root: pathlib.Path, version_override: str | None = None) -> str:
    """Resolve the pinned GUT git tag from an explicit override or `.gut-version`."""
    if version_override is not None and version_override.strip():
        return version_override.strip()

    version_file = repo_root / GUT_VERSION_FILENAME
    if not version_file.is_file():
        raise BootstrapError(
            f"Missing {GUT_VERSION_FILENAME} manifest at '{version_file}'. "
            "Create it with a pinned GUT tag (e.g. v9.7.1) or pass --version."
        )

    for raw_line in version_file.read_text(encoding="utf-8").splitlines():
        line = raw_line.strip()
        if not line or line.startswith("#"):
            continue
        return line

    raise BootstrapError(
        f"{GUT_VERSION_FILENAME} at '{version_file}' is empty. "
        "Specify a pinned GUT tag (e.g. v9.7.1) or pass --version."
    )


def _handle_remove_readonly(
    func: Callable[[str], object], path: str, _exc_info: object
) -> None:
    """Make read-only files (such as `.git/objects` on Windows) writable and retry."""
    try:
        os.chmod(path, stat.S_IWRITE)
    except OSError:
        pass
    func(path)


def remove_tree(path: pathlib.Path) -> None:
    """Recursively remove a directory tree safely on both Windows and Linux."""
    if not path.exists():
        return
    if sys.version_info >= (3, 12):
        shutil.rmtree(path, onexc=_handle_remove_readonly)
    else:
        shutil.rmtree(path, onerror=_handle_remove_readonly)


def get_installed_gut_version(addons_gut_dir: pathlib.Path) -> str | None:
    """Return the recorded GUT version if `addons/gut/` appears intact, else None."""
    entry_script = addons_gut_dir / GUT_ENTRY_SCRIPT
    marker_file = addons_gut_dir / GUT_MARKER_FILENAME
    if not entry_script.is_file() or not marker_file.is_file():
        return None
    installed = marker_file.read_text(encoding="utf-8").strip()
    return installed or None


def resolve_executable(name_or_path: str, label: str, hint: str) -> str:
    """Resolve an executable from PATH or an explicit filesystem path."""
    candidate_path = pathlib.Path(name_or_path)
    if candidate_path.is_file():
        return str(candidate_path)
    resolved = shutil.which(name_or_path)
    if resolved:
        return resolved
    raise BootstrapError(f"{label} executable '{name_or_path}' was not found on PATH. {hint}")


def ensure_gut_installed(
    repo_root: pathlib.Path,
    version: str,
    *,
    repo_url: str = DEFAULT_GUT_REPO_URL,
    force: bool = False,
) -> bool:
    """Install pinned GUT into `addons/gut/`.

    Returns True if GUT was freshly cloned and installed, or False if an existing
    matching installation was reused.
    """
    addons_dir = repo_root / "addons"
    addons_gut_dir = addons_dir / "gut"

    if not force:
        installed = get_installed_gut_version(addons_gut_dir)
        if installed == version:
            print(f"GUT {version} is already installed in {addons_gut_dir}; skipping clone.")
            return False

    git_bin = resolve_executable(
        "git",
        "Git",
        "Install Git and ensure 'git' is available on PATH.",
    )

    tmp_dir = pathlib.Path(tempfile.mkdtemp(prefix="bellasdk-gut-"))
    try:
        clone_dir = tmp_dir / "gut"
        clone_cmd = [
            git_bin,
            "clone",
            "--depth",
            "1",
            "--branch",
            version,
            repo_url,
            str(clone_dir),
        ]
        print(f"Installing GUT {version} from {repo_url} into {addons_gut_dir}...")
        try:
            subprocess.run(
                clone_cmd,
                check=True,
                capture_output=True,
                text=True,
            )
        except subprocess.CalledProcessError as exc:
            stderr = (exc.stderr or "").strip()
            detail = f"\n{stderr}" if stderr else ""
            raise BootstrapError(
                f"Failed to clone GUT {version} from '{repo_url}'. "
                "Check network access to GitHub and verify that the tag in "
                f"{GUT_VERSION_FILENAME} exists.{detail}"
            ) from exc

        cloned_addon_dir = clone_dir / "addons" / "gut"
        if not (cloned_addon_dir / GUT_ENTRY_SCRIPT).is_file():
            raise BootstrapError(
                f"Cloned GUT repository ({version}) did not contain "
                f"'addons/gut/{GUT_ENTRY_SCRIPT}'."
            )

        addons_dir.mkdir(parents=True, exist_ok=True)
        remove_tree(addons_gut_dir)
        shutil.copytree(cloned_addon_dir, addons_gut_dir)
        (addons_gut_dir / GUT_MARKER_FILENAME).write_text(
            f"{version}\n", encoding="utf-8"
        )
        print(f"Installed GUT {version} into {addons_gut_dir}.")
        return True
    finally:
        remove_tree(tmp_dir)


def normalize_test_selection(selection: str) -> str:
    """Normalize a test path or filename into the stem expected by GUT `-gselect=`."""
    normalized = selection.strip().replace("\\", "/")
    if normalized.startswith("res://"):
        normalized = normalized[len("res://") :]
    name = pathlib.PurePosixPath(normalized).name
    if name.endswith(".gd"):
        name = name[:-3]
    if not name:
        raise BootstrapError(
            f"Invalid test selection '{selection}'. Pass a test name or path such as 'test_foo'."
        )
    return name


def build_gut_command(
    godot_bin: str,
    *,
    select: str | None = None,
    unit_test_name: str | None = None,
    no_junit_xml: bool = False,
) -> list[str]:
    """Build the Godot headless GUT command line matching `.gutconfig.json`."""
    cmd = [
        godot_bin,
        "--headless",
        "-s",
        "res://addons/gut/gut_cmdln.gd",
        "-gconfig=res://.gutconfig.json",
    ]
    if select:
        cmd.append(f"-gselect={normalize_test_selection(select)}")
    if unit_test_name:
        cmd.append(f"-gunit_test_name={unit_test_name.strip()}")
    if no_junit_xml:
        cmd.append("-gjunit_xml_file=")
    cmd.extend(["-gexit", "-gignore_pause"])
    return cmd


def _run_step(cmd: Sequence[str], cwd: pathlib.Path, description: str) -> int:
    """Run a subprocess step streaming output directly to the console."""
    print(f"==> {description}")
    completed = subprocess.run(list(cmd), cwd=str(cwd), check=False)
    return completed.returncode


def build_parser() -> argparse.ArgumentParser:
    """Build the CLI argument parser."""
    parser = argparse.ArgumentParser(
        description=(
            "Bootstrap pinned GUT into addons/gut/ and run BellaSDK's headless "
            "GUT unit test suite (Windows & Linux)."
        )
    )
    parser.add_argument(
        "--bootstrap-only",
        action="store_true",
        help="Install or verify pinned GUT in addons/gut/ and exit without creating stubs or running Godot.",
    )
    parser.add_argument(
        "--skip-stubs",
        "--no-stubs",
        dest="skip_stubs",
        action="store_true",
        help="Skip running .github/scripts/create_excluded_asset_stubs.py before tests.",
    )
    parser.add_argument(
        "--skip-import",
        action="store_true",
        help="Skip running 'godot --headless --import' before executing GUT.",
    )
    parser.add_argument(
        "--select",
        "--test",
        "-s",
        dest="select",
        default=None,
        help="Run a single GUT test script (e.g. test_asset_resolver or test/unit/test_asset_resolver.gd).",
    )
    parser.add_argument(
        "--unit-test-name",
        default=None,
        help="Optional single GUT test method name passed via -gunit_test_name=<name>.",
    )
    parser.add_argument(
        "--no-junit-xml",
        action="store_true",
        help="Disable JUnit XML output by passing -gjunit_xml_file= to GUT.",
    )
    parser.add_argument(
        "--force",
        action="store_true",
        help="Force re-cloning and reinstalling GUT even if the pinned version is already present.",
    )
    parser.add_argument(
        "--version",
        default=None,
        help=f"Override the GUT git tag from {GUT_VERSION_FILENAME}.",
    )
    parser.add_argument(
        "--godot",
        default=None,
        help="Path or executable name for Godot (defaults to GODOT_BIN env var or 'godot').",
    )
    parser.add_argument(
        "--repo-url",
        default=DEFAULT_GUT_REPO_URL,
        help=f"Git repository URL for GUT (default: {DEFAULT_GUT_REPO_URL}).",
    )
    parser.add_argument(
        "--repo-root",
        type=pathlib.Path,
        default=None,
        help="Repository root directory (defaults to the root containing this script).",
    )
    return parser


def main(argv: Sequence[str] | None = None) -> int:
    """Entry point for bootstrapping GUT and running headless GUT unit tests."""
    parser = build_parser()
    args = parser.parse_args(argv)

    repo_root = (args.repo_root or default_repo_root()).resolve()

    try:
        version = read_gut_version(repo_root, args.version)

        godot_bin: str | None = None
        if not args.bootstrap_only:
            godot_candidate = args.godot or os.environ.get("GODOT_BIN") or "godot"
            godot_bin = resolve_executable(
                godot_candidate,
                "Godot",
                "Install Godot 4.8 and add it to PATH, or pass --godot <path> (or set GODOT_BIN).",
            )
            if not (repo_root / GUT_CONFIG_REL).is_file():
                raise BootstrapError(
                    f"Missing {GUT_CONFIG_REL} at '{repo_root / GUT_CONFIG_REL}'."
                )

        ensure_gut_installed(
            repo_root,
            version,
            repo_url=args.repo_url,
            force=args.force,
        )

        if args.bootstrap_only:
            return 0

        if not args.skip_stubs:
            stubs_script = repo_root / STUBS_SCRIPT_REL
            if not stubs_script.is_file():
                raise BootstrapError(f"Asset stub script not found at '{stubs_script}'.")
            rc = _run_step(
                [sys.executable, str(stubs_script)],
                cwd=repo_root,
                description="Creating excluded asset stubs",
            )
            if rc != 0:
                return rc

        assert godot_bin is not None
        if not args.skip_import:
            rc = _run_step(
                [godot_bin, "--headless", "--import"],
                cwd=repo_root,
                description="Importing Godot assets and building script class cache",
            )
            if rc != 0:
                return rc

        gut_cmd = build_gut_command(
            godot_bin,
            select=args.select,
            unit_test_name=args.unit_test_name,
            no_junit_xml=args.no_junit_xml,
        )
        return _run_step(gut_cmd, cwd=repo_root, description="Running headless GUT unit tests")
    except BootstrapError as exc:
        print(f"Error: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
