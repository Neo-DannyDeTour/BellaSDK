"""Unit and integration tests for tools/scripts/verify_release_gate.py and publish_release.sh."""

from __future__ import annotations

import http.server
import json
import os
import shutil
import stat
import struct
import subprocess
import sys
import tempfile
import threading
import unittest
from pathlib import Path

SCRIPTS_DIR = Path(__file__).resolve().parents[1]
REPO_ROOT = Path(__file__).resolve().parents[3]
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

import verify_export_artifacts as artifact_verifier  # noqa: E402
import verify_release_gate as gate  # noqa: E402


DEFAULT_VALID_PCK_ENTRIES: list[str] = [
    "res://project.binary",
    "res://ui/main_menu.tscn",
    "res://addons/sunshineclouds2/clouds.gd",
]


def _write_synthetic_pck(pck_path: Path, entries: list[str]) -> None:
    """Write a minimal valid Godot 4 (format version 2) PCK archive with ``entries``."""
    parts: list[bytes] = [
        b"GDPC",
        struct.pack("<4I", 2, 4, 8, 0),
        struct.pack("<I", 0),  # pack_flags (unencrypted)
        struct.pack("<Q", 0),  # file_base
        b"\x00" * 64,  # 16 reserved uint32s
        struct.pack("<I", len(entries)),
    ]
    for entry in entries:
        encoded = entry.encode("utf-8")
        parts.append(struct.pack("<I", len(encoded)))
        parts.append(encoded)
        parts.append(struct.pack("<QQ16sI", 0, 0, b"\x00" * 16, 0))
    pck_path.write_bytes(b"".join(parts))


def _populate_valid_export_dir(
    export_dir: Path,
    pck_entries: list[str] | None = None,
) -> None:
    """Create valid Linux and Windows export directories with binaries and synthetic PCKs."""
    entries = DEFAULT_VALID_PCK_ENTRIES if pck_entries is None else pck_entries
    linux_dir = export_dir / "BellaSDK_Linux"
    windows_dir = export_dir / "BellaSDK_Windows"
    linux_dir.mkdir(parents=True, exist_ok=True)
    windows_dir.mkdir(parents=True, exist_ok=True)
    (linux_dir / "BellaSDK.x86_64").write_bytes(b"linux-bin")
    (windows_dir / "BellaSDK.exe").write_bytes(b"win-bin")
    _write_synthetic_pck(linux_dir / "BellaSDK.pck", entries)
    _write_synthetic_pck(windows_dir / "BellaSDK.pck", entries)


def _copy_release_scripts(local_repo: Path) -> Path:
    """Copy release scripts and ruleset manifest into ``local_repo``."""
    ruleset_dst = local_repo / ".github" / "rulesets" / "main-branch-protection.json"
    ruleset_dst.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(
        REPO_ROOT / ".github" / "rulesets" / "main-branch-protection.json",
        ruleset_dst,
    )
    scripts_dst = local_repo / "tools" / "scripts"
    scripts_dst.mkdir(parents=True, exist_ok=True)
    for script_name in (
        "publish_release.sh",
        "verify_release_gate.py",
        "verify_export_artifacts.py",
        "audit_export_pck.py",
    ):
        shutil.copy2(REPO_ROOT / "tools" / "scripts" / script_name, scripts_dst / script_name)
    return scripts_dst


def _create_mock_gh(tmp_path: Path) -> tuple[Path, Path]:
    """Create a mock ``gh`` CLI script that logs arguments to a file."""
    mock_bin = tmp_path / "bin"
    mock_bin.mkdir(exist_ok=True)
    gh_log = tmp_path / "gh_args.log"
    mock_gh = mock_bin / "gh"
    mock_gh.write_text(
        "#!/bin/bash\n"
        'if [[ "$1" == "api" ]]; then\n'
        "  echo 'Auto release notes'\n"
        "  exit 0\n"
        "fi\n"
        'if [[ "$1" == "auth" && "$2" == "token" ]]; then\n'
        "  echo 'mock-token'\n"
        "  exit 0\n"
        "fi\n"
        f'printf \'%s\\n\' "$@" > "{gh_log}"\n'
        "exit 0\n",
        encoding="utf-8",
    )
    mock_gh.chmod(mock_gh.stat().st_mode | stat.S_IXUSR)
    return mock_bin, gh_log


def _git(cwd: Path, *args: str) -> str:
    result = subprocess.run(
        ["git", *args],
        cwd=cwd,
        capture_output=True,
        text=True,
        check=True,
    )
    return result.stdout.strip()


def _init_git_repo_with_origin(tmp_path: Path) -> tuple[Path, Path, str, str]:
    """Create a bare origin + local clone with a commit on main and an unmerged feature commit.

    Returns ``(local_repo, bare_origin, main_sha, feature_sha)``.
    """
    bare_origin = tmp_path / "origin.git"
    local_repo = tmp_path / "repo"

    _git(tmp_path, "init", "--bare", str(bare_origin))
    _git(tmp_path, "clone", str(bare_origin), str(local_repo))
    _git(local_repo, "config", "user.name", "BellaSDK Test")
    _git(local_repo, "config", "user.email", "test@bellasdk.example")

    _git(local_repo, "checkout", "-b", "main")
    (local_repo / "README.md").write_text("initial\n", encoding="utf-8")
    _git(local_repo, "add", "README.md")
    _git(local_repo, "commit", "-m", "initial commit")
    main_sha = _git(local_repo, "rev-parse", "HEAD")
    _git(local_repo, "push", "-u", "origin", "main")

    # Add a second commit on main on origin so main_sha is an older ancestor of origin/main
    (local_repo / "README.md").write_text("initial\nsecond\n", encoding="utf-8")
    _git(local_repo, "add", "README.md")
    _git(local_repo, "commit", "-m", "second main commit")
    _git(local_repo, "push", "origin", "main")

    # Create an unmerged feature branch commit
    _git(local_repo, "checkout", "-b", "feature/unmerged", main_sha)
    (local_repo / "feature.txt").write_text("wip\n", encoding="utf-8")
    _git(local_repo, "add", "feature.txt")
    _git(local_repo, "commit", "-m", "unmerged feature commit")
    feature_sha = _git(local_repo, "rev-parse", "HEAD")

    _git(local_repo, "checkout", "main")
    return local_repo, bare_origin, main_sha, feature_sha


class TestPrereleaseTagDetection(unittest.TestCase):
    """Verify stable vs. hyphenated SemVer prerelease tag detection."""

    def test_stable_tags_are_not_prereleases(self) -> None:
        stable_tags = [
            "v0.5.4",
            "v0.6.0",
            "v1.2.3",
            "1.2.3",
            "v1.2.3+build.42",
            "refs/tags/v0.6.0",
            "",
        ]
        for tag in stable_tags:
            with self.subTest(tag=tag):
                self.assertFalse(gate.is_prerelease_tag(tag))

    def test_hyphenated_semver_tags_are_prereleases(self) -> None:
        prerelease_tags = [
            "v0.6.0-rc1",
            "v0.6.0-rc.1",
            "v1.0.0-beta.1",
            "v2.0.0-alpha",
            "v1.0.0-alpha.1+exp.sha.5114f85",
            "refs/tags/v0.6.0-rc1",
            "0.6.0-preview-2",
        ]
        for tag in prerelease_tags:
            with self.subTest(tag=tag):
                self.assertTrue(gate.is_prerelease_tag(tag))


class TestLoadRequiredChecks(unittest.TestCase):
    """Verify reading required checks from main-branch-protection.json and excluding exports."""

    def test_loads_repo_manifest_and_excludes_export_checks(self) -> None:
        ruleset_path = REPO_ROOT / ".github" / "rulesets" / "main-branch-protection.json"
        checks = gate.load_required_checks(ruleset_path)

        self.assertNotIn("Export (linux)", checks)
        self.assertNotIn("Export (windows)", checks)
        self.assertEqual(
            checks,
            [
                "GDFormat & GDLint Checks",
                "Fresh-Clone Headless Boot Check",
                "GUT Headless Unit Tests",
                "Godot Asset & Leak Validation",
                "Python Video2Mocap Lint & Tests",
                "API Docs Generator Tests & MkDocs Build",
                "check-lfs",
                "Gitleaks Secret Scan",
                "Headless CPU Simulation Gate",
            ],
        )

    def test_missing_manifest_raises(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            with self.assertRaises(gate.ReleaseGateError):
                gate.load_required_checks(Path(tmp) / "missing.json")


class TestMainAncestryVerification(unittest.TestCase):
    """Verify origin/main ancestry pass and fail cases."""

    def test_ancestor_of_origin_main_passes(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            local_repo, _origin, main_sha, _feature_sha = _init_git_repo_with_origin(
                Path(tmp)
            )
            _git(local_repo, "tag", "-a", "v0.6.0", main_sha, "-m", "Release v0.6.0")

            resolved = gate.verify_main_ancestry(local_repo, "v0.6.0")
            self.assertEqual(resolved, main_sha)

    def test_unmerged_feature_commit_fails(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            local_repo, _origin, _main_sha, feature_sha = _init_git_repo_with_origin(
                Path(tmp)
            )
            _git(local_repo, "tag", "v0.6.0-rc1", feature_sha)

            with self.assertRaises(gate.ReleaseGateError) as ctx:
                gate.verify_main_ancestry(local_repo, "v0.6.0-rc1")
            self.assertIn("not an ancestor of origin/main", str(ctx.exception))


class TestCheckRunEvaluation(unittest.TestCase):
    """Verify check run pass, missing, failed, in-progress, and re-run cases."""

    def setUp(self) -> None:
        self.required = [
            "GDFormat & GDLint Checks",
            "check-lfs",
            "Gitleaks Secret Scan",
        ]

    def test_all_required_checks_passing(self) -> None:
        runs = [
            {"id": 1, "name": "GDFormat & GDLint Checks", "status": "completed", "conclusion": "success"},
            {"id": 2, "name": "check-lfs", "status": "completed", "conclusion": "success"},
            {"id": 3, "name": "Gitleaks Secret Scan", "status": "completed", "conclusion": "success"},
            {"id": 4, "name": "Export (linux)", "status": "completed", "conclusion": "failure"},
        ]
        result = gate.evaluate_required_checks(self.required, runs)
        self.assertTrue(result.ok)
        self.assertEqual(result.passed, self.required)
        self.assertEqual(result.missing, [])
        self.assertEqual(result.failed, [])

    def test_missing_required_check_fails(self) -> None:
        runs = [
            {"id": 1, "name": "GDFormat & GDLint Checks", "status": "completed", "conclusion": "success"},
            {"id": 2, "name": "check-lfs", "status": "completed", "conclusion": "success"},
        ]
        result = gate.evaluate_required_checks(self.required, runs)
        self.assertFalse(result.ok)
        self.assertEqual(result.missing, ["Gitleaks Secret Scan"])
        self.assertEqual(result.failed, [])

    def test_failed_and_in_progress_checks_fail(self) -> None:
        runs = [
            {"id": 1, "name": "GDFormat & GDLint Checks", "status": "completed", "conclusion": "failure"},
            {"id": 2, "name": "check-lfs", "status": "in_progress", "conclusion": None},
            {"id": 3, "name": "Gitleaks Secret Scan", "status": "completed", "conclusion": "success"},
        ]
        result = gate.evaluate_required_checks(self.required, runs)
        self.assertFalse(result.ok)
        self.assertEqual(result.missing, [])
        self.assertEqual(len(result.failed), 2)
        self.assertIn("GDFormat & GDLint Checks", result.failed[0])
        self.assertIn("failure", result.failed[0])
        self.assertIn("check-lfs", result.failed[1])
        self.assertIn("in_progress", result.failed[1])

    def test_rerun_uses_latest_check_run(self) -> None:
        runs = [
            {
                "id": 10,
                "name": "GDFormat & GDLint Checks",
                "status": "completed",
                "conclusion": "failure",
                "completed_at": "2026-12-28T01:00:00Z",
            },
            {
                "id": 11,
                "name": "GDFormat & GDLint Checks",
                "status": "completed",
                "conclusion": "success",
                "completed_at": "2026-12-28T01:05:00Z",
            },
            {"id": 12, "name": "check-lfs", "status": "completed", "conclusion": "success"},
            {"id": 13, "name": "Gitleaks Secret Scan", "status": "completed", "conclusion": "success"},
        ]
        result = gate.evaluate_required_checks(self.required, runs)
        self.assertTrue(result.ok)


class TestGitHubApiPagination(unittest.TestCase):
    """Verify fetch_check_runs follows GitHub API Link rel=next pagination."""

    def test_fetches_multiple_pages(self) -> None:
        class PaginatedHandler(http.server.BaseHTTPRequestHandler):
            def do_GET(self) -> None:  # noqa: N802
                host = f"http://127.0.0.1:{self.server.server_port}"
                if "page=2" in self.path:
                    body = json.dumps(
                        {
                            "total_count": 2,
                            "check_runs": [
                                {"id": 2, "name": "check-lfs", "status": "completed", "conclusion": "success"}
                            ],
                        }
                    ).encode("utf-8")
                    self.send_response(200)
                    self.send_header("Content-Type", "application/json")
                    self.end_headers()
                    self.wfile.write(body)
                else:
                    body = json.dumps(
                        {
                            "total_count": 2,
                            "check_runs": [
                                {"id": 1, "name": "Gitleaks Secret Scan", "status": "completed", "conclusion": "success"}
                            ],
                        }
                    ).encode("utf-8")
                    self.send_response(200)
                    self.send_header("Content-Type", "application/json")
                    self.send_header(
                        "Link",
                        f'<{host}/repos/Neo-DannyDeTour/BellaSDK/commits/abc123/check-runs?filter=latest&per_page=100&page=2>; rel="next"',
                    )
                    self.end_headers()
                    self.wfile.write(body)

            def log_message(self, format: str, *args: object) -> None:
                return

        server = http.server.HTTPServer(("127.0.0.1", 0), PaginatedHandler)
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        try:
            runs = gate.fetch_check_runs(
                "Neo-DannyDeTour/BellaSDK",
                "abc123",
                token="test-token",
                api_base_url=f"http://127.0.0.1:{server.server_port}",
            )
            names = [run["name"] for run in runs]
            self.assertEqual(names, ["Gitleaks Secret Scan", "check-lfs"])
        finally:
            server.shutdown()
            server.server_close()


class TestCliAndPublishScript(unittest.TestCase):
    """End-to-end CLI tests for verify_release_gate.py and tools/scripts/publish_release.sh."""

    def test_cli_main_writes_github_output_on_success(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tmp_path = Path(tmp)
            local_repo, _origin, main_sha, _feature_sha = _init_git_repo_with_origin(tmp_path)

            ruleset_dst = local_repo / ".github" / "rulesets" / "main-branch-protection.json"
            ruleset_dst.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(
                REPO_ROOT / ".github" / "rulesets" / "main-branch-protection.json",
                ruleset_dst,
            )

            required_checks = gate.load_required_checks(ruleset_dst)
            check_runs_file = tmp_path / "check_runs.json"
            check_runs_file.write_text(
                json.dumps(
                    {
                        "check_runs": [
                            {
                                "id": idx + 1,
                                "name": name,
                                "status": "completed",
                                "conclusion": "success",
                            }
                            for idx, name in enumerate(required_checks)
                        ]
                    }
                ),
                encoding="utf-8",
            )
            github_output = tmp_path / "github_output.txt"

            exit_code = gate.main(
                [
                    "--repo-root",
                    str(local_repo),
                    "--tag",
                    "v0.6.0-rc1",
                    "--commit",
                    main_sha,
                    "--check-runs-json",
                    str(check_runs_file),
                    "--github-output",
                    str(github_output),
                ]
            )
            self.assertEqual(exit_code, 0)
            output_text = github_output.read_text(encoding="utf-8")
            self.assertIn("is_prerelease=true\n", output_text)
            self.assertIn(f"commit_sha={main_sha}\n", output_text)

    def test_publish_release_script_draft_prerelease_and_gate_blocking(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tmp_path = Path(tmp)
            local_repo, _origin, main_sha, feature_sha = _init_git_repo_with_origin(tmp_path)

            # Copy ruleset and scripts into the temporary repo
            scripts_dst = _copy_release_scripts(local_repo)
            ruleset_dst = local_repo / ".github" / "rulesets" / "main-branch-protection.json"

            # Prepare valid export directories with synthetic BellaSDK.pck fixtures
            export_dir = tmp_path / "build"
            _populate_valid_export_dir(export_dir)

            # Mock gh CLI that records arguments
            mock_bin, gh_log = _create_mock_gh(tmp_path)

            required_checks = gate.load_required_checks(ruleset_dst)
            green_payload = {
                "check_runs": [
                    {
                        "id": idx + 1,
                        "name": name,
                        "status": "completed",
                        "conclusion": "success",
                    }
                    for idx, name in enumerate(required_checks)
                ]
            }

            class MockGitHubHandler(http.server.BaseHTTPRequestHandler):
                def do_GET(self) -> None:  # noqa: N802
                    body = json.dumps(green_payload).encode("utf-8")
                    self.send_response(200)
                    self.send_header("Content-Type", "application/json")
                    self.end_headers()
                    self.wfile.write(body)

                def log_message(self, format: str, *args: object) -> None:
                    return

            server = http.server.HTTPServer(("127.0.0.1", 0), MockGitHubHandler)
            thread = threading.Thread(target=server.serve_forever, daemon=True)
            thread.start()

            env = os.environ.copy()
            env["PATH"] = f"{mock_bin}:{env.get('PATH', '')}"
            env["GITHUB_API_URL"] = f"http://127.0.0.1:{server.server_port}"
            env["GITHUB_TOKEN"] = "mock-token"
            env["RELEASE_REPO"] = "Neo-DannyDeTour/BellaSDK"

            try:
                # 1. Stable tag -> --draft, no --prerelease
                stable_res = subprocess.run(
                    [
                        "bash",
                        str(scripts_dst / "publish_release.sh"),
                        "--commit",
                        main_sha,
                        "v0.6.0",
                        str(export_dir),
                    ],
                    cwd=local_repo,
                    env=env,
                    capture_output=True,
                    text=True,
                    check=False,
                )
                self.assertEqual(stable_res.returncode, 0, msg=stable_res.stderr + stable_res.stdout)
                stable_args = gh_log.read_text(encoding="utf-8").splitlines()
                self.assertIn("--draft", stable_args)
                self.assertNotIn("--prerelease", stable_args)

                # 2. Prerelease tag -> --draft AND --prerelease
                gh_log.unlink()
                pre_res = subprocess.run(
                    [
                        "bash",
                        str(scripts_dst / "publish_release.sh"),
                        "--commit",
                        main_sha,
                        "v0.6.0-rc1",
                        str(export_dir),
                    ],
                    cwd=local_repo,
                    env=env,
                    capture_output=True,
                    text=True,
                    check=False,
                )
                self.assertEqual(pre_res.returncode, 0, msg=pre_res.stderr + pre_res.stdout)
                pre_args = gh_log.read_text(encoding="utf-8").splitlines()
                self.assertIn("--draft", pre_args)
                self.assertIn("--prerelease", pre_args)

                # 3. --publish override omits --draft
                gh_log.unlink()
                pub_res = subprocess.run(
                    [
                        "bash",
                        str(scripts_dst / "publish_release.sh"),
                        "--publish",
                        "--commit",
                        main_sha,
                        "v0.6.0",
                        str(export_dir),
                    ],
                    cwd=local_repo,
                    env=env,
                    capture_output=True,
                    text=True,
                    check=False,
                )
                self.assertEqual(pub_res.returncode, 0, msg=pub_res.stderr + pub_res.stdout)
                pub_args = gh_log.read_text(encoding="utf-8").splitlines()
                self.assertNotIn("--draft", pub_args)
                self.assertNotIn("--prerelease", pub_args)

                # 4. Unmerged commit fails release gate before calling gh release create
                gh_log.unlink()
                fail_res = subprocess.run(
                    [
                        "bash",
                        str(scripts_dst / "publish_release.sh"),
                        "--commit",
                        feature_sha,
                        "v0.6.0",
                        str(export_dir),
                    ],
                    cwd=local_repo,
                    env=env,
                    capture_output=True,
                    text=True,
                    check=False,
                )
                self.assertNotEqual(fail_res.returncode, 0)
                self.assertIn("not an ancestor of origin/main", fail_res.stderr)
                self.assertFalse(gh_log.exists())
            finally:
                server.shutdown()
                server.server_close()

    def test_publish_release_script_blocks_bad_artifacts_even_with_skip_gate(self) -> None:
        cases = [
            ("zero_byte_linux_binary", lambda d: (d / "BellaSDK_Linux" / "BellaSDK.x86_64").write_bytes(b"")),
            ("zero_byte_windows_binary", lambda d: (d / "BellaSDK_Windows" / "BellaSDK.exe").write_bytes(b"")),
            ("missing_linux_pck", lambda d: (d / "BellaSDK_Linux" / "BellaSDK.pck").unlink()),
            ("missing_windows_pck", lambda d: (d / "BellaSDK_Windows" / "BellaSDK.pck").unlink()),
            (
                "tainted_pck_entry",
                lambda d: _write_synthetic_pck(
                    d / "BellaSDK_Linux" / "BellaSDK.pck",
                    [*DEFAULT_VALID_PCK_ENTRIES, "res://test/unit/example.gd"],
                ),
            ),
        ]

        for case_name, mutate_export_dir in cases:
            with self.subTest(case=case_name), tempfile.TemporaryDirectory() as tmp:
                tmp_path = Path(tmp)
                local_repo, _origin, _main_sha, _feature_sha = _init_git_repo_with_origin(tmp_path)
                scripts_dst = _copy_release_scripts(local_repo)
                export_dir = tmp_path / "build"
                _populate_valid_export_dir(export_dir)
                mutate_export_dir(export_dir)

                mock_bin, gh_log = _create_mock_gh(tmp_path)
                env = os.environ.copy()
                env["PATH"] = f"{mock_bin}:{env.get('PATH', '')}"
                env.pop("RELEASE_REPO", None)

                res = subprocess.run(
                    [
                        "bash",
                        str(scripts_dst / "publish_release.sh"),
                        "--skip-gate",
                        "v0.6.0",
                        str(export_dir),
                    ],
                    cwd=local_repo,
                    env=env,
                    capture_output=True,
                    text=True,
                    check=False,
                )
                self.assertEqual(res.returncode, 1, msg=res.stderr + res.stdout)
                self.assertFalse(gh_log.exists(), msg="gh release create should not be called on invalid artifacts")

    def test_publish_release_script_default_repo_fallback(self) -> None:
        for scenario in ("non_github_origin", "no_origin"):
            with self.subTest(scenario=scenario), tempfile.TemporaryDirectory() as tmp:
                tmp_path = Path(tmp)
                local_repo, _origin, _main_sha, _feature_sha = _init_git_repo_with_origin(tmp_path)
                if scenario == "no_origin":
                    _git(local_repo, "remote", "remove", "origin")

                scripts_dst = _copy_release_scripts(local_repo)
                export_dir = tmp_path / "build"
                _populate_valid_export_dir(export_dir)

                mock_bin, gh_log = _create_mock_gh(tmp_path)
                env = os.environ.copy()
                env["PATH"] = f"{mock_bin}:{env.get('PATH', '')}"
                env.pop("RELEASE_REPO", None)

                res = subprocess.run(
                    [
                        "bash",
                        str(scripts_dst / "publish_release.sh"),
                        "--skip-gate",
                        "v0.6.0",
                        str(export_dir),
                    ],
                    cwd=local_repo,
                    env=env,
                    capture_output=True,
                    text=True,
                    check=False,
                )
                self.assertEqual(res.returncode, 0, msg=res.stderr + res.stdout)
                gh_args = gh_log.read_text(encoding="utf-8").splitlines()
                repo_idx = gh_args.index("--repo")
                self.assertEqual(gh_args[repo_idx + 1], "Neo-DannyDeTour/BellaSDK")


class TestVerifyExportArtifacts(unittest.TestCase):
    """Unit tests for tools/scripts/verify_export_artifacts.py."""

    def test_single_platform_dir_valid_passes(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            export_dir = Path(tmp) / "build"
            _populate_valid_export_dir(export_dir)
            exit_code = artifact_verifier.main(
                [
                    "--platform-dir",
                    str(export_dir / "BellaSDK_Linux"),
                    "--binary-name",
                    "BellaSDK.x86_64",
                ]
            )
            self.assertEqual(exit_code, 0)

    def test_release_dir_valid_passes(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            export_dir = Path(tmp) / "build"
            _populate_valid_export_dir(export_dir)
            exit_code = artifact_verifier.main(["--release-dir", str(export_dir)])
            self.assertEqual(exit_code, 0)

    def test_release_dir_rejects_empty_missing_and_tainted_files(self) -> None:
        mutations = [
            ("empty_linux_binary", lambda d: (d / "BellaSDK_Linux" / "BellaSDK.x86_64").write_bytes(b"")),
            ("empty_windows_pck", lambda d: (d / "BellaSDK_Windows" / "BellaSDK.pck").write_bytes(b"")),
            ("missing_windows_binary", lambda d: (d / "BellaSDK_Windows" / "BellaSDK.exe").unlink()),
            ("missing_linux_pck", lambda d: (d / "BellaSDK_Linux" / "BellaSDK.pck").unlink()),
            (
                "forbidden_tools_entry",
                lambda d: _write_synthetic_pck(
                    d / "BellaSDK_Windows" / "BellaSDK.pck",
                    [*DEFAULT_VALID_PCK_ENTRIES, "res://tools/scripts/audit_export_pck.py"],
                ),
            ),
            (
                "forbidden_addon_entry",
                lambda d: _write_synthetic_pck(
                    d / "BellaSDK_Linux" / "BellaSDK.pck",
                    [*DEFAULT_VALID_PCK_ENTRIES, "res://addons/molotok/plugin.gd"],
                ),
            ),
        ]
        for label, mutate in mutations:
            with self.subTest(case=label), tempfile.TemporaryDirectory() as tmp:
                export_dir = Path(tmp) / "build"
                _populate_valid_export_dir(export_dir)
                mutate(export_dir)
                exit_code = artifact_verifier.main(["--release-dir", str(export_dir)])
                self.assertEqual(exit_code, 1)

    def test_unreadable_file_fails(self) -> None:
        if hasattr(os, "geteuid") and os.geteuid() == 0:
            self.skipTest("Unreadable permission test is bypassed when running as root")
        with tempfile.TemporaryDirectory() as tmp:
            export_dir = Path(tmp) / "build"
            _populate_valid_export_dir(export_dir)
            linux_bin = export_dir / "BellaSDK_Linux" / "BellaSDK.x86_64"
            linux_bin.chmod(0)
            try:
                exit_code = artifact_verifier.main(["--release-dir", str(export_dir)])
                self.assertEqual(exit_code, 1)
            finally:
                linux_bin.chmod(0o644)


if __name__ == "__main__":
    unittest.main()
