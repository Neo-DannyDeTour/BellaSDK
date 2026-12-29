#!/usr/bin/env python3
"""Verify release gate requirements before publishing a GitHub Release.

Checks performed:
1. Resolves the target commit SHA (default: ``HEAD``) and verifies via
   ``git merge-base --is-ancestor`` that it is an ancestor of ``origin/main``
   (after fetching ``origin/main`` unless ``--skip-fetch`` is passed).
2. Reads required status check contexts from
   ``.github/rulesets/main-branch-protection.json``, excludes ``Export (linux)``
   and ``Export (windows)`` (which run inside ``ci-build.yml``), queries GitHub
   check runs for the commit SHA, and fails if any required check is missing or
   not completed with ``conclusion == "success"``.
3. Detects hyphenated SemVer pre-release tags (for example ``v0.6.0-rc1`` or
   ``v1.0.0-beta.1``) and writes ``is_prerelease=true|false`` (and
   ``commit_sha=<sha>``) to ``GITHUB_OUTPUT`` when configured.
"""

from __future__ import annotations

import argparse
import json
import os
import re
import subprocess
import sys
import urllib.error
import urllib.parse
import urllib.request
from dataclasses import dataclass
from pathlib import Path
from typing import Any

DEFAULT_RULESET_RELPATH = Path(".github/rulesets/main-branch-protection.json")
DEFAULT_EXCLUDED_CHECKS: tuple[str, ...] = ("Export (linux)", "Export (windows)")
DEFAULT_REMOTE = "origin"
DEFAULT_BASE_BRANCH = "main"
DEFAULT_API_BASE_URL = "https://api.github.com"

PRERELEASE_TAG_RE = re.compile(
    r"^v?\d+\.\d+\.\d+-[0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*(?:\+[0-9A-Za-z.-]+)?$"
)
GITHUB_REMOTE_RE = re.compile(r"github\.com[:/]([^/]+/[^/]+?)(?:\.git)?/?$")
LINK_NEXT_RE = re.compile(r'<([^>]+)>;\s*rel="next"')


class ReleaseGateError(RuntimeError):
    """Raised when a release gate check fails."""


@dataclass(frozen=True)
class CheckEvaluation:
    """Evaluation result for required status checks on a commit."""

    passed: list[str]
    missing: list[str]
    failed: list[str]

    @property
    def ok(self) -> bool:
        return not self.missing and not self.failed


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


def normalize_tag_name(tag: str) -> str:
    """Strip an optional ``refs/tags/`` prefix from a tag string."""
    cleaned = tag.strip()
    if cleaned.startswith("refs/tags/"):
        return cleaned[len("refs/tags/") :]
    return cleaned


def is_prerelease_tag(tag: str) -> bool:
    """Return True if ``tag`` has a hyphenated SemVer prerelease suffix."""
    normalized = normalize_tag_name(tag)
    if not normalized:
        return False
    return bool(PRERELEASE_TAG_RE.match(normalized))


def load_required_checks(
    ruleset_path: Path,
    excluded_checks: tuple[str, ...] | list[str] = DEFAULT_EXCLUDED_CHECKS,
) -> list[str]:
    """Load required check contexts from the branch protection ruleset manifest."""
    if not ruleset_path.is_file():
        raise ReleaseGateError(f"Ruleset manifest not found: {ruleset_path}")

    try:
        payload = json.loads(ruleset_path.read_text(encoding="utf-8"))
    except json.JSONDecodeError as exc:
        raise ReleaseGateError(
            f"Invalid JSON in ruleset manifest {ruleset_path}: {exc}"
        ) from exc

    if not isinstance(payload, dict):
        raise ReleaseGateError(f"Ruleset manifest must be a JSON object: {ruleset_path}")

    rules = payload.get("rules")
    if not isinstance(rules, list):
        raise ReleaseGateError(f"Ruleset manifest 'rules' must be a list: {ruleset_path}")

    excluded = set(excluded_checks)
    required: list[str] = []
    seen: set[str] = set()
    found_status_rule = False

    for rule in rules:
        if not isinstance(rule, dict) or rule.get("type") != "required_status_checks":
            continue
        found_status_rule = True
        params = rule.get("parameters")
        if not isinstance(params, dict):
            raise ReleaseGateError(
                "Ruleset 'required_status_checks' rule is missing a 'parameters' object."
            )
        checks = params.get("required_status_checks")
        if not isinstance(checks, list):
            raise ReleaseGateError(
                "Ruleset 'required_status_checks.parameters.required_status_checks' must be a list."
            )
        for entry in checks:
            if not isinstance(entry, dict):
                continue
            context = entry.get("context")
            if not isinstance(context, str) or not context.strip():
                continue
            if context in excluded or context in seen:
                continue
            seen.add(context)
            required.append(context)

    if not found_status_rule:
        raise ReleaseGateError(
            f"Ruleset manifest {ruleset_path} does not define a 'required_status_checks' rule."
        )
    if not required:
        raise ReleaseGateError(
            f"No required status checks remained from {ruleset_path} after excluding {sorted(excluded)}."
        )

    return required


def _run_git(repo_root: Path, args: list[str]) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        ["git", *args],
        cwd=repo_root,
        capture_output=True,
        text=True,
        check=False,
    )


def resolve_commit_sha(repo_root: Path, commit_ref: str = "HEAD") -> str:
    """Resolve a Git ref, tag, or SHA to a full commit SHA."""
    result = _run_git(repo_root, ["rev-parse", "--verify", f"{commit_ref}^{{commit}}"])
    if result.returncode != 0 or not result.stdout.strip():
        stderr = result.stderr.strip() or result.stdout.strip()
        raise ReleaseGateError(f"Unable to resolve commit ref {commit_ref!r}: {stderr}")
    return result.stdout.strip()


def resolve_repo_slug(
    repo_root: Path,
    explicit_repo: str | None = None,
    remote: str = DEFAULT_REMOTE,
) -> str:
    """Resolve ``owner/repo`` from CLI args, environment, or git remote URL."""
    if explicit_repo and explicit_repo.strip():
        return explicit_repo.strip()

    env_repo = os.environ.get("GITHUB_REPOSITORY", "").strip()
    if env_repo:
        return env_repo

    result = _run_git(repo_root, ["remote", "get-url", remote])
    if result.returncode == 0:
        remote_url = result.stdout.strip()
        match = GITHUB_REMOTE_RE.search(remote_url)
        if match:
            return match.group(1)

    raise ReleaseGateError(
        f"Unable to determine GitHub repository slug from --repo, GITHUB_REPOSITORY, or remote {remote!r}."
    )


def verify_main_ancestry(
    repo_root: Path,
    commit_ref: str = "HEAD",
    *,
    remote: str = DEFAULT_REMOTE,
    base_branch: str = DEFAULT_BASE_BRANCH,
    skip_fetch: bool = False,
) -> str:
    """Fetch ``<remote>/<base_branch>`` and verify ``commit_ref`` is its ancestor.

    Returns the resolved full commit SHA on success.
    """
    commit_sha = resolve_commit_sha(repo_root, commit_ref)
    target_ref = f"{remote}/{base_branch}"

    if not skip_fetch:
        shallow = _run_git(repo_root, ["rev-parse", "--is-shallow-repository"])
        if shallow.returncode == 0 and shallow.stdout.strip().lower() == "true":
            unshallow = _run_git(repo_root, ["fetch", "--no-tags", "--unshallow", remote])
            if unshallow.returncode != 0:
                stderr = unshallow.stderr.strip() or unshallow.stdout.strip()
                raise ReleaseGateError(
                    f"Failed to unshallow repository from remote {remote!r}: {stderr}"
                )

        fetch_refspec = f"refs/heads/{base_branch}:refs/remotes/{remote}/{base_branch}"
        fetch_result = _run_git(repo_root, ["fetch", "--no-tags", remote, fetch_refspec])
        if fetch_result.returncode != 0:
            stderr = fetch_result.stderr.strip() or fetch_result.stdout.strip()
            raise ReleaseGateError(
                f"Failed to fetch {target_ref} from remote {remote!r}: {stderr}"
            )

    verify_target = _run_git(repo_root, ["rev-parse", "--verify", f"{target_ref}^{{commit}}"])
    if verify_target.returncode != 0:
        stderr = verify_target.stderr.strip() or verify_target.stdout.strip()
        raise ReleaseGateError(
            f"Target branch ref {target_ref!r} could not be resolved: {stderr}"
        )

    ancestry = _run_git(
        repo_root,
        ["merge-base", "--is-ancestor", commit_sha, target_ref],
    )
    if ancestry.returncode == 0:
        return commit_sha

    if ancestry.returncode == 1:
        raise ReleaseGateError(
            f"Commit {commit_sha} ({commit_ref}) is not an ancestor of {target_ref}. "
            f"Only commits merged into {base_branch} may be released."
        )

    stderr = ancestry.stderr.strip() or ancestry.stdout.strip()
    raise ReleaseGateError(
        f"git merge-base --is-ancestor failed for {commit_sha} against {target_ref}: {stderr}"
    )


def resolve_github_token(explicit_token: str | None = None) -> str | None:
    """Resolve a GitHub API token from CLI args, environment, or ``gh auth token``."""
    if explicit_token and explicit_token.strip():
        return explicit_token.strip()

    for env_var in ("GITHUB_TOKEN", "GH_TOKEN"):
        value = os.environ.get(env_var, "").strip()
        if value:
            return value

    try:
        result = subprocess.run(
            ["gh", "auth", "token"],
            capture_output=True,
            text=True,
            check=False,
        )
    except FileNotFoundError:
        return None

    if result.returncode == 0 and result.stdout.strip():
        return result.stdout.strip()
    return None


def _parse_next_link(link_header: str | None) -> str | None:
    if not link_header:
        return None
    match = LINK_NEXT_RE.search(link_header)
    return match.group(1) if match else None


def fetch_check_runs(
    repo: str,
    commit_sha: str,
    *,
    token: str | None = None,
    api_base_url: str = DEFAULT_API_BASE_URL,
    timeout_seconds: int = 30,
) -> list[dict[str, Any]]:
    """Fetch all latest GitHub check runs for ``commit_sha`` via the REST API."""
    base = api_base_url.rstrip("/")
    next_url: str | None = (
        f"{base}/repos/{repo}/commits/{urllib.parse.quote(commit_sha, safe='')}"
        "/check-runs?filter=latest&per_page=100"
    )

    headers = {
        "Accept": "application/vnd.github+json",
        "X-GitHub-Api-Version": "2022-11-28",
        "User-Agent": "BellaSDK-Release-Gate",
    }
    if token:
        headers["Authorization"] = f"Bearer {token}"

    all_runs: list[dict[str, Any]] = []
    visited: set[str] = set()

    while next_url and next_url not in visited:
        visited.add(next_url)
        request = urllib.request.Request(next_url, headers=headers, method="GET")
        try:
            with urllib.request.urlopen(request, timeout=timeout_seconds) as response:
                raw_body = response.read().decode("utf-8")
                link_header = response.headers.get("Link")
        except urllib.error.HTTPError as exc:
            error_body = ""
            try:
                error_body = exc.read().decode("utf-8", errors="replace").strip()
            except OSError:
                error_body = ""
            detail = f": {error_body}" if error_body else ""
            raise ReleaseGateError(
                f"GitHub API request failed ({exc.code}) for {next_url}{detail}"
            ) from exc
        except urllib.error.URLError as exc:
            raise ReleaseGateError(
                f"Unable to reach GitHub API at {next_url}: {exc.reason}"
            ) from exc

        try:
            payload = json.loads(raw_body)
        except json.JSONDecodeError as exc:
            raise ReleaseGateError(
                f"GitHub API returned invalid JSON for {next_url}: {exc}"
            ) from exc

        runs = payload.get("check_runs") if isinstance(payload, dict) else None
        if not isinstance(runs, list):
            raise ReleaseGateError(
                f"GitHub API response for {next_url} is missing a 'check_runs' list."
            )

        all_runs.extend(run for run in runs if isinstance(run, dict))
        next_url = _parse_next_link(link_header)

    return all_runs


def load_check_runs_from_json(json_path: Path) -> list[dict[str, Any]]:
    """Load check runs from a saved JSON file (object with ``check_runs`` or list)."""
    if not json_path.is_file():
        raise ReleaseGateError(f"Check runs JSON file not found: {json_path}")

    try:
        payload = json.loads(json_path.read_text(encoding="utf-8"))
    except json.JSONDecodeError as exc:
        raise ReleaseGateError(f"Invalid JSON in {json_path}: {exc}") from exc

    if isinstance(payload, list):
        return [item for item in payload if isinstance(item, dict)]
    if isinstance(payload, dict) and isinstance(payload.get("check_runs"), list):
        return [item for item in payload["check_runs"] if isinstance(item, dict)]

    raise ReleaseGateError(
        f"Check runs JSON {json_path} must be a list or an object with a 'check_runs' list."
    )


def _check_run_recency_key(run: dict[str, Any]) -> tuple[str, int]:
    timestamp = str(run.get("completed_at") or run.get("started_at") or "")
    raw_id = run.get("id")
    run_id = raw_id if isinstance(raw_id, int) else 0
    return (timestamp, run_id)


def evaluate_required_checks(
    required_checks: list[str],
    check_runs: list[dict[str, Any]],
) -> CheckEvaluation:
    """Verify every required check has a latest run with ``completed`` and ``success``."""
    latest_by_name: dict[str, dict[str, Any]] = {}
    for run in check_runs:
        name = run.get("name")
        if not isinstance(name, str) or not name.strip():
            continue
        existing = latest_by_name.get(name)
        if existing is None or _check_run_recency_key(run) >= _check_run_recency_key(
            existing
        ):
            latest_by_name[name] = run

    passed: list[str] = []
    missing: list[str] = []
    failed: list[str] = []

    for context in required_checks:
        run = latest_by_name.get(context)
        if run is None:
            missing.append(context)
            continue

        status = str(run.get("status") or "unknown")
        conclusion = run.get("conclusion")
        if status == "completed" and conclusion == "success":
            passed.append(context)
        else:
            failed.append(f"{context} (status={status}, conclusion={conclusion})")

    return CheckEvaluation(passed=passed, missing=missing, failed=failed)


def write_github_output(output_path: Path, values: dict[str, str]) -> None:
    """Append ``key=value`` lines to a GitHub Actions output file."""
    output_path.parent.mkdir(parents=True, exist_ok=True)
    with output_path.open("a", encoding="utf-8") as handle:
        for key, value in values.items():
            handle.write(f"{key}={value}\n")


def _resolve_default_tag(repo_root: Path, commit_ref: str) -> str:
    env_ref = os.environ.get("GITHUB_REF", "").strip()
    env_ref_name = os.environ.get("GITHUB_REF_NAME", "").strip()
    if env_ref.startswith("refs/tags/") and env_ref_name:
        return env_ref_name

    result = _run_git(repo_root, ["describe", "--tags", "--exact-match", commit_ref])
    if result.returncode == 0 and result.stdout.strip():
        return result.stdout.strip()
    return ""


def build_arg_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        description=(
            "Verify that a release commit is on origin/main and has green required "
            "CI status checks from .github/rulesets/main-branch-protection.json."
        )
    )
    parser.add_argument(
        "--tag",
        default=None,
        help="Release tag name (e.g. v0.6.0 or v0.6.0-rc1). Defaults to GITHUB_REF_NAME or exact tag on --commit.",
    )
    parser.add_argument(
        "--commit",
        default="HEAD",
        help="Commit SHA, tag, or Git ref to verify (default: HEAD).",
    )
    parser.add_argument(
        "--remote",
        default=DEFAULT_REMOTE,
        help=f"Git remote name to fetch base branch from (default: {DEFAULT_REMOTE}).",
    )
    parser.add_argument(
        "--base-branch",
        default=DEFAULT_BASE_BRANCH,
        help=f"Protected base branch name (default: {DEFAULT_BASE_BRANCH}).",
    )
    parser.add_argument(
        "--skip-fetch",
        action="store_true",
        help="Skip 'git fetch' and verify ancestry against the local remote-tracking ref.",
    )
    parser.add_argument(
        "--ruleset",
        default=None,
        help=f"Path to branch protection ruleset manifest (default: {DEFAULT_RULESET_RELPATH}).",
    )
    parser.add_argument(
        "--exclude-check",
        action="append",
        default=None,
        help=(
            "Required check context to exclude (repeatable). "
            f"Defaults to: {', '.join(DEFAULT_EXCLUDED_CHECKS)}."
        ),
    )
    parser.add_argument(
        "--repo",
        default=None,
        help="GitHub repository in 'owner/repo' format (defaults to GITHUB_REPOSITORY or origin remote).",
    )
    parser.add_argument(
        "--token",
        default=None,
        help="GitHub token (defaults to GITHUB_TOKEN, GH_TOKEN, or 'gh auth token').",
    )
    parser.add_argument(
        "--api-base-url",
        default=os.environ.get("GITHUB_API_URL", DEFAULT_API_BASE_URL),
        help=f"GitHub REST API base URL (default: {DEFAULT_API_BASE_URL}).",
    )
    parser.add_argument(
        "--check-runs-json",
        default=None,
        help="Optional path to a saved GitHub check-runs JSON file instead of querying the live API.",
    )
    parser.add_argument(
        "--github-output",
        default=os.environ.get("GITHUB_OUTPUT") or None,
        help="Optional path to write GitHub Actions outputs (defaults to GITHUB_OUTPUT env var).",
    )
    parser.add_argument(
        "--repo-root",
        default=None,
        help="Optional repository root path (defaults to 'git rev-parse --show-toplevel').",
    )
    parser.add_argument(
        "--detect-prerelease-only",
        action="store_true",
        help="Only evaluate prerelease status for --tag and write outputs without running git/API checks.",
    )
    return parser


def main(argv: list[str] | None = None) -> int:
    parser = build_arg_parser()
    args = parser.parse_args(argv)

    repo_root = resolve_repo_root(args.repo_root)
    tag = args.tag if args.tag is not None else _resolve_default_tag(repo_root, args.commit)
    prerelease = is_prerelease_tag(tag)
    prerelease_str = "true" if prerelease else "false"

    if args.detect_prerelease_only:
        if args.github_output:
            write_github_output(
                Path(args.github_output),
                {"is_prerelease": prerelease_str},
            )
        print(f"Release tag: {normalize_tag_name(tag) or '<unspecified>'}")
        print(f"Prerelease: {prerelease_str}")
        return 0

    try:
        commit_sha = verify_main_ancestry(
            repo_root,
            args.commit,
            remote=args.remote,
            base_branch=args.base_branch,
            skip_fetch=args.skip_fetch,
        )

        ruleset_path = (
            Path(args.ruleset)
            if args.ruleset
            else repo_root / DEFAULT_RULESET_RELPATH
        )
        excluded_checks = (
            tuple(args.exclude_check)
            if args.exclude_check is not None
            else DEFAULT_EXCLUDED_CHECKS
        )
        required_checks = load_required_checks(ruleset_path, excluded_checks)

        if args.check_runs_json:
            check_runs = load_check_runs_from_json(Path(args.check_runs_json))
            repo_label = args.repo or "<local-json>"
        else:
            repo_slug = resolve_repo_slug(repo_root, args.repo, remote=args.remote)
            token = resolve_github_token(args.token)
            check_runs = fetch_check_runs(
                repo_slug,
                commit_sha,
                token=token,
                api_base_url=args.api_base_url,
            )
            repo_label = repo_slug

        evaluation = evaluate_required_checks(required_checks, check_runs)
        if not evaluation.ok:
            details: list[str] = []
            if evaluation.missing:
                details.append(
                    "Missing required checks:\n"
                    + "\n".join(f"  - {name}" for name in evaluation.missing)
                )
            if evaluation.failed:
                details.append(
                    "Non-passing required checks:\n"
                    + "\n".join(f"  - {item}" for item in evaluation.failed)
                )
            raise ReleaseGateError(
                f"Release gate failed for commit {commit_sha} in {repo_label}.\n"
                + "\n".join(details)
            )
    except ReleaseGateError as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 1

    if args.github_output:
        write_github_output(
            Path(args.github_output),
            {
                "is_prerelease": prerelease_str,
                "commit_sha": commit_sha,
            },
        )

    print(
        f"Release gate passed for commit {commit_sha} "
        f"(ancestor of {args.remote}/{args.base_branch}, {len(evaluation.passed)} required checks green)."
    )
    if tag:
        print(f"Release tag: {normalize_tag_name(tag)} (is_prerelease={prerelease_str})")
    for context in evaluation.passed:
        print(f"  - {context}: success")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
