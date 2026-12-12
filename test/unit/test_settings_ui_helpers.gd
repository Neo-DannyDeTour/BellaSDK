## Unit tests for [SettingsSliderBinder] and [SettingsControlHelpers].
class_name TestSettingsUiHelpers
extends GutTest

const TEST_SECTION: String = "TestSettingsUiHelpers"

var _saved_aim_assist_mode: int = 1
var _saved_aim_assist: bool = true


## Captures mutable GlobalSettings keys before each test.
func before_each() -> void:
	_saved_aim_assist_mode = GlobalSettings.get_setting_int("Gameplay", "aim_assist_mode", 1)
	_saved_aim_assist = GlobalSettings.get_setting_bool("Gameplay", "aim_assist", true)


## Restores mutable GlobalSettings keys after each test.
func after_each() -> void:
	GlobalSettings.save_setting("Gameplay", "aim_assist_mode", _saved_aim_assist_mode)
	GlobalSettings.save_setting("Gameplay", "aim_assist", _saved_aim_assist)


## Verifies integer, one-decimal (step 0.1), and two-decimal formatting rules.
func test_format_value_rules() -> void:
	assert_eq(SettingsSliderBinder.format_value(75.9, true, 1.0), "75")
	assert_eq(SettingsSliderBinder.format_value(0.8, false, 0.1), "0.8")
	assert_eq(SettingsSliderBinder.format_value(1.25, false, 0.05), "1.25")
	assert_eq(SettingsSliderBinder.format_value(1.5, false, 0.0), "1.50")


## Verifies THROTTLED_GLOBAL commit mode, pre_focus_text fallback, clamping, and load_slider.
func test_throttled_global_commit_clamping_and_fallback() -> void:
	var slider: HSlider = HSlider.new()
	slider.step = 0.05
	var line: LineEdit = LineEdit.new()
	add_child_autofree(slider)
	add_child_autofree(line)

	var key: String = "throttled_test_val"
	GlobalSettings.save_setting(TEST_SECTION, key, 1.0)

	var received: Array[float] = []
	SettingsSliderBinder.bind_slider(
		slider,
		line,
		key,
		0.5,
		2.0,
		SettingsSliderBinder.CommitMode.THROTTLED_GLOBAL,
		TEST_SECTION,
		false,
		0.0,
		func(val: float) -> void: received.append(val)
	)
	SettingsSliderBinder.load_slider(slider, line, key, 1.0, TEST_SECTION)
	assert_almost_eq(slider.value, 1.0, 0.001)
	assert_eq(line.text, "1.00")
	assert_eq(received.size(), 0)

	# Simulate focus entered, invalid text, and focus exited -> restores pre_focus_text.
	line.focus_entered.emit()
	assert_eq(line.text, "")
	assert_eq(str(line.get_meta("pre_focus_text", "")), "1.00")
	line.text = "not_a_number"
	line.focus_exited.emit()
	assert_eq(line.text, "1.00")
	assert_eq(received.size(), 0)

	# Simulate out-of-range text submission -> clamps to max_val (2.0), formats, saves, invokes cb.
	line.focus_entered.emit()
	line.text = "99.5"
	line.text_submitted.emit("99.5")
	assert_eq(line.text, "2.00")
	assert_almost_eq(slider.value, 2.0, 0.001)
	assert_almost_eq(GlobalSettings.get_setting_float(TEST_SECTION, key, -1.0), 2.0, 0.001)
	assert_eq(received.size(), 1)
	assert_almost_eq(received[0], 2.0, 0.001)

	# Value change while mouse is not pressed commits and updates LineEdit.
	slider.value = 0.75
	assert_eq(line.text, "0.75")
	assert_almost_eq(GlobalSettings.get_setting_float(TEST_SECTION, key, -1.0), 0.75, 0.001)
	assert_eq(received.size(), 2)


## Verifies LIVE_DRAG_SAVE_GLOBAL invokes live callbacks and persists on drag_ended and text edit.
func test_live_drag_save_global_mode() -> void:
	var slider: HSlider = HSlider.new()
	var line: LineEdit = LineEdit.new()
	add_child_autofree(slider)
	add_child_autofree(line)

	var key: String = "live_drag_test_val"
	GlobalSettings.save_setting(TEST_SECTION, key, 24.0)

	var received: Array[float] = []
	SettingsSliderBinder.bind_slider(
		slider,
		line,
		key,
		12.0,
		48.0,
		SettingsSliderBinder.CommitMode.LIVE_DRAG_SAVE_GLOBAL,
		TEST_SECTION,
		true,
		0.0,
		func(val: float) -> void: received.append(val)
	)
	SettingsSliderBinder.load_slider(slider, line, key, 24.0, TEST_SECTION, true)
	assert_eq(line.text, "24")

	# Live value_changed calls callback immediately without saving yet.
	slider.value = 30.0
	assert_eq(line.text, "30")
	assert_eq(received.size(), 1)
	assert_almost_eq(received[0], 30.0, 0.001)
	assert_almost_eq(GlobalSettings.get_setting_float(TEST_SECTION, key, -1.0), 24.0, 0.001)

	# drag_ended(true) persists slider.value to GlobalSettings.
	slider.drag_ended.emit(true)
	assert_almost_eq(GlobalSettings.get_setting_float(TEST_SECTION, key, -1.0), 30.0, 0.001)

	# Invalid text submission restores pre_focus_text.
	line.focus_entered.emit()
	line.text = "abc"
	line.text_submitted.emit("abc")
	assert_eq(line.text, "30")

	# Valid clamped text submission saves and updates slider.
	line.focus_entered.emit()
	line.text = "5"
	line.text_submitted.emit("5")
	assert_eq(line.text, "12")
	assert_almost_eq(slider.value, 12.0, 0.001)
	assert_almost_eq(GlobalSettings.get_setting_float(TEST_SECTION, key, -1.0), 12.0, 0.001)
	assert_eq(received.size(), 2)
	assert_almost_eq(received[1], 12.0, 0.001)


## Verifies IMMEDIATE_CALLBACK snaps manual text input with snappedf and preserves step formatting.
func test_immediate_callback_snapping_and_formatting() -> void:
	var slider: HSlider = HSlider.new()
	var line: LineEdit = LineEdit.new()
	add_child_autofree(slider)
	add_child_autofree(line)

	var received: Array[float] = []
	SettingsSliderBinder.bind_slider(
		slider,
		line,
		"res_scale_test",
		0.5,
		1.0,
		SettingsSliderBinder.CommitMode.IMMEDIATE_CALLBACK,
		TEST_SECTION,
		false,
		0.1,
		func(val: float) -> void: received.append(val)
	)
	slider.set_value_no_signal(0.8)
	line.text = "0.8"

	# Invalid input restores pre_focus_text without invoking callback.
	line.focus_entered.emit()
	line.text = ""
	line.focus_exited.emit()
	assert_eq(line.text, "0.8")
	assert_eq(received.size(), 0)

	# Manual entry 0.74 snaps to 0.7 with 1-decimal formatting for step 0.1.
	line.focus_entered.emit()
	line.text = "0.74"
	line.text_submitted.emit("0.74")
	assert_eq(line.text, "0.7")
	assert_almost_eq(slider.value, 0.7, 0.001)
	assert_eq(received.size(), 1)
	assert_almost_eq(received[0], 0.7, 0.001)

	# Out-of-bounds value clamps to 1.0 and snaps cleanly.
	line.focus_entered.emit()
	line.text = "2.5"
	line.focus_exited.emit()
	assert_eq(line.text, "1.0")
	assert_almost_eq(slider.value, 1.0, 0.001)
	assert_eq(received.size(), 2)
	assert_almost_eq(received[1], 1.0, 0.001)


## Verifies exclusive button group setup, silent syncing, row wiring, and dropdown selection.
func test_button_group_and_dropdown_helpers() -> void:
	var btn_off: Button = Button.new()
	var btn_low: Button = Button.new()
	var btn_high: Button = Button.new()
	add_child_autofree(btn_off)
	add_child_autofree(btn_low)
	add_child_autofree(btn_high)

	var mapping: Dictionary[String, Button] = {
		"Off": btn_off,
		"Low": btn_low,
		"High": btn_high,
	}
	SettingsControlHelpers.setup_button_group(mapping)

	assert_true(btn_off.toggle_mode)
	assert_true(btn_low.toggle_mode)
	assert_true(btn_high.toggle_mode)
	assert_not_null(btn_off.button_group)
	assert_eq(btn_off.button_group, btn_low.button_group)
	assert_eq(btn_low.button_group, btn_high.button_group)
	assert_true(btn_off.has_theme_stylebox_override("pressed"))
	assert_true(btn_off.has_theme_stylebox_override("hover_pressed"))
	assert_true(btn_off.has_theme_color_override("font_pressed_color"))

	# Silent sync with fallback key activates "Off" without emitting toggled.
	var toggled_count: Array[int] = [0]
	btn_off.toggled.connect(func(_p: bool) -> void: toggled_count[0] += 1)
	SettingsControlHelpers.set_group_button_silent(mapping, "InvalidTier", "Off")
	assert_true(btn_off.button_pressed)
	assert_false(btn_low.button_pressed)
	assert_false(btn_high.button_pressed)
	assert_eq(toggled_count[0], 0)

	# sync_button_row reads from GlobalSettings and validates against valid_keys.
	GlobalSettings.save_setting(TEST_SECTION, "tier_key", "High")
	var valid_tiers: Array[String] = ["Off", "Low", "High"]
	SettingsControlHelpers.sync_button_row(
		mapping, "tier_key", "Low", valid_tiers, "Off", TEST_SECTION
	)
	assert_false(btn_off.button_pressed)
	assert_false(btn_low.button_pressed)
	assert_true(btn_high.button_pressed)

	# connect_button_row forwards bound config_key and mode_key.
	var pressed_events: Array[String] = []
	SettingsControlHelpers.connect_button_row(
		mapping,
		"tier_key",
		func(cfg: String, mode: String) -> void: pressed_events.append(cfg + ":" + mode)
	)
	btn_low.pressed.emit()
	assert_eq(pressed_events, ["tier_key:Low"])

	# select_dropdown_text selects the matching OptionButton item.
	var dropdown: OptionButton = OptionButton.new()
	add_child_autofree(dropdown)
	dropdown.add_item("Linear")
	dropdown.add_item("Filmic")
	dropdown.add_item("ACES")
	SettingsControlHelpers.select_dropdown_text(dropdown, "ACES")
	assert_eq(dropdown.selected, 2)


## Verifies aim assist mode syncing and safe camera controller lookup.
func test_aim_assist_and_camera_helpers() -> void:
	var off_btn: Button = Button.new()
	var mid_btn: Button = Button.new()
	var full_btn: Button = Button.new()
	off_btn.toggle_mode = true
	mid_btn.toggle_mode = true
	full_btn.toggle_mode = true
	var slider: HSlider = HSlider.new()
	var line: LineEdit = LineEdit.new()
	add_child_autofree(off_btn)
	add_child_autofree(mid_btn)
	add_child_autofree(full_btn)
	add_child_autofree(slider)
	add_child_autofree(line)

	SettingsControlHelpers.set_aim_assist_mode(0, off_btn, mid_btn, full_btn, slider, line)
	assert_true(off_btn.button_pressed)
	assert_false(mid_btn.button_pressed)
	assert_false(full_btn.button_pressed)
	assert_false(slider.editable)
	assert_false(line.editable)
	assert_eq(GlobalSettings.get_setting_int("Gameplay", "aim_assist_mode", -1), 0)
	assert_false(GlobalSettings.get_setting_bool("Gameplay", "aim_assist", true))

	SettingsControlHelpers.set_aim_assist_mode(2, off_btn, mid_btn, full_btn, slider, line)
	assert_false(off_btn.button_pressed)
	assert_false(mid_btn.button_pressed)
	assert_true(full_btn.button_pressed)
	assert_true(slider.editable)
	assert_true(line.editable)
	assert_eq(GlobalSettings.get_setting_int("Gameplay", "aim_assist_mode", -1), 2)
	assert_true(GlobalSettings.get_setting_bool("Gameplay", "aim_assist", false))

	assert_null(SettingsControlHelpers.get_camera_controller(get_tree()))
