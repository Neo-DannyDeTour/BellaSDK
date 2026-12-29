"""Unit tests for tools/scripts/check_ui_translations.py."""

from __future__ import annotations

import sys
import tempfile
import unittest
from pathlib import Path

SCRIPTS_DIR = Path(__file__).resolve().parents[1]
REPO_ROOT = Path(__file__).resolve().parents[3]
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

import check_ui_translations as checker  # noqa: E402


class TestCheckUITranslations(unittest.TestCase):
    """Verify UI translation key extraction, CSV validation, and ignore rules."""

    def _write_repo(
        self,
        root: Path,
        csv_rows: list[str],
        tscn_content: str = "",
        gd_content: str = "",
        sys_menu_content: str = "",
    ) -> None:
        (root / "translations").mkdir(parents=True, exist_ok=True)
        (root / "ui").mkdir(parents=True, exist_ok=True)
        (root / "player").mkdir(parents=True, exist_ok=True)

        csv_text = "id,en,es,ru\n" + "\n".join(csv_rows) + "\n"
        (root / "translations" / "translations.csv").write_text(csv_text, encoding="utf-8")

        if tscn_content:
            (root / "ui" / "sample.tscn").write_text(tscn_content, encoding="utf-8")
        if gd_content:
            (root / "ui" / "sample.gd").write_text(gd_content, encoding="utf-8")
        if sys_menu_content:
            (root / "player" / "system_menu_controller.gd").write_text(
                sys_menu_content, encoding="utf-8"
            )

    def test_passes_when_all_ui_keys_present_and_non_empty(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            self._write_repo(
                root,
                csv_rows=[
                    '"Apply Changes","Apply Changes","Aplicar cambios","Применить изменения"',
                    '"Cancel","Cancel","Cancelar","Отмена"',
                    '"Quicksaved","Quicksaved","Guardado rápido realizado","Быстрое сохранение выполнено"',
                    '"WRENCH","WRENCH","LLAVE","КЛЮЧ"',
                ],
                tscn_content=(
                    '[node name="Btn" type="Button"]\n'
                    'text = "Apply Changes"\n'
                    'custom_text = "Cancel"\n'
                    '[node name="Digit" type="Label"]\n'
                    'text = "0"\n'
                    '[node name="Arrow" type="Button"]\n'
                    'text = "v"\n'
                ),
                gd_content=(
                    'const WEAPON_NAMES: Dictionary[String, String] = {"wrench": "WRENCH"}\n'
                    'func _ready() -> void:\n'
                    '\tvar a: String = tr("Cancel")\n'
                    '\tvar b: String = tr(WEAPON_NAMES["wrench"])\n'
                    '\tvar c: String = tr("A")\n'
                    '\tSettingsControlHelpers.register_localized_modal(dlg, "Apply Changes", "Cancel")\n'
                ),
                sys_menu_content='func _qs() -> void:\n\tprint(tr("Quicksaved"))\n',
            )
            violations, files_checked, keys_checked = checker.check_ui_translations(root)
            self.assertEqual(violations, [])
            self.assertEqual(files_checked, 3)
            self.assertGreaterEqual(keys_checked, 6)

    def test_fails_when_tscn_or_gd_key_is_missing(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            self._write_repo(
                root,
                csv_rows=['"Cancel","Cancel","Cancelar","Отмена"'],
                tscn_content='[node name="Btn" type="Button"]\ntext = "Missing Scene Key"\n',
                gd_content='func f() -> void:\n\tvar x: String = tr("Missing Script Key")\n',
            )
            violations, _, _ = checker.check_ui_translations(root)
            reasons = [v.reason for v in violations]
            self.assertEqual(len(violations), 2)
            self.assertTrue(any("Missing Scene Key" in r for r in reasons))
            self.assertTrue(any("Missing Script Key" in r for r in reasons))

    def test_fails_when_es_or_ru_cell_is_empty(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            self._write_repo(
                root,
                csv_rows=[
                    '"Unlock","Unlock","","Разблокировать"',
                    '"Dismiss","Dismiss","Cerrar",""',
                ],
                tscn_content='[node name="Btn" type="Button"]\ntext = "Unlock"\n',
                gd_content='func f() -> void:\n\tvar x: String = tr("Dismiss")\n',
            )
            violations, _, _ = checker.check_ui_translations(root)
            reasons = [v.reason for v in violations]
            self.assertEqual(len(violations), 2)
            self.assertTrue(any("Unlock" in r and "es" in r for r in reasons))
            self.assertTrue(any("Dismiss" in r and "ru" in r for r in reasons))

    def test_detects_multiline_concatenation_and_modal_helper_keys(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            self._write_repo(
                root,
                csv_rows=['"Keep","Keep","Mantener","Сохранить"'],
                gd_content=(
                    "func f() -> void:\n"
                    "\tvar msg: String = tr(\n"
                    '\t\t("Hello " + "world?")\n'
                    "\t)\n"
                    "\tSettingsControlHelpers.register_localized_modal(\n"
                    '\t\tdlg, "Keep", "MissingOK", "MissingCancel", "", [{"button": b, "key": "MissingCustom"}]\n'
                    "\t)\n"
                ),
            )
            violations, _, _ = checker.check_ui_translations(root)
            missing_keys = {v.snippet for v in violations}
            self.assertEqual(
                missing_keys,
                {"Hello world?", "MissingOK", "MissingCancel", "MissingCustom"},
            )

    def test_detects_csv_duplicate_and_cyrillic_in_spanish(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            self._write_repo(
                root,
                csv_rows=[
                    '"Cancel","Cancel","Отмена","Отмена"',
                    '"Cancel","Cancel","Cancelar","Отмена"',
                ],
            )
            violations, _, _ = checker.check_ui_translations(root)
            reasons = [v.reason for v in violations]
            self.assertTrue(any("Cyrillic" in r for r in reasons))
            self.assertTrue(any("duplicate" in r for r in reasons))

    def test_detects_multiline_const_restart_emit_and_save_error_keys(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            self._write_repo(
                root,
                csv_rows=[
                    '"SAVE_ERR_OK","Save ok.","Guardado ok.","Сохранение ок."',
                    '"LOAD_ERR_PATH","Failed at user://saves/a.dat","Error en user://saves/a.dat","Ошибка user://saves/a.dat"',
                ],
                gd_content=(
                    "const MULTI_MSG: String = (\n"
                    '\t"Line one. "\n'
                    '\t+ "Line two."\n'
                    ")\n"
                    "func f() -> void:\n"
                    "\tvar x: String = tr(MULTI_MSG)\n"
                    '\trestart_required.emit("Missing restart body", "", 0, ["GPU"])\n'
                ),
            )
            (root / "core").mkdir(parents=True, exist_ok=True)
            (root / "core" / "save_manager.gd").write_text(
                (
                    'const ERR_SAVE_OK: String = "SAVE_ERR_OK"\n'
                    'const ERR_LOAD_MISSING_KEY: String = "LOAD_ERR_MISSING_KEY"\n'
                    'const ERR_LOAD_PATH: String = "LOAD_ERR_PATH"\n'
                ),
                encoding="utf-8",
            )
            violations, _, _ = checker.check_ui_translations(root)
            reasons = [v.reason for v in violations]
            self.assertTrue(any("Line one. Line two." in r for r in reasons))
            self.assertTrue(any("Missing restart body" in r for r in reasons))
            self.assertTrue(any("LOAD_ERR_MISSING_KEY" in r for r in reasons))
            self.assertTrue(any("LOAD_ERR_PATH" in r and "user://" in r for r in reasons))
            self.assertFalse(any("SAVE_ERR_OK" in r for r in reasons))

    def test_detects_action_categories_dynamic_keys_and_allowlist(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            self._write_repo(
                root,
                csv_rows=[
                    '"Weapon Next","Weapon Next","Siguiente arma","Следующее оружие"',
                    '"Quicksave","Quicksave","Guardado rápido","Быстрое сохранение"',
                ],
                gd_content=(
                    "const ACTION_CATEGORIES: Dictionary = {\n"
                    '\t"Combat": [\n'
                    '\t\t"weapon_next",\n'
                    '\t\t"weapon_prev",\n'
                    '\t\t"internal_only_action",  # ui-translation: ignore\n'
                    "\t],\n"
                    '\t"UI": ["quicksave", "quickload"],\n'
                    "}\n"
                ),
            )
            violations, _, _ = checker.check_ui_translations(root)
            by_key = {v.snippet: v for v in violations}
            self.assertEqual(set(by_key.keys()), {"Weapon Prev", "Quickload"})
            self.assertEqual(by_key["Weapon Prev"].line, 4)
            self.assertEqual(by_key["Quickload"].line, 7)

    def test_detects_subtitle_preview_emit_keys_and_allowlist(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            self._write_repo(
                root,
                csv_rows=[
                    '"Narrator","Narrator","Narrador","Рассказчик"',
                ],
                gd_content=(
                    'const PREVIEW_LINE: String = "Missing preview const"\n'
                    "func f() -> void:\n"
                    "\tEvents.subtitle_preview_requested.emit(\n"
                    '\t\t"Narrator", "Missing preview body", 2.5\n'
                    "\t)\n"
                    '\tEvents.subtitle_preview_requested.emit("Missing Speaker", PREVIEW_LINE, 2.0)\n'
                    '\tEvents.subtitle_preview_requested.emit("Ignored Speaker", "Ignored Body", 1.0)  # ui-translation: ignore\n'
                ),
            )
            violations, _, _ = checker.check_ui_translations(root)
            by_key = {v.snippet: v for v in violations}
            self.assertEqual(
                set(by_key.keys()),
                {"Missing preview body", "Missing Speaker", "Missing preview const"},
            )
            self.assertEqual(by_key["Missing preview body"].line, 4)
            self.assertEqual(by_key["Missing Speaker"].line, 6)
            self.assertEqual(by_key["Missing preview const"].line, 6)

    def test_detects_show_warning_message_keys_and_skips_declaration_and_allowlist(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            self._write_repo(
                root,
                csv_rows=[
                    '"Can\'t move!","Can\'t move!","¡No puedes moverte!","Нельзя двигаться!"',
                ],
                gd_content=(
                    'const WARN_CONST: String = "Missing const warning"\n'
                    "func show_warning_message(message: String, duration: float = 2.0) -> void:\n"
                    "\tpass\n"
                    "func trigger() -> void:\n"
                    '\tnotification_hud.show_warning_message("Can\'t move!", 2.0)\n'
                    '\tnotification_hud.show_warning_message("Can\'t sprint", 2.0)\n'
                    "\tnotification_hud.show_warning_message(WARN_CONST, 2.0)\n"
                    '\tnotification_hud.show_warning_message("Debug Only", 1.0)  # ui-translation: ignore\n'
                    '\tnotification_hud.show_warning_message("RT", 1.0)\n'
                ),
            )
            violations, _, _ = checker.check_ui_translations(root)
            by_key = {v.snippet: v for v in violations}
            self.assertEqual(set(by_key.keys()), {"Can't sprint", "Missing const warning"})
            self.assertEqual(by_key["Can't sprint"].line, 6)
            self.assertEqual(by_key["Missing const warning"].line, 7)

    def test_repository_passes_with_zero_violations(self) -> None:
        exit_code = checker.main(["--root", str(REPO_ROOT)])
        self.assertEqual(exit_code, 0)


if __name__ == "__main__":
    unittest.main()
