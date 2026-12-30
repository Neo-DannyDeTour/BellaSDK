## Unit tests for [SettingsSliderBinder] and [SettingsControlHelpers].
class_name TestSettingsUiHelpers
extends GutTest

const TEST_SECTION: String = "TestSettingsUiHelpers"
const CONTROLS_PANEL_SCENE: PackedScene = preload("res://ui/controls_panel.tscn")
const ACCESSIBILITY_PANEL_SCENE: PackedScene = preload("res://ui/accessibility_panel.tscn")
const AUDIO_PANEL_SCENE: PackedScene = preload("res://ui/audio_panel.tscn")
const VIDEO_OPTIONS_PANEL_SCENE: PackedScene = preload("res://ui/video_options_panel.tscn")

var _saved_aim_assist_mode: int = 1
var _saved_aim_assist: bool = true
var _saved_mouse_sensitivity: float = 1.0
var _saved_invert_y: bool = false
var _saved_aim_assist_amount: float = 0.5
var _saved_vibration_strength: float = 1.0
var _saved_font_mode: int = 0


## Captures mutable GlobalSettings keys before each test.
func before_each() -> void:
	_saved_aim_assist_mode = GlobalSettings.get_setting_int("Gameplay", "aim_assist_mode", 1)
	_saved_aim_assist = GlobalSettings.get_setting_bool("Gameplay", "aim_assist", true)
	_saved_mouse_sensitivity = GlobalSettings.get_setting_float(
		"Controls", "mouse_sensitivity", 1.0
	)
	_saved_invert_y = GlobalSettings.get_setting_bool("Controls", "invert_y", false)
	_saved_aim_assist_amount = GlobalSettings.get_setting_float(
		"Gameplay", "aim_assist_amount", 0.5
	)
	_saved_vibration_strength = GlobalSettings.get_setting_float(
		"Gameplay", "vibration_strength", 1.0
	)
	_saved_font_mode = GlobalSettings.get_setting_int(
		SettingsSchema.SECTION_SETTINGS,
		SettingsSchema.KEY_FONT_MODE,
		SettingsSchema.DEFAULT_FONT_MODE
	)


## Restores mutable GlobalSettings keys after each test.
func after_each() -> void:
	GlobalSettings.save_setting("Gameplay", "aim_assist_mode", _saved_aim_assist_mode)
	GlobalSettings.save_setting("Gameplay", "aim_assist", _saved_aim_assist)
	GlobalSettings.save_setting("Controls", "mouse_sensitivity", _saved_mouse_sensitivity)
	GlobalSettings.save_setting("Controls", "invert_y", _saved_invert_y)
	GlobalSettings.save_setting("Gameplay", "aim_assist_amount", _saved_aim_assist_amount)
	GlobalSettings.save_setting("Gameplay", "vibration_strength", _saved_vibration_strength)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_SETTINGS, SettingsSchema.KEY_FONT_MODE, _saved_font_mode
	)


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

	# Focus preserves and selects text; invalid text on focus_exited restores pre_focus_text.
	line.grab_focus()
	assert_eq(line.text, "1.00")
	assert_eq(line.get_selected_text(), "1.00")
	assert_eq(str(line.get_meta("pre_focus_text", "")), "1.00")
	line.text = "not_a_number"
	line.focus_exited.emit()
	assert_eq(line.text, "1.00")
	assert_eq(received.size(), 0)

	# Out-of-range text submission clamps to max_val (2.0), saves, invokes cb, and focuses slider.
	line.grab_focus()
	line.text = "99.5"
	line.text_submitted.emit("99.5")
	assert_eq(line.text, "2.00")
	assert_almost_eq(slider.value, 2.0, 0.001)
	assert_almost_eq(GlobalSettings.get_setting_float(TEST_SECTION, key, -1.0), 2.0, 0.001)
	assert_eq(received.size(), 1)
	assert_almost_eq(received[0], 2.0, 0.001)
	assert_true(slider.has_focus())

	# Value change while mouse is not pressed commits and updates LineEdit.
	slider.value = 0.75
	assert_eq(line.text, "0.75")
	assert_almost_eq(GlobalSettings.get_setting_float(TEST_SECTION, key, -1.0), 0.75, 0.001)
	assert_eq(received.size(), 2)


## Verifies LIVE_DRAG_SAVE_GLOBAL defers mouse drags, persists non-drag edits, and keeps focus.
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

	# Active mouse drag calls live callback without saving until drag_ended(true).
	var save_count: Array[int] = [0]
	var count_saves: Callable = func(sec: String, k: String, _v: Variant) -> void:
		if sec == TEST_SECTION and k == key:
			save_count[0] += 1
	GlobalSettings.setting_changed.connect(count_saves)

	slider.drag_started.emit()
	slider.value = 30.0
	assert_eq(line.text, "30")
	assert_eq(received.size(), 1)
	assert_almost_eq(received[0], 30.0, 0.001)
	assert_almost_eq(GlobalSettings.get_setting_float(TEST_SECTION, key, -1.0), 24.0, 0.001)
	assert_eq(save_count[0], 0)

	# drag_ended(true) persists slider.value once to GlobalSettings.
	slider.drag_ended.emit(true)
	assert_almost_eq(GlobalSettings.get_setting_float(TEST_SECTION, key, -1.0), 30.0, 0.001)
	assert_eq(save_count[0], 1)

	# Non-drag edit (keyboard/gamepad) invokes live callback and persists without drag_ended.
	save_count[0] = 0
	slider.value = 36.0
	assert_eq(line.text, "36")
	assert_eq(received.size(), 2)
	assert_almost_eq(received[1], 36.0, 0.001)
	assert_almost_eq(GlobalSettings.get_setting_float(TEST_SECTION, key, -1.0), 36.0, 0.001)
	assert_eq(save_count[0], 1)

	# Focusing LineEdit keeps and selects text; invalid submission restores pre_focus_text.
	line.grab_focus()
	assert_eq(line.text, "36")
	assert_eq(line.get_selected_text(), "36")
	line.text = "abc"
	line.text_submitted.emit("abc")
	assert_eq(line.text, "36")
	assert_true(slider.has_focus())

	# Valid clamped text submission saves once, updates slider, and returns focus to slider.
	save_count[0] = 0
	line.grab_focus()
	line.text = "5"
	line.text_submitted.emit("5")
	assert_eq(line.text, "12")
	assert_almost_eq(slider.value, 12.0, 0.001)
	assert_almost_eq(GlobalSettings.get_setting_float(TEST_SECTION, key, -1.0), 12.0, 0.001)
	assert_eq(save_count[0], 1)
	assert_eq(received.size(), 3)
	assert_almost_eq(received[2], 12.0, 0.001)
	assert_true(slider.has_focus())

	GlobalSettings.setting_changed.disconnect(count_saves)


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


## Verifies bind_aim_assist_buttons wires off, mid, and full buttons to set_aim_assist_mode.
func test_bind_aim_assist_buttons() -> void:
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

	SettingsControlHelpers.bind_aim_assist_buttons(off_btn, mid_btn, full_btn, slider, line)

	off_btn.pressed.emit()
	assert_eq(GlobalSettings.get_setting_int("Gameplay", "aim_assist_mode", -1), 0)
	assert_true(off_btn.button_pressed)
	assert_false(slider.editable)
	assert_false(line.editable)

	mid_btn.pressed.emit()
	assert_eq(GlobalSettings.get_setting_int("Gameplay", "aim_assist_mode", -1), 1)
	assert_true(mid_btn.button_pressed)
	assert_true(slider.editable)
	assert_true(line.editable)

	full_btn.pressed.emit()
	assert_eq(GlobalSettings.get_setting_int("Gameplay", "aim_assist_mode", -1), 2)
	assert_true(full_btn.button_pressed)
	assert_true(slider.editable)
	assert_true(line.editable)


## Verifies shared input helpers under LIVE_DRAG_SAVE_GLOBAL (ControlsPanel path).
func test_shared_input_controls_live_drag_save_global() -> void:
	var mouse_slider: HSlider = HSlider.new()
	var mouse_input: LineEdit = LineEdit.new()
	var aim_slider: HSlider = HSlider.new()
	var aim_input: LineEdit = LineEdit.new()
	var vib_slider: HSlider = HSlider.new()
	var vib_input: LineEdit = LineEdit.new()
	var invert_y: CheckButton = CheckButton.new()
	var off_btn: Button = Button.new()
	var mid_btn: Button = Button.new()
	var full_btn: Button = Button.new()
	mouse_slider.step = 0.05
	aim_slider.step = 0.05
	vib_slider.step = 0.05
	off_btn.toggle_mode = true
	mid_btn.toggle_mode = true
	full_btn.toggle_mode = true
	for node: Control in [
		mouse_slider,
		mouse_input,
		aim_slider,
		aim_input,
		vib_slider,
		vib_input,
		invert_y,
		off_btn,
		mid_btn,
		full_btn,
	]:
		add_child_autofree(node)

	GlobalSettings.save_setting("Controls", "mouse_sensitivity", 1.25)
	GlobalSettings.save_setting("Controls", "invert_y", false)
	GlobalSettings.save_setting("Gameplay", "aim_assist_mode", 0)
	GlobalSettings.save_setting("Gameplay", "aim_assist_amount", 0.35)
	GlobalSettings.save_setting("Gameplay", "vibration_strength", 0.8)

	var sliders: Array[HSlider] = [mouse_slider, aim_slider, vib_slider]
	var inputs: Array[LineEdit] = [mouse_input, aim_input, vib_input]
	var aim_buttons: Array[Button] = [off_btn, mid_btn, full_btn]

	SettingsControlHelpers.bind_shared_input_controls(
		SettingsSliderBinder.CommitMode.LIVE_DRAG_SAVE_GLOBAL,
		get_tree(),
		sliders,
		inputs,
		invert_y,
		aim_buttons,
		false
	)
	SettingsControlHelpers.load_shared_input_controls(
		get_tree(), sliders, inputs, invert_y, aim_buttons
	)

	assert_almost_eq(mouse_slider.value, 1.25, 0.001)
	assert_eq(mouse_input.text, "1.25")
	assert_almost_eq(aim_slider.value, 0.35, 0.001)
	assert_eq(aim_input.text, "0.35")
	assert_almost_eq(vib_slider.value, 0.8, 0.001)
	assert_eq(vib_input.text, "0.80")
	assert_false(invert_y.button_pressed)
	assert_true(off_btn.button_pressed)
	assert_false(aim_slider.editable)
	assert_false(aim_input.editable)

	# Active mouse drag updates LineEdit live and defers saving until drag_ended(true).
	mouse_slider.drag_started.emit()
	mouse_slider.value = 2.5
	assert_eq(mouse_input.text, "2.50")
	assert_almost_eq(
		GlobalSettings.get_setting_float("Controls", "mouse_sensitivity", -1.0), 1.25, 0.001
	)
	mouse_slider.drag_ended.emit(true)
	assert_almost_eq(
		GlobalSettings.get_setting_float("Controls", "mouse_sensitivity", -1.0), 2.5, 0.001
	)

	# Non-drag (keyboard/gamepad) adjustment persists without drag_ended.
	mouse_slider.value = 3.0
	assert_eq(mouse_input.text, "3.00")
	assert_almost_eq(
		GlobalSettings.get_setting_float("Controls", "mouse_sensitivity", -1.0), 3.0, 0.001
	)

	# Vibration slider defers mouse drags and persists non-drag edits.
	vib_slider.drag_started.emit()
	vib_slider.value = 1.5
	assert_almost_eq(
		GlobalSettings.get_setting_float("Gameplay", "vibration_strength", -1.0), 0.8, 0.001
	)
	vib_slider.drag_ended.emit(true)
	assert_almost_eq(
		GlobalSettings.get_setting_float("Gameplay", "vibration_strength", -1.0), 1.5, 0.001
	)
	vib_slider.value = 1.75
	assert_almost_eq(
		GlobalSettings.get_setting_float("Gameplay", "vibration_strength", -1.0), 1.75, 0.001
	)

	# Aim assist button enables slider/input and persists mode; non-drag aim edit persists.
	full_btn.pressed.emit()
	assert_true(aim_slider.editable)
	assert_true(aim_input.editable)
	assert_eq(GlobalSettings.get_setting_int("Gameplay", "aim_assist_mode", -1), 2)
	aim_slider.value = 0.7
	assert_almost_eq(
		GlobalSettings.get_setting_float("Gameplay", "aim_assist_amount", -1.0), 0.7, 0.001
	)

	# Invert Y toggle persists immediately.
	invert_y.toggled.emit(true)
	assert_true(GlobalSettings.get_setting_bool("Controls", "invert_y", false))


## Verifies shared input helpers under THROTTLED_GLOBAL (AccessibilityControlsSection path).
func test_shared_input_controls_throttled_global() -> void:
	var mouse_slider: HSlider = HSlider.new()
	var mouse_input: LineEdit = LineEdit.new()
	var aim_slider: HSlider = HSlider.new()
	var aim_input: LineEdit = LineEdit.new()
	var vib_slider: HSlider = HSlider.new()
	var vib_input: LineEdit = LineEdit.new()
	var invert_y: CheckButton = CheckButton.new()
	var off_btn: Button = Button.new()
	var mid_btn: Button = Button.new()
	var full_btn: Button = Button.new()
	mouse_slider.step = 0.05
	aim_slider.step = 0.05
	vib_slider.step = 0.05
	off_btn.toggle_mode = true
	mid_btn.toggle_mode = true
	full_btn.toggle_mode = true
	for node: Control in [
		mouse_slider,
		mouse_input,
		aim_slider,
		aim_input,
		vib_slider,
		vib_input,
		invert_y,
		off_btn,
		mid_btn,
		full_btn,
	]:
		add_child_autofree(node)

	GlobalSettings.save_setting("Controls", "mouse_sensitivity", 1.0)
	GlobalSettings.save_setting("Controls", "invert_y", true)
	GlobalSettings.save_setting("Gameplay", "aim_assist_mode", 1)
	GlobalSettings.save_setting("Gameplay", "aim_assist_amount", 0.5)
	GlobalSettings.save_setting("Gameplay", "vibration_strength", 1.0)

	var sliders: Array[HSlider] = [mouse_slider, aim_slider, vib_slider]
	var inputs: Array[LineEdit] = [mouse_input, aim_input, vib_input]
	var aim_buttons: Array[Button] = [off_btn, mid_btn, full_btn]

	SettingsControlHelpers.bind_shared_input_controls(
		SettingsSliderBinder.CommitMode.THROTTLED_GLOBAL,
		get_tree(),
		sliders,
		inputs,
		invert_y,
		aim_buttons,
		true
	)
	SettingsControlHelpers.load_shared_input_controls(
		get_tree(), sliders, inputs, invert_y, aim_buttons
	)

	assert_true(invert_y.button_pressed)
	assert_true(mid_btn.button_pressed)
	assert_true(aim_slider.editable)
	assert_true(aim_input.editable)

	# THROTTLED_GLOBAL commits immediately on value_changed when mouse button is not held.
	mouse_slider.value = 3.0
	assert_eq(mouse_input.text, "3.00")
	assert_almost_eq(
		GlobalSettings.get_setting_float("Controls", "mouse_sensitivity", -1.0), 3.0, 0.001
	)

	aim_slider.value = 0.75
	assert_eq(aim_input.text, "0.75")
	assert_almost_eq(
		GlobalSettings.get_setting_float("Gameplay", "aim_assist_amount", -1.0), 0.75, 0.001
	)

	vib_slider.value = 1.25
	assert_eq(vib_input.text, "1.25")
	assert_almost_eq(
		GlobalSettings.get_setting_float("Gameplay", "vibration_strength", -1.0), 1.25, 0.001
	)

	# Unchanged invert Y toggle is ignored cleanly; changed toggle persists.
	invert_y.toggled.emit(true)
	assert_true(GlobalSettings.get_setting_bool("Controls", "invert_y", false))
	invert_y.toggled.emit(false)
	assert_false(GlobalSettings.get_setting_bool("Controls", "invert_y", true))

	# Aim assist off button disables slider/input and persists mode 0.
	off_btn.pressed.emit()
	assert_false(aim_slider.editable)
	assert_false(aim_input.editable)
	assert_eq(GlobalSettings.get_setting_int("Gameplay", "aim_assist_mode", -1), 0)


## Verifies shared input helpers safely skip omitted or hidden vibration widgets.
func test_shared_input_controls_null_and_hidden_vibration_safe() -> void:
	var mouse_slider: HSlider = HSlider.new()
	var mouse_input: LineEdit = LineEdit.new()
	var aim_slider: HSlider = HSlider.new()
	var aim_input: LineEdit = LineEdit.new()
	var hidden_vib_slider: HSlider = HSlider.new()
	var hidden_vib_input: LineEdit = LineEdit.new()
	hidden_vib_slider.visible = false
	hidden_vib_input.visible = false
	var invert_y: CheckButton = CheckButton.new()
	var off_btn: Button = Button.new()
	var mid_btn: Button = Button.new()
	var full_btn: Button = Button.new()
	for node: Control in [
		mouse_slider,
		mouse_input,
		aim_slider,
		aim_input,
		hidden_vib_slider,
		hidden_vib_input,
		invert_y,
		off_btn,
		mid_btn,
		full_btn,
	]:
		add_child_autofree(node)

	GlobalSettings.save_setting("Gameplay", "vibration_strength", 0.9)

	# 1. Omitted vibration widgets (2-element arrays).
	var short_sliders: Array[HSlider] = [mouse_slider, aim_slider]
	var short_inputs: Array[LineEdit] = [mouse_input, aim_input]
	var aim_buttons: Array[Button] = [off_btn, mid_btn, full_btn]
	SettingsControlHelpers.bind_shared_input_controls(
		SettingsSliderBinder.CommitMode.THROTTLED_GLOBAL,
		get_tree(),
		short_sliders,
		short_inputs,
		invert_y,
		aim_buttons,
		true
	)
	SettingsControlHelpers.load_shared_input_controls(
		get_tree(), short_sliders, short_inputs, invert_y, aim_buttons
	)

	# 2. Hidden vibration widgets do not bind or overwrite GlobalSettings.
	var hidden_sliders: Array[HSlider] = [mouse_slider, aim_slider, hidden_vib_slider]
	var hidden_inputs: Array[LineEdit] = [mouse_input, aim_input, hidden_vib_input]
	SettingsControlHelpers.bind_shared_input_controls(
		SettingsSliderBinder.CommitMode.THROTTLED_GLOBAL,
		get_tree(),
		hidden_sliders,
		hidden_inputs,
		invert_y,
		aim_buttons,
		true
	)
	SettingsControlHelpers.load_shared_input_controls(
		get_tree(), hidden_sliders, hidden_inputs, invert_y, aim_buttons
	)
	hidden_vib_slider.value = 1.75
	assert_almost_eq(
		GlobalSettings.get_setting_float("Gameplay", "vibration_strength", -1.0), 0.9, 0.001
	)


## Verifies SettingsSchema registers canonical Settings/font_mode constants and metadata.
func test_settings_schema_registers_font_mode() -> void:
	assert_eq(SettingsSchema.KEY_FONT_MODE, "font_mode")
	assert_eq(SettingsSchema.DEFAULT_FONT_MODE, 0)
	var def: SettingsSchema.SettingDef = SettingsSchema.get_definition(
		SettingsSchema.SECTION_SETTINGS, SettingsSchema.KEY_FONT_MODE
	)
	assert_not_null(def)
	assert_eq(def.section, SettingsSchema.SECTION_SETTINGS)
	assert_eq(def.key, SettingsSchema.KEY_FONT_MODE)
	assert_eq(def.default_value, 0)
	assert_eq(def.value_type, TYPE_INT)


## Builds a container with the 5 shared input widgets and returns them in a dictionary.
func _build_shared_input_rig(root: Node) -> Dictionary:
	var mouse_slider: HSlider = HSlider.new()
	var mouse_input: LineEdit = LineEdit.new()
	var aim_slider: HSlider = HSlider.new()
	var aim_input: LineEdit = LineEdit.new()
	var vib_slider: HSlider = HSlider.new()
	var vib_input: LineEdit = LineEdit.new()
	var invert_y: CheckButton = CheckButton.new()
	var off_btn: Button = Button.new()
	var mid_btn: Button = Button.new()
	var full_btn: Button = Button.new()
	mouse_slider.step = 0.05
	aim_slider.step = 0.05
	vib_slider.step = 0.05
	off_btn.toggle_mode = true
	mid_btn.toggle_mode = true
	full_btn.toggle_mode = true
	for ctrl: Control in [
		mouse_slider,
		mouse_input,
		aim_slider,
		aim_input,
		vib_slider,
		vib_input,
		invert_y,
		off_btn,
		mid_btn,
		full_btn,
	]:
		root.add_child(ctrl)
	return {
		"sliders": [mouse_slider, aim_slider, vib_slider] as Array[HSlider],
		"inputs": [mouse_input, aim_input, vib_input] as Array[LineEdit],
		"invert_y": invert_y,
		"aim_buttons": [off_btn, mid_btn, full_btn] as Array[Button],
	}


## Verifies bidirectional live sync across both commit modes and external saves without loops.
func test_shared_input_controls_cross_tab_sync_and_no_loops() -> void:
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_CONTROLS, SettingsSchema.KEY_MOUSE_SENSITIVITY, 1.0
	)
	GlobalSettings.save_setting(SettingsSchema.SECTION_CONTROLS, SettingsSchema.KEY_INVERT_Y, false)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_GAMEPLAY, SettingsSchema.KEY_AIM_ASSIST_MODE, 1
	)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_GAMEPLAY, SettingsSchema.KEY_AIM_ASSIST_AMOUNT, 0.5
	)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_GAMEPLAY, SettingsSchema.KEY_VIBRATION_STRENGTH, 1.0
	)

	var root_a: Control = Control.new()
	var root_b: Control = Control.new()
	add_child_autofree(root_a)
	add_child_autofree(root_b)
	var rig_a: Dictionary = _build_shared_input_rig(root_a)
	var rig_b: Dictionary = _build_shared_input_rig(root_b)

	var sliders_a: Array[HSlider] = rig_a["sliders"]
	var inputs_a: Array[LineEdit] = rig_a["inputs"]
	var invert_a: CheckButton = rig_a["invert_y"]
	var buttons_a: Array[Button] = rig_a["aim_buttons"]

	var sliders_b: Array[HSlider] = rig_b["sliders"]
	var inputs_b: Array[LineEdit] = rig_b["inputs"]
	var invert_b: CheckButton = rig_b["invert_y"]
	var buttons_b: Array[Button] = rig_b["aim_buttons"]

	SettingsControlHelpers.bind_shared_input_controls(
		SettingsSliderBinder.CommitMode.LIVE_DRAG_SAVE_GLOBAL,
		get_tree(),
		sliders_a,
		inputs_a,
		invert_a,
		buttons_a,
		false
	)
	SettingsControlHelpers.load_shared_input_controls(
		get_tree(), sliders_a, inputs_a, invert_a, buttons_a
	)

	SettingsControlHelpers.bind_shared_input_controls(
		SettingsSliderBinder.CommitMode.THROTTLED_GLOBAL,
		get_tree(),
		sliders_b,
		inputs_b,
		invert_b,
		buttons_b,
		true
	)
	SettingsControlHelpers.load_shared_input_controls(
		get_tree(), sliders_b, inputs_b, invert_b, buttons_b
	)

	var emission_count: Array[int] = [0]
	var counter_cb: Callable = func(_s: String, _k: String, _v: Variant) -> void:
		emission_count[0] += 1
	GlobalSettings.setting_changed.connect(counter_cb)

	# Tab A (LIVE_DRAG_SAVE_GLOBAL) -> Tab B (THROTTLED_GLOBAL): mouse_sensitivity
	emission_count[0] = 0
	sliders_a[0].value = 2.25
	sliders_a[0].drag_ended.emit(true)
	assert_almost_eq(sliders_b[0].value, 2.25, 0.001)
	assert_eq(inputs_b[0].text, "2.25")
	assert_eq(emission_count[0], 1)

	# Tab B -> Tab A: aim_assist_amount & vibration_strength
	emission_count[0] = 0
	sliders_b[1].value = 0.85
	assert_almost_eq(sliders_a[1].value, 0.85, 0.001)
	assert_eq(inputs_a[1].text, "0.85")
	assert_eq(emission_count[0], 1)

	emission_count[0] = 0
	sliders_b[2].value = 1.6
	assert_almost_eq(sliders_a[2].value, 1.6, 0.001)
	assert_eq(inputs_a[2].text, "1.60")
	assert_eq(emission_count[0], 1)

	# Tab A -> Tab B: invert_y
	emission_count[0] = 0
	invert_a.toggled.emit(true)
	assert_true(invert_b.button_pressed)
	assert_eq(emission_count[0], 1)

	# Tab B -> Tab A: invert_y
	emission_count[0] = 0
	invert_b.toggled.emit(false)
	assert_false(invert_a.button_pressed)
	assert_eq(emission_count[0], 1)

	# Tab A -> Tab B: aim_assist_mode = 0 disables slider & input on both tabs.
	buttons_a[0].pressed.emit()
	assert_true(buttons_a[0].button_pressed)
	assert_true(buttons_b[0].button_pressed)
	assert_false(buttons_b[1].button_pressed)
	assert_false(buttons_b[2].button_pressed)
	assert_false(sliders_a[1].editable)
	assert_false(inputs_a[1].editable)
	assert_false(sliders_b[1].editable)
	assert_false(inputs_b[1].editable)

	# Tab B -> Tab A: aim_assist_mode = 2 re-enables slider & input on both tabs.
	buttons_b[2].pressed.emit()
	assert_true(buttons_a[2].button_pressed)
	assert_false(buttons_a[0].button_pressed)
	assert_true(sliders_a[1].editable)
	assert_true(inputs_a[1].editable)
	assert_true(sliders_b[1].editable)
	assert_true(inputs_b[1].editable)

	# External console update syncs both tabs immediately with no duplicate saves.
	emission_count[0] = 0
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_CONTROLS, SettingsSchema.KEY_MOUSE_SENSITIVITY, 3.5
	)
	assert_almost_eq(sliders_a[0].value, 3.5, 0.001)
	assert_eq(inputs_a[0].text, "3.50")
	assert_almost_eq(sliders_b[0].value, 3.5, 0.001)
	assert_eq(inputs_b[0].text, "3.50")
	assert_eq(emission_count[0], 1)

	GlobalSettings.setting_changed.disconnect(counter_cb)


## Verifies focused LineEdit text is not overwritten by external setting_changed notifications.
func test_slider_binder_guards_focused_line_edit() -> void:
	var slider: HSlider = HSlider.new()
	var line: LineEdit = LineEdit.new()
	add_child_autofree(slider)
	add_child_autofree(line)

	var key: String = "focused_guard_test_val"
	GlobalSettings.save_setting(TEST_SECTION, key, 1.0)
	SettingsSliderBinder.bind_slider(
		slider, line, key, 0.0, 5.0, SettingsSliderBinder.CommitMode.THROTTLED_GLOBAL, TEST_SECTION
	)
	SettingsSliderBinder.load_slider(slider, line, key, 1.0, TEST_SECTION)

	line.grab_focus()
	line.text = "2.7"
	assert_true(line.has_focus())

	GlobalSettings.save_setting(TEST_SECTION, key, 4.0)
	assert_almost_eq(slider.value, 4.0, 0.001)
	assert_eq(line.text, "2.7")
	line.release_focus()


## Verifies font_mode loads in SubsAudio and syncs bidirectionally with DisplayUI without loops.
func test_font_mode_loads_and_syncs_across_display_and_subs_sections() -> void:
	GlobalSettings.save_setting(SettingsSchema.SECTION_SETTINGS, SettingsSchema.KEY_FONT_MODE, 2)

	var display_sec: AccessibilityDisplayUISection = AccessibilityDisplayUISection.new()
	var font_opt_1: OptionButton = OptionButton.new()
	font_opt_1.name = "FontOption"
	display_sec.add_child(font_opt_1)
	font_opt_1.owner = display_sec
	font_opt_1.unique_name_in_owner = true

	var subs_sec: AccessibilitySubsAudioSection = AccessibilitySubsAudioSection.new()
	var font_opt_2: OptionButton = OptionButton.new()
	font_opt_2.name = "FontOption2"
	subs_sec.add_child(font_opt_2)
	font_opt_2.owner = subs_sec
	font_opt_2.unique_name_in_owner = true

	add_child_autofree(display_sec)
	add_child_autofree(subs_sec)
	display_sec.load_settings()

	assert_eq(display_sec.font_option.selected, 2)
	assert_eq(subs_sec.font_option_2.selected, 2)

	var emission_count: Array[int] = [0]
	var counter_cb: Callable = func(_s: String, _k: String, _v: Variant) -> void:
		emission_count[0] += 1
	GlobalSettings.setting_changed.connect(counter_cb)

	# DisplayUI -> SubsAudio
	emission_count[0] = 0
	display_sec.font_option.select(3)
	display_sec.font_option.item_selected.emit(3)
	assert_eq(subs_sec.font_option_2.selected, 3)
	assert_eq(emission_count[0], 1)

	# SubsAudio -> DisplayUI
	emission_count[0] = 0
	subs_sec.font_option_2.select(1)
	subs_sec.font_option_2.item_selected.emit(1)
	assert_eq(display_sec.font_option.selected, 1)
	assert_eq(emission_count[0], 1)

	# External save updates both silently
	emission_count[0] = 0
	GlobalSettings.save_setting(SettingsSchema.SECTION_SETTINGS, SettingsSchema.KEY_FONT_MODE, 4)
	assert_eq(display_sec.font_option.selected, 4)
	assert_eq(subs_sec.font_option_2.selected, 4)
	assert_eq(emission_count[0], 1)

	GlobalSettings.setting_changed.disconnect(counter_cb)


## Verifies freeing panels and sections leaves no dangling GlobalSettings.setting_changed listeners.
func test_freeing_panels_leaves_no_dangling_setting_changed_connections() -> void:
	var baseline_count: int = GlobalSettings.setting_changed.get_connections().size()

	# 1. AccessibilityDisplayUISection
	var display_sec: AccessibilityDisplayUISection = AccessibilityDisplayUISection.new()
	var font_opt_1: OptionButton = OptionButton.new()
	font_opt_1.name = "FontOption"
	display_sec.add_child(font_opt_1)
	font_opt_1.owner = display_sec
	font_opt_1.unique_name_in_owner = true
	add_child(display_sec)
	assert_gt(GlobalSettings.setting_changed.get_connections().size(), baseline_count)
	remove_child(display_sec)
	display_sec.free()
	assert_eq(GlobalSettings.setting_changed.get_connections().size(), baseline_count)

	# 2. AccessibilitySubsAudioSection
	var subs_sec: AccessibilitySubsAudioSection = AccessibilitySubsAudioSection.new()
	var font_opt_2: OptionButton = OptionButton.new()
	font_opt_2.name = "FontOption2"
	subs_sec.add_child(font_opt_2)
	font_opt_2.owner = subs_sec
	font_opt_2.unique_name_in_owner = true
	add_child(subs_sec)
	assert_gt(GlobalSettings.setting_changed.get_connections().size(), baseline_count)
	remove_child(subs_sec)
	subs_sec.free()
	assert_eq(GlobalSettings.setting_changed.get_connections().size(), baseline_count)

	# 3. AccessibilityControlsSection
	var controls_sec: AccessibilityControlsSection = AccessibilityControlsSection.new()
	var ctrl_nodes: Dictionary[String, Control] = {
		"MouseSensitivitySlider": HSlider.new(),
		"MouseSensitivityLine": LineEdit.new(),
		"InvertYToggle": CheckButton.new(),
		"AimAssistOffButton": Button.new(),
		"AimAssistMidButton": Button.new(),
		"AimAssistFullButton": Button.new(),
		"AimAssistSlider": HSlider.new(),
		"AimAssistLine": LineEdit.new(),
		"VibrationSlider": HSlider.new(),
		"VibrationLine": LineEdit.new(),
		"InfiniteSwimToggle": CheckButton.new(),
		"InfiniteAmmoToggle": CheckButton.new(),
	}
	for node_name: String in ctrl_nodes.keys():
		var ctrl: Control = ctrl_nodes[node_name]
		ctrl.name = node_name
		controls_sec.add_child(ctrl)
		ctrl.owner = controls_sec
		ctrl.unique_name_in_owner = true
	add_child(controls_sec)
	assert_gt(GlobalSettings.setting_changed.get_connections().size(), baseline_count)
	remove_child(controls_sec)
	controls_sec.free()
	assert_eq(GlobalSettings.setting_changed.get_connections().size(), baseline_count)

	# 4. ControlsPanel (via scene)
	if is_instance_valid(CONTROLS_PANEL_SCENE):
		var panel: Node = CONTROLS_PANEL_SCENE.instantiate()
		add_child(panel)
		assert_gt(GlobalSettings.setting_changed.get_connections().size(), baseline_count)
		remove_child(panel)
		panel.free()
		assert_eq(GlobalSettings.setting_changed.get_connections().size(), baseline_count)


## Verifies reset_shared_input_controls restores defaults and emits aim assist signals.
func test_reset_shared_input_controls() -> void:
	GlobalSettings.save_setting("Controls", "mouse_sensitivity", 3.5)
	GlobalSettings.save_setting("Controls", "invert_y", true)
	GlobalSettings.save_setting("Gameplay", "aim_assist_mode", 0)
	GlobalSettings.save_setting("Gameplay", "aim_assist", false)
	GlobalSettings.save_setting("Gameplay", "aim_assist_amount", 0.15)
	GlobalSettings.save_setting("Gameplay", "vibration_strength", 0.25)

	var received_modes: Array[int] = []
	var received_amounts: Array[float] = []
	var on_mode: Callable = func(m: int) -> void: received_modes.append(m)
	var on_amount: Callable = func(a: float) -> void: received_amounts.append(a)
	Events.aim_assist_mode_changed.connect(on_mode)
	Events.aim_assist_amount_changed.connect(on_amount)

	SettingsControlHelpers.reset_shared_input_controls(get_tree())

	Events.aim_assist_mode_changed.disconnect(on_mode)
	Events.aim_assist_amount_changed.disconnect(on_amount)

	assert_almost_eq(
		GlobalSettings.get_setting_float("Controls", "mouse_sensitivity", -1.0),
		SettingsSchema.DEFAULT_MOUSE_SENSITIVITY,
		0.001
	)
	assert_eq(
		GlobalSettings.get_setting_bool("Controls", "invert_y", true),
		SettingsSchema.DEFAULT_INVERT_Y
	)
	assert_eq(
		GlobalSettings.get_setting_int("Gameplay", "aim_assist_mode", -1),
		SettingsSchema.DEFAULT_AIM_ASSIST_MODE
	)
	assert_true(GlobalSettings.get_setting_bool("Gameplay", "aim_assist", false))
	assert_almost_eq(
		GlobalSettings.get_setting_float("Gameplay", "aim_assist_amount", -1.0),
		SettingsSchema.DEFAULT_AIM_ASSIST_AMOUNT,
		0.001
	)
	assert_almost_eq(
		GlobalSettings.get_setting_float("Gameplay", "vibration_strength", -1.0),
		SettingsSchema.DEFAULT_VIBRATION_STRENGTH,
		0.001
	)
	assert_eq(received_modes, [SettingsSchema.DEFAULT_AIM_ASSIST_MODE])
	assert_eq(received_amounts.size(), 1)
	assert_almost_eq(received_amounts[0], SettingsSchema.DEFAULT_AIM_ASSIST_AMOUNT, 0.001)


## Verifies controller sensitivity and stick deadzone sliders sync across panels and reset cleanly.
func test_controller_sensitivity_and_deadzone_cross_panel_sync_and_reset() -> void:
	var saved_sens: float = GlobalSettings.get_setting_float(
		SettingsSchema.SECTION_CONTROLS,
		SettingsSchema.KEY_GAMEPAD_SENSITIVITY,
		SettingsSchema.DEFAULT_GAMEPAD_SENSITIVITY
	)
	var saved_dz: float = GlobalSettings.get_setting_float(
		SettingsSchema.SECTION_CONTROLS,
		SettingsSchema.KEY_GAMEPAD_DEADZONE,
		SettingsSchema.DEFAULT_GAMEPAD_DEADZONE
	)

	assert_not_null(CONTROLS_PANEL_SCENE)
	assert_not_null(ACCESSIBILITY_PANEL_SCENE)

	var controls_panel: ControlsPanel = CONTROLS_PANEL_SCENE.instantiate() as ControlsPanel
	var acc_panel: Control = ACCESSIBILITY_PANEL_SCENE.instantiate() as Control
	add_child_autofree(controls_panel)
	add_child_autofree(acc_panel)

	var acc_section: AccessibilityControlsSection = (
		acc_panel.find_child("ControlsSection", true, false) as AccessibilityControlsSection
	)
	assert_not_null(acc_section)
	assert_not_null(controls_panel.controller_sens_slider)
	assert_not_null(controls_panel.stick_deadzone_slider)
	assert_not_null(acc_section.controller_sens_slider)
	assert_not_null(acc_section.stick_deadzone_slider)

	# ControlsPanel (LIVE_DRAG_SAVE_GLOBAL) -> AccessibilityControlsSection
	controls_panel.controller_sens_slider.value = 2.15
	controls_panel.controller_sens_slider.drag_ended.emit(true)
	assert_almost_eq(acc_section.controller_sens_slider.value, 2.15, 0.001)
	assert_eq(acc_section.controller_sens_input.text, "2.15")

	# AccessibilityControlsSection (THROTTLED_GLOBAL) -> ControlsPanel
	acc_section.stick_deadzone_slider.value = 0.32
	assert_almost_eq(controls_panel.stick_deadzone_slider.value, 0.32, 0.001)
	assert_eq(controls_panel.stick_deadzone_input.text, "0.32")

	# Reset restores both settings and syncs both panels.
	SettingsControlHelpers.reset_shared_input_controls(get_tree())
	assert_almost_eq(
		GlobalSettings.get_setting_float(
			SettingsSchema.SECTION_CONTROLS, SettingsSchema.KEY_GAMEPAD_SENSITIVITY, -1.0
		),
		SettingsSchema.DEFAULT_GAMEPAD_SENSITIVITY,
		0.001
	)
	assert_almost_eq(
		GlobalSettings.get_setting_float(
			SettingsSchema.SECTION_CONTROLS, SettingsSchema.KEY_GAMEPAD_DEADZONE, -1.0
		),
		SettingsSchema.DEFAULT_GAMEPAD_DEADZONE,
		0.001
	)
	assert_almost_eq(
		controls_panel.controller_sens_slider.value,
		SettingsSchema.DEFAULT_GAMEPAD_SENSITIVITY,
		0.001
	)
	assert_almost_eq(
		acc_section.stick_deadzone_slider.value, SettingsSchema.DEFAULT_GAMEPAD_DEADZONE, 0.001
	)

	GlobalSettings.save_setting(
		SettingsSchema.SECTION_CONTROLS, SettingsSchema.KEY_GAMEPAD_SENSITIVITY, saved_sens
	)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_CONTROLS, SettingsSchema.KEY_GAMEPAD_DEADZONE, saved_dz
	)


## Verifies shared subtitle/caption dropdown, preview, load, and bidirectional sync helpers.
func test_shared_subtitle_caption_helpers_populate_preview_and_sync() -> void:
	var saved_subs: bool = GlobalSettings.get_setting_bool(
		SettingsSchema.SECTION_ACCESSIBILITY,
		SettingsSchema.KEY_SUBTITLES_ENABLED,
		SettingsSchema.DEFAULT_SUBTITLES_ENABLED
	)
	var saved_size: float = GlobalSettings.get_setting_float(
		SettingsSchema.SECTION_ACCESSIBILITY,
		SettingsSchema.KEY_SUBTITLE_SIZE,
		SettingsSchema.DEFAULT_SUBTITLE_SIZE
	)
	var saved_opacity: float = GlobalSettings.get_setting_float(
		SettingsSchema.SECTION_ACCESSIBILITY,
		SettingsSchema.KEY_SUBTITLE_BG_OPACITY,
		SettingsSchema.DEFAULT_SUBTITLE_BG_OPACITY
	)
	var saved_cc: bool = GlobalSettings.get_setting_bool(
		SettingsSchema.SECTION_ACCESSIBILITY,
		SettingsSchema.KEY_CLOSED_CAPTIONS_ENABLED,
		SettingsSchema.DEFAULT_CLOSED_CAPTIONS_ENABLED
	)
	var saved_filter: int = GlobalSettings.get_setting_int(
		SettingsSchema.SECTION_ACCESSIBILITY,
		SettingsSchema.KEY_CLOSED_CAPTION_FILTER,
		SettingsSchema.DEFAULT_CLOSED_CAPTION_FILTER
	)
	var saved_arrows: bool = GlobalSettings.get_setting_bool(
		SettingsSchema.SECTION_ACCESSIBILITY,
		SettingsSchema.KEY_CLOSED_CAPTION_ARROWS,
		SettingsSchema.DEFAULT_CLOSED_CAPTION_ARROWS
	)

	GlobalSettings.save_setting(
		SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_SUBTITLES_ENABLED, true
	)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_SUBTITLE_SIZE, 28.0
	)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_SUBTITLE_BG_OPACITY, 60.0
	)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_CLOSED_CAPTIONS_ENABLED, false
	)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_CLOSED_CAPTION_FILTER, 0
	)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_CLOSED_CAPTION_ARROWS, true
	)

	var subs_a: CheckButton = CheckButton.new()
	var size_slider_a: HSlider = HSlider.new()
	var size_input_a: LineEdit = LineEdit.new()
	var opacity_slider_a: HSlider = HSlider.new()
	var opacity_input_a: LineEdit = LineEdit.new()
	var cc_a: CheckButton = CheckButton.new()
	var filter_a: OptionButton = OptionButton.new()
	var arrows_a: CheckButton = CheckButton.new()

	var subs_b: CheckButton = CheckButton.new()
	var size_slider_b: HSlider = HSlider.new()
	var size_input_b: LineEdit = LineEdit.new()
	var opacity_slider_b: HSlider = HSlider.new()
	var opacity_input_b: LineEdit = LineEdit.new()
	var cc_b: CheckButton = CheckButton.new()
	var filter_b: OptionButton = OptionButton.new()
	var arrows_b: CheckButton = CheckButton.new()

	for ctrl: Control in [
		subs_a,
		size_slider_a,
		size_input_a,
		opacity_slider_a,
		opacity_input_a,
		cc_a,
		filter_a,
		arrows_a,
		subs_b,
		size_slider_b,
		size_input_b,
		opacity_slider_b,
		opacity_input_b,
		cc_b,
		filter_b,
		arrows_b,
	]:
		add_child_autofree(ctrl)

	SettingsControlHelpers.populate_caption_filter_dropdown(filter_a)
	SettingsControlHelpers.populate_caption_filter_dropdown(filter_b)
	assert_eq(filter_a.get_item_count(), 2)
	assert_eq(filter_b.get_item_count(), 2)

	SettingsControlHelpers.bind_shared_subtitle_caption_controls(
		SettingsSliderBinder.CommitMode.LIVE_DRAG_SAVE_GLOBAL,
		2.5,
		false,
		subs_a,
		size_slider_a,
		size_input_a,
		opacity_slider_a,
		opacity_input_a,
		cc_a,
		filter_a,
		arrows_a
	)
	SettingsControlHelpers.bind_shared_subtitle_caption_controls(
		SettingsSliderBinder.CommitMode.THROTTLED_GLOBAL,
		3.0,
		true,
		subs_b,
		size_slider_b,
		size_input_b,
		opacity_slider_b,
		opacity_input_b,
		cc_b,
		filter_b,
		arrows_b
	)
	SettingsControlHelpers.load_shared_subtitle_caption_controls(
		subs_a,
		size_slider_a,
		size_input_a,
		opacity_slider_a,
		opacity_input_a,
		cc_a,
		filter_a,
		arrows_a
	)
	SettingsControlHelpers.load_shared_subtitle_caption_controls(
		subs_b,
		size_slider_b,
		size_input_b,
		opacity_slider_b,
		opacity_input_b,
		cc_b,
		filter_b,
		arrows_b
	)

	assert_true(subs_a.button_pressed)
	assert_true(subs_b.button_pressed)
	assert_almost_eq(size_slider_a.value, 28.0, 0.001)
	assert_almost_eq(opacity_slider_b.value, 60.0, 0.001)
	assert_false(cc_a.button_pressed)
	assert_eq(filter_a.selected, 0)
	assert_true(arrows_b.button_pressed)

	# Verify preview durations and suppression when disabled.
	var sub_preview_durations: Array[float] = []
	var on_sub_preview: Callable = func(_s: String, _t: String, dur: float) -> void:
		sub_preview_durations.append(dur)
	Events.subtitle_preview_requested.connect(on_sub_preview)

	SettingsControlHelpers.request_preview_subtitle(subs_a, 2.5)
	SettingsControlHelpers.request_preview_subtitle(subs_b, 3.0)
	assert_eq(sub_preview_durations, [2.5, 3.0])

	subs_a.button_pressed = false
	assert_false(subs_b.button_pressed)
	sub_preview_durations.clear()
	SettingsControlHelpers.request_preview_subtitle(subs_a, 2.5)
	assert_eq(sub_preview_durations.size(), 0)
	Events.subtitle_preview_requested.disconnect(on_sub_preview)

	# Bidirectional sync for closed-caption controls.
	cc_b.button_pressed = true
	assert_true(cc_a.button_pressed)
	filter_a.select(1)
	filter_a.item_selected.emit(1)
	assert_eq(filter_b.selected, 1)
	arrows_a.button_pressed = false
	assert_false(arrows_b.button_pressed)

	# Restore original GlobalSettings values.
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_SUBTITLES_ENABLED, saved_subs
	)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_SUBTITLE_SIZE, saved_size
	)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_SUBTITLE_BG_OPACITY, saved_opacity
	)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_CLOSED_CAPTIONS_ENABLED, saved_cc
	)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_CLOSED_CAPTION_FILTER, saved_filter
	)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_ACCESSIBILITY, SettingsSchema.KEY_CLOSED_CAPTION_ARROWS, saved_arrows
	)


## Verifies freeing AudioPanel and AccessibilitySubsAudioSection leaves zero dangling listeners.
func test_freeing_subtitle_caption_panels_leaves_no_dangling_connections() -> void:
	var base_settings: int = GlobalSettings.setting_changed.get_connections().size()
	var base_subs: int = Events.subtitles_toggled.get_connections().size()
	var base_size: int = Events.subtitle_size_changed.get_connections().size()
	var base_opacity: int = Events.subtitle_bg_opacity_changed.get_connections().size()
	var base_cc: int = Events.closed_captions_toggled.get_connections().size()
	var base_filter: int = Events.closed_caption_filter_changed.get_connections().size()
	var base_arrows: int = Events.closed_caption_arrows_toggled.get_connections().size()

	# 1. AudioPanel (full scene)
	var audio_scene: PackedScene = AUDIO_PANEL_SCENE
	assert_not_null(audio_scene)
	var audio_panel: AudioPanel = audio_scene.instantiate() as AudioPanel
	add_child(audio_panel)
	assert_gt(GlobalSettings.setting_changed.get_connections().size(), base_settings)
	assert_gt(Events.subtitles_toggled.get_connections().size(), base_subs)
	assert_gt(Events.subtitle_size_changed.get_connections().size(), base_size)
	assert_gt(Events.subtitle_bg_opacity_changed.get_connections().size(), base_opacity)
	assert_gt(Events.closed_captions_toggled.get_connections().size(), base_cc)
	assert_gt(Events.closed_caption_filter_changed.get_connections().size(), base_filter)
	assert_gt(Events.closed_caption_arrows_toggled.get_connections().size(), base_arrows)
	remove_child(audio_panel)
	audio_panel.free()
	assert_eq(GlobalSettings.setting_changed.get_connections().size(), base_settings)
	assert_eq(Events.subtitles_toggled.get_connections().size(), base_subs)
	assert_eq(Events.subtitle_size_changed.get_connections().size(), base_size)
	assert_eq(Events.subtitle_bg_opacity_changed.get_connections().size(), base_opacity)
	assert_eq(Events.closed_captions_toggled.get_connections().size(), base_cc)
	assert_eq(Events.closed_caption_filter_changed.get_connections().size(), base_filter)
	assert_eq(Events.closed_caption_arrows_toggled.get_connections().size(), base_arrows)

	# 2. AccessibilitySubsAudioSection (with all mirrored subtitle/caption controls)
	var subs_sec: AccessibilitySubsAudioSection = AccessibilitySubsAudioSection.new()
	var subs_nodes: Dictionary[String, Control] = {
		"EnableSubsToggle": CheckButton.new(),
		"SubSizeSlider": HSlider.new(),
		"SubSizeLine": LineEdit.new(),
		"SubBgOpacitySlider": HSlider.new(),
		"SubBgOpacityLine": LineEdit.new(),
		"ClosedCaptionsToggle": CheckButton.new(),
		"CaptionFilterOption": OptionButton.new(),
		"CaptionArrowsToggle": CheckButton.new(),
	}
	for node_name: String in subs_nodes.keys():
		var ctrl: Control = subs_nodes[node_name]
		ctrl.name = node_name
		subs_sec.add_child(ctrl)
		ctrl.owner = subs_sec
		ctrl.unique_name_in_owner = true
	add_child(subs_sec)
	assert_gt(GlobalSettings.setting_changed.get_connections().size(), base_settings)
	assert_gt(Events.subtitles_toggled.get_connections().size(), base_subs)
	assert_gt(Events.subtitle_size_changed.get_connections().size(), base_size)
	assert_gt(Events.subtitle_bg_opacity_changed.get_connections().size(), base_opacity)
	assert_gt(Events.closed_captions_toggled.get_connections().size(), base_cc)
	assert_gt(Events.closed_caption_filter_changed.get_connections().size(), base_filter)
	assert_gt(Events.closed_caption_arrows_toggled.get_connections().size(), base_arrows)
	remove_child(subs_sec)
	subs_sec.free()
	assert_eq(GlobalSettings.setting_changed.get_connections().size(), base_settings)
	assert_eq(Events.subtitles_toggled.get_connections().size(), base_subs)
	assert_eq(Events.subtitle_size_changed.get_connections().size(), base_size)
	assert_eq(Events.subtitle_bg_opacity_changed.get_connections().size(), base_opacity)
	assert_eq(Events.closed_captions_toggled.get_connections().size(), base_cc)
	assert_eq(Events.closed_caption_filter_changed.get_connections().size(), base_filter)
	assert_eq(Events.closed_caption_arrows_toggled.get_connections().size(), base_arrows)


## Verifies select-all on focus and post-submit focus transfer/retention across all commit modes.
func test_slider_binder_focus_retention_all_commit_modes() -> void:
	var modes: Array[SettingsSliderBinder.CommitMode] = [
		SettingsSliderBinder.CommitMode.THROTTLED_GLOBAL,
		SettingsSliderBinder.CommitMode.LIVE_DRAG_SAVE_GLOBAL,
		SettingsSliderBinder.CommitMode.IMMEDIATE_CALLBACK,
	]
	for idx: int in range(modes.size()):
		var mode: SettingsSliderBinder.CommitMode = modes[idx]
		var slider: HSlider = HSlider.new()
		var line: LineEdit = LineEdit.new()
		add_child_autofree(slider)
		add_child_autofree(line)

		var key: String = "focus_retention_mode_" + str(idx)
		GlobalSettings.save_setting(TEST_SECTION, key, 1.0)
		SettingsSliderBinder.bind_slider(slider, line, key, 0.0, 10.0, mode, TEST_SECTION)
		slider.set_value_no_signal(1.0)
		line.text = "1.00"

		# Focusing selects existing text instead of clearing it.
		line.grab_focus()
		assert_true(line.has_focus())
		assert_eq(line.text, "1.00")
		assert_eq(line.get_selected_text(), "1.00")

		# Submitting with a focusable slider transfers focus to the slider.
		line.text = "4.5"
		line.text_submitted.emit("4.5")
		assert_true(slider.has_focus())
		assert_false(line.has_focus())

		# Submitting when slider is not focusable keeps focus on the LineEdit.
		slider.focus_mode = Control.FOCUS_NONE
		line.grab_focus()
		assert_true(line.has_focus())
		line.text = "6.25"
		line.text_submitted.emit("6.25")
		assert_true(line.has_focus())
		assert_false(slider.has_focus())


## Verifies AudioPanel bus and subtitle sliders persist non-drag edits and defer drags.
func test_audio_panel_unified_bus_sliders_and_focus() -> void:
	var saved_audio: Dictionary[String, float] = {}
	for bus_name: String in SettingsSchema.AUDIO_BUSES:
		saved_audio[bus_name] = GlobalSettings.get_setting_float(
			SettingsSchema.SECTION_AUDIO, bus_name, AudioPanel.DEFAULT_VOLUME
		)
		GlobalSettings.save_setting(SettingsSchema.SECTION_AUDIO, bus_name, 80.0)
	var saved_sub_size: float = GlobalSettings.get_setting_float(
		SettingsSchema.SECTION_ACCESSIBILITY, "subtitle_size", 24.0
	)
	var saved_sub_opacity: float = GlobalSettings.get_setting_float(
		SettingsSchema.SECTION_ACCESSIBILITY, "subtitle_bg_opacity", 50.0
	)
	GlobalSettings.save_setting(SettingsSchema.SECTION_ACCESSIBILITY, "subtitle_size", 24.0)
	GlobalSettings.save_setting(SettingsSchema.SECTION_ACCESSIBILITY, "subtitle_bg_opacity", 50.0)

	var baseline_conns: int = GlobalSettings.setting_changed.get_connections().size()
	var audio_scene: PackedScene = AUDIO_PANEL_SCENE
	assert_not_null(audio_scene)
	var panel: AudioPanel = audio_scene.instantiate() as AudioPanel
	assert_not_null(panel)
	add_child(panel)

	var bus_pairs: Array[Array] = [
		[SettingsSchema.KEY_AUDIO_MASTER, panel.master_slider, panel.master_input, 65.0],
		[SettingsSchema.KEY_AUDIO_SFX, panel.sfx_slider, panel.sfx_input, 55.0],
		[
			SettingsSchema.KEY_AUDIO_ACCESSIBILITY_SFX,
			panel.accessibility_sfx_slider,
			panel.accessibility_sfx_input,
			45.0,
		],
		[SettingsSchema.KEY_AUDIO_MUSIC, panel.music_slider, panel.music_input, 35.0],
		[SettingsSchema.KEY_AUDIO_VOICE, panel.voice_slider, panel.voice_input, 70.0],
		[SettingsSchema.KEY_AUDIO_AMBIENT, panel.ambient_slider, panel.ambient_input, 25.0],
	]

	# All 6 audio bus sliders persist non-drag keyboard/gamepad edits without drag_ended.
	for entry: Array in bus_pairs:
		var bus_name: String = entry[0]
		var slider: HSlider = entry[1]
		var input_box: LineEdit = entry[2]
		var target_val: float = entry[3]
		slider.value = target_val
		assert_eq(input_box.text, str(int(target_val)))
		assert_almost_eq(
			GlobalSettings.get_setting_float(SettingsSchema.SECTION_AUDIO, bus_name, -1.0),
			target_val,
			0.001
		)

	# Subtitle sliders also persist non-drag edits without drag_ended.
	panel.sub_size_slider.value = 32.0
	assert_almost_eq(
		GlobalSettings.get_setting_float(
			SettingsSchema.SECTION_ACCESSIBILITY, "subtitle_size", -1.0
		),
		32.0,
		0.001
	)
	panel.sub_bg_opacity_slider.value = 75.0
	assert_almost_eq(
		GlobalSettings.get_setting_float(
			SettingsSchema.SECTION_ACCESSIBILITY, "subtitle_bg_opacity", -1.0
		),
		75.0,
		0.001
	)

	# Mouse drag on Master defers save until drag_ended(true).
	panel.master_slider.drag_started.emit()
	panel.master_slider.value = 40.0
	assert_almost_eq(
		GlobalSettings.get_setting_float(
			SettingsSchema.SECTION_AUDIO, SettingsSchema.KEY_AUDIO_MASTER, -1.0
		),
		65.0,
		0.001
	)
	panel.master_slider.drag_ended.emit(true)
	assert_almost_eq(
		GlobalSettings.get_setting_float(
			SettingsSchema.SECTION_AUDIO, SettingsSchema.KEY_AUDIO_MASTER, -1.0
		),
		40.0,
		0.001
	)

	# Focusing Master LineEdit selects text; submitting returns focus to master_slider and saves once.
	var master_saves: Array[int] = [0]
	var on_master_save: Callable = func(sec: String, k: String, _v: Variant) -> void:
		if sec == SettingsSchema.SECTION_AUDIO and k == SettingsSchema.KEY_AUDIO_MASTER:
			master_saves[0] += 1
	GlobalSettings.setting_changed.connect(on_master_save)

	panel.master_input.grab_focus()
	assert_eq(panel.master_input.text, "40")
	assert_eq(panel.master_input.get_selected_text(), "40")
	panel.master_input.text = "90"
	panel.master_input.text_submitted.emit("90")
	assert_eq(panel.master_input.text, "90")
	assert_almost_eq(panel.master_slider.value, 90.0, 0.001)
	assert_almost_eq(
		GlobalSettings.get_setting_float(
			SettingsSchema.SECTION_AUDIO, SettingsSchema.KEY_AUDIO_MASTER, -1.0
		),
		90.0,
		0.001
	)
	assert_eq(master_saves[0], 1)
	assert_true(panel.master_slider.has_focus())
	GlobalSettings.setting_changed.disconnect(on_master_save)

	# External GlobalSettings.setting_changed syncs AudioPanel bus sliders.
	GlobalSettings.save_setting(SettingsSchema.SECTION_AUDIO, SettingsSchema.KEY_AUDIO_MUSIC, 15.0)
	assert_almost_eq(panel.music_slider.value, 15.0, 0.001)
	assert_eq(panel.music_input.text, "15")

	# Removing and freeing AudioPanel cleans up all setting_changed listeners.
	remove_child(panel)
	panel.free()
	assert_eq(GlobalSettings.setting_changed.get_connections().size(), baseline_conns)

	# Restore original GlobalSettings values.
	for bus_name: String in SettingsSchema.AUDIO_BUSES:
		GlobalSettings.save_setting(SettingsSchema.SECTION_AUDIO, bus_name, saved_audio[bus_name])
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_ACCESSIBILITY, "subtitle_size", saved_sub_size
	)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_ACCESSIBILITY, "subtitle_bg_opacity", saved_sub_opacity
	)


## Verifies set_group_button_silent and sync_button_row resolve unknown keys identically.
func test_button_row_fallback_parity_on_unknown_key() -> void:
	var btn_off: Button = Button.new()
	var btn_med: Button = Button.new()
	var btn_high: Button = Button.new()
	add_child_autofree(btn_off)
	add_child_autofree(btn_med)
	add_child_autofree(btn_high)

	var mapping: Dictionary[String, Button] = {
		"Off": btn_off,
		"Medium": btn_med,
		"High": btn_high,
	}
	SettingsControlHelpers.setup_button_group(mapping)

	# With explicit fallback "Off", both apply and reload resolve unknown keys to "Off".
	SettingsControlHelpers.set_group_button_silent(mapping, "UnknownTier", "Off")
	assert_true(btn_off.button_pressed)
	assert_false(btn_med.button_pressed)

	GlobalSettings.save_setting(TEST_SECTION, "parity_key", "UnknownTier")
	var valid_tiers: Array[String] = ["Off", "Medium", "High"]
	SettingsControlHelpers.sync_button_row(
		mapping, "parity_key", "Medium", valid_tiers, "Off", TEST_SECTION
	)
	assert_true(
		btn_off.button_pressed,
		"sync_button_row must match set_group_button_silent when explicit fallback_key is given."
	)
	assert_false(btn_med.button_pressed)

	# With fallback matching default, both apply and reload resolve unknown keys to "Medium".
	SettingsControlHelpers.set_group_button_silent(mapping, "UnknownTier", "Medium")
	assert_true(btn_med.button_pressed)
	SettingsControlHelpers.sync_button_row(
		mapping, "parity_key", "Medium", valid_tiers, "Medium", TEST_SECTION
	)
	assert_true(btn_med.button_pressed)


## Verifies Ultra SSAO sync, FSR 1.0/2.2 selector, two-decimal scale, and custom scale clearing.
func test_video_options_ssao_ultra_fsr_modes_and_custom_scale() -> void:
	var prev_config: Dictionary = GraphicsManager.active_config.duplicate(true)
	var panel: VideoOptions = VIDEO_OPTIONS_PANEL_SCENE.instantiate() as VideoOptions
	add_child_autofree(panel)

	var quality: QualitySection = panel.quality_section
	var effects: EffectsSection = panel.effects_section

	# Applying Ultra preset immediately highlights SSAO Ultra and keeps it on reload.
	quality.preset_ultra_button.pressed.emit()
	assert_true(
		effects.ssao_ultra_button.button_pressed,
		"Ultra preset must immediately highlight SSAO Ultra."
	)
	assert_false(effects.ssao_off_button.button_pressed)
	assert_false(effects.ssao_medium_button.button_pressed)

	effects.load_settings()
	assert_true(
		effects.ssao_ultra_button.button_pressed,
		"Reloading EffectsSection must keep SSAO Ultra highlighted."
	)

	# FSROptionButton exposes all 7 VideoConfig.FSR_MODES keys.
	assert_eq(
		quality.fsr_options.get_item_count(),
		VideoConfig.FSR_MODES.size(),
		"FSROptionButton must expose every entry in VideoConfig.FSR_MODES."
	)
	var exposed_fsr_keys: Array[String] = []
	for idx: int in range(quality.fsr_options.get_item_count()):
		exposed_fsr_keys.append(
			SettingsControlHelpers.get_dropdown_canonical_value(quality.fsr_options, idx)
		)
	for expected_key: String in VideoConfig.FSR_MODES.keys():
		assert_true(
			exposed_fsr_keys.has(expected_key),
			"FSROptionButton must include canonical mode: " + expected_key
		)

	# Selecting FSR 2.2 Quality displays exact 2-decimal scale "0.77".
	var fsr2_quality_idx: int = exposed_fsr_keys.find("Quality")
	quality.fsr_options.select(fsr2_quality_idx)
	quality.fsr_options.item_selected.emit(fsr2_quality_idx)
	assert_eq(quality.res_scale_line.text, "0.77")
	assert_almost_eq(quality.res_scale_slider.value, 0.77, 0.001)

	# Selecting FSR 1.0 Balanced displays "0.67" and persists cleanly across reload.
	var fsr1_bal_idx: int = exposed_fsr_keys.find("FSR 1.0 Balanced")
	quality.fsr_options.select(fsr1_bal_idx)
	quality.fsr_options.item_selected.emit(fsr1_bal_idx)
	assert_eq(quality.res_scale_line.text, "0.67")
	assert_almost_eq(quality.res_scale_slider.value, 0.67, 0.001)
	assert_eq(str(GlobalSettings.get_setting("Settings", "fsr_mode", "")), "FSR 1.0 Balanced")

	quality.load_settings()
	assert_eq(
		SettingsControlHelpers.get_dropdown_canonical_value(
			quality.fsr_options, quality.fsr_options.selected
		),
		"FSR 1.0 Balanced",
		"Reloading QualitySection must preserve saved FSR 1.0 Balanced selection."
	)
	assert_eq(quality.res_scale_line.text, "0.67")

	# Custom resolution scale (0.80) switches fsr_mode to Disabled (Native).
	quality.res_scale_slider.value = 0.80
	assert_eq(quality.res_scale_line.text, "0.80")
	assert_eq(
		SettingsControlHelpers.get_dropdown_canonical_value(
			quality.fsr_options, quality.fsr_options.selected
		),
		VideoConfig.DEFAULT_FSR_MODE,
		"Custom resolution scale must switch FSR selector to Disabled (Native)."
	)
	assert_eq(
		str(GlobalSettings.get_setting("Settings", "fsr_mode", "")), VideoConfig.DEFAULT_FSR_MODE
	)

	# Restore previous GraphicsManager/GlobalSettings state.
	GlobalSettings.save_settings_bulk("Settings", prev_config, false)
	GraphicsManager.load_from_disk()


## Verifies live SDFGI->SSIL and FSR 2->TAA override indicators preserve saved settings.
func test_video_options_sdfgi_and_fsr2_override_indicators() -> void:
	var prev_config: Dictionary = GraphicsManager.active_config.duplicate(true)
	var prev_locale: String = TranslationServer.get_locale()
	TranslationServer.set_locale("en")

	var panel: VideoOptions = VIDEO_OPTIONS_PANEL_SCENE.instantiate() as VideoOptions
	add_child_autofree(panel)
	var quality: QualitySection = panel.quality_section
	var effects: EffectsSection = panel.effects_section

	# Start with SDFGI Off and SSIL High; SSIL buttons must be enabled and note hidden.
	effects.sdfgi_off_button.button_pressed = true
	effects.sdfgi_off_button.pressed.emit()
	effects.ssi_high_button.button_pressed = true
	effects.ssi_high_button.pressed.emit()
	assert_false(effects.ssi_low_button.disabled)
	assert_false(effects.ssi_medium_button.disabled)
	assert_false(effects.ssi_high_button.disabled)
	assert_false(effects.ssi_override_note_label.visible)

	# Enabling SDFGI disables SSIL tiers above Off and shows helper note without wiping saved ssi.
	effects.sdfgi_high_button.button_pressed = true
	effects.sdfgi_high_button.pressed.emit()
	assert_false(effects.ssi_off_button.disabled)
	assert_true(effects.ssi_low_button.disabled)
	assert_true(effects.ssi_medium_button.disabled)
	assert_true(effects.ssi_high_button.disabled)
	assert_true(effects.ssi_override_note_label.visible)
	assert_false(effects.ssi_override_note_label.text.is_empty())
	assert_eq(
		str(GlobalSettings.get_setting("Settings", "ssi", "")),
		"High",
		"Enabling SDFGI must preserve the player's saved ssi tier."
	)

	# Turning SDFGI Off re-enables SSIL buttons and hides the override note.
	effects.sdfgi_off_button.button_pressed = true
	effects.sdfgi_off_button.pressed.emit()
	assert_false(effects.ssi_low_button.disabled)
	assert_false(effects.ssi_medium_button.disabled)
	assert_false(effects.ssi_high_button.disabled)
	assert_false(effects.ssi_override_note_label.visible)
	assert_true(effects.ssi_high_button.button_pressed)

	# Pick TAA (Smooth) while FSR is Disabled (Native).
	var taa_idx: int = -1
	var taa_fxaa_idx: int = -1
	for idx: int in range(quality.aa_options.get_item_count()):
		var aa_key: String = SettingsControlHelpers.get_dropdown_canonical_value(
			quality.aa_options, idx
		)
		if aa_key == "TAA (Smooth)":
			taa_idx = idx
		elif aa_key == "TAA + FXAA (High)":
			taa_fxaa_idx = idx
	assert_ne(taa_idx, -1)
	assert_ne(taa_fxaa_idx, -1)

	quality.aa_options.select(taa_idx)
	quality.aa_options.item_selected.emit(taa_idx)
	assert_false(quality.aa_options.is_item_disabled(taa_idx))
	assert_false(quality.aa_options.is_item_disabled(taa_fxaa_idx))
	assert_false(quality.aa_override_note_label.visible)

	# Enable FSR 2.2 Quality -> TAA items become disabled and note appears, saved aa_mode preserved.
	var fsr2_idx: int = -1
	var fsr1_idx: int = -1
	var native_idx: int = -1
	for idx: int in range(quality.fsr_options.get_item_count()):
		var fsr_key: String = SettingsControlHelpers.get_dropdown_canonical_value(
			quality.fsr_options, idx
		)
		if fsr_key == "Quality":
			fsr2_idx = idx
		elif fsr_key == "FSR 1.0 Quality":
			fsr1_idx = idx
		elif fsr_key == VideoConfig.DEFAULT_FSR_MODE:
			native_idx = idx

	quality.fsr_options.select(fsr2_idx)
	quality.fsr_options.item_selected.emit(fsr2_idx)
	assert_true(quality.aa_options.is_item_disabled(taa_idx))
	assert_true(quality.aa_options.is_item_disabled(taa_fxaa_idx))
	assert_true(quality.aa_override_note_label.visible)
	assert_false(quality.aa_override_note_label.tooltip_text.is_empty())
	assert_eq(
		str(GlobalSettings.get_setting("Settings", "aa_mode", "")),
		"TAA (Smooth)",
		"Enabling FSR 2 must preserve the player's saved aa_mode."
	)

	# Switching to FSR 1.0 Quality restores TAA availability and preserves saved TAA selection.
	quality.fsr_options.select(fsr1_idx)
	quality.fsr_options.item_selected.emit(fsr1_idx)
	assert_false(quality.aa_options.is_item_disabled(taa_idx))
	assert_false(quality.aa_options.is_item_disabled(taa_fxaa_idx))
	assert_false(quality.aa_override_note_label.visible)
	assert_eq(
		SettingsControlHelpers.get_dropdown_canonical_value(
			quality.aa_options, quality.aa_options.selected
		),
		"TAA (Smooth)"
	)

	# Switching back to FSR 2.2 then Disabled (Native) via custom scale also clears TAA override.
	quality.fsr_options.select(fsr2_idx)
	quality.fsr_options.item_selected.emit(fsr2_idx)
	assert_true(quality.aa_override_note_label.visible)
	quality.res_scale_slider.value = 0.80
	assert_eq(quality.fsr_options.selected, native_idx)
	assert_false(quality.aa_options.is_item_disabled(taa_idx))
	assert_false(quality.aa_override_note_label.visible)

	# Restore locale and previous GraphicsManager/GlobalSettings state.
	TranslationServer.set_locale(prev_locale)
	GlobalSettings.save_settings_bulk("Settings", prev_config, false)
	GraphicsManager.load_from_disk()
