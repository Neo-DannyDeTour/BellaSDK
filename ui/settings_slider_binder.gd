## Stateless helper unifying companion HSlider and LineEdit binding, validation, and loading.
class_name SettingsSliderBinder
extends RefCounted

## Commit strategy governing how slider drags and manual text edits persist changes.
enum CommitMode {
	## Throttles commits while MOUSE_BUTTON_LEFT is pressed and saves to GlobalSettings.
	THROTTLED_GLOBAL,
	## Invokes apply callback live on value_changed and saves to GlobalSettings on drag end/text.
	LIVE_DRAG_SAVE_GLOBAL,
	## Snaps manual text input with snappedf and invokes the commit callback immediately.
	IMMEDIATE_CALLBACK,
}


## Formats a numeric slider value preserving integer, one-decimal, or two-decimal rules.
static func format_value(val: float, is_int: bool = false, step_val: float = 0.0) -> String:
	if is_int:
		return str(int(val))
	if is_equal_approx(step_val, 0.1):
		return "%.1f" % val
	return "%.2f" % val


## Connects a companion [HSlider] and [LineEdit] pair using the specified [enum CommitMode].
static func bind_slider(
	slider: HSlider,
	input_box: LineEdit,
	key: String,
	min_val: float,
	max_val: float,
	commit_mode: CommitMode,
	section: String = "Settings",
	is_int: bool = false,
	step_val: float = 0.0,
	apply_cb: Callable = Callable()
) -> void:
	match commit_mode:
		CommitMode.THROTTLED_GLOBAL:
			_bind_throttled_global(
				slider, input_box, key, min_val, max_val, section, is_int, step_val, apply_cb
			)
			_bind_global_setting_sync(
				slider, input_box, section, key, min_val, max_val, is_int, step_val
			)
		CommitMode.LIVE_DRAG_SAVE_GLOBAL:
			_bind_live_drag_save_global(
				slider, input_box, key, min_val, max_val, section, is_int, step_val, apply_cb
			)
			_bind_global_setting_sync(
				slider, input_box, section, key, min_val, max_val, is_int, step_val
			)
		CommitMode.IMMEDIATE_CALLBACK:
			_bind_immediate_callback(
				slider, input_box, min_val, max_val, is_int, step_val, apply_cb
			)


## Reads a float setting from [GlobalSettings] and silently syncs slider and [LineEdit].
static func load_slider(
	slider: HSlider,
	input_box: LineEdit,
	key: String,
	default_val: float,
	section: String = "Settings",
	is_int: bool = false,
	step_val: float = 0.0
) -> void:
	if is_instance_valid(slider):
		var val: float = GlobalSettings.get_setting_float(section, key, default_val)
		slider.set_value_no_signal(val)
		if is_instance_valid(input_box):
			input_box.text = format_value(val, is_int, step_val)


## Subscribes a slider and [LineEdit] pair to [signal GlobalSettings.setting_changed] silently.
static func _bind_global_setting_sync(
	slider: HSlider,
	input_box: LineEdit,
	section: String,
	key: String,
	min_val: float,
	max_val: float,
	is_int: bool,
	step_val: float
) -> void:
	if not is_instance_valid(GlobalSettings):
		return
	var lifecycle_node: Control = (
		(slider as Control) if is_instance_valid(slider) else (input_box as Control)
	)
	if not is_instance_valid(lifecycle_node):
		return

	var on_setting_changed: Callable = func(
		changed_section: String, changed_key: String, value: Variant
	) -> void:
		if changed_section != section or changed_key != key:
			return
		if not (value is float or value is int):
			return
		var float_val: float = clampf(float(value), min_val, max_val)
		if is_instance_valid(slider) and not is_equal_approx(slider.value, float_val):
			slider.set_value_no_signal(float_val)
		if is_instance_valid(input_box) and not input_box.has_focus():
			var formatted: String = format_value(float_val, is_int, step_val)
			if input_box.text != formatted:
				input_box.text = formatted
			input_box.set_meta("pre_focus_text", formatted)

	GlobalSettings.setting_changed.connect(on_setting_changed)
	lifecycle_node.tree_exiting.connect(
		func() -> void:
			if (
				is_instance_valid(GlobalSettings)
				and GlobalSettings.setting_changed.is_connected(on_setting_changed)
			):
				GlobalSettings.setting_changed.disconnect(on_setting_changed),
		Object.CONNECT_ONE_SHOT
	)


## Configures [HSlider] bounds and optional step size.
static func _configure_slider_range(
	slider: HSlider, min_val: float, max_val: float, step_val: float
) -> void:
	slider.min_value = min_val
	slider.max_value = max_val
	if step_val > 0.0:
		slider.step = step_val


## Connects [LineEdit] focus_entered to cache pre_focus_text and select all text.
static func _bind_focus_select(input_box: LineEdit) -> void:
	input_box.select_all_on_focus = true
	input_box.focus_entered.connect(
		func() -> void:
			input_box.set_meta("pre_focus_text", input_box.text)
			input_box.select_all()
	)


## Moves focus back to [param slider] after text submission when valid and focusable.
static func _return_focus_to_slider(slider: HSlider) -> void:
	if (
		is_instance_valid(slider)
		and slider.is_inside_tree()
		and slider.is_visible_in_tree()
		and slider.editable
		and slider.focus_mode != Control.FOCUS_NONE
	):
		slider.grab_focus()


## Saves [param val] to [GlobalSettings] only when unset or different from the stored value.
static func _save_global_if_changed(section: String, key: String, val: float) -> bool:
	var existing: Variant = GlobalSettings.get_setting(section, key, null)
	if (existing is float or existing is int) and is_equal_approx(float(existing), val):
		return false
	GlobalSettings.save_setting(section, key, val)
	return true


## Resolves a [WeakRef] to a valid [HSlider], or null if freed.
static func _resolve_slider(slider_ref: WeakRef) -> HSlider:
	if slider_ref == null:
		return null
	var obj: Variant = slider_ref.get_ref()
	if obj is HSlider and is_instance_valid(obj):
		return obj as HSlider
	return null


## Reads the cached pre_focus_text fallback string safely.
static func _get_pre_focus_fallback(input_box: LineEdit) -> String:
	var raw_fallback: Variant = input_box.get_meta("pre_focus_text", "")
	if raw_fallback is String:
		return raw_fallback
	return str(raw_fallback)


## Binds a slider and [LineEdit] pair with MOUSE_BUTTON_LEFT throttling and GlobalSettings saves.
static func _bind_throttled_global(
	slider: HSlider,
	input_box: LineEdit,
	key: String,
	min_val: float,
	max_val: float,
	section: String,
	is_int: bool,
	step_val: float,
	apply_cb: Callable
) -> void:
	if is_instance_valid(slider):
		_configure_slider_range(slider, min_val, max_val, step_val)
		slider.value_changed.connect(
			func(val: float) -> void:
				if is_instance_valid(input_box) and not input_box.has_focus():
					input_box.text = format_value(val, is_int, step_val)
				if not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
					_commit_throttled_global(section, key, val, apply_cb)
		)
		slider.drag_ended.connect(
			func(changed: bool) -> void:
				if changed:
					print("Player adjusted ", key, " to: ", slider.value)
					_commit_throttled_global(section, key, slider.value, apply_cb)
		)

	if is_instance_valid(input_box):
		_bind_focus_select(input_box)
		var slider_ref: WeakRef = weakref(slider) if is_instance_valid(slider) else null
		input_box.text_submitted.connect(
			func(_txt: String) -> void:
				var bound_slider: HSlider = _resolve_slider(slider_ref)
				_commit_throttled_line_edit(
					bound_slider,
					input_box,
					key,
					min_val,
					max_val,
					section,
					is_int,
					step_val,
					apply_cb
				)
				_return_focus_to_slider(bound_slider)
		)
		input_box.focus_exited.connect(
			func() -> void:
				if not input_box.is_inside_tree():
					return
				_commit_throttled_line_edit(
					_resolve_slider(slider_ref),
					input_box,
					key,
					min_val,
					max_val,
					section,
					is_int,
					step_val,
					apply_cb
				)
		)


## Saves a changed value to [GlobalSettings] and invokes [param apply_cb].
static func _commit_throttled_global(
	section: String, key: String, val: float, apply_cb: Callable
) -> void:
	if _save_global_if_changed(section, key, val) and apply_cb.is_valid():
		apply_cb.call(val)


## Validates, clamps, formats, and commits a throttled [LineEdit] entry.
static func _commit_throttled_line_edit(
	slider: HSlider,
	input_box: LineEdit,
	key: String,
	min_val: float,
	max_val: float,
	section: String,
	is_int: bool,
	step_val: float,
	apply_cb: Callable
) -> void:
	var trimmed: String = input_box.text.strip_edges()
	var fallback: String = _get_pre_focus_fallback(input_box)
	if trimmed.is_empty() or not trimmed.is_valid_float():
		input_box.text = fallback
		return

	var clamped_val: float = clampf(trimmed.to_float(), min_val, max_val)
	var formatted: String = format_value(clamped_val, is_int, step_val)
	input_box.text = formatted
	input_box.set_meta("pre_focus_text", formatted)

	if is_instance_valid(slider):
		slider.set_value_no_signal(clamped_val)

	_commit_throttled_global(section, key, clamped_val, apply_cb)


## Binds a slider and [LineEdit] with live callbacks and release/non-drag GlobalSettings saves.
static func _bind_live_drag_save_global(
	slider: HSlider,
	input_box: LineEdit,
	key: String,
	min_val: float,
	max_val: float,
	section: String,
	is_int: bool,
	step_val: float,
	apply_cb: Callable
) -> void:
	if is_instance_valid(slider):
		_configure_slider_range(slider, min_val, max_val, step_val)
		var is_dragging: Array[bool] = [false]
		slider.drag_started.connect(func() -> void: is_dragging[0] = true)
		slider.value_changed.connect(
			func(val: float) -> void:
				if is_instance_valid(input_box) and not input_box.has_focus():
					input_box.text = format_value(val, is_int, step_val)
				if apply_cb.is_valid():
					apply_cb.call(val)
				if not is_dragging[0] and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
					_save_global_if_changed(section, key, val)
		)
		slider.drag_ended.connect(
			func(changed: bool) -> void:
				is_dragging[0] = false
				if changed:
					if _save_global_if_changed(section, key, slider.value):
						print("SettingsSliderBinder: Saved ", key, " -> ", slider.value)
		)

	if is_instance_valid(input_box):
		_bind_focus_select(input_box)
		var slider_ref: WeakRef = weakref(slider) if is_instance_valid(slider) else null
		input_box.text_submitted.connect(
			func(txt: String) -> void:
				var bound_slider: HSlider = _resolve_slider(slider_ref)
				_commit_live_drag_line_edit(
					bound_slider,
					input_box,
					txt,
					key,
					min_val,
					max_val,
					section,
					is_int,
					step_val,
					apply_cb
				)
				_return_focus_to_slider(bound_slider)
		)
		input_box.focus_exited.connect(
			func() -> void:
				if not input_box.is_inside_tree():
					return
				_commit_live_drag_line_edit(
					_resolve_slider(slider_ref),
					input_box,
					input_box.text,
					key,
					min_val,
					max_val,
					section,
					is_int,
					step_val,
					apply_cb
				)
		)


## Validates, clamps, formats, and commits a live-drag [LineEdit] entry without duplicate saves.
static func _commit_live_drag_line_edit(
	slider: HSlider,
	input_box: LineEdit,
	raw_text: String,
	key: String,
	min_val: float,
	max_val: float,
	section: String,
	is_int: bool,
	step_val: float,
	apply_cb: Callable
) -> void:
	var trimmed: String = raw_text.strip_edges()
	var fallback: String = _get_pre_focus_fallback(input_box)
	if trimmed.is_empty() or not trimmed.is_valid_float():
		input_box.text = fallback
		return

	var clamped_val: float = clampf(trimmed.to_float(), min_val, max_val)
	var formatted: String = format_value(clamped_val, is_int, step_val)
	input_box.text = formatted
	input_box.set_meta("pre_focus_text", formatted)

	var slider_changed: bool = (
		not is_instance_valid(slider) or not is_equal_approx(slider.value, clamped_val)
	)
	if is_instance_valid(slider):
		slider.set_value_no_signal(clamped_val)

	var saved: bool = _save_global_if_changed(section, key, clamped_val)
	if saved:
		print("SettingsSliderBinder: Manually entered ", key, " -> ", clamped_val)
	if (slider_changed or saved) and apply_cb.is_valid():
		apply_cb.call(clamped_val)


## Binds a slider and [LineEdit] pair with snapped text validation and immediate callbacks.
static func _bind_immediate_callback(
	slider: HSlider,
	input_box: LineEdit,
	min_val: float,
	max_val: float,
	is_int: bool,
	step_val: float,
	apply_cb: Callable
) -> void:
	if is_instance_valid(slider):
		_configure_slider_range(slider, min_val, max_val, step_val)
		slider.value_changed.connect(
			func(val: float) -> void:
				if is_instance_valid(input_box) and not input_box.has_focus():
					input_box.text = format_value(val, is_int, step_val)
				if apply_cb.is_valid():
					apply_cb.call(val)
		)

	if is_instance_valid(input_box):
		_bind_focus_select(input_box)
		var slider_ref: WeakRef = weakref(slider) if is_instance_valid(slider) else null
		input_box.text_submitted.connect(
			func(_text: String) -> void:
				var bound_slider: HSlider = _resolve_slider(slider_ref)
				_commit_immediate_line_edit(
					bound_slider, input_box, min_val, max_val, is_int, step_val, apply_cb, false
				)
				_return_focus_to_slider(bound_slider)
		)
		input_box.focus_exited.connect(
			func() -> void:
				if not input_box.is_inside_tree():
					return
				_commit_immediate_line_edit(
					_resolve_slider(slider_ref),
					input_box,
					min_val,
					max_val,
					is_int,
					step_val,
					apply_cb,
					true
				)
		)


## Validates, clamps, snaps, and commits an immediate-callback [LineEdit] entry.
static func _commit_immediate_line_edit(
	slider: HSlider,
	input_box: LineEdit,
	min_val: float,
	max_val: float,
	is_int: bool,
	step_val: float,
	apply_cb: Callable,
	only_if_changed: bool = false
) -> void:
	var trimmed: String = input_box.text.strip_edges()
	var fallback: String = _get_pre_focus_fallback(input_box)
	if trimmed.is_empty() or not trimmed.is_valid_float():
		input_box.text = fallback
		return

	var clamped: float = clampf(trimmed.to_float(), min_val, max_val)
	if step_val > 0.0:
		clamped = snappedf(clamped, step_val)
	var formatted: String = format_value(clamped, is_int, step_val)
	input_box.text = formatted
	input_box.set_meta("pre_focus_text", formatted)
	var slider_changed: bool = (
		not is_instance_valid(slider) or not is_equal_approx(slider.value, clamped)
	)
	if is_instance_valid(slider):
		slider.set_value_no_signal(clamped)
	if (not only_if_changed or slider_changed) and apply_cb.is_valid():
		apply_cb.call(clamped)
