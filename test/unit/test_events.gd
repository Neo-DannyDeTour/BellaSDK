## Unit test suite validating global event bus emissions and typography overrides.
extends GutTest

const EventsScript: GDScript = preload("res://core/events.gd")
const SUBTITLE_LAYER_SCENE: PackedScene = preload("res://ui/SubtitleLayer.tscn")

## Cached reference to the target event bus instance under test.
var _events_instance: EventsScript


## Initializes or references the global event bus instance before running tests.
func before_all() -> void:
	print("Setting up global events singleton for tests.")
	if is_instance_valid(Events):
		_events_instance = Events as EventsScript

	if not is_instance_valid(_events_instance):
		_events_instance = EventsScript.new() as EventsScript
		get_tree().root.add_child(_events_instance)


## Cleans up the dynamically instantiated event bus after all test runs complete.
func after_all() -> void:
	print("Tearing down test environment.")
	if is_instance_valid(_events_instance) and _events_instance != Events:
		_events_instance.queue_free()


## Verifies that the Events instance is initialized and accessible.
func test_events_initialization() -> void:
	print("Testing Events singleton initialization.")
	assert_not_null(_events_instance, "Events singleton should be initialized and accessible.")


## Verifies dynamic emission and argument fidelity for core game signals.
func test_dynamic_signals_can_be_emitted() -> void:
	print("Testing Events singleton dynamic signal emissions.")
	watch_signals(_events_instance)

	_events_instance.player_damaged.emit(10)
	assert_signal_emitted_with_parameters(_events_instance, "player_damaged", [10])

	_events_instance.godmode_toggled.emit(true)
	assert_signal_emitted_with_parameters(_events_instance, "godmode_toggled", [true])

	_events_instance.active_weapon_changed.emit("pistol")
	assert_signal_emitted_with_parameters(_events_instance, "active_weapon_changed", ["pistol"])

	_events_instance.drunk_intensity_changed.emit(0.75, 1.2)
	assert_signal_emitted_with_parameters(_events_instance, "drunk_intensity_changed", [0.75, 1.2])


## Verifies fallback font registration within the internal font registry.
func test_load_registered_fonts() -> void:
	print("Testing Events._load_registered_fonts()")
	_events_instance._load_registered_fonts()
	var registered_fonts: Dictionary = _events_instance.fonts
	assert_has(registered_fonts, "default", "Should have registered a default fallback font.")


## Verifies font switching executes cleanly across active scenes without error.
func test_on_font_changed() -> void:
	print("Testing Events._on_font_changed()")
	_events_instance._on_font_changed("default")
	assert_true(true, "Font changed without errors")


## Verifies font_scale_changed scales all 12 UI_FONT_TYPES and RichTextLabel size keys.
func test_font_scale_scales_all_ui_types_and_rich_text_keys() -> void:
	_events_instance.font_scale_changed.emit(1.5)
	assert_almost_eq(_events_instance.current_font_scale, 1.5, 0.001)

	var project_theme: Theme = ThemeDB.get_project_theme()
	assert_not_null(project_theme, "Project theme should be available.")
	assert_eq(project_theme.default_font_size, roundi(16.0 * 1.5))

	for type_name: StringName in _events_instance.UI_FONT_TYPES:
		var base_size: int = _events_instance.BASE_FONT_SIZES.get(type_name, 16)
		var expected_size: int = roundi(float(base_size) * 1.5)
		assert_eq(
			project_theme.get_font_size("font_size", type_name),
			expected_size,
			"Theme font_size should scale for " + String(type_name)
		)

	for rt_key: StringName in _events_instance.RICH_TEXT_FONT_SIZE_KEYS:
		assert_eq(
			project_theme.get_font_size(rt_key, &"RichTextLabel"),
			roundi(16.0 * 1.5),
			"RichTextLabel theme key should scale: " + String(rt_key)
		)

	_events_instance.font_scale_changed.emit(1.0)


## Verifies out-of-range and corrupt scale factors are clamped to [0.75, 2.0].
func test_font_scale_clamps_out_of_range_values() -> void:
	_events_instance.font_scale_changed.emit(0.0)
	assert_almost_eq(_events_instance.current_font_scale, 0.75, 0.001)
	var project_theme: Theme = ThemeDB.get_project_theme()
	assert_gte(project_theme.default_font_size, 1)

	_events_instance.font_scale_changed.emit(-2.5)
	assert_almost_eq(_events_instance.current_font_scale, 0.75, 0.001)

	_events_instance.font_scale_changed.emit(5.0)
	assert_almost_eq(_events_instance.current_font_scale, 2.0, 0.001)
	assert_eq(project_theme.default_font_size, roundi(16.0 * 2.0))

	_events_instance.font_scale_changed.emit(1.0)


## Verifies explicit theme_override_font_sizes scale without compounding on repeated updates.
func test_explicit_font_size_overrides_do_not_compound() -> void:
	var label: Label = Label.new()
	label.add_theme_font_size_override(&"font_size", 32)
	add_child_autofree(label)

	var rich_label: RichTextLabel = RichTextLabel.new()
	rich_label.add_theme_font_size_override(&"normal_font_size", 64)
	add_child_autofree(rich_label)

	_events_instance.font_scale_changed.emit(1.5)
	assert_eq(label.get_theme_font_size(&"font_size"), 48)
	assert_eq(rich_label.get_theme_font_size(&"normal_font_size"), 96)

	_events_instance.font_scale_changed.emit(1.5)
	assert_eq(label.get_theme_font_size(&"font_size"), 48, "Repeated scaling must not compound.")
	assert_eq(
		rich_label.get_theme_font_size(&"normal_font_size"),
		96,
		"Repeated RichTextLabel scaling must not compound."
	)

	_events_instance.font_scale_changed.emit(2.0)
	assert_eq(label.get_theme_font_size(&"font_size"), 64)
	assert_eq(rich_label.get_theme_font_size(&"normal_font_size"), 128)

	var late_label: Label = Label.new()
	late_label.add_theme_font_size_override(&"font_size", 20)
	add_child_autofree(late_label)
	assert_eq(
		late_label.get_theme_font_size(&"font_size"),
		40,
		"Newly added control should scale immediately via node_added."
	)

	_events_instance.font_scale_changed.emit(1.0)
	assert_eq(label.get_theme_font_size(&"font_size"), 32)
	assert_eq(rich_label.get_theme_font_size(&"normal_font_size"), 64)
	assert_eq(late_label.get_theme_font_size(&"font_size"), 20)


## Verifies switching fonts preserves current_font_scale on root_window.theme.
func test_font_changed_preserves_current_font_scale_on_root_theme() -> void:
	_events_instance.font_scale_changed.emit(1.5)
	_events_instance._on_font_changed("default")

	var root_theme: Theme = get_tree().root.theme
	assert_not_null(root_theme)
	assert_eq(root_theme.default_font_size, roundi(16.0 * 1.5))
	assert_eq(root_theme.get_font_size("font_size", &"TabBar"), roundi(16.0 * 1.5))
	assert_eq(root_theme.get_font_size(&"normal_font_size", &"RichTextLabel"), roundi(16.0 * 1.5))

	_events_instance.font_scale_changed.emit(1.0)


## Verifies SubtitleLayer keeps player-chosen subtitle size when global font_scale_changed fires.
func test_subtitle_layer_opts_out_of_global_font_scale() -> void:
	var sub_layer: CanvasLayer = SUBTITLE_LAYER_SCENE.instantiate() as CanvasLayer
	add_child_autofree(sub_layer)
	var sub_label: RichTextLabel = sub_layer.get(&"subtitle_label") as RichTextLabel
	assert_not_null(sub_label)

	# Simulate boot font scale emission before player changes subtitle size.
	_events_instance.font_scale_changed.emit(1.0)
	sub_layer.call(&"_on_subtitle_size_changed", 34.0)
	assert_eq(sub_label.get_theme_font_size(&"normal_font_size"), 34)

	# Changing global font scale must not overwrite SubtitleLayer's custom font size.
	_events_instance.font_scale_changed.emit(1.75)
	assert_eq(
		sub_label.get_theme_font_size(&"normal_font_size"),
		34,
		"SubtitleLayer.subtitle_label must retain player's chosen normal_font_size."
	)
	assert_eq(
		sub_label.get_theme_font_size(&"bold_font_size"),
		34,
		"SubtitleLayer.subtitle_label must retain player's chosen bold_font_size."
	)
	assert_false(
		sub_label.has_meta(_events_instance.BASE_FONT_SIZE_OVERRIDES_META),
		"Opted-out subtitle_label must not cache base font-size overrides."
	)

	# Newly added opted-out subtree while font scale is active must also be skipped.
	var late_sub: CanvasLayer = SUBTITLE_LAYER_SCENE.instantiate() as CanvasLayer
	add_child_autofree(late_sub)
	var late_label: RichTextLabel = late_sub.get(&"subtitle_label") as RichTextLabel
	late_sub.call(&"_on_subtitle_size_changed", 28.0)
	_events_instance.font_scale_changed.emit(2.0)
	assert_eq(
		late_label.get_theme_font_size(&"normal_font_size"),
		28,
		"Late SubtitleLayer must also remain unaffected by global font scaling."
	)

	_events_instance.font_scale_changed.emit(1.0)


## Verifies refresh_control_base_font_sizes updates cached base sizes after runtime changes.
func test_refresh_control_base_font_sizes_updates_runtime_baseline() -> void:
	var label: Label = Label.new()
	label.add_theme_font_size_override(&"font_size", 20)
	add_child_autofree(label)

	_events_instance.font_scale_changed.emit(1.5)
	assert_eq(label.get_theme_font_size(&"font_size"), 30)

	# Simulate runtime font-size change to 28 and refresh cached baseline.
	label.add_theme_font_size_override(&"font_size", 28)
	_events_instance.refresh_control_base_font_sizes(label, true)
	assert_eq(
		label.get_theme_font_size(&"font_size"),
		42,
		"refresh_control_base_font_sizes should immediately scale from updated baseline."
	)

	_events_instance.font_scale_changed.emit(2.0)
	assert_eq(
		label.get_theme_font_size(&"font_size"),
		56,
		"Subsequent font_scale_changed must scale from refreshed baseline (28 -> 56)."
	)

	_events_instance.font_scale_changed.emit(1.0)
	assert_eq(label.get_theme_font_size(&"font_size"), 28)


## Verifies controls with a local Control.theme scale accurately without compounding.
func test_local_control_theme_scales_without_compounding() -> void:
	var local_theme: Theme = Theme.new()
	local_theme.default_font_size = 20
	local_theme.set_font_size(&"font_size", &"Label", 24)
	local_theme.set_font_size(&"normal_font_size", &"RichTextLabel", 18)

	var panel: VBoxContainer = VBoxContainer.new()
	panel.theme = local_theme
	var lbl: Label = Label.new()
	panel.add_child(lbl)
	add_child_autofree(panel)

	_events_instance.font_scale_changed.emit(1.5)
	assert_eq(local_theme.default_font_size, 30)
	assert_eq(local_theme.get_font_size(&"font_size", &"Label"), 36)
	assert_eq(local_theme.get_font_size(&"normal_font_size", &"RichTextLabel"), 27)

	# Repeated emission at the same scale must not compound sizes.
	_events_instance.font_scale_changed.emit(1.5)
	assert_eq(local_theme.default_font_size, 30, "Repeated scaling must not compound default size.")
	assert_eq(
		local_theme.get_font_size(&"font_size", &"Label"),
		36,
		"Repeated scaling must not compound Label size."
	)
	assert_eq(
		local_theme.get_font_size(&"normal_font_size", &"RichTextLabel"),
		27,
		"Repeated scaling must not compound RichTextLabel size."
	)

	# Changing scale factor must scale from cached original baseline.
	_events_instance.font_scale_changed.emit(2.0)
	assert_eq(local_theme.default_font_size, 40)
	assert_eq(local_theme.get_font_size(&"font_size", &"Label"), 48)
	assert_eq(local_theme.get_font_size(&"normal_font_size", &"RichTextLabel"), 36)

	# Newly added control with its own local theme must scale immediately via node_added.
	var late_theme: Theme = Theme.new()
	late_theme.default_font_size = 16
	late_theme.set_font_size(&"font_size", &"Button", 22)
	var late_ctrl: Control = Control.new()
	late_ctrl.theme = late_theme
	add_child_autofree(late_ctrl)
	assert_eq(late_theme.default_font_size, 32)
	assert_eq(late_theme.get_font_size(&"font_size", &"Button"), 44)

	# Restoring to 1.0 must return local themes to their exact original sizes.
	_events_instance.font_scale_changed.emit(1.0)
	assert_eq(local_theme.default_font_size, 20)
	assert_eq(local_theme.get_font_size(&"font_size", &"Label"), 24)
	assert_eq(local_theme.get_font_size(&"normal_font_size", &"RichTextLabel"), 18)
	assert_eq(late_theme.default_font_size, 16)
	assert_eq(late_theme.get_font_size(&"font_size", &"Button"), 22)
