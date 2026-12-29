## Unit tests verifying [FastLevelLoader] caching, error recovery, hotkeys, and soft reset.
class_name TestFastLevelLoader
extends GutTest

var _orig_locale: String = "en"


func before_each() -> void:
	_orig_locale = TranslationServer.get_locale()
	TranslationServer.set_locale("en")
	if is_instance_valid(UIFocusManager):
		UIFocusManager.clear_history()
	FastLevelLoader.dismiss_error_overlay()
	FastLevelLoader.clear_scene_cache()
	FastLevelLoader.fade_duration = 0.0


func after_each() -> void:
	FastLevelLoader.dismiss_error_overlay()
	FastLevelLoader.clear_scene_cache()
	FastLevelLoader.fade_duration = FastLevelLoader.DEFAULT_FADE_DURATION
	if is_instance_valid(UIFocusManager):
		UIFocusManager.clear_history()
	TranslationServer.set_locale(_orig_locale)
	FastLevelLoader.notification(Node.NOTIFICATION_TRANSLATION_CHANGED)


## Verifies missing scene paths enter ERROR state, restore cursor, and emit load_failed.
func test_missing_path_enters_error_state_and_recovers() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	watch_signals(FastLevelLoader)

	var bad_path: String = "res://levels/does_not_exist_fast_loader_test.tscn"
	FastLevelLoader.load_scene_fast(bad_path)
	assert_push_error_count(1)

	assert_eq(FastLevelLoader.get_state(), FastLevelLoader.LoadState.ERROR)
	assert_false(FastLevelLoader.is_loading())
	assert_signal_emitted(FastLevelLoader, &"load_failed")
	assert_eq(Input.mouse_mode, Input.MOUSE_MODE_VISIBLE)

	var overlay: Control = FastLevelLoader.get_node_or_null("FastLoaderErrorOverlay") as Control
	assert_not_null(overlay)
	assert_true(overlay.visible)

	FastLevelLoader.dismiss_error_overlay()
	assert_eq(FastLevelLoader.get_state(), FastLevelLoader.LoadState.IDLE)
	assert_false(overlay.visible)


## Verifies FastLevelLoader reuses SceneLoadRecoveryOverlay with focus layer and neighbor wiring.
func test_error_overlay_reuses_shared_overlay_focus_layer_and_neighbors() -> void:
	var bg_container: VBoxContainer = VBoxContainer.new()
	var prev_btn: Button = Button.new()
	prev_btn.focus_mode = Control.FOCUS_ALL
	bg_container.add_child(prev_btn)
	add_child_autofree(bg_container)
	prev_btn.grab_focus()
	assert_eq(get_viewport().gui_get_focus_owner(), prev_btn)

	FastLevelLoader.load_scene_fast("res://levels/does_not_exist_focus_layer_test.tscn")
	assert_push_error_count(1)

	var overlay: SceneLoadRecoveryOverlay = (
		FastLevelLoader.get_node_or_null("FastLoaderErrorOverlay") as SceneLoadRecoveryOverlay
	)
	assert_not_null(overlay)
	assert_true(overlay.visible)
	assert_not_null(overlay.retry_button)
	assert_not_null(overlay.return_to_menu_button)
	assert_eq(overlay.retry_button.focus_mode, Control.FOCUS_ALL)
	assert_eq(overlay.return_to_menu_button.focus_mode, Control.FOCUS_ALL)
	assert_eq(get_viewport().gui_get_focus_owner(), overlay.retry_button)

	assert_eq(
		overlay.retry_button.get_node_or_null(overlay.retry_button.focus_neighbor_left),
		overlay.return_to_menu_button
	)
	assert_eq(
		overlay.retry_button.get_node_or_null(overlay.retry_button.focus_neighbor_right),
		overlay.return_to_menu_button
	)
	assert_eq(
		overlay.retry_button.get_node_or_null(overlay.retry_button.focus_next),
		overlay.return_to_menu_button
	)
	assert_eq(
		overlay.retry_button.get_node_or_null(overlay.retry_button.focus_previous),
		overlay.return_to_menu_button
	)
	assert_eq(
		overlay.return_to_menu_button.get_node_or_null(
			overlay.return_to_menu_button.focus_neighbor_left
		),
		overlay.retry_button
	)
	assert_eq(
		overlay.return_to_menu_button.get_node_or_null(
			overlay.return_to_menu_button.focus_neighbor_right
		),
		overlay.retry_button
	)
	assert_eq(
		overlay.return_to_menu_button.get_node_or_null(overlay.return_to_menu_button.focus_next),
		overlay.retry_button
	)
	assert_eq(
		overlay.return_to_menu_button.get_node_or_null(
			overlay.return_to_menu_button.focus_previous
		),
		overlay.retry_button
	)

	FastLevelLoader.dismiss_error_overlay()
	assert_false(overlay.visible)
	if is_instance_valid(UIFocusManager):
		var restored: Control = UIFocusManager.restore_previous_focus(bg_container)
		assert_eq(restored, prev_btn)


## Verifies locale changes refresh the corner spinner and recovery overlay strings live.
func test_locale_change_refreshes_spinner_and_recovery_overlay() -> void:
	FastLevelLoader.load_scene_fast("res://levels/does_not_exist_locale_test.tscn")
	assert_push_error_count(1)

	var spinner: Label = FastLevelLoader.get_node_or_null("MinimalSpinnerLabel") as Label
	var overlay: SceneLoadRecoveryOverlay = (
		FastLevelLoader.get_node_or_null("FastLoaderErrorOverlay") as SceneLoadRecoveryOverlay
	)
	assert_not_null(spinner)
	assert_not_null(overlay)

	assert_eq(spinner.text, "Loading...")
	assert_eq(overlay.title_label.text, "Unable to Load Level")
	assert_eq(overlay.message_label.text, FastLevelLoader.MISSING_SCENE_MESSAGE)
	assert_eq(overlay.retry_button.text, "Retry")
	assert_eq(overlay.return_to_menu_button.text, "Return to Main Menu")

	TranslationServer.set_locale("es")
	FastLevelLoader.notification(Node.NOTIFICATION_TRANSLATION_CHANGED)
	assert_eq(spinner.text, "Cargando...")
	assert_eq(overlay.title_label.text, "No se pudo cargar el nivel")
	assert_eq(
		overlay.message_label.text,
		"No se pudo encontrar el nivel solicitado. Inténtalo de nuevo o vuelve al menú principal."
	)
	assert_eq(overlay.retry_button.text, "Reintentar")
	assert_eq(overlay.return_to_menu_button.text, "Volver al menú principal")

	TranslationServer.set_locale("ru")
	FastLevelLoader.notification(Node.NOTIFICATION_TRANSLATION_CHANGED)
	assert_eq(spinner.text, "Загрузка...")
	assert_eq(overlay.title_label.text, "Не удалось загрузить уровень")
	assert_eq(
		overlay.message_label.text,
		"Запрошенный уровень не найден. Попробуйте ещё раз или вернитесь в главное меню."
	)
	assert_eq(overlay.retry_button.text, "Повторить")
	assert_eq(overlay.return_to_menu_button.text, "Вернуться в главное меню")

	FastLevelLoader._enter_error_state(
		"res://levels/broken_locale_test.tscn",
		FastLevelLoader.DEFAULT_ERROR_MESSAGE,
		"[FastLevelLoader] Test default error locale refresh."
	)
	assert_push_error_count(2)
	assert_eq(
		overlay.message_label.text,
		"Сейчас не удалось загрузить этот уровень. Попробуйте ещё раз или вернитесь в главное меню."
	)

	TranslationServer.set_locale("es")
	FastLevelLoader.notification(Node.NOTIFICATION_TRANSLATION_CHANGED)
	assert_eq(
		overlay.message_label.text,
		"No pudimos cargar ese nivel en este momento. Inténtalo de nuevo o vuelve al menú principal."
	)


## Verifies register_dev_map updates F5 dev map target, anchor, and fallback paths.
func test_register_dev_map_updates_configuration() -> void:
	var prev_map: String = FastLevelLoader.dev_map_path
	var prev_anchor: StringName = FastLevelLoader.dev_spawn_anchor
	var prev_fallback: String = FastLevelLoader.fallback_scene_path

	(
		FastLevelLoader
		. register_dev_map(
			"res://levels/game_test.tscn",
			&"park_hub",
			"res://levels/fallback_blockout.tscn",
		)
	)
	assert_eq(FastLevelLoader.dev_map_path, "res://levels/game_test.tscn")
	assert_eq(FastLevelLoader.dev_spawn_anchor, &"park_hub")
	assert_eq(FastLevelLoader.fallback_scene_path, "res://levels/fallback_blockout.tscn")

	FastLevelLoader.register_dev_map(prev_map, prev_anchor, prev_fallback)


## Verifies bounded RAM scene cache evicts oldest entry past MAX_CACHED_SCENES.
func test_scene_cache_is_bounded() -> void:
	for i: int in range(FastLevelLoader.MAX_CACHED_SCENES + 2):
		var packed: PackedScene = PackedScene.new()
		FastLevelLoader._cache_scene("res://fake/scene_%d.tscn" % i, packed)

	assert_false(FastLevelLoader.is_scene_cached("res://fake/scene_0.tscn"))
	assert_false(FastLevelLoader.is_scene_cached("res://fake/scene_1.tscn"))
	assert_true(
		FastLevelLoader.is_scene_cached(
			"res://fake/scene_%d.tscn" % (FastLevelLoader.MAX_CACHED_SCENES + 1)
		)
	)
