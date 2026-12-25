## Stateless helper sharing camera controls, aim assist, button groups, and dropdown helpers.
class_name SettingsControlHelpers
extends RefCounted

## Metadata key storing localization keys for registered modal dialogs.
const MODAL_LOCALIZATION_META: StringName = &"_localized_modal_keys"


## Retrieves the active [CameraController] node from the player group safely.
static func get_camera_controller(tree: SceneTree) -> CameraController:
	if not is_instance_valid(tree):
		return null
	var player: Node = tree.get_first_node_in_group(&"player")
	if not is_instance_valid(player):
		return null
	var controller_val: Variant = player.get(&"camera_controller")
	if controller_val is CameraController:
		var camera_node: CameraController = controller_val
		if is_instance_valid(camera_node):
			return camera_node
	return null


## Applies mouse sensitivity settings to the active player [CameraController].
static func apply_mouse_sensitivity(tree: SceneTree, sens: float) -> void:
	print("Engine: Applying Mouse Sensitivity: ", sens)
	var controller: CameraController = get_camera_controller(tree)
	if is_instance_valid(controller):
		controller.set_mouse_sensitivity(sens)


## Applies gamepad look sensitivity multiplier to active camera controllers.
static func apply_gamepad_sensitivity(tree: SceneTree, sens: float) -> void:
	var clamped: float = clampf(
		sens, SettingsSchema.MIN_GAMEPAD_SENSITIVITY, SettingsSchema.MAX_GAMEPAD_SENSITIVITY
	)
	var controller: CameraController = get_camera_controller(tree)
	if is_instance_valid(controller):
		controller.set_gamepad_sensitivity(clamped)
	if is_instance_valid(tree):
		var player: Node = tree.get_first_node_in_group(&"player")
		if is_instance_valid(player) and player.has_method(&"set_gamepad_sensitivity"):
			player.call(&"set_gamepad_sensitivity", clamped)


## Applies gamepad right-stick deadzone threshold to active camera controllers.
static func apply_gamepad_deadzone(tree: SceneTree, deadzone: float) -> void:
	var clamped: float = clampf(
		deadzone, SettingsSchema.MIN_GAMEPAD_DEADZONE, SettingsSchema.MAX_GAMEPAD_DEADZONE
	)
	var controller: CameraController = get_camera_controller(tree)
	if is_instance_valid(controller):
		controller.set_gamepad_deadzone(clamped)
	if is_instance_valid(tree):
		var player: Node = tree.get_first_node_in_group(&"player")
		if is_instance_valid(player) and player.has_method(&"set_gamepad_deadzone"):
			player.call(&"set_gamepad_deadzone", clamped)


## Applies vertical camera look inversion to the active player [CameraController].
static func apply_invert_y(tree: SceneTree, inverted: bool) -> void:
	print("Engine: Applying Invert Y: ", inverted)
	var controller: CameraController = get_camera_controller(tree)
	if is_instance_valid(controller):
		controller.invert_y = inverted


## Applies runtime gamepad vibration strength and emits a brief confirmation pulse if requested.
static func apply_vibration_strength(
	tree: SceneTree, strength: float, emit_confirmation: bool = true
) -> void:
	if not is_instance_valid(tree) or not is_instance_valid(tree.root):
		return
	var haptics: Node = tree.root.get_node_or_null("HapticsManager")
	if not is_instance_valid(haptics):
		return
	if haptics.has_method(&"set_vibration_strength"):
		haptics.call(&"set_vibration_strength", strength)
	if emit_confirmation and strength > 0.0 and haptics.has_method(&"play_confirmation_pulse"):
		haptics.call(&"play_confirmation_pulse")


## Updates toggle button active states for aim assist modes without firing signals.
static func update_aim_assist_buttons(
	off_btn: Button, mid_btn: Button, full_btn: Button, active_mode: int
) -> void:
	if is_instance_valid(off_btn):
		off_btn.set_pressed_no_signal(active_mode == 0)
	if is_instance_valid(mid_btn):
		mid_btn.set_pressed_no_signal(active_mode == 1)
	if is_instance_valid(full_btn):
		full_btn.set_pressed_no_signal(active_mode == 2)


## Saves aim assist mode, syncs mode buttons and slider editability, and emits event signal.
static func set_aim_assist_mode(
	mode: int,
	off_btn: Button,
	mid_btn: Button,
	full_btn: Button,
	slider: HSlider,
	input_box: LineEdit
) -> void:
	print("SettingsControlHelpers: Aim Assist mode -> ", mode)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_GAMEPLAY, SettingsSchema.KEY_AIM_ASSIST_MODE, mode
	)
	GlobalSettings.save_setting(SettingsSchema.SECTION_GAMEPLAY, "aim_assist", mode > 0)
	update_aim_assist_buttons(off_btn, mid_btn, full_btn, mode)
	if is_instance_valid(slider):
		slider.editable = mode > 0
	if is_instance_valid(input_box):
		input_box.editable = mode > 0
	if is_instance_valid(Events):
		Events.aim_assist_mode_changed.emit(mode)


## Connects off, medium, and full aim-assist mode buttons to [method set_aim_assist_mode].
static func bind_aim_assist_buttons(
	off_btn: Button, mid_btn: Button, full_btn: Button, slider: HSlider, input_box: LineEdit
) -> void:
	var buttons: Array[Button] = [off_btn, mid_btn, full_btn]
	for mode: int in range(buttons.size()):
		var btn: Button = buttons[mode]
		if is_instance_valid(btn):
			btn.pressed.connect(
				func() -> void:
					set_aim_assist_mode(mode, off_btn, mid_btn, full_btn, slider, input_box)
			)

	var lifecycle_node: Control = _first_valid_control(
		[off_btn, mid_btn, full_btn, slider, input_box]
	)
	if is_instance_valid(lifecycle_node) and is_instance_valid(GlobalSettings):
		var on_aim_mode_changed: Callable = func(
			changed_section: String, changed_key: String, value: Variant
		) -> void:
			if (
				changed_section != SettingsSchema.SECTION_GAMEPLAY
				or changed_key != SettingsSchema.KEY_AIM_ASSIST_MODE
			):
				return
			if not (value is int or value is float):
				return
			var synced_mode: int = clampi(int(value), 0, 2)
			update_aim_assist_buttons(off_btn, mid_btn, full_btn, synced_mode)
			if is_instance_valid(slider):
				slider.editable = synced_mode > 0
			if is_instance_valid(input_box):
				input_box.editable = synced_mode > 0

		GlobalSettings.setting_changed.connect(on_aim_mode_changed)
		lifecycle_node.tree_exiting.connect(
			func() -> void:
				if (
					is_instance_valid(GlobalSettings)
					and GlobalSettings.setting_changed.is_connected(on_aim_mode_changed)
				):
					GlobalSettings.setting_changed.disconnect(on_aim_mode_changed),
			Object.CONNECT_ONE_SHOT
		)


## Returns the first valid [Control] from [param candidates], or null if none are valid.
static func _first_valid_control(candidates: Array[Control]) -> Control:
	for ctrl: Control in candidates:
		if is_instance_valid(ctrl):
			return ctrl
	return null


## Connects the shared input controls using the given [enum SettingsSliderBinder.CommitMode].
static func bind_shared_input_controls(
	commit_mode: SettingsSliderBinder.CommitMode,
	tree: SceneTree,
	sliders: Array[HSlider],
	inputs: Array[LineEdit],
	invert_y_toggle: CheckButton,
	aim_assist_buttons: Array[Button],
	skip_unchanged_invert_y: bool = false
) -> void:
	var mouse_slider: HSlider = sliders[0] if sliders.size() > 0 else null
	var aim_slider: HSlider = sliders[1] if sliders.size() > 1 else null
	var vib_slider: HSlider = sliders[2] if sliders.size() > 2 else null
	var gamepad_sens_slider: HSlider = sliders[3] if sliders.size() > 3 else null
	var deadzone_slider: HSlider = sliders[4] if sliders.size() > 4 else null
	var mouse_input: LineEdit = inputs[0] if inputs.size() > 0 else null
	var aim_input: LineEdit = inputs[1] if inputs.size() > 1 else null
	var vib_input: LineEdit = inputs[2] if inputs.size() > 2 else null
	var gamepad_sens_input: LineEdit = inputs[3] if inputs.size() > 3 else null
	var deadzone_input: LineEdit = inputs[4] if inputs.size() > 4 else null
	var off_btn: Button = aim_assist_buttons[0] if aim_assist_buttons.size() > 0 else null
	var mid_btn: Button = aim_assist_buttons[1] if aim_assist_buttons.size() > 1 else null
	var full_btn: Button = aim_assist_buttons[2] if aim_assist_buttons.size() > 2 else null

	SettingsSliderBinder.bind_slider(
		mouse_slider,
		mouse_input,
		SettingsSchema.KEY_MOUSE_SENSITIVITY,
		0.05,
		5.0,
		commit_mode,
		SettingsSchema.SECTION_CONTROLS,
		false,
		0.0,
		func(val: float) -> void: apply_mouse_sensitivity(tree, val)
	)
	if is_instance_valid(gamepad_sens_slider) or is_instance_valid(gamepad_sens_input):
		SettingsSliderBinder.bind_slider(
			gamepad_sens_slider,
			gamepad_sens_input,
			SettingsSchema.KEY_GAMEPAD_SENSITIVITY,
			SettingsSchema.MIN_GAMEPAD_SENSITIVITY,
			SettingsSchema.MAX_GAMEPAD_SENSITIVITY,
			commit_mode,
			SettingsSchema.SECTION_CONTROLS,
			false,
			0.05,
			func(val: float) -> void: apply_gamepad_sensitivity(tree, val)
		)
	if is_instance_valid(deadzone_slider) or is_instance_valid(deadzone_input):
		SettingsSliderBinder.bind_slider(
			deadzone_slider,
			deadzone_input,
			SettingsSchema.KEY_GAMEPAD_DEADZONE,
			SettingsSchema.MIN_GAMEPAD_DEADZONE,
			SettingsSchema.MAX_GAMEPAD_DEADZONE,
			commit_mode,
			SettingsSchema.SECTION_CONTROLS,
			false,
			0.01,
			func(val: float) -> void: apply_gamepad_deadzone(tree, val)
		)
	SettingsSliderBinder.bind_slider(
		aim_slider,
		aim_input,
		SettingsSchema.KEY_AIM_ASSIST_AMOUNT,
		0.0,
		1.0,
		commit_mode,
		SettingsSchema.SECTION_GAMEPLAY,
		false,
		0.0,
		func(val: float) -> void:
			if is_instance_valid(Events):
				Events.aim_assist_amount_changed.emit(val)
	)
	if is_instance_valid(vib_slider) and vib_slider.visible:
		SettingsSliderBinder.bind_slider(
			vib_slider,
			vib_input,
			SettingsSchema.KEY_VIBRATION_STRENGTH,
			0.0,
			2.0,
			commit_mode,
			SettingsSchema.SECTION_GAMEPLAY,
			false,
			0.0,
			func(val: float) -> void: apply_vibration_strength(tree, val, true)
		)

	if is_instance_valid(invert_y_toggle):
		invert_y_toggle.toggled.connect(
			func(toggled_on: bool) -> void:
				if skip_unchanged_invert_y:
					var current: bool = GlobalSettings.get_setting_bool(
						SettingsSchema.SECTION_CONTROLS,
						SettingsSchema.KEY_INVERT_Y,
						SettingsSchema.DEFAULT_INVERT_Y
					)
					if current == toggled_on:
						return
				print("SettingsControlHelpers: Invert Y changed -> ", toggled_on)
				GlobalSettings.save_setting(
					SettingsSchema.SECTION_CONTROLS, SettingsSchema.KEY_INVERT_Y, toggled_on
				)
				apply_invert_y(tree, toggled_on)
		)
		if is_instance_valid(GlobalSettings):
			var on_invert_y_changed: Callable = func(
				changed_section: String, changed_key: String, value: Variant
			) -> void:
				if (
					changed_section != SettingsSchema.SECTION_CONTROLS
					or changed_key != SettingsSchema.KEY_INVERT_Y
					or not (value is bool)
				):
					return
				var inverted: bool = value as bool
				if (
					is_instance_valid(invert_y_toggle)
					and invert_y_toggle.button_pressed != inverted
				):
					invert_y_toggle.set_pressed_no_signal(inverted)

			GlobalSettings.setting_changed.connect(on_invert_y_changed)
			invert_y_toggle.tree_exiting.connect(
				func() -> void:
					if (
						is_instance_valid(GlobalSettings)
						and GlobalSettings.setting_changed.is_connected(on_invert_y_changed)
					):
						GlobalSettings.setting_changed.disconnect(on_invert_y_changed),
				Object.CONNECT_ONE_SHOT
			)

	bind_aim_assist_buttons(off_btn, mid_btn, full_btn, aim_slider, aim_input)


## Loads the shared input settings from [GlobalSettings] and syncs widget states silently.
static func load_shared_input_controls(
	tree: SceneTree,
	sliders: Array[HSlider],
	inputs: Array[LineEdit],
	invert_y_toggle: CheckButton,
	aim_assist_buttons: Array[Button],
	default_mouse_sens: float = 1.0,
	default_aim_assist_amount: float = 0.5,
	default_vibration: float = 1.0,
	default_invert_y: bool = false,
	default_aim_assist_mode: int = 1,
	default_gamepad_sens: float = SettingsSchema.DEFAULT_GAMEPAD_SENSITIVITY,
	default_gamepad_deadzone: float = SettingsSchema.DEFAULT_GAMEPAD_DEADZONE
) -> void:
	var mouse_slider: HSlider = sliders[0] if sliders.size() > 0 else null
	var aim_slider: HSlider = sliders[1] if sliders.size() > 1 else null
	var vib_slider: HSlider = sliders[2] if sliders.size() > 2 else null
	var gamepad_sens_slider: HSlider = sliders[3] if sliders.size() > 3 else null
	var deadzone_slider: HSlider = sliders[4] if sliders.size() > 4 else null
	var mouse_input: LineEdit = inputs[0] if inputs.size() > 0 else null
	var aim_input: LineEdit = inputs[1] if inputs.size() > 1 else null
	var vib_input: LineEdit = inputs[2] if inputs.size() > 2 else null
	var gamepad_sens_input: LineEdit = inputs[3] if inputs.size() > 3 else null
	var deadzone_input: LineEdit = inputs[4] if inputs.size() > 4 else null
	var off_btn: Button = aim_assist_buttons[0] if aim_assist_buttons.size() > 0 else null
	var mid_btn: Button = aim_assist_buttons[1] if aim_assist_buttons.size() > 1 else null
	var full_btn: Button = aim_assist_buttons[2] if aim_assist_buttons.size() > 2 else null

	if is_instance_valid(invert_y_toggle):
		var inv: bool = GlobalSettings.get_setting_bool(
			SettingsSchema.SECTION_CONTROLS, SettingsSchema.KEY_INVERT_Y, default_invert_y
		)
		invert_y_toggle.set_pressed_no_signal(inv)

	var mode: int = GlobalSettings.get_setting_int(
		SettingsSchema.SECTION_GAMEPLAY, SettingsSchema.KEY_AIM_ASSIST_MODE, default_aim_assist_mode
	)
	update_aim_assist_buttons(off_btn, mid_btn, full_btn, clampi(mode, 0, 2))
	if is_instance_valid(aim_slider):
		aim_slider.editable = mode > 0
	if is_instance_valid(aim_input):
		aim_input.editable = mode > 0

	SettingsSliderBinder.load_slider(
		mouse_slider,
		mouse_input,
		SettingsSchema.KEY_MOUSE_SENSITIVITY,
		default_mouse_sens,
		SettingsSchema.SECTION_CONTROLS
	)
	if is_instance_valid(gamepad_sens_slider):
		SettingsSliderBinder.load_slider(
			gamepad_sens_slider,
			gamepad_sens_input,
			SettingsSchema.KEY_GAMEPAD_SENSITIVITY,
			default_gamepad_sens,
			SettingsSchema.SECTION_CONTROLS,
			false,
			0.05
		)
	if is_instance_valid(deadzone_slider):
		var clamped_dz: float = clampf(
			GlobalSettings.get_setting_float(
				SettingsSchema.SECTION_CONTROLS,
				SettingsSchema.KEY_GAMEPAD_DEADZONE,
				default_gamepad_deadzone
			),
			SettingsSchema.MIN_GAMEPAD_DEADZONE,
			SettingsSchema.MAX_GAMEPAD_DEADZONE
		)
		deadzone_slider.set_value_no_signal(clamped_dz)
		if is_instance_valid(deadzone_input):
			deadzone_input.text = SettingsSliderBinder.format_value(clamped_dz, false, 0.01)
	SettingsSliderBinder.load_slider(
		aim_slider,
		aim_input,
		SettingsSchema.KEY_AIM_ASSIST_AMOUNT,
		default_aim_assist_amount,
		SettingsSchema.SECTION_GAMEPLAY
	)
	if is_instance_valid(vib_slider) and vib_slider.visible:
		SettingsSliderBinder.load_slider(
			vib_slider,
			vib_input,
			SettingsSchema.KEY_VIBRATION_STRENGTH,
			default_vibration,
			SettingsSchema.SECTION_GAMEPLAY
		)
		apply_vibration_strength(tree, vib_slider.value, false)
	else:
		apply_vibration_strength(
			tree,
			GlobalSettings.get_setting_float(
				SettingsSchema.SECTION_GAMEPLAY,
				SettingsSchema.KEY_VIBRATION_STRENGTH,
				default_vibration
			),
			false
		)
	apply_mouse_sensitivity(
		tree, mouse_slider.value if is_instance_valid(mouse_slider) else default_mouse_sens
	)
	var active_gamepad_sens: float = (
		gamepad_sens_slider.value
		if is_instance_valid(gamepad_sens_slider)
		else GlobalSettings.get_setting_float(
			SettingsSchema.SECTION_CONTROLS,
			SettingsSchema.KEY_GAMEPAD_SENSITIVITY,
			default_gamepad_sens
		)
	)
	var active_deadzone: float = (
		deadzone_slider.value
		if is_instance_valid(deadzone_slider)
		else GlobalSettings.get_setting_float(
			SettingsSchema.SECTION_CONTROLS,
			SettingsSchema.KEY_GAMEPAD_DEADZONE,
			default_gamepad_deadzone
		)
	)
	apply_gamepad_sensitivity(tree, active_gamepad_sens)
	apply_gamepad_deadzone(tree, active_deadzone)


## Resets the shared mouse, controller look, aim assist, and vibration settings to defaults,
## applies live [CameraController] updates, and emits [Events] aim assist signals.
static func reset_shared_input_controls(
	tree: SceneTree,
	default_mouse_sens: float = SettingsSchema.DEFAULT_MOUSE_SENSITIVITY,
	default_aim_assist_amount: float = SettingsSchema.DEFAULT_AIM_ASSIST_AMOUNT,
	default_vibration: float = SettingsSchema.DEFAULT_VIBRATION_STRENGTH,
	default_invert_y: bool = SettingsSchema.DEFAULT_INVERT_Y,
	default_aim_assist_mode: int = SettingsSchema.DEFAULT_AIM_ASSIST_MODE,
	default_gamepad_sens: float = SettingsSchema.DEFAULT_GAMEPAD_SENSITIVITY,
	default_gamepad_deadzone: float = SettingsSchema.DEFAULT_GAMEPAD_DEADZONE
) -> void:
	var clamped_mode: int = clampi(default_aim_assist_mode, 0, 2)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_CONTROLS, SettingsSchema.KEY_MOUSE_SENSITIVITY, default_mouse_sens
	)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_CONTROLS,
		SettingsSchema.KEY_GAMEPAD_SENSITIVITY,
		default_gamepad_sens
	)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_CONTROLS,
		SettingsSchema.KEY_GAMEPAD_DEADZONE,
		default_gamepad_deadzone
	)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_CONTROLS, SettingsSchema.KEY_INVERT_Y, default_invert_y
	)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_GAMEPLAY, SettingsSchema.KEY_AIM_ASSIST_MODE, clamped_mode
	)
	GlobalSettings.save_setting(SettingsSchema.SECTION_GAMEPLAY, "aim_assist", clamped_mode > 0)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_GAMEPLAY,
		SettingsSchema.KEY_AIM_ASSIST_AMOUNT,
		default_aim_assist_amount
	)
	GlobalSettings.save_setting(
		SettingsSchema.SECTION_GAMEPLAY, SettingsSchema.KEY_VIBRATION_STRENGTH, default_vibration
	)

	apply_mouse_sensitivity(tree, default_mouse_sens)
	apply_gamepad_sensitivity(tree, default_gamepad_sens)
	apply_gamepad_deadzone(tree, default_gamepad_deadzone)
	apply_invert_y(tree, default_invert_y)
	apply_vibration_strength(tree, default_vibration, false)

	if is_instance_valid(Events):
		Events.aim_assist_mode_changed.emit(clamped_mode)
		Events.aim_assist_amount_changed.emit(default_aim_assist_amount)


## Assigns a unified exclusive [ButtonGroup] and pressed visual styles to a button dictionary.
static func setup_button_group(mapping: Dictionary[String, Button]) -> void:
	var group: ButtonGroup = ButtonGroup.new()
	var pressed_style: StyleBoxFlat = StyleBoxFlat.new()
	pressed_style.bg_color = Color(0.06, 0.06, 0.07, 1.0)
	pressed_style.border_color = Color(0.3, 0.3, 0.35, 1.0)
	pressed_style.set_border_width_all(1)
	pressed_style.set_corner_radius_all(3)

	for btn: Button in mapping.values():
		if not is_instance_valid(btn):
			continue
		btn.toggle_mode = true
		btn.button_group = group
		btn.add_theme_stylebox_override("pressed", pressed_style)
		btn.add_theme_stylebox_override("hover_pressed", pressed_style)
		btn.add_theme_color_override("font_pressed_color", Color(0.7, 0.7, 0.7, 1.0))


## Connects button presses in [param mapping] to [param on_pressed] with bound config and mode keys.
static func connect_button_row(
	mapping: Dictionary[String, Button], config_key: String, on_pressed: Callable
) -> void:
	if not on_pressed.is_valid():
		return
	for mode_key: String in mapping.keys():
		var btn: Button = mapping[mode_key]
		if is_instance_valid(btn):
			btn.pressed.connect(on_pressed.bind(config_key, mode_key))


## Activates the button matching [param target_key] without firing signals.
static func set_group_button_silent(
	mapping: Dictionary[String, Button], target_key: String, fallback_key: String = ""
) -> void:
	var resolved_key: String = target_key
	if not mapping.has(resolved_key) and not fallback_key.is_empty():
		resolved_key = fallback_key
	for key: String in mapping.keys():
		var btn: Button = mapping[key]
		if is_instance_valid(btn):
			btn.set_pressed_no_signal(key == resolved_key)


## Syncs a button row with saved [GlobalSettings] values silently.
static func sync_button_row(
	mapping: Dictionary[String, Button],
	config_key: String,
	default_val: String,
	valid_keys: Array[String] = [],
	fallback_key: String = "",
	section: String = "Settings"
) -> void:
	var raw_saved: Variant = GlobalSettings.get_setting(section, config_key, default_val)
	var saved: String = raw_saved if raw_saved is String else default_val
	var is_valid_choice: bool = (
		valid_keys.has(saved) if not valid_keys.is_empty() else mapping.has(saved)
	)
	var resolved: String = saved if is_valid_choice else default_val
	set_group_button_silent(mapping, resolved, fallback_key)


## Selects the [OptionButton] item matching [param target_text] by metadata or text.
static func select_dropdown_text(dropdown: OptionButton, target_text: String) -> void:
	if not is_instance_valid(dropdown):
		return
	for idx: int in range(dropdown.get_item_count()):
		var meta: Variant = dropdown.get_item_metadata(idx)
		if meta is String and meta == target_text:
			dropdown.select(idx)
			return
	for idx: int in range(dropdown.get_item_count()):
		if dropdown.get_item_text(idx) == target_text:
			dropdown.select(idx)
			return


## Returns the canonical string stored in item metadata, falling back to item text.
static func get_dropdown_canonical_value(dropdown: OptionButton, index: int) -> String:
	if not is_instance_valid(dropdown) or index < 0 or index >= dropdown.get_item_count():
		return ""
	var meta: Variant = dropdown.get_item_metadata(index)
	if meta is String:
		var meta_str: String = meta
		if not meta_str.is_empty():
			return meta_str
	return dropdown.get_item_text(index)


## Scales TopHeaderBar tab button font sizes so all tabs and search edit fit in [param avail_width].
static func fit_header_tab_typography(
	tab_buttons: Array[Button],
	search_edit: LineEdit,
	avail_width: float,
	tab_sep: float = 8.0,
	bar_sep: float = 4.0,
	max_font_size: int = 24,
	min_font_size: int = 14,
	min_search_width: float = 200.0
) -> int:
	var valid_tabs: Array[Button] = []
	for btn: Button in tab_buttons:
		if is_instance_valid(btn):
			valid_tabs.append(btn)
	if valid_tabs.is_empty():
		return max_font_size

	var effective_width: float = avail_width if avail_width > 0.0 else 1216.0
	var search_reserve: float = min_search_width
	if is_instance_valid(search_edit):
		search_reserve = maxf(search_reserve, search_edit.custom_minimum_size.x)

	var max_tabs_width: float = maxf(
		200.0, effective_width - search_reserve - bar_sep - tab_sep * float(valid_tabs.size() - 1)
	)

	var chosen_size: int = min_font_size
	var candidate: int = max_font_size
	while candidate >= min_font_size:
		var total_w: float = 0.0
		for btn: Button in valid_tabs:
			var font: Font = btn.get_theme_font(&"font", &"Button")
			if font == null:
				font = ThemeDB.fallback_font
			var style: StyleBox = btn.get_theme_stylebox(&"normal", &"Button")
			var pad_x: float = style.get_minimum_size().x if is_instance_valid(style) else 20.0
			var text_w: float = (
				font.get_string_size(btn.tr(btn.text), HORIZONTAL_ALIGNMENT_LEFT, -1.0, candidate).x
			)
			total_w += text_w + pad_x + 4.0
		if total_w <= max_tabs_width:
			chosen_size = candidate
			break
		candidate -= 1

	for btn: Button in valid_tabs:
		btn.add_theme_font_size_override(&"font_size", chosen_size)
	if is_instance_valid(search_edit):
		search_edit.add_theme_font_size_override(&"font_size", mini(chosen_size, 22))
	return chosen_size


## Registers translation keys on [param dialog] and immediately applies localized text.
static func register_localized_modal(
	dialog: AcceptDialog,
	title_key: String,
	ok_key: String,
	cancel_key: String = "",
	body_key: String = "",
	custom_buttons: Array[Dictionary] = []
) -> void:
	if not is_instance_valid(dialog):
		return
	var meta: Dictionary = {
		"title": title_key,
		"ok": ok_key,
		"cancel": cancel_key,
		"body": body_key,
		"body_args": [],
		"custom_buttons": custom_buttons.duplicate(),
	}
	dialog.set_meta(MODAL_LOCALIZATION_META, meta)
	refresh_localized_modal(dialog)


## Updates the stored title translation key on a registered modal dialog and refreshes it.
static func set_localized_modal_title_key(dialog: AcceptDialog, title_key: String) -> void:
	if not is_instance_valid(dialog):
		return
	var raw_meta: Variant = (
		dialog.get_meta(MODAL_LOCALIZATION_META) if dialog.has_meta(MODAL_LOCALIZATION_META) else {}
	)
	var meta: Dictionary = raw_meta if raw_meta is Dictionary else {}
	meta["title"] = title_key
	dialog.set_meta(MODAL_LOCALIZATION_META, meta)
	refresh_localized_modal(dialog)


## Updates the stored body translation key and optional format args on a registered modal dialog.
static func set_localized_modal_body(
	dialog: AcceptDialog, body_key: String, format_args: Array = []
) -> void:
	if not is_instance_valid(dialog):
		return
	var raw_meta: Variant = (
		dialog.get_meta(MODAL_LOCALIZATION_META) if dialog.has_meta(MODAL_LOCALIZATION_META) else {}
	)
	var meta: Dictionary = raw_meta if raw_meta is Dictionary else {}
	meta["body"] = body_key
	meta["body_args"] = format_args.duplicate()
	dialog.set_meta(MODAL_LOCALIZATION_META, meta)
	refresh_localized_modal(dialog)


## Reapplies tr() to title, OK, cancel, body, and custom buttons for a registered modal dialog.
static func refresh_localized_modal(dialog: AcceptDialog) -> void:
	if not is_instance_valid(dialog) or not dialog.has_meta(MODAL_LOCALIZATION_META):
		return
	var raw_meta: Variant = dialog.get_meta(MODAL_LOCALIZATION_META)
	if not (raw_meta is Dictionary):
		return
	var meta: Dictionary = raw_meta

	var title_key: String = str(meta.get("title", ""))
	if not title_key.is_empty():
		dialog.title = dialog.tr(title_key)

	var ok_key: String = str(meta.get("ok", ""))
	if not ok_key.is_empty():
		dialog.ok_button_text = dialog.tr(ok_key)

	if dialog is ConfirmationDialog:
		var cancel_key: String = str(meta.get("cancel", ""))
		if not cancel_key.is_empty():
			(dialog as ConfirmationDialog).cancel_button_text = dialog.tr(cancel_key)

	var body_key: String = str(meta.get("body", ""))
	if not body_key.is_empty():
		var translated_body: String = dialog.tr(body_key)
		var raw_args: Variant = meta.get("body_args", [])
		if raw_args is Array:
			var args_arr: Array = raw_args
			if not args_arr.is_empty():
				dialog.dialog_text = translated_body % args_arr
			else:
				dialog.dialog_text = translated_body
		else:
			dialog.dialog_text = translated_body

	var raw_buttons: Variant = meta.get("custom_buttons", [])
	if raw_buttons is Array:
		var buttons_arr: Array = raw_buttons
		for entry_val: Variant in buttons_arr:
			if not (entry_val is Dictionary):
				continue
			var entry: Dictionary = entry_val
			var btn_val: Variant = entry.get("button", null)
			var key_str: String = str(entry.get("key", ""))
			if btn_val is Button and is_instance_valid(btn_val) and not key_str.is_empty():
				(btn_val as Button).text = dialog.tr(key_str)


## Refreshes an array of registered modal dialogs on locale change.
static func refresh_localized_modals(dialogs: Array[AcceptDialog]) -> void:
	for dialog: AcceptDialog in dialogs:
		refresh_localized_modal(dialog)
