"""Guardrail tests ensuring script validator exclusions match CI GUT settings."""

from __future__ import annotations

import re
import unittest
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[1]
WORKFLOW_PATH = REPO_ROOT / ".github" / "workflows" / "code-quality.yml"

SCRIPT_VALIDATORS = (
    "addons/ci_tools/validate_all_scripts.gd",
    "addons/ci_tools/validate_tool_scripts.gd",
)

ALL_JOB_VALIDATORS = (
    "addons/ci_tools/validate_all_scripts.gd",
    "addons/ci_tools/validate_tool_scripts.gd",
    "addons/ci_tools/validate_assets.gd",
    "addons/ci_tools/validate_leaks.gd",
)

DEVELOPER_GUIDES = (
    "AGENTS.md",
    "CONTRIBUTING.md",
    "docs/CI_AND_DEV_GUIDE.md",
)

EXCLUDED_DIRS_RE = re.compile(
    r"const\s+EXCLUDED_DIRS\s*(?::\s*Array\[String\])?\s*=\s*\[(?P<body>.*?)\]",
    re.DOTALL,
)
STRING_LITERAL_RE = re.compile(r"""(['"])([^'"]+)\1""")
INSTALL_GUT_RE = re.compile(r"^\s*install-gut\s*:\s*(?P<value>.+?)\s*$")


def extract_job_block(workflow_text: str, job_id: str) -> str:
    """Extract the YAML block for ``job_id`` under top-level ``jobs:``."""
    lines = workflow_text.splitlines()
    in_jobs = False
    job_indent: int | None = None
    captured: list[str] = []

    for line in lines:
        stripped = line.strip()
        if not in_jobs:
            if re.match(r"^jobs\s*:", line):
                in_jobs = True
            continue

        if stripped and not stripped.startswith("#"):
            indent = len(line) - len(line.lstrip(" "))
            if indent == 0:
                break
            if job_indent is None:
                if re.match(rf"^{re.escape(job_id)}\s*:", stripped):
                    job_indent = indent
                    captured.append(line)
                continue
            if indent <= job_indent:
                break

        if job_indent is not None:
            captured.append(line)

    if not captured:
        raise ValueError(f"Job '{job_id}' not found in workflow.")
    return "\n".join(captured)


def job_enables_install_gut(job_block: str) -> bool:
    """Return True if the job's setup-godot-env step explicitly enables install-gut."""
    lines = job_block.splitlines()
    in_setup_step = False
    step_indent: int | None = None

    for line in lines:
        stripped = line.strip()
        if not stripped or stripped.startswith("#"):
            continue
        indent = len(line) - len(line.lstrip(" "))

        if "uses:" in stripped and "./.github/actions/setup-godot-env" in stripped:
            in_setup_step = True
            step_indent = indent
            continue

        if in_setup_step:
            if stripped.startswith("- ") and step_indent is not None and indent <= step_indent:
                in_setup_step = False
                continue
            match = INSTALL_GUT_RE.match(line)
            if match:
                raw_value = match.group("value").split("#", 1)[0].strip()
                unquoted = raw_value.strip("\"'").lower()
                return unquoted == "true"

    return False


def parse_excluded_dirs(gdscript_text: str) -> list[str]:
    """Parse string entries from ``const EXCLUDED_DIRS`` in a GDScript file."""
    match = EXCLUDED_DIRS_RE.search(gdscript_text)
    if not match:
        raise ValueError("const EXCLUDED_DIRS declaration not found.")

    entries: list[str] = []
    for raw_line in match.group("body").splitlines():
        code_part = raw_line.split("#", 1)[0]
        for literal in STRING_LITERAL_RE.finditer(code_part):
            entries.append(literal.group(2))
    return entries


def check_validator_gut_parity(
    workflow_text: str,
    validator_sources: dict[str, str],
    job_id: str = "validate-assets-and-leaks",
) -> list[str]:
    """Verify validators exclude ``test`` whenever the CI job does not install GUT."""
    job_block = extract_job_block(workflow_text, job_id)
    gut_enabled = job_enables_install_gut(job_block)
    errors: list[str] = []

    if gut_enabled:
        return errors

    for rel_path, source in validator_sources.items():
        if f"res://{rel_path}" not in job_block:
            errors.append(f"Job '{job_id}' does not invoke res://{rel_path}.")
            continue
        excluded = parse_excluded_dirs(source)
        if "test" not in excluded:
            errors.append(
                f"{rel_path} must include 'test' in EXCLUDED_DIRS when '{job_id}' "
                "does not set install-gut: \"true\"."
            )

    return errors


class ScriptValidatorsCiParityTests(unittest.TestCase):
    def test_repo_validators_exclude_test_when_ci_job_omits_gut(self) -> None:
        workflow_text = WORKFLOW_PATH.read_text(encoding="utf-8")
        job_block = extract_job_block(workflow_text, "validate-assets-and-leaks")

        self.assertFalse(
            job_enables_install_gut(job_block),
            "validate-assets-and-leaks should run without installing GUT.",
        )

        validator_sources = {
            rel_path: (REPO_ROOT / rel_path).read_text(encoding="utf-8")
            for rel_path in SCRIPT_VALIDATORS
        }
        errors = check_validator_gut_parity(workflow_text, validator_sources)
        self.assertEqual(errors, [])

        for rel_path, source in validator_sources.items():
            self.assertIn("test", parse_excluded_dirs(source), msg=rel_path)

    def test_detects_missing_test_exclusion_without_gut(self) -> None:
        workflow_text = WORKFLOW_PATH.read_text(encoding="utf-8")
        broken_sources = {
            "addons/ci_tools/validate_all_scripts.gd": (
                'const EXCLUDED_DIRS: Array[String] = [\n\t"addons",\n\t"venv",\n]\n'
            ),
            "addons/ci_tools/validate_tool_scripts.gd": (
                'const EXCLUDED_DIRS: Array[String] = [\n\t"addons",\n\t"test",\n]\n'
            ),
        }
        errors = check_validator_gut_parity(workflow_text, broken_sources)
        self.assertEqual(len(errors), 1)
        self.assertIn("validate_all_scripts.gd", errors[0])
        self.assertIn("EXCLUDED_DIRS", errors[0])

    def test_allows_scanning_test_when_install_gut_is_true(self) -> None:
        workflow_with_gut = """
jobs:
  validate-assets-and-leaks:
    steps:
      - name: Setup Environment
        uses: ./.github/actions/setup-godot-env
        with:
          install-gut: "true"
      - run: godot --headless -s res://addons/ci_tools/validate_all_scripts.gd
      - run: godot --headless -s res://addons/ci_tools/validate_tool_scripts.gd
"""
        sources_without_test_excl = {
            "addons/ci_tools/validate_all_scripts.gd": (
                'const EXCLUDED_DIRS: Array[String] = [\n\t"addons",\n]\n'
            ),
            "addons/ci_tools/validate_tool_scripts.gd": (
                'const EXCLUDED_DIRS: Array[String] = [\n\t"addons",\n]\n'
            ),
        }
        errors = check_validator_gut_parity(workflow_with_gut, sources_without_test_excl)
        self.assertEqual(errors, [])

    def test_developer_guides_document_all_validate_assets_and_leaks_commands(self) -> None:
        workflow_text = WORKFLOW_PATH.read_text(encoding="utf-8")
        job_block = extract_job_block(workflow_text, "validate-assets-and-leaks")

        for validator in ALL_JOB_VALIDATORS:
            expected_cmd = f"godot --headless -s res://{validator}"
            self.assertIn(expected_cmd, job_block)
            for guide in DEVELOPER_GUIDES:
                guide_text = (REPO_ROOT / guide).read_text(encoding="utf-8")
                self.assertIn(
                    expected_cmd,
                    guide_text,
                    msg=f"{guide} is missing '{expected_cmd}' from validate-assets-and-leaks.",
                )


if __name__ == "__main__":
    unittest.main()
