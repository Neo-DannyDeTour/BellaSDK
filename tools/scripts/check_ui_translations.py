#!/usr/bin/env python3
"""Verify that UI scenes and scripts reference only valid translations.csv keys.

Extracts translatable strings from ``ui/*.tscn`` and ``tr()`` / modal helper calls
from ``ui/*.gd`` and ``player/system_menu_controller.gd``, then verifies that each
key exists in ``translations/translations.csv`` with non-empty ``en``, ``es``, and
``ru`` values and clean CSV formatting.
"""

from __future__ import annotations

import argparse
import csv
import re
import sys
from dataclasses import dataclass
from pathlib import Path

ALLOWLIST_COMMENT = "ui-translation: ignore"

# Documented non-translatable UI symbols and hardware button labels ignored by the checker.
IGNORED_UI_SYMBOLS: frozenset[str] = frozenset(
    {
        # Directional / decorative glyphs and dividers
        "^",
        "v",
        "/",
        "—",
        "–",
        "-",
        "●",
        "•",
        "+",
        "...",
        # Universal hardware gamepad button labels (ui/InputHelper.gd)
        "A",
        "B",
        "X",
        "Y",
        "L3",
        "R3",
        "LB",
        "RB",
        "LT",
        "RT",
        "P1",
        "P2",
        "P3",
        "P4",
    }
)

# Translatable string properties inspected in ui/*.tscn files.
TSCN_TRANSLATABLE_PROPS: frozenset[str] = frozenset(
    {
        "text",
        "title",
        "dialog_text",
        "ok_button_text",
        "cancel_button_text",
        "placeholder_text",
        "tooltip_text",
        "custom_text",
        "glitch_text",
    }
)

TSCN_PROP_RE = re.compile(
    r'^(?P<prop>[a-zA-Z0-9_]+)\s*=\s*"(?P<raw>(?:\\.|[^"\\])*)"\s*$'
)
NUMERIC_OR_SYMBOL_RE = re.compile(r"^[\d\s.,:%/+\-—–•●^v()\[\]{}#|*?!]+$")
CYRILLIC_RE = re.compile(r"[\u0400-\u04FF]")
ZWSP_CHARS = ("\u200b", "\u200c", "\u200d", "\ufeff")

TR_CALL_RE = re.compile(r"(?<![A-Za-z0-9_])tr\s*\(")
MODAL_HELPER_CALL_RE = re.compile(
    r"\b(?P<func>register_localized_modal|set_localized_modal_title_key|set_localized_modal_body)\s*\("
)
RESTART_REQUIRED_EMIT_RE = re.compile(r"\brestart_required\s*\.\s*emit\s*\(")
SUBTITLE_PREVIEW_EMIT_RE = re.compile(r"\bsubtitle_preview_requested\s*\.\s*emit\s*\(")
SHOW_WARNING_CALL_RE = re.compile(r"\bshow_warning_message\s*\(")
ACTION_CATEGORIES_HEADER_RE = re.compile(
    r"""^\s*const\s+ACTION_CATEGORIES\s*(?::\s*Dictionary(?:\[[^\]]+\])?\s*)?=\s*\{""",
    re.MULTILINE,
)
SAVE_ERROR_CONST_RE = re.compile(r"^ERR_(?:SAVE|LOAD)_[A-Z0-9_]+$")
INTERNAL_PATH_RE = re.compile(r"(?:user|res)://")
CONST_STRING_HEADER_RE = re.compile(
    r"""^\s*const\s+(?P<name>[A-Z][A-Z0-9_]*)\s*(?::\s*String\s*)?=\s*""",
    re.MULTILINE,
)
CONST_DICT_HEADER_RE = re.compile(
    r"""^\s*const\s+(?P<name>[A-Z][A-Z0-9_]*)\s*(?::\s*Dictionary(?:\[[^\]]+\])?\s*)?=\s*\{""",
    re.MULTILINE,
)
STRING_LITERAL_RE = re.compile(r"""(?P<quote>["'])(?P<raw>(?:\\.|(?!(?P=quote)).)*)(?P=quote)""")
IDENT_RE = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*$")
DICT_INDEX_RE = re.compile(r"^(?P<name>[A-Z][A-Z0-9_]*)\s*\[.+\]$")
DICT_KEY_LITERAL_RE = re.compile(
    r"""["']key["']\s*:\s*(?P<quote>["'])(?P<raw>(?:\\.|(?!(?P=quote)).)*)(?P=quote)"""
)


@dataclass(frozen=True)
class KeyReference:
    """A single translatable UI key extracted from a scene or script."""

    path: Path
    line: int
    key: str
    source_kind: str


@dataclass(frozen=True)
class Violation:
    """A single translation guardrail violation."""

    path: Path
    line: int
    reason: str
    snippet: str


def _unescape_gd_string(raw: str) -> str:
    """Decode common Godot string escape sequences."""
    out: list[str] = []
    i = 0
    n = len(raw)
    escapes = {"n": "\n", "t": "\t", "r": "\r", '"': '"', "'": "'", "\\": "\\"}
    while i < n:
        ch = raw[i]
        if ch == "\\" and i + 1 < n and raw[i + 1] in escapes:
            out.append(escapes[raw[i + 1]])
            i += 2
        else:
            out.append(ch)
            i += 1
    return "".join(out)


def is_ignored_symbol(value: str) -> bool:
    """Return True if a UI string is empty, numeric, or in the documented ignore list."""
    stripped = value.strip()
    if not stripped:
        return True
    if stripped in IGNORED_UI_SYMBOLS:
        return True
    if NUMERIC_OR_SYMBOL_RE.fullmatch(stripped):
        return True
    return False


def load_translation_csv(csv_path: Path) -> tuple[dict[str, dict[str, str]], list[Violation]]:
    """Load translations.csv and return (catalog, csv_integrity_violations)."""
    catalog: dict[str, dict[str, str]] = {}
    violations: list[Violation] = []

    if not csv_path.is_file():
        violations.append(
            Violation(
                path=csv_path,
                line=1,
                reason="translations.csv file does not exist",
                snippet=str(csv_path),
            )
        )
        return catalog, violations

    with csv_path.open("r", encoding="utf-8", newline="") as handle:
        reader = csv.reader(handle)
        try:
            header = next(reader)
        except StopIteration:
            violations.append(
                Violation(
                    path=csv_path,
                    line=1,
                    reason="translations.csv is empty",
                    snippet="",
                )
            )
            return catalog, violations

        if header != ["id", "en", "es", "ru"]:
            violations.append(
                Violation(
                    path=csv_path,
                    line=1,
                    reason=f"expected CSV header ['id', 'en', 'es', 'ru'], got {header}",
                    snippet=",".join(header),
                )
            )
            return catalog, violations

        for row in reader:
            line_no = reader.line_num
            if len(row) == 1 and row[0] == "":
                continue
            if len(row) != 4:
                violations.append(
                    Violation(
                        path=csv_path,
                        line=line_no,
                        reason=f"CSV row must have 4 columns, found {len(row)}",
                        snippet=",".join(row),
                    )
                )
                continue

            key, en_val, es_val, ru_val = row
            if key in catalog:
                violations.append(
                    Violation(
                        path=csv_path,
                        line=line_no,
                        reason=f"duplicate translation key '{key}'",
                        snippet=key,
                    )
                )
                continue

            for col_name, col_val in (("id", key), ("en", en_val), ("es", es_val), ("ru", ru_val)):
                if col_val.endswith("\n"):
                    violations.append(
                        Violation(
                            path=csv_path,
                            line=line_no,
                            reason=f"column '{col_name}' for key '{key}' has a trailing newline",
                            snippet=key,
                        )
                    )
                if any(zw in col_val for zw in ZWSP_CHARS):
                    violations.append(
                        Violation(
                            path=csv_path,
                            line=line_no,
                            reason=f"column '{col_name}' for key '{key}' contains a zero-width character",
                            snippet=key,
                        )
                    )

            if CYRILLIC_RE.search(es_val):
                violations.append(
                    Violation(
                        path=csv_path,
                        line=line_no,
                        reason=f"Spanish translation for '{key}' contains Cyrillic characters",
                        snippet=es_val,
                    )
                )

            catalog[key] = {"en": en_val, "es": es_val, "ru": ru_val}

    return catalog, violations


def _mask_gd_comments(source: str) -> str:
    """Replace GDScript # comments outside string literals with spaces, preserving newlines."""
    out: list[str] = []
    i = 0
    n = len(source)
    while i < n:
        ch = source[i]
        if ch == "#":
            while i < n and source[i] != "\n":
                out.append(" ")
                i += 1
            continue
        if source[i : i + 3] in ('"""', "'''"):
            quote = source[i : i + 3]
            out.append(quote)
            i += 3
            while i < n:
                if source[i : i + 3] == quote:
                    out.append(quote)
                    i += 3
                    break
                out.append(source[i])
                i += 1
            continue
        if ch in ('"', "'"):
            quote = ch
            out.append(ch)
            i += 1
            while i < n:
                c = source[i]
                if c == "\\" and i + 1 < n:
                    out.append(source[i : i + 2])
                    i += 2
                    continue
                out.append(c)
                i += 1
                if c == quote:
                    break
            continue
        out.append(ch)
        i += 1
    return "".join(out)


def _split_call_args(source: str, open_paren_idx: int) -> tuple[list[str], int] | None:
    """Split top-level comma-separated call arguments starting at open_paren_idx."""
    if open_paren_idx >= len(source) or source[open_paren_idx] != "(":
        return None
    args: list[str] = []
    depth = 0
    brace_depth = 0
    bracket_depth = 0
    arg_start = open_paren_idx + 1
    i = open_paren_idx
    n = len(source)
    while i < n:
        ch = source[i]
        if ch in ('"', "'"):
            quote = ch
            i += 1
            while i < n:
                if source[i] == "\\" and i + 1 < n:
                    i += 2
                    continue
                if source[i] == quote:
                    i += 1
                    break
                i += 1
            continue
        if ch == "(":
            depth += 1
        elif ch == ")":
            depth -= 1
            if depth == 0:
                args.append(source[arg_start:i].strip())
                return args, i
        elif ch == "{":
            brace_depth += 1
        elif ch == "}":
            brace_depth -= 1
        elif ch == "[":
            bracket_depth += 1
        elif ch == "]":
            bracket_depth -= 1
        elif ch == "," and depth == 1 and brace_depth == 0 and bracket_depth == 0:
            args.append(source[arg_start:i].strip())
            arg_start = i + 1
        i += 1
    return None


def _eval_string_expr(expr: str) -> str | None:
    """Evaluate a GDScript string literal or '+' concatenation of string literals."""
    cleaned = expr.strip()
    while cleaned.startswith("(") and cleaned.endswith(")"):
        depth = 0
        wraps_all = True
        in_quote: str | None = None
        i = 0
        while i < len(cleaned):
            ch = cleaned[i]
            if in_quote:
                if ch == "\\" and i + 1 < len(cleaned):
                    i += 2
                    continue
                if ch == in_quote:
                    in_quote = None
            elif ch in ('"', "'"):
                in_quote = ch
            elif ch == "(":
                depth += 1
            elif ch == ")":
                depth -= 1
                if depth == 0 and i < len(cleaned) - 1:
                    wraps_all = False
                    break
            i += 1
        if wraps_all and depth == 0:
            cleaned = cleaned[1:-1].strip()
        else:
            break

    parts: list[str] = []
    pos = 0
    n = len(cleaned)
    while pos < n:
        while pos < n and cleaned[pos].isspace():
            pos += 1
        if pos >= n:
            break
        match = STRING_LITERAL_RE.match(cleaned, pos)
        if not match:
            return None
        parts.append(_unescape_gd_string(match.group("raw")))
        pos = match.end()
        while pos < n and cleaned[pos].isspace():
            pos += 1
        if pos < n:
            if cleaned[pos] != "+":
                return None
            pos += 1
    return "".join(parts) if parts else None


def _extract_gd_constants(
    masked_source: str,
) -> tuple[dict[str, str], dict[str, int], dict[str, list[str]]]:
    """Extract top-level string constants (with line numbers) and dict constants from GDScript."""
    string_consts: dict[str, str] = {}
    string_const_lines: dict[str, int] = {}
    n = len(masked_source)
    for match in CONST_STRING_HEADER_RE.finditer(masked_source):
        name = match.group("name")
        expr_start = match.end()
        line_no = masked_source.count("\n", 0, match.start()) + 1
        if expr_start < n and masked_source[expr_start] == "(":
            # Scan to matching closing paren for multiline parenthesized string expressions.
            depth = 0
            i = expr_start
            end = -1
            while i < n:
                ch = masked_source[i]
                if ch in ('"', "'"):
                    quote = ch
                    i += 1
                    while i < n:
                        if masked_source[i] == "\\" and i + 1 < n:
                            i += 2
                            continue
                        if masked_source[i] == quote:
                            i += 1
                            break
                        i += 1
                    continue
                if ch == "(":
                    depth += 1
                elif ch == ")":
                    depth -= 1
                    if depth == 0:
                        end = i + 1
                        break
                i += 1
            raw_expr = masked_source[expr_start:end] if end != -1 else ""
        else:
            line_end = masked_source.find("\n", expr_start)
            raw_expr = masked_source[expr_start : (line_end if line_end != -1 else n)]

        val = _eval_string_expr(raw_expr)
        if val is not None:
            string_consts[name] = val
            string_const_lines[name] = line_no

    dict_consts: dict[str, list[str]] = {}
    for match in CONST_DICT_HEADER_RE.finditer(masked_source):
        name = match.group("name")
        start = match.end() - 1
        depth = 0
        i = start
        end = -1
        while i < n:
            ch = masked_source[i]
            if ch in ('"', "'"):
                quote = ch
                i += 1
                while i < n:
                    if masked_source[i] == "\\" and i + 1 < n:
                        i += 2
                        continue
                    if masked_source[i] == quote:
                        i += 1
                        break
                    i += 1
                continue
            if ch == "{":
                depth += 1
            elif ch == "}":
                depth -= 1
                if depth == 0:
                    end = i
                    break
            i += 1
        if end == -1:
            continue
        body = masked_source[start + 1 : end]
        values: list[str] = []
        for entry_match in re.finditer(
            r""":\s*(?P<quote>["'])(?P<raw>(?:\\.|(?!(?P=quote)).)*)(?P=quote)""",
            body,
        ):
            values.append(_unescape_gd_string(entry_match.group("raw")))
        if values:
            dict_consts[name] = values

    return string_consts, string_const_lines, dict_consts


def extract_tscn_keys(path: Path) -> list[KeyReference]:
    """Extract translatable string properties from a .tscn file."""
    refs: list[KeyReference] = []
    lines = path.read_text(encoding="utf-8", errors="replace").splitlines()
    for line_no, raw_line in enumerate(lines, start=1):
        if ALLOWLIST_COMMENT in raw_line:
            continue
        match = TSCN_PROP_RE.match(raw_line.strip())
        if not match:
            continue
        prop = match.group("prop")
        if prop not in TSCN_TRANSLATABLE_PROPS:
            continue
        value = _unescape_gd_string(match.group("raw"))
        if is_ignored_symbol(value):
            continue
        refs.append(KeyReference(path=path, line=line_no, key=value, source_kind=f"tscn:{prop}"))
    return refs


def _gd_capitalize_action(action: str) -> str:
    """Mirror GDScript `action.replace('_', ' ').capitalize()` display-key formatting."""
    words = action.replace("_", " ").split()
    return " ".join(word[:1].upper() + word[1:].lower() for word in words)


def _resolve_string_arg(arg_expr: str, string_consts: dict[str, str]) -> str | None:
    """Resolve a GDScript string literal expression or string constant identifier."""
    cleaned = arg_expr.strip()
    val = _eval_string_expr(cleaned)
    if val is None and IDENT_RE.fullmatch(cleaned) and cleaned in string_consts:
        val = string_consts[cleaned]
    return val


def _extract_action_category_refs(
    source: str,
    masked: str,
    lines: list[str],
    path: Path,
) -> list[KeyReference]:
    """Extract dynamic display-name keys from `const ACTION_CATEGORIES` action arrays."""
    refs: list[KeyReference] = []
    n = len(masked)
    for match in ACTION_CATEGORIES_HEADER_RE.finditer(masked):
        decl_line = source.count("\n", 0, match.start()) + 1
        decl_text = lines[decl_line - 1] if 0 < decl_line <= len(lines) else ""
        if ALLOWLIST_COMMENT in decl_text:
            continue

        start = match.end() - 1
        depth = 0
        i = start
        end = -1
        while i < n:
            ch = masked[i]
            if ch in ('"', "'"):
                quote = ch
                i += 1
                while i < n:
                    if masked[i] == "\\" and i + 1 < n:
                        i += 2
                        continue
                    if masked[i] == quote:
                        i += 1
                        break
                    i += 1
                continue
            if ch == "{":
                depth += 1
            elif ch == "}":
                depth -= 1
                if depth == 0:
                    end = i
                    break
            i += 1
        if end == -1:
            continue

        # Scan top-level [...] value lists inside the dictionary body.
        pos = start + 1
        while pos < end:
            ch = masked[pos]
            if ch in ('"', "'"):
                quote = ch
                pos += 1
                while pos < end:
                    if masked[pos] == "\\" and pos + 1 < end:
                        pos += 2
                        continue
                    if masked[pos] == quote:
                        pos += 1
                        break
                    pos += 1
                continue
            if ch == "[":
                arr_start = pos
                bracket_depth = 0
                arr_end = -1
                while pos < end:
                    c = masked[pos]
                    if c in ('"', "'"):
                        quote = c
                        pos += 1
                        while pos < end:
                            if masked[pos] == "\\" and pos + 1 < end:
                                pos += 2
                                continue
                            if masked[pos] == quote:
                                pos += 1
                                break
                            pos += 1
                        continue
                    if c == "[":
                        bracket_depth += 1
                    elif c == "]":
                        bracket_depth -= 1
                        if bracket_depth == 0:
                            arr_end = pos
                            pos += 1
                            break
                    pos += 1
                if arr_end == -1:
                    break
                for lit_match in STRING_LITERAL_RE.finditer(masked, arr_start + 1, arr_end):
                    line_no = source.count("\n", 0, lit_match.start()) + 1
                    line_text = lines[line_no - 1] if 0 < line_no <= len(lines) else ""
                    if ALLOWLIST_COMMENT in line_text:
                        continue
                    raw_action = _unescape_gd_string(lit_match.group("raw"))
                    action_key = _gd_capitalize_action(raw_action)
                    if not is_ignored_symbol(action_key):
                        refs.append(
                            KeyReference(
                                path=path,
                                line=line_no,
                                key=action_key,
                                source_kind="ACTION_CATEGORIES",
                            )
                        )
                continue
            pos += 1

    return refs


def extract_gd_keys(path: Path) -> list[KeyReference]:
    """Extract translatable keys from tr(), modal helpers, dynamic action tables, and HUD calls."""
    source = path.read_text(encoding="utf-8", errors="replace")
    lines = source.splitlines()
    masked = _mask_gd_comments(source)
    string_consts, string_const_lines, dict_consts = _extract_gd_constants(masked)
    refs: list[KeyReference] = []
    refs.extend(_extract_action_category_refs(source, masked, lines, path))

    for const_name, const_val in string_consts.items():
        if SAVE_ERROR_CONST_RE.fullmatch(const_name):
            line_no = string_const_lines.get(const_name, 1)
            line_text = lines[line_no - 1] if 0 < line_no <= len(lines) else ""
            if ALLOWLIST_COMMENT in line_text:
                continue
            if not is_ignored_symbol(const_val):
                refs.append(
                    KeyReference(
                        path=path,
                        line=line_no,
                        key=const_val,
                        source_kind=f"save_error_key:{const_name}",
                    )
                )

    for match in TR_CALL_RE.finditer(masked):
        start = match.start()
        line_no = source.count("\n", 0, start) + 1
        line_text = lines[line_no - 1] if 0 < line_no <= len(lines) else ""
        if ALLOWLIST_COMMENT in line_text:
            continue
        # Skip function declarations like `func tr(`.
        line_start = source.rfind("\n", 0, start) + 1
        if re.search(r"\bfunc\s+$", masked[line_start:start]):
            continue
        parsed = _split_call_args(masked, match.end() - 1)
        if not parsed or not parsed[0]:
            continue
        first_arg = parsed[0][0].strip()
        literal = _eval_string_expr(first_arg)
        if literal is not None:
            if not is_ignored_symbol(literal):
                refs.append(KeyReference(path=path, line=line_no, key=literal, source_kind="tr()"))
            continue
        if IDENT_RE.fullmatch(first_arg) and first_arg in string_consts:
            val = string_consts[first_arg]
            if not is_ignored_symbol(val):
                refs.append(
                    KeyReference(path=path, line=line_no, key=val, source_kind=f"tr({first_arg})")
                )
            continue
        dict_match = DICT_INDEX_RE.fullmatch(first_arg)
        if dict_match and dict_match.group("name") in dict_consts:
            dict_name = dict_match.group("name")
            for val in dict_consts[dict_name]:
                if not is_ignored_symbol(val):
                    refs.append(
                        KeyReference(
                            path=path,
                            line=line_no,
                            key=val,
                            source_kind=f"tr({dict_name}[...])",
                        )
                    )

    for match in MODAL_HELPER_CALL_RE.finditer(masked):
        start = match.start()
        line_no = source.count("\n", 0, start) + 1
        line_text = lines[line_no - 1] if 0 < line_no <= len(lines) else ""
        if ALLOWLIST_COMMENT in line_text:
            continue
        line_start = source.rfind("\n", 0, start) + 1
        if re.search(r"\bfunc\s+$", masked[line_start:start]):
            continue
        parsed = _split_call_args(masked, match.end() - 1)
        if not parsed:
            continue
        args = parsed[0]
        func_name = match.group("func")
        if func_name == "register_localized_modal":
            # (dialog, title_key, ok_key, cancel_key="", body_key="", custom_buttons=[])
            for idx in (1, 2, 3, 4):
                if idx < len(args):
                    val = _eval_string_expr(args[idx])
                    if val is not None and not is_ignored_symbol(val):
                        refs.append(
                            KeyReference(path=path, line=line_no, key=val, source_kind=func_name)
                        )
            if len(args) > 5:
                for key_match in DICT_KEY_LITERAL_RE.finditer(args[5]):
                    val = _unescape_gd_string(key_match.group("raw"))
                    if not is_ignored_symbol(val):
                        refs.append(
                            KeyReference(path=path, line=line_no, key=val, source_kind=func_name)
                        )
        elif func_name in ("set_localized_modal_title_key", "set_localized_modal_body"):
            if len(args) > 1:
                arg_expr = args[1].strip()
                val = _eval_string_expr(arg_expr)
                if val is None and IDENT_RE.fullmatch(arg_expr) and arg_expr in string_consts:
                    val = string_consts[arg_expr]
                if val is not None and not is_ignored_symbol(val):
                    refs.append(
                        KeyReference(path=path, line=line_no, key=val, source_kind=func_name)
                    )

    for match in RESTART_REQUIRED_EMIT_RE.finditer(masked):
        start = match.start()
        line_no = source.count("\n", 0, start) + 1
        line_text = lines[line_no - 1] if 0 < line_no <= len(lines) else ""
        if ALLOWLIST_COMMENT in line_text:
            continue
        parsed = _split_call_args(masked, match.end() - 1)
        if not parsed or not parsed[0]:
            continue
        first_arg = parsed[0][0].strip()
        val = _eval_string_expr(first_arg)
        if val is None and IDENT_RE.fullmatch(first_arg) and first_arg in string_consts:
            val = string_consts[first_arg]
        if val is not None and not is_ignored_symbol(val):
            refs.append(
                KeyReference(
                    path=path, line=line_no, key=val, source_kind="restart_required.emit"
                )
            )

    for match in SUBTITLE_PREVIEW_EMIT_RE.finditer(masked):
        start = match.start()
        call_line_no = source.count("\n", 0, start) + 1
        call_line_text = lines[call_line_no - 1] if 0 < call_line_no <= len(lines) else ""
        if ALLOWLIST_COMMENT in call_line_text:
            continue
        parsed = _split_call_args(masked, match.end() - 1)
        if not parsed or not parsed[0]:
            continue
        args, close_paren_idx = parsed
        search_from = match.end()
        for idx in (0, 1):
            if idx >= len(args):
                break
            arg_expr = args[idx].strip()
            if not arg_expr:
                continue
            arg_offset = masked.find(arg_expr, search_from, close_paren_idx)
            if arg_offset != -1:
                arg_line_no = source.count("\n", 0, arg_offset) + 1
                search_from = arg_offset + len(arg_expr)
            else:
                arg_line_no = call_line_no
            arg_line_text = lines[arg_line_no - 1] if 0 < arg_line_no <= len(lines) else ""
            if ALLOWLIST_COMMENT in arg_line_text:
                continue
            val = _resolve_string_arg(arg_expr, string_consts)
            if val is not None and not is_ignored_symbol(val):
                refs.append(
                    KeyReference(
                        path=path,
                        line=arg_line_no,
                        key=val,
                        source_kind="subtitle_preview_requested.emit",
                    )
                )

    for match in SHOW_WARNING_CALL_RE.finditer(masked):
        start = match.start()
        call_line_no = source.count("\n", 0, start) + 1
        call_line_text = lines[call_line_no - 1] if 0 < call_line_no <= len(lines) else ""
        if ALLOWLIST_COMMENT in call_line_text:
            continue
        line_start = source.rfind("\n", 0, start) + 1
        if re.search(r"\bfunc\s+$", masked[line_start:start]):
            continue
        parsed = _split_call_args(masked, match.end() - 1)
        if not parsed or not parsed[0]:
            continue
        args, close_paren_idx = parsed
        first_arg = args[0].strip()
        if not first_arg:
            continue
        arg_offset = masked.find(first_arg, match.end(), close_paren_idx)
        arg_line_no = source.count("\n", 0, arg_offset) + 1 if arg_offset != -1 else call_line_no
        arg_line_text = lines[arg_line_no - 1] if 0 < arg_line_no <= len(lines) else ""
        if ALLOWLIST_COMMENT in arg_line_text:
            continue
        val = _resolve_string_arg(first_arg, string_consts)
        if val is not None and not is_ignored_symbol(val):
            refs.append(
                KeyReference(
                    path=path,
                    line=arg_line_no,
                    key=val,
                    source_kind="show_warning_message",
                )
            )

    return refs


def collect_target_files(paths: list[Path], repo_root: Path) -> tuple[list[Path], list[Path]]:
    """Resolve input paths (or defaults) into sorted (.tscn, .gd) target file lists."""
    tscn_files: set[Path] = set()
    gd_files: set[Path] = set()

    if not paths:
        ui_dir = repo_root / "ui"
        if ui_dir.is_dir():
            tscn_files.update(ui_dir.glob("*.tscn"))
            gd_files.update(ui_dir.glob("*.gd"))
        sys_menu = repo_root / "player" / "system_menu_controller.gd"
        if sys_menu.is_file():
            gd_files.add(sys_menu)
        save_mgr = repo_root / "core" / "save_manager.gd"
        if save_mgr.is_file():
            gd_files.add(save_mgr)
        return sorted(tscn_files), sorted(gd_files)

    for target in paths:
        if target.is_dir():
            tscn_files.update(target.rglob("*.tscn"))
            gd_files.update(target.rglob("*.gd"))
        elif target.is_file():
            if target.suffix == ".tscn":
                tscn_files.add(target)
            elif target.suffix == ".gd":
                gd_files.add(target)

    return sorted(tscn_files), sorted(gd_files)


def check_ui_translations(
    repo_root: Path,
    csv_path: Path | None = None,
    paths: list[Path] | None = None,
) -> tuple[list[Violation], int, int]:
    """Run the full UI translation audit and return (violations, files_checked, keys_checked)."""
    resolved_csv = csv_path if csv_path is not None else repo_root / "translations" / "translations.csv"
    catalog, violations = load_translation_csv(resolved_csv)
    if violations and not catalog:
        return violations, 0, 0

    tscn_files, gd_files = collect_target_files(paths or [], repo_root)
    refs: list[KeyReference] = []
    for tscn_file in tscn_files:
        refs.extend(extract_tscn_keys(tscn_file))
    for gd_file in gd_files:
        refs.extend(extract_gd_keys(gd_file))

    seen_missing: set[tuple[Path, int, str]] = set()
    for ref in refs:
        dedupe_id = (ref.path, ref.line, ref.key)
        if dedupe_id in seen_missing:
            continue
        if ref.key not in catalog:
            seen_missing.add(dedupe_id)
            violations.append(
                Violation(
                    path=ref.path,
                    line=ref.line,
                    reason=f"missing translation key '{ref.key}' ({ref.source_kind}) in translations.csv",
                    snippet=ref.key,
                )
            )
            continue

        entry = catalog[ref.key]
        missing_locales = [loc for loc in ("en", "es", "ru") if not entry[loc].strip()]
        if missing_locales:
            seen_missing.add(dedupe_id)
            violations.append(
                Violation(
                    path=ref.path,
                    line=ref.line,
                    reason=(
                        f"translation key '{ref.key}' ({ref.source_kind}) has empty "
                        f"locale value(s): {', '.join(missing_locales)}"
                    ),
                    snippet=ref.key,
                )
            )
            continue

        if ref.source_kind.startswith("save_error_key:"):
            leaked_locales = [
                loc for loc in ("en", "es", "ru") if INTERNAL_PATH_RE.search(entry[loc])
            ]
            if leaked_locales:
                seen_missing.add(dedupe_id)
                violations.append(
                    Violation(
                        path=ref.path,
                        line=ref.line,
                        reason=(
                            f"save error key '{ref.key}' exposes internal user:// or res:// "
                            f"path in locale(s): {', '.join(leaked_locales)}"
                        ),
                        snippet=ref.key,
                    )
                )

    return violations, len(tscn_files) + len(gd_files), len(refs)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description=(
            "Verify that UI scenes (ui/*.tscn) and UI scripts (ui/*.gd, "
            "player/system_menu_controller.gd) only reference keys present in "
            "translations/translations.csv with non-empty en, es, and ru values."
        )
    )
    parser.add_argument(
        "--csv",
        type=Path,
        default=None,
        help="Path to translations.csv (defaults to <repo_root>/translations/translations.csv).",
    )
    parser.add_argument(
        "--root",
        type=Path,
        default=None,
        help="Repository root directory (defaults to two levels above this script).",
    )
    parser.add_argument(
        "paths",
        nargs="*",
        type=Path,
        help="Optional .tscn/.gd files or directories to scan.",
    )
    args = parser.parse_args(argv)

    repo_root = args.root.resolve() if args.root is not None else Path(__file__).resolve().parents[2]
    violations, files_checked, keys_checked = check_ui_translations(
        repo_root=repo_root,
        csv_path=args.csv,
        paths=args.paths,
    )

    if violations:
        for v in violations:
            try:
                display_path = v.path.resolve().relative_to(repo_root).as_posix()
            except ValueError:
                display_path = v.path.as_posix()
            print(f"{display_path}:{v.line}: {v.reason}", file=sys.stderr)
            if v.snippet:
                print(f"    {v.snippet}", file=sys.stderr)
        print(
            f"\nFound {len(violations)} UI translation violation(s). "
            "Add missing en/es/ru rows to translations/translations.csv.",
            file=sys.stderr,
        )
        return 1

    print(
        f"Checked {files_checked} UI file(s) and {keys_checked} translation reference(s): "
        "all UI keys exist with non-empty en, es, and ru values."
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
