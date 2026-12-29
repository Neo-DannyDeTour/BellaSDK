#!/usr/bin/env python3
"""Read-only audit and drift-check script for the main branch protection ruleset.

Validates ``.github/rulesets/main-branch-protection.json`` against:
1. Canonical GitHub repository ruleset schema requirements (target ``branch``,
   ``enforcement == "active"``, ``refs/heads/main`` included, ``deletion``,
   ``non_fast_forward``, and ``required_status_checks`` pinned to GitHub
   Actions ``integration_id: 15368``).
2. Active ``pull_request`` jobs targeting ``main`` discovered from
   ``.github/workflows/*.yml``.
3. Optionally, the live GitHub repository ruleset via ``gh api`` (``--check-live``)
   or a saved API JSON snapshot (``--live-json``).
"""

from __future__ import annotations

import argparse
import fnmatch
import itertools
import json
import os
import re
import subprocess
import sys
from collections.abc import Collection, Mapping
from dataclasses import dataclass
from pathlib import Path
from typing import Any

GITHUB_ACTIONS_INTEGRATION_ID = 15368
DEFAULT_RULESET_RELPATH = Path(".github/rulesets/main-branch-protection.json")
DEFAULT_WORKFLOWS_RELPATH = Path(".github/workflows")
DEFAULT_REPO = "Neo-DannyDeTour/BellaSDK"
DEFAULT_RULESET_ID = 18296356
DEFAULT_TARGET_REF = "refs/heads/main"
DEFAULT_TARGET_BRANCH = "main"

# Active pull_request jobs that are intentionally NOT required by branch
# protection (e.g., internal utility workflows whose `if:` condition skips fork
# pull requests, which would otherwise block external contributor PRs).
EXCLUDED_NON_GATING_CHECKS: dict[str, str] = {
    "label": (
        "Non-gating PR title labeler (.github/workflows/pr-labeler.yml) skips "
        "fork pull requests via its if: condition."
    ),
}

BLOCK_SCALAR_RE = re.compile(r"^[|>][+-]?\d*$")
MATRIX_EXPR_RE = re.compile(r"\$\{\{\s*matrix\.([A-Za-z0-9_-]+)\s*\}\}")
TAG_ONLY_IF_RE = re.compile(
    r"startsWith\(\s*github\.ref\s*,\s*['\"]refs/tags/", re.IGNORECASE
)
PUSH_ONLY_IF_RE = re.compile(
    r"github\.event_name\s*==\s*['\"](?:push|workflow_dispatch|schedule)['\"]",
    re.IGNORECASE,
)


@dataclass(frozen=True)
class WorkflowCheck:
    """A single check run context emitted by a pull_request workflow job."""

    context: str
    workflow_file: str
    job_id: str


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


def _strip_yaml_comment(text: str) -> str:
    """Strip an unquoted ``# ...`` comment from a YAML line."""
    in_single = False
    in_double = False
    escaped = False
    for idx, ch in enumerate(text):
        if in_double:
            if escaped:
                escaped = False
            elif ch == "\\":
                escaped = True
            elif ch == '"':
                in_double = False
        elif in_single:
            if ch == "'":
                in_single = False
        else:
            if ch == '"':
                in_double = True
            elif ch == "'":
                in_single = True
            elif ch == "#" and (idx == 0 or text[idx - 1].isspace()):
                return text[:idx].rstrip()
    return text.rstrip()


def _split_inline_items(inner: str) -> list[str]:
    """Split comma-separated YAML flow sequence items respecting quotes."""
    items: list[str] = []
    current: list[str] = []
    in_single = False
    in_double = False
    escaped = False
    for ch in inner:
        if in_double:
            current.append(ch)
            if escaped:
                escaped = False
            elif ch == "\\":
                escaped = True
            elif ch == '"':
                in_double = False
        elif in_single:
            current.append(ch)
            if ch == "'":
                in_single = False
        else:
            if ch == '"':
                in_double = True
                current.append(ch)
            elif ch == "'":
                in_single = True
                current.append(ch)
            elif ch == ",":
                token = "".join(current).strip()
                if token:
                    items.append(token)
                current = []
            else:
                current.append(ch)
    tail = "".join(current).strip()
    if tail:
        items.append(tail)
    return items


def _parse_scalar(raw: str) -> Any:
    """Parse a YAML scalar or inline list into a Python value."""
    value = raw.strip()
    if not value or value in {"null", "~"}:
        return None
    if value.startswith("[") and value.endswith("]"):
        inner = value[1:-1].strip()
        if not inner:
            return []
        return [_parse_scalar(item) for item in _split_inline_items(inner)]
    if len(value) >= 2 and value[0] == '"' and value[-1] == '"':
        try:
            return json.loads(value)
        except json.JSONDecodeError:
            return value[1:-1]
    if len(value) >= 2 and value[0] == "'" and value[-1] == "'":
        return value[1:-1].replace("''", "'")
    lower = value.lower()
    if lower == "true":
        return True
    if lower == "false":
        return False
    return value


def _split_key_value(content: str) -> tuple[str, str] | None:
    """Split a YAML ``key: value`` mapping line outside quotes."""
    in_single = False
    in_double = False
    escaped = False
    for idx, ch in enumerate(content):
        if in_double:
            if escaped:
                escaped = False
            elif ch == "\\":
                escaped = True
            elif ch == '"':
                in_double = False
        elif in_single:
            if ch == "'":
                in_single = False
        else:
            if ch == '"':
                in_double = True
            elif ch == "'":
                in_single = True
            elif ch == ":" and (idx + 1 == len(content) or content[idx + 1].isspace()):
                key = content[:idx].strip()
                if len(key) >= 2 and key[0] == key[-1] and key[0] in {"'", '"'}:
                    key = key[1:-1]
                val = content[idx + 1 :].strip()
                return key, val
    return None


def _tokenize_yaml_lines(text: str) -> list[tuple[int, str]]:
    """Return ``(indent, content)`` tuples for significant YAML lines.

    Block scalar bodies (e.g. ``run: |``) are skipped so embedded shell or
    Python code never interferes with structural parsing.
    """
    raw_lines = text.splitlines()
    tokens: list[tuple[int, str]] = []
    idx = 0
    while idx < len(raw_lines):
        raw_line = raw_lines[idx]
        idx += 1
        stripped = raw_line.lstrip(" ")
        if not stripped or stripped.startswith("#"):
            continue
        indent = len(raw_line) - len(stripped)
        cleaned = _strip_yaml_comment(stripped)
        if not cleaned:
            continue
        tokens.append((indent, cleaned))

        # Skip block scalar payloads (e.g., `run: |`, `script: |-`).
        kv = _split_key_value(cleaned)
        if kv is not None and BLOCK_SCALAR_RE.match(kv[1]):
            while idx < len(raw_lines):
                next_raw = raw_lines[idx]
                next_stripped = next_raw.lstrip(" ")
                if not next_stripped:
                    idx += 1
                    continue
                next_indent = len(next_raw) - len(next_stripped)
                if next_indent > indent:
                    idx += 1
                    continue
                break
    return tokens


def _parse_yaml_block(
    tokens: list[tuple[int, str]], start: int, min_indent: int
) -> tuple[Any, int]:
    """Parse a YAML mapping or sequence block starting at ``tokens[start]``."""
    if start >= len(tokens):
        return None, start

    first_indent, first_content = tokens[start]
    if first_indent < min_indent:
        return None, start

    if first_content == "-" or first_content.startswith("- "):
        return _parse_yaml_sequence(tokens, start, first_indent)
    return _parse_yaml_mapping(tokens, start, first_indent)


def _parse_yaml_sequence(
    tokens: list[tuple[int, str]], start: int, seq_indent: int
) -> tuple[list[Any], int]:
    items: list[Any] = []
    idx = start
    while idx < len(tokens):
        indent, content = tokens[idx]
        if indent < seq_indent:
            break
        if indent > seq_indent:
            # Unexpected extra indentation; stop this sequence cleanly.
            break
        if not (content == "-" or content.startswith("- ")):
            break

        rest = content[1:].strip()
        idx += 1

        if not rest:
            if idx < len(tokens) and tokens[idx][0] > seq_indent:
                nested, idx = _parse_yaml_block(tokens, idx, seq_indent + 1)
                items.append(nested)
            else:
                items.append(None)
            continue

        kv = _split_key_value(rest)
        if kv is not None:
            key, raw_val = kv
            item_dict: dict[str, Any] = {}
            if raw_val and not BLOCK_SCALAR_RE.match(raw_val):
                item_dict[key] = _parse_scalar(raw_val)
            elif idx < len(tokens) and tokens[idx][0] > seq_indent + 2:
                item_dict[key], idx = _parse_yaml_block(tokens, idx, seq_indent + 3)
            else:
                item_dict[key] = None

            if idx < len(tokens) and tokens[idx][0] > seq_indent:
                extra, idx = _parse_yaml_mapping(tokens, idx, tokens[idx][0])
                item_dict.update(extra)
            items.append(item_dict)
        else:
            items.append(_parse_scalar(rest))

    return items, idx


def _parse_yaml_mapping(
    tokens: list[tuple[int, str]], start: int, map_indent: int
) -> tuple[dict[str, Any], int]:
    mapping: dict[str, Any] = {}
    idx = start
    while idx < len(tokens):
        indent, content = tokens[idx]
        if indent < map_indent:
            break
        if indent > map_indent:
            # Skip unexpected deeper lines belonging to an unhandled construct.
            idx += 1
            continue
        if content == "-" or content.startswith("- "):
            break

        kv = _split_key_value(content)
        idx += 1
        if kv is None:
            continue
        key, raw_val = kv

        if raw_val:
            if BLOCK_SCALAR_RE.match(raw_val):
                mapping[key] = ""
            else:
                mapping[key] = _parse_scalar(raw_val)
        else:
            if idx < len(tokens) and tokens[idx][0] > map_indent:
                nested, idx = _parse_yaml_block(tokens, idx, map_indent + 1)
                mapping[key] = nested
            else:
                mapping[key] = None
    return mapping, idx


def parse_workflow_yaml(text: str) -> dict[str, Any]:
    """Parse a GitHub Actions workflow YAML document using only the stdlib."""
    tokens = _tokenize_yaml_lines(text)
    if not tokens:
        return {}
    parsed, _ = _parse_yaml_block(tokens, 0, tokens[0][0])
    return parsed if isinstance(parsed, dict) else {}


def _branch_matches_patterns(branch: str, patterns: list[str]) -> bool:
    """Return True if ``branch`` matches any GitHub Actions branch glob pattern."""
    for pattern in patterns:
        if pattern == branch or fnmatch.fnmatch(branch, pattern):
            return True
    return False


def workflow_targets_pull_request_branch(
    workflow: dict[str, Any], target_branch: str = DEFAULT_TARGET_BRANCH
) -> bool:
    """Return True if a parsed workflow triggers on ``pull_request`` for ``target_branch``."""
    triggers = workflow.get("on")
    if isinstance(triggers, str):
        return triggers == "pull_request"
    if isinstance(triggers, list):
        return "pull_request" in triggers
    if not isinstance(triggers, dict):
        return False
    if "pull_request" not in triggers:
        return False

    pr_config = triggers["pull_request"]
    if pr_config is None:
        return True
    if not isinstance(pr_config, dict):
        return True

    branches = pr_config.get("branches")
    if isinstance(branches, str):
        branches = [branches]
    if isinstance(branches, list) and branches:
        if not _branch_matches_patterns(target_branch, [str(b) for b in branches]):
            return False

    branches_ignore = pr_config.get("branches-ignore")
    if isinstance(branches_ignore, str):
        branches_ignore = [branches_ignore]
    if isinstance(branches_ignore, list) and branches_ignore:
        if _branch_matches_patterns(target_branch, [str(b) for b in branches_ignore]):
            return False

    return True


def _is_non_pr_job_condition(job_config: dict[str, Any]) -> bool:
    """Return True if a job's ``if:`` expression restricts it away from PRs."""
    condition = job_config.get("if")
    if not isinstance(condition, str):
        return False
    return bool(TAG_ONLY_IF_RE.search(condition) or PUSH_ONLY_IF_RE.search(condition))


def _expand_matrix_combinations(matrix: dict[str, Any]) -> list[dict[str, Any]]:
    """Expand a GitHub Actions ``strategy.matrix`` into combination dicts."""
    base_keys = [
        key
        for key, value in matrix.items()
        if key not in {"include", "exclude"} and isinstance(value, list)
    ]

    combinations: list[dict[str, Any]] = []
    if base_keys:
        value_lists = [matrix[key] for key in base_keys]
        for combo in itertools.product(*value_lists):
            combinations.append(dict(zip(base_keys, combo)))

    excludes = matrix.get("exclude")
    if isinstance(excludes, list):
        filtered: list[dict[str, Any]] = []
        for combo in combinations:
            excluded = False
            for rule in excludes:
                if isinstance(rule, dict) and all(
                    combo.get(k) == v for k, v in rule.items()
                ):
                    excluded = True
                    break
            if not excluded:
                filtered.append(combo)
        combinations = filtered

    includes = matrix.get("include")
    if isinstance(includes, list):
        for inc in includes:
            if not isinstance(inc, dict):
                continue
            if not base_keys:
                combinations.append(dict(inc))
                continue
            matched = False
            for combo in combinations:
                if all(
                    k not in combo or combo[k] == v
                    for k, v in inc.items()
                    if k in base_keys
                ):
                    combo.update(inc)
                    matched = True
            if not matched:
                combinations.append(dict(inc))

    return combinations


def _resolve_job_contexts(job_id: str, job_config: dict[str, Any]) -> list[str]:
    """Resolve the emitted GitHub Actions check run context name(s) for a job."""
    raw_name = job_config.get("name")
    template = str(raw_name) if raw_name is not None else None

    strategy = job_config.get("strategy")
    matrix = strategy.get("matrix") if isinstance(strategy, dict) else None

    if isinstance(matrix, dict):
        combinations = _expand_matrix_combinations(matrix)
        if combinations:
            contexts: list[str] = []
            for combo in combinations:
                if template is not None:
                    resolved = MATRIX_EXPR_RE.sub(
                        lambda m: str(combo.get(m.group(1), m.group(0))), template
                    )
                    contexts.append(resolved)
                else:
                    values = ", ".join(str(v) for v in combo.values())
                    contexts.append(f"{job_id} ({values})")
            return contexts

    return [template if template is not None else job_id]


def discover_pr_workflow_checks(
    workflows_dir: Path, target_branch: str = DEFAULT_TARGET_BRANCH
) -> dict[str, list[WorkflowCheck]]:
    """Discover all active ``pull_request`` check contexts from ``workflows_dir``."""
    checks: dict[str, list[WorkflowCheck]] = {}
    if not workflows_dir.is_dir():
        return checks

    workflow_files = sorted(
        p
        for p in workflows_dir.iterdir()
        if p.is_file() and p.suffix in {".yml", ".yaml"}
    )

    for wf_path in workflow_files:
        workflow = parse_workflow_yaml(wf_path.read_text(encoding="utf-8"))
        if not workflow_targets_pull_request_branch(workflow, target_branch):
            continue

        jobs = workflow.get("jobs")
        if not isinstance(jobs, dict):
            continue

        for job_id, job_config in jobs.items():
            if not isinstance(job_config, dict):
                continue
            if _is_non_pr_job_condition(job_config):
                continue
            for context in _resolve_job_contexts(str(job_id), job_config):
                checks.setdefault(context, []).append(
                    WorkflowCheck(
                        context=context,
                        workflow_file=wf_path.name,
                        job_id=str(job_id),
                    )
                )

    return checks


def validate_ruleset_manifest(
    ruleset: Any,
    pr_checks: dict[str, list[WorkflowCheck]],
    *,
    target_ref: str = DEFAULT_TARGET_REF,
    excluded_checks: Mapping[str, str] | Collection[str] | None = None,
) -> tuple[list[str], list[str]]:
    """Validate the ruleset manifest schema and check contexts against PR workflows.

    Enforces two-way completeness between ``required_status_checks`` in the
    manifest and active ``pull_request`` jobs targeting ``main`` discovered in
    ``.github/workflows/``, excluding documented non-gating utility jobs in
    ``excluded_checks`` (defaults to ``EXCLUDED_NON_GATING_CHECKS``).

    Returns ``(resolved_contexts, errors)``.
    """
    errors: list[str] = []
    resolved_contexts: list[str] = []
    effective_excluded: Mapping[str, str] | Collection[str] = (
        EXCLUDED_NON_GATING_CHECKS if excluded_checks is None else excluded_checks
    )

    if not isinstance(ruleset, dict):
        return [], ["Ruleset manifest must be a JSON object."]

    name = ruleset.get("name")
    if not isinstance(name, str) or not name.strip():
        errors.append("Ruleset 'name' must be a non-empty string.")

    if ruleset.get("target") != "branch":
        errors.append(
            f"Ruleset 'target' must be 'branch', got {ruleset.get('target')!r}."
        )

    if ruleset.get("enforcement") != "active":
        errors.append(
            f"Ruleset 'enforcement' must be 'active', got {ruleset.get('enforcement')!r}."
        )

    conditions = ruleset.get("conditions")
    ref_name = conditions.get("ref_name") if isinstance(conditions, dict) else None
    include_refs = ref_name.get("include") if isinstance(ref_name, dict) else None
    if not isinstance(include_refs, list) or target_ref not in include_refs:
        errors.append(
            f"Ruleset 'conditions.ref_name.include' must contain {target_ref!r}."
        )

    rules = ruleset.get("rules")
    if not isinstance(rules, list):
        errors.append("Ruleset 'rules' must be a list.")
        return [], errors

    rule_types = [
        rule.get("type") for rule in rules if isinstance(rule, dict) and "type" in rule
    ]
    for required_rule in ("deletion", "non_fast_forward", "required_status_checks"):
        if required_rule not in rule_types:
            errors.append(f"Ruleset is missing required rule type {required_rule!r}.")

    status_rules = [
        rule
        for rule in rules
        if isinstance(rule, dict) and rule.get("type") == "required_status_checks"
    ]
    if len(status_rules) > 1:
        errors.append(
            "Ruleset contains multiple 'required_status_checks' rules; expected exactly one."
        )

    if status_rules:
        params = status_rules[0].get("parameters")
        if not isinstance(params, dict):
            errors.append("'required_status_checks' rule must define a 'parameters' object.")
        else:
            checks = params.get("required_status_checks")
            if not isinstance(checks, list) or not checks:
                errors.append(
                    "'required_status_checks.parameters.required_status_checks' must be a non-empty list."
                )
            else:
                seen: set[str] = set()
                for idx, entry in enumerate(checks):
                    if not isinstance(entry, dict):
                        errors.append(
                            f"required_status_checks[{idx}] must be a JSON object."
                        )
                        continue
                    context = entry.get("context")
                    integration_id = entry.get("integration_id")
                    if not isinstance(context, str) or not context.strip():
                        errors.append(
                            f"required_status_checks[{idx}].context must be a non-empty string."
                        )
                        continue
                    if context in seen:
                        errors.append(
                            f"Duplicate required status check context: {context!r}."
                        )
                        continue
                    seen.add(context)

                    if integration_id != GITHUB_ACTIONS_INTEGRATION_ID:
                        errors.append(
                            f"Check {context!r} must pin integration_id="
                            f"{GITHUB_ACTIONS_INTEGRATION_ID} (GitHub Actions), "
                            f"got {integration_id!r}."
                        )

                    if context in effective_excluded:
                        reason = (
                            effective_excluded[context]
                            if isinstance(effective_excluded, Mapping)
                            else "Excluded non-gating utility job."
                        )
                        errors.append(
                            f"Required status check {context!r} is explicitly excluded "
                            f"from branch protection and must not be required: {reason}"
                        )
                    elif context not in pr_checks:
                        errors.append(
                            f"Required status check {context!r} does not match any active "
                            f"pull_request job targeting '{DEFAULT_TARGET_BRANCH}' in .github/workflows/."
                        )
                    else:
                        resolved_contexts.append(context)

                for context in sorted(pr_checks):
                    if context in effective_excluded or context in seen:
                        continue
                    sources = ", ".join(
                        f"{chk.workflow_file}:{chk.job_id}" for chk in pr_checks[context]
                    )
                    errors.append(
                        f"Active pull_request check {context!r} ({sources}) is missing "
                        f"from required_status_checks in the ruleset manifest "
                        f"(add it to {DEFAULT_RULESET_RELPATH} or document it in "
                        f"EXCLUDED_NON_GATING_CHECKS if it is a non-gating utility job)."
                    )

    return resolved_contexts, errors


def _normalize_ruleset_for_diff(ruleset: dict[str, Any]) -> dict[str, Any]:
    """Normalize a ruleset manifest or GitHub API response for drift comparison."""
    conditions = ruleset.get("conditions")
    ref_name = conditions.get("ref_name") if isinstance(conditions, dict) else {}
    include_refs = sorted(str(r) for r in (ref_name.get("include") or []))
    exclude_refs = sorted(str(r) for r in (ref_name.get("exclude") or []))

    bypass_actors = sorted(
        (
            {
                "actor_id": actor.get("actor_id"),
                "actor_type": actor.get("actor_type"),
                "bypass_mode": actor.get("bypass_mode"),
            }
            for actor in (ruleset.get("bypass_actors") or [])
            if isinstance(actor, dict)
        ),
        key=lambda a: (
            str(a.get("actor_type")),
            str(a.get("actor_id")),
            str(a.get("bypass_mode")),
        ),
    )

    normalized_rules: list[dict[str, Any]] = []
    for rule in ruleset.get("rules") or []:
        if not isinstance(rule, dict):
            continue
        rule_type = rule.get("type")
        if rule_type == "required_status_checks":
            params = rule.get("parameters") or {}
            checks = sorted(
                (
                    {
                        "context": c.get("context"),
                        "integration_id": c.get("integration_id"),
                    }
                    for c in (params.get("required_status_checks") or [])
                    if isinstance(c, dict)
                ),
                key=lambda c: (str(c.get("context")), str(c.get("integration_id"))),
            )
            normalized_rules.append(
                {
                    "type": "required_status_checks",
                    "parameters": {
                        "strict_required_status_checks_policy": bool(
                            params.get("strict_required_status_checks_policy", False)
                        ),
                        "do_not_enforce_on_create": bool(
                            params.get("do_not_enforce_on_create", False)
                        ),
                        "required_status_checks": checks,
                    },
                }
            )
        else:
            entry: dict[str, Any] = {"type": rule_type}
            params = rule.get("parameters")
            if params:
                entry["parameters"] = params
            normalized_rules.append(entry)

    normalized_rules.sort(key=lambda r: str(r.get("type")))

    return {
        "name": ruleset.get("name"),
        "target": ruleset.get("target"),
        "enforcement": ruleset.get("enforcement"),
        "bypass_actors": bypass_actors,
        "conditions": {
            "ref_name": {
                "include": include_refs,
                "exclude": exclude_refs,
            }
        },
        "rules": normalized_rules,
    }


def compare_rulesets(
    expected_manifest: dict[str, Any], live_ruleset: dict[str, Any]
) -> list[str]:
    """Compare a local ruleset manifest against a live GitHub ruleset API payload.

    Returns a list of human-readable drift descriptions (empty when in sync).
    """
    expected = _normalize_ruleset_for_diff(expected_manifest)
    live = _normalize_ruleset_for_diff(live_ruleset)
    diffs: list[str] = []

    for field in ("name", "target", "enforcement", "bypass_actors", "conditions"):
        if expected[field] != live[field]:
            diffs.append(
                f"Field '{field}' drift: expected {expected[field]!r}, live has {live[field]!r}."
            )

    expected_by_type = {r["type"]: r for r in expected["rules"]}
    live_by_type = {r["type"]: r for r in live["rules"]}

    for rule_type in sorted(set(expected_by_type) | set(live_by_type)):
        if rule_type not in live_by_type:
            diffs.append(f"Live ruleset is missing rule {rule_type!r}.")
            continue
        if rule_type not in expected_by_type:
            diffs.append(f"Live ruleset has unexpected extra rule {rule_type!r}.")
            continue

        exp_rule = expected_by_type[rule_type]
        live_rule = live_by_type[rule_type]
        if exp_rule == live_rule:
            continue

        if rule_type == "required_status_checks":
            exp_params = exp_rule["parameters"]
            live_params = live_rule["parameters"]
            for flag in (
                "strict_required_status_checks_policy",
                "do_not_enforce_on_create",
            ):
                if exp_params[flag] != live_params[flag]:
                    diffs.append(
                        f"required_status_checks.{flag} drift: "
                        f"expected {exp_params[flag]!r}, live has {live_params[flag]!r}."
                    )
            exp_checks = {
                (c["context"], c["integration_id"])
                for c in exp_params["required_status_checks"]
            }
            live_checks = {
                (c["context"], c["integration_id"])
                for c in live_params["required_status_checks"]
            }
            for context, integration_id in sorted(exp_checks - live_checks):
                diffs.append(
                    f"Live ruleset is missing required status check "
                    f"{context!r} (integration_id={integration_id})."
                )
            for context, integration_id in sorted(live_checks - exp_checks):
                diffs.append(
                    f"Live ruleset has unexpected required status check "
                    f"{context!r} (integration_id={integration_id})."
                )
        else:
            diffs.append(
                f"Rule {rule_type!r} drift: expected {exp_rule!r}, live has {live_rule!r}."
            )

    return diffs


def compare_effective_branch_rules(
    expected_manifest: dict[str, Any],
    effective_rules: list[dict[str, Any]],
    *,
    branch: str = DEFAULT_TARGET_BRANCH,
) -> list[str]:
    """Compare expected manifest rules against effective branch rules from GitHub.

    Validates that every rule required by ``expected_manifest`` (``deletion``,
    ``non_fast_forward``, and all ``required_status_checks`` contexts with their
    pinned ``integration_id``) is actively enforced in ``effective_rules`` (from
    ``GET /repos/{owner}/{repo}/rules/branches/{branch}``).

    Returns a list of human-readable drift descriptions (empty when enforced).
    """
    expected = _normalize_ruleset_for_diff(expected_manifest)
    diffs: list[str] = []

    valid_effective = [r for r in effective_rules if isinstance(r, dict)]
    effective_by_type: dict[str, list[dict[str, Any]]] = {}
    for rule in valid_effective:
        rule_type = rule.get("type")
        if isinstance(rule_type, str):
            effective_by_type.setdefault(rule_type, []).append(rule)

    for exp_rule in expected["rules"]:
        rule_type = exp_rule["type"]
        matching_rules = effective_by_type.get(rule_type, [])
        if not matching_rules:
            diffs.append(
                f"Effective branch rules for {branch!r} are missing rule {rule_type!r}."
            )
            continue

        if rule_type == "required_status_checks":
            exp_params = exp_rule["parameters"]
            exp_checks = {
                (c["context"], c["integration_id"])
                for c in exp_params["required_status_checks"]
            }
            live_checks: set[tuple[Any, Any]] = set()
            for eff_rule in matching_rules:
                params = eff_rule.get("parameters") or {}
                if not isinstance(params, dict):
                    continue
                for check in params.get("required_status_checks") or []:
                    if isinstance(check, dict):
                        live_checks.add((check.get("context"), check.get("integration_id")))

            for context, integration_id in sorted(exp_checks - live_checks):
                diffs.append(
                    f"Effective branch rules for {branch!r} are missing required status check "
                    f"{context!r} (integration_id={integration_id})."
                )

    return diffs


def _gh_api_get(endpoint: str) -> Any:
    """Perform a read-only ``gh api`` GET request with clear auth/permission errors."""
    in_gha = os.environ.get("GITHUB_ACTIONS", "").lower() == "true"
    has_env_token = bool(
        os.environ.get("GH_TOKEN", "").strip()
        or os.environ.get("GITHUB_TOKEN", "").strip()
    )
    if in_gha and not has_env_token:
        raise RuntimeError(
            f"Missing GitHub read token for gh api {endpoint} in CI. "
            "Configure a read-only repository secret (e.g. RULESET_AUDIT_TOKEN with "
            "'Administration: Read' permission) and expose it as GH_TOKEN."
        )

    try:
        result = subprocess.run(
            [
                "gh",
                "api",
                "-H",
                "Accept: application/vnd.github+json",
                "-H",
                "X-GitHub-Api-Version: 2022-11-28",
                endpoint,
            ],
            capture_output=True,
            text=True,
            check=False,
        )
    except FileNotFoundError as exc:
        raise RuntimeError(
            "GitHub CLI ('gh') is not installed or not on PATH."
        ) from exc

    if result.returncode != 0:
        stderr = result.stderr.strip() or result.stdout.strip()
        lowered = stderr.lower()
        if any(
            marker in lowered
            for marker in (
                "gh auth login",
                "not logged into",
                "requires authentication",
                "bad credentials",
                "http 401",
                "401 unauthorized",
            )
        ):
            raise RuntimeError(
                f"GitHub authentication missing or invalid for gh api {endpoint}: {stderr}. "
                "Authenticate via 'gh auth login' or set GH_TOKEN to a read-only token "
                "with 'Administration: Read' permission."
            )
        if any(
            marker in lowered
            for marker in (
                "http 403",
                "403 forbidden",
                "http 404",
                "404 not found",
                "resource not accessible",
                "must have admin rights",
                "forbidden",
            )
        ):
            raise RuntimeError(
                f"GitHub token lacks permission to read {endpoint} (exit {result.returncode}): "
                f"{stderr}. Ensure GH_TOKEN is a fine-grained PAT or GitHub App token with "
                "read-only 'Administration: Read' permission on the repository."
            )
        raise RuntimeError(f"gh api {endpoint} failed (exit {result.returncode}): {stderr}")

    try:
        return json.loads(result.stdout)
    except json.JSONDecodeError as exc:
        raise RuntimeError(f"Invalid JSON returned by gh api {endpoint}: {exc}") from exc


def fetch_live_ruleset(repo: str, ruleset_id: int) -> dict[str, Any]:
    """Fetch the live GitHub repository ruleset via read-only ``gh api``."""
    endpoint = f"repos/{repo}/rulesets/{ruleset_id}"
    payload = _gh_api_get(endpoint)
    if not isinstance(payload, dict):
        raise RuntimeError(f"Unexpected non-object JSON returned by gh api {endpoint}.")
    return payload


def fetch_effective_branch_rules(
    repo: str, branch: str = DEFAULT_TARGET_BRANCH
) -> list[dict[str, Any]]:
    """Fetch effective branch rules from GitHub via read-only ``gh api``."""
    endpoint = f"repos/{repo}/rules/branches/{branch}"
    payload = _gh_api_get(endpoint)
    if not isinstance(payload, list) or not all(isinstance(item, dict) for item in payload):
        raise RuntimeError(
            f"Unexpected non-array JSON returned by gh api {endpoint}."
        )
    return payload


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description=(
            "Validate .github/rulesets/main-branch-protection.json against active "
            "pull_request workflows and optionally compare against live GitHub ruleset state."
        )
    )
    parser.add_argument(
        "--repo-root",
        type=Path,
        default=None,
        help="Path to the repository root (defaults to current Git repository).",
    )
    parser.add_argument(
        "--ruleset-file",
        type=Path,
        default=None,
        help=f"Path to ruleset JSON file (default: {DEFAULT_RULESET_RELPATH}).",
    )
    parser.add_argument(
        "--workflows-dir",
        type=Path,
        default=None,
        help=f"Path to GitHub workflows directory (default: {DEFAULT_WORKFLOWS_RELPATH}).",
    )
    parser.add_argument(
        "--check-live",
        action="store_true",
        help="Compare the local ruleset manifest against the live GitHub ruleset via gh api.",
    )
    parser.add_argument(
        "--live-json",
        type=Path,
        default=None,
        help="Compare the local ruleset manifest against a saved GitHub API JSON file.",
    )
    parser.add_argument(
        "--effective-rules-json",
        type=Path,
        default=None,
        help=(
            "Compare the local ruleset manifest against a saved effective branch rules "
            "JSON array (from GET /repos/{owner}/{repo}/rules/branches/{branch})."
        ),
    )
    parser.add_argument(
        "--repo",
        default=DEFAULT_REPO,
        help=f"GitHub repository in owner/repo format for --check-live (default: {DEFAULT_REPO}).",
    )
    parser.add_argument(
        "--ruleset-id",
        type=int,
        default=DEFAULT_RULESET_ID,
        help=f"GitHub ruleset ID for --check-live (default: {DEFAULT_RULESET_ID}).",
    )
    parser.add_argument(
        "--branch",
        default=DEFAULT_TARGET_BRANCH,
        help=(
            "Target branch name for effective branch rules verification "
            f"(default: {DEFAULT_TARGET_BRANCH})."
        ),
    )
    args = parser.parse_args(argv)

    repo_root = resolve_repo_root(args.repo_root)
    ruleset_path = (
        args.ruleset_file.resolve()
        if args.ruleset_file is not None
        else repo_root / DEFAULT_RULESET_RELPATH
    )
    workflows_dir = (
        args.workflows_dir.resolve()
        if args.workflows_dir is not None
        else repo_root / DEFAULT_WORKFLOWS_RELPATH
    )

    if not ruleset_path.is_file():
        print(f"ERROR: Ruleset manifest not found: {ruleset_path}", file=sys.stderr)
        return 1

    try:
        manifest = json.loads(ruleset_path.read_text(encoding="utf-8"))
    except json.JSONDecodeError as exc:
        print(f"ERROR: Invalid JSON in {ruleset_path}: {exc}", file=sys.stderr)
        return 1

    if not workflows_dir.is_dir():
        print(f"ERROR: Workflows directory not found: {workflows_dir}", file=sys.stderr)
        return 1

    pr_checks = discover_pr_workflow_checks(workflows_dir)
    resolved_contexts, errors = validate_ruleset_manifest(manifest, pr_checks)

    if errors:
        for err in errors:
            print(f"ERROR: {err}", file=sys.stderr)
        print(
            f"Ruleset validation failed with {len(errors)} error(s).",
            file=sys.stderr,
        )
        return 1

    print(
        f"Ruleset manifest validated: {len(resolved_contexts)} required status check(s) "
        f"resolved to active pull_request jobs in {workflows_dir}:"
    )
    for context in resolved_contexts:
        sources = ", ".join(
            f"{chk.workflow_file}:{chk.job_id}" for chk in pr_checks[context]
        )
        print(f"  - {context} ({sources})")

    excluded_present = sorted(c for c in pr_checks if c in EXCLUDED_NON_GATING_CHECKS)
    if excluded_present:
        print(
            f"Excluded non-gating pull_request check(s) ({len(excluded_present)}):"
        )
        for context in excluded_present:
            sources = ", ".join(
                f"{chk.workflow_file}:{chk.job_id}" for chk in pr_checks[context]
            )
            print(
                f"  - {context} ({sources}): {EXCLUDED_NON_GATING_CHECKS[context]}"
            )

    live_payload: dict[str, Any] | None = None
    effective_rules_payload: list[dict[str, Any]] | None = None

    if args.live_json is not None:
        live_path = args.live_json.resolve()
        if not live_path.is_file():
            print(f"ERROR: Live ruleset JSON file not found: {live_path}", file=sys.stderr)
            return 1
        try:
            live_payload = json.loads(live_path.read_text(encoding="utf-8"))
        except json.JSONDecodeError as exc:
            print(f"ERROR: Invalid JSON in {live_path}: {exc}", file=sys.stderr)
            return 1
        if not isinstance(live_payload, dict):
            print(
                f"ERROR: Live ruleset JSON in {live_path} must be an object.",
                file=sys.stderr,
            )
            return 1

    if args.effective_rules_json is not None:
        eff_path = args.effective_rules_json.resolve()
        if not eff_path.is_file():
            print(
                f"ERROR: Effective branch rules JSON file not found: {eff_path}",
                file=sys.stderr,
            )
            return 1
        try:
            raw_eff = json.loads(eff_path.read_text(encoding="utf-8"))
        except json.JSONDecodeError as exc:
            print(f"ERROR: Invalid JSON in {eff_path}: {exc}", file=sys.stderr)
            return 1
        if not isinstance(raw_eff, list) or not all(
            isinstance(item, dict) for item in raw_eff
        ):
            print(
                f"ERROR: Effective branch rules JSON in {eff_path} must be a JSON array of objects.",
                file=sys.stderr,
            )
            return 1
        effective_rules_payload = raw_eff

    if args.check_live:
        try:
            if live_payload is None:
                live_payload = fetch_live_ruleset(args.repo, args.ruleset_id)
            if effective_rules_payload is None:
                effective_rules_payload = fetch_effective_branch_rules(
                    args.repo, args.branch
                )
        except RuntimeError as exc:
            print(f"ERROR: {exc}", file=sys.stderr)
            return 1

    all_diffs: list[str] = []
    if live_payload is not None:
        all_diffs.extend(compare_rulesets(manifest, live_payload))
    if effective_rules_payload is not None:
        all_diffs.extend(
            compare_effective_branch_rules(
                manifest, effective_rules_payload, branch=args.branch
            )
        )

    if live_payload is not None or effective_rules_payload is not None:
        if all_diffs:
            for diff in all_diffs:
                print(f"DRIFT: {diff}", file=sys.stderr)
            print(
                f"Live ruleset drift check failed with {len(all_diffs)} difference(s).",
                file=sys.stderr,
            )
            return 1
        if live_payload is not None:
            print(
                f"Live ruleset drift check passed: ruleset {args.ruleset_id} matches "
                f"{ruleset_path.name} with zero differences."
            )
        if effective_rules_payload is not None:
            print(
                f"Effective branch rules check passed: branch '{args.branch}' enforces "
                f"all rules from {ruleset_path.name}."
            )

    return 0


if __name__ == "__main__":
    sys.exit(main())
