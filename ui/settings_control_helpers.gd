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
	if not is_instance_valid(HapticsManager):
		return
	HapticsManager.set_vibration_strength(strength)
	if emit_confirmation and strength > 0.0:
		HapticsManager.play_confirmation_pulse()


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


## Populates closed-caption filter choices (All Sounds, Threats Only) on a dropdown.
static func populate_caption_filter_dropdown(caption_filter_option: OptionButton) -> void:
	if not is_instance_valid(caption_filter_option):
		return
	caption_filter_option.clear()
	caption_filter_option.add_item(caption_filter_option.tr("All Sounds"))
	caption_filter_option.add_item(caption_filter_option.tr("Threats Only"))


## Emits a live dialogue subtitle preview when subtitles are enabled.
static func request_preview_subtitle(
	enable_subs_toggle: CheckButton, duration: float = 2.5
) -> void:
	if is_instance_valid(enable_subs_toggle) and not enable_subs_toggle.button_pressed:
		return
	if is_instance_valid(Events):
		Events.subtitle_preview_requested.emit(
			"Narrator", "This is a preview of dialogue text with current settings.", duration
		)


## Emits a live closed-caption preview when closed captions are enabled.
static func request_preview_closed_caption(
	closed_captions_toggle: CheckButton, duration: float = 2.5
) -> void:
	if is_instance_valid(closed_captions_toggle) and not closed_captions_toggle.button_pressed:
		return
	if is_instance_valid(Events):
		Events.closed_caption_requested.emit(
			"CC_PREVIEW_CAPTION",
			AudioCaptionRegistry.CATEGORY_COMBAT,
			AudioCaptionRegistry.PRIORITY_HIGH,
			Vector3(5.0, 0.0, 0.0),
			true,
			0.0,
			duration
		)


## Synchronizes the subtitles enabled toggle silently without firing signals.
static func sync_subtitles_enabled(enable_subs_toggle: CheckButton, enabled: bool) -> void:
	if is_instance_valid(enable_subs_toggle) and enable_subs_toggle.button_pressed != enabled:
		enable_subs_toggle.set_pressed_no_signal(enabled)


## Synchronizes the subtitle font size slider and input silently without firing signals.
static func sync_subtitle_size(
	sub_size_slider: HSlider, sub_size_input: LineEdit, size_val: float
) -> void:
	if is_instance_valid(sub_size_slider) and not is_equal_approx(sub_size_slider.value, size_val):
		sub_size_slider.set_value_no_signal(size_val)
		if is_instance_valid(sub_size_input):
			sub_size_input.text = str(int(size_val))


## Synchronizes the subtitle background opacity slider and input silently from normalized alpha.
static func sync_subtitle_opacity(
	sub_bg_opacity_slider: HSlider, sub_bg_opacity_input: LineEdit, norm_alpha: float
) -> void:
	var percent_val: float = norm_alpha * 100.0
	if (
		is_instance_valid(sub_bg_opacity_slider)
		and not is_equal_approx(sub_bg_opacity_slider.value, percent_val)
	):
		sub_bg_opacity_slider.set_value_no_signal(percent_val)
		if is_instance_valid(sub_bg_opacity_input):
			sub_bg_opacity_input.text = str(int(percent_val))


## Synchronizes the closed-captions enabled toggle silently without firing signals.
static func sync_closed_captions_enabled(
	closed_captions_toggle: CheckButton, enabled: bool
) -> void:
	if (
		is_instance_valid(closed_captions_toggle)
		and closed_captions_toggle.button_pressed != enabled
	):
		closed_captions_toggle.set_pressed_no_signal(enabled)


## Synchronizes the closed-caption filter dropdown silently without firing signals.
static func sync_caption_filter(caption_filter_option: OptionButton, mode: int) -> void:
	var clamped: int = clampi(mode, 0, 1)
	if is_instance_valid(caption_filter_option) and caption_filter_option.selected != clamped:
		caption_filter_option.select(clamped)


## Synchronizes the closed-caption directional arrows toggle silently without firing signals.
static func sync_caption_arrows(caption_arrows_toggle: CheckButton, enabled: bool) -> void:
	if is_instance_valid(caption_arrows_toggle) and caption_arrows_toggle.button_pressed != enabled:
		caption_arrows_toggle.set_pressed_no_signal(enabled)


## Connects the 6 mirrored subtitle and closed-caption controls and auto-disconnects listeners.
static func bind_shared_subtitle_caption_controls(
	commit_mode: SettingsSliderBinder.CommitMode,
	preview_duration: float,
	skip_unchanged_subs_toggle: bool,
	enable_subs_toggle: CheckButton,
	sub_size_slider: HSlider,
	sub_size_input: LineEdit,
	sub_bg_opacity_slider: HSlider,
	sub_bg_opacity_input: LineEdit,
	closed_captions_toggle: CheckButton,
	caption_filter_option: OptionButton,
	caption_arrows_toggle: CheckButton,
	caption_preview_duration: float = 2.5
) -> void:
	if is_instance_valid(enable_subs_toggle):
		enable_subs_toggle.toggled.connect(
			func(toggled_on: bool) -> void:
				if skip_unchanged_subs_toggle:
					var current: bool = GlobalSettings.get_setting_bool(
						SettingsSchema.SECTION_ACCESSIBILITY,
						SettingsSchema.KEY_SUBTITLES_ENABLED,
						SettingsSchema.DEFAULT_SUBTITLES_ENABLED
					)
					if current == toggled_on:
						return
				GlobalSettings.save_setting(
					SettingsSchema.SECTION_ACCESSIBILITY,
					SettingsSchema.KEY_SUBTITLES_ENABLED,
					toggled_on
				)
				if is_instance_valid(Events):
					Events.subtitles_toggled.emit(toggled_on)
				if toggled_on:
					request_preview_subtitle(enable_subs_toggle, preview_duration)
		)

	SettingsSliderBinder.bind_slider(
		sub_size_slider,
		sub_size_input,
		SettingsSchema.KEY_SUBTITLE_SIZE,
		12.0,
		48.0,
		commit_mode,
		SettingsSchema.SECTION_ACCESSIBILITY,
		true,
		0.0,
		func(val: float) -> void:
			if is_instance_valid(Events):
				Events.subtitle_size_changed.emit(val)
			request_preview_subtitle(enable_subs_toggle, preview_duration)
	)

	SettingsSliderBinder.bind_slider(
		sub_bg_opacity_slider,
		sub_bg_opacity_input,
		SettingsSchema.KEY_SUBTITLE_BG_OPACITY,
		0.0,
		100.0,
		commit_mode,
		SettingsSchema.SECTION_ACCESSIBILITY,
		true,
		0.0,
		func(val: float) -> void:
			var alpha: float = clampf(val / 100.0, 0.0, 1.0)
			if is_instance_valid(Events):
				Events.subtitle_bg_opacity_changed.emit(alpha)
			request_preview_subtitle(enable_subs_toggle, preview_duration)
	)

	if is_instance_valid(closed_captions_toggle):
		closed_captions_toggle.toggled.connect(
			func(toggled_on: bool) -> void:
				var current: bool = GlobalSettings.get_setting_bool(
					SettingsSchema.SECTION_ACCESSIBILITY,
					SettingsSchema.KEY_CLOSED_CAPTIONS_ENABLED,
					SettingsSchema.DEFAULT_CLOSED_CAPTIONS_ENABLED
				)
				if current == toggled_on:
					return
				GlobalSettings.save_setting(
					SettingsSchema.SECTION_ACCESSIBILITY,
					SettingsSchema.KEY_CLOSED_CAPTIONS_ENABLED,
					toggled_on
				)
				if is_instance_valid(Events):
					Events.closed_captions_toggled.emit(toggled_on)
				if toggled_on:
					request_preview_closed_caption(closed_captions_toggle, caption_preview_duration)
		)

	if is_instance_valid(caption_filter_option):
		caption_filter_option.item_selected.connect(
			func(index: int) -> void:
				var clamped: int = clampi(index, 0, 1)
				var current: int = GlobalSettings.get_setting_int(
					SettingsSchema.SECTION_ACCESSIBILITY,
					SettingsSchema.KEY_CLOSED_CAPTION_FILTER,
					SettingsSchema.DEFAULT_CLOSED_CAPTION_FILTER
				)
				if current == clamped:
					return
				GlobalSettings.save_setting(
					SettingsSchema.SECTION_ACCESSIBILITY,
					SettingsSchema.KEY_CLOSED_CAPTION_FILTER,
					clamped
				)
				if is_instance_valid(Events):
					Events.closed_caption_filter_changed.emit(clamped)
				request_preview_closed_caption(closed_captions_toggle, caption_preview_duration)
		)

	if is_instance_valid(caption_arrows_toggle):
		caption_arrows_toggle.toggled.connect(
			func(toggled_on: bool) -> void:
				var current: bool = GlobalSettings.get_setting_bool(
					SettingsSchema.SECTION_ACCESSIBILITY,
					SettingsSchema.KEY_CLOSED_CAPTION_ARROWS,
					SettingsSchema.DEFAULT_CLOSED_CAPTION_ARROWS
				)
				if current == toggled_on:
					return
				GlobalSettings.save_setting(
					SettingsSchema.SECTION_ACCESSIBILITY,
					SettingsSchema.KEY_CLOSED_CAPTION_ARROWS,
					toggled_on
				)
				if is_instance_valid(Events):
					Events.closed_caption_arrows_toggled.emit(toggled_on)
				request_preview_closed_caption(closed_captions_toggle, caption_preview_duration)
		)

	var lifecycle_node: Control = _first_valid_control(
		[
			enable_subs_toggle,
			sub_size_slider,
			sub_size_input,
			sub_bg_opacity_slider,
			sub_bg_opacity_input,
			closed_captions_toggle,
			caption_filter_option,
			caption_arrows_toggle,
		]
	)
	if not is_instance_valid(lifecycle_node):
		return

	var on_subtitles_toggled: Callable = func(enabled: bool) -> void:
		sync_subtitles_enabled(enable_subs_toggle, enabled)
	var on_subtitle_size_changed: Callable = func(val: float) -> void:
		sync_subtitle_size(sub_size_slider, sub_size_input, val)
	var on_subtitle_opacity_changed: Callable = func(alpha: float) -> void:
		sync_subtitle_opacity(sub_bg_opacity_slider, sub_bg_opacity_input, alpha)
	var on_closed_captions_toggled: Callable = func(enabled: bool) -> void:
		sync_closed_captions_enabled(closed_captions_toggle, enabled)
	var on_caption_filter_changed: Callable = func(mode: int) -> void:
		sync_caption_filter(caption_filter_option, mode)
	var on_caption_arrows_toggled: Callable = func(enabled: bool) -> void:
		sync_caption_arrows(caption_arrows_toggle, enabled)

	if is_instance_valid(Events):
		Events.subtitles_toggled.connect(on_subtitles_toggled)
		Events.subtitle_size_changed.connect(on_subtitle_size_changed)
		Events.subtitle_bg_opacity_changed.connect(on_subtitle_opacity_changed)
		Events.closed_captions_toggled.connect(on_closed_captions_toggled)
		Events.closed_caption_filter_changed.connect(on_caption_filter_changed)
		Events.closed_caption_arrows_toggled.connect(on_caption_arrows_toggled)

	var on_setting_changed: Callable = func(
		changed_section: String, changed_key: String, value: Variant
	) -> void:
		if changed_section != SettingsSchema.SECTION_ACCESSIBILITY:
			return
		if changed_key == SettingsSchema.KEY_SUBTITLES_ENABLED and value is bool:
			sync_subtitles_enabled(enable_subs_toggle, value as bool)
		elif changed_key == SettingsSchema.KEY_CLOSED_CAPTIONS_ENABLED and value is bool:
			sync_closed_captions_enabled(closed_captions_toggle, value as bool)
		elif changed_key == SettingsSchema.KEY_CLOSED_CAPTION_FILTER and value is int:
			sync_caption_filter(caption_filter_option, value as int)
		elif changed_key == SettingsSchema.KEY_CLOSED_CAPTION_ARROWS and value is bool:
			sync_caption_arrows(caption_arrows_toggle, value as bool)

	if is_instance_valid(GlobalSettings):
		GlobalSettings.setting_changed.connect(on_setting_changed)

	lifecycle_node.tree_exiting.connect(
		func() -> void:
			if is_instance_valid(GlobalSettings):
				if GlobalSettings.setting_changed.is_connected(on_setting_changed):
					GlobalSettings.setting_changed.disconnect(on_setting_changed)
			if is_instance_valid(Events):
				if Events.subtitles_toggled.is_connected(on_subtitles_toggled):
					Events.subtitles_toggled.disconnect(on_subtitles_toggled)
				if Events.subtitle_size_changed.is_connected(on_subtitle_size_changed):
					Events.subtitle_size_changed.disconnect(on_subtitle_size_changed)
				if Events.subtitle_bg_opacity_changed.is_connected(on_subtitle_opacity_changed):
					Events.subtitle_bg_opacity_changed.disconnect(on_subtitle_opacity_changed)
				if Events.closed_captions_toggled.is_connected(on_closed_captions_toggled):
					Events.closed_captions_toggled.disconnect(on_closed_captions_toggled)
				if Events.closed_caption_filter_changed.is_connected(on_caption_filter_changed):
					Events.closed_caption_filter_changed.disconnect(on_caption_filter_changed)
				if Events.closed_caption_arrows_toggled.is_connected(on_caption_arrows_toggled):
					Events.closed_caption_arrows_toggled.disconnect(on_caption_arrows_toggled),
		Object.CONNECT_ONE_SHOT
	)


## Loads the 6 shared subtitle and closed-caption settings from [GlobalSettings] silently.
static func load_shared_subtitle_caption_controls(
	enable_subs_toggle: CheckButton,
	sub_size_slider: HSlider,
	sub_size_input: LineEdit,
	sub_bg_opacity_slider: HSlider,
	sub_bg_opacity_input: LineEdit,
	closed_captions_toggle: CheckButton,
	caption_filter_option: OptionButton,
	caption_arrows_toggle: CheckButton,
	default_subtitles_enabled: bool = SettingsSchema.DEFAULT_SUBTITLES_ENABLED,
	default_sub_size: float = SettingsSchema.DEFAULT_SUBTITLE_SIZE,
	default_sub_bg_opacity: float = SettingsSchema.DEFAULT_SUBTITLE_BG_OPACITY
) -> void:
	if is_instance_valid(enable_subs_toggle):
		var subs_enabled: bool = GlobalSettings.get_setting_bool(
			SettingsSchema.SECTION_ACCESSIBILITY,
			SettingsSchema.KEY_SUBTITLES_ENABLED,
			default_subtitles_enabled
		)
		enable_subs_toggle.set_pressed_no_signal(subs_enabled)

	SettingsSliderBinder.load_slider(
		sub_size_slider,
		sub_size_input,
		SettingsSchema.KEY_SUBTITLE_SIZE,
		default_sub_size,
		SettingsSchema.SECTION_ACCESSIBILITY,
		true
	)
	SettingsSliderBinder.load_slider(
		sub_bg_opacity_slider,
		sub_bg_opacity_input,
		SettingsSchema.KEY_SUBTITLE_BG_OPACITY,
		default_sub_bg_opacity,
		SettingsSchema.SECTION_ACCESSIBILITY,
		true
	)

	if is_instance_valid(closed_captions_toggle):
		var cc_enabled: bool = GlobalSettings.get_setting_bool(
			SettingsSchema.SECTION_ACCESSIBILITY,
			SettingsSchema.KEY_CLOSED_CAPTIONS_ENABLED,
			SettingsSchema.DEFAULT_CLOSED_CAPTIONS_ENABLED
		)
		closed_captions_toggle.set_pressed_no_signal(cc_enabled)

	if is_instance_valid(caption_filter_option):
		var cc_filter: int = GlobalSettings.get_setting_int(
			SettingsSchema.SECTION_ACCESSIBILITY,
			SettingsSchema.KEY_CLOSED_CAPTION_FILTER,
			SettingsSchema.DEFAULT_CLOSED_CAPTION_FILTER
		)
		caption_filter_option.select(clampi(cc_filter, 0, 1))

	if is_instance_valid(caption_arrows_toggle):
		var cc_arrows: bool = GlobalSettings.get_setting_bool(
			SettingsSchema.SECTION_ACCESSIBILITY,
			SettingsSchema.KEY_CLOSED_CAPTION_ARROWS,
			SettingsSchema.DEFAULT_CLOSED_CAPTION_ARROWS
		)
		caption_arrows_toggle.set_pressed_no_signal(cc_arrows)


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


## Resolves the active button key for [param mapping] using a unified fallback policy.
static func resolve_group_button_key(
	mapping: Dictionary[String, Button],
	target_key: String,
	fallback_key: String = "",
	valid_keys: Array[String] = []
) -> String:
	var is_valid_choice: bool = (
		mapping.has(target_key) and (valid_keys.is_empty() or valid_keys.has(target_key))
	)
	if is_valid_choice:
		return target_key
	if not fallback_key.is_empty() and mapping.has(fallback_key):
		return fallback_key
	return ""


## Activates the button matching [param target_key] without firing signals.
static func set_group_button_silent(
	mapping: Dictionary[String, Button], target_key: String, fallback_key: String = ""
) -> void:
	var resolved_key: String = resolve_group_button_key(mapping, target_key, fallback_key)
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
	var effective_fallback: String = (
		fallback_key if (not fallback_key.is_empty() and mapping.has(fallback_key)) else default_val
	)
	var resolved_key: String = resolve_group_button_key(
		mapping, saved, effective_fallback, valid_keys
	)
	set_group_button_silent(mapping, resolved_key, effective_fallback)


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
