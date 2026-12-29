## Shared base class for full-screen shader overlays gated by [VisualSafetyManager].
## Centralizes [ColorRect] setup, [ShaderMaterial] caching, tween cleanup,
## [Events] signal tracking, and photosensitivity intensity scaling.
class_name ScreenEffectOverlay
extends ColorRect

## Shader uniform identifier for overall screen effect intensity [0.0, 1.0].
const PARAM_INTENSITY: StringName = &"intensity"

## Active [Tween] driving overlay transitions and decay envelopes.
var _tween: Tween = null

## Cached [ShaderMaterial] bound to this overlay [ColorRect].
var _shader_mat: ShaderMaterial = null

## Tracked [Events] signal names connected by this overlay for automatic cleanup.
var _connected_event_signals: Array[StringName] = []

## Tracked [Callable] handlers paired with [member _connected_event_signals].
var _connected_event_callables: Array[Callable] = []


## Kills active tweens and disconnects tracked [Events] signals on tree exit.
func _exit_tree() -> void:
	_kill_tween()
	_disconnect_tracked_events()


## Initializes overlay layout, idle tick disabling, visibility, and shader material binding.
func _init_overlay(
	default_shader: Shader = null,
	apply_full_rect: bool = true,
	error_context: String = "ScreenEffectOverlay"
) -> void:
	if apply_full_rect:
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_process(false)
	set_physics_process(false)
	visible = false
	_ensure_shader_material(default_shader)
	assert(is_instance_valid(_shader_mat), "%s requires a ShaderMaterial." % error_context)
	_set_intensity(0.0)


## Ensures [member _shader_mat] references a valid [ShaderMaterial], creating a fallback when
## [param default_shader] is provided.
func _ensure_shader_material(default_shader: Shader = null) -> void:
	if is_instance_valid(_shader_mat):
		return
	if material is ShaderMaterial:
		var existing_mat: ShaderMaterial = material as ShaderMaterial
		if default_shader == null:
			_shader_mat = existing_mat
			return
		if existing_mat.shader == default_shader or is_instance_valid(existing_mat.shader):
			_shader_mat = existing_mat
			return
	if default_shader != null:
		_shader_mat = ShaderMaterial.new()
		_shader_mat.shader = default_shader
		material = _shader_mat


## Returns whether strobes and rapid flashes are allowed under [VisualSafetyManager].
func _is_strobe_allowed() -> bool:
	if is_instance_valid(VisualSafetyManager):
		return VisualSafetyManager.is_strobe_allowed()
	return true


## Returns whether reduce-motion protections are currently active in [VisualSafetyManager].
func _is_reduce_motion_active() -> bool:
	if is_instance_valid(VisualSafetyManager):
		return VisualSafetyManager.is_reduce_motion_active()
	return false


## Returns whether high-frequency screen jitter is allowed under [VisualSafetyManager].
func _is_jitter_allowed() -> bool:
	return _is_strobe_allowed() and not _is_reduce_motion_active()


## Returns the active screen-effect intensity multiplier from [VisualSafetyManager].
func _get_screen_effect_scale() -> float:
	if is_instance_valid(VisualSafetyManager):
		return VisualSafetyManager.get_screen_effect_scale()
	return 1.0


## Scales [param raw_intensity] by the active visual safety multiplier and clamps to [0.0, 1.0].
func _scale_intensity(raw_intensity: float) -> float:
	return clampf(raw_intensity * _get_screen_effect_scale(), 0.0, 1.0)


## Kills any active tween and creates a new [Tween] bound to this overlay.
func _reset_tween() -> Tween:
	_tween = Utilities.reset_tween(self, _tween)
	return _tween


## Safely kills the active tween and clears [member _tween].
func _kill_tween() -> void:
	Utilities.safe_kill_tween(_tween)
	_tween = null


## Sets the shader intensity uniform directly on [member _shader_mat].
func _set_intensity(value: float) -> void:
	if is_instance_valid(_shader_mat):
		_shader_mat.set_shader_parameter(PARAM_INTENSITY, value)


## Connects [param signal_name] on [Events] to [param callable] and tracks it for cleanup.
func _connect_event(signal_name: StringName, callable: Callable) -> void:
	if not is_instance_valid(Events) or not Events.has_signal(signal_name):
		return
	if not callable.is_valid():
		return
	Utilities.safe_connect(Signal(Events, signal_name), callable)
	for i: int in range(_connected_event_signals.size()):
		if _connected_event_signals[i] == signal_name and _connected_event_callables[i] == callable:
			return
	_connected_event_signals.append(signal_name)
	_connected_event_callables.append(callable)


## Disconnects all tracked [Events] signal connections and clears the tracking lists.
func _disconnect_tracked_events() -> void:
	if is_instance_valid(Events):
		for i: int in range(_connected_event_signals.size()):
			var signal_name: StringName = _connected_event_signals[i]
			var callable: Callable = _connected_event_callables[i]
			if Events.has_signal(signal_name) and Events.is_connected(signal_name, callable):
				Events.disconnect(signal_name, callable)
	_connected_event_signals.clear()
	_connected_event_callables.clear()
