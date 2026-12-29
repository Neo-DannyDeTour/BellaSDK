## Full-screen HL2 Episode Two Advisor psychic attack distortion controller.
## Attach directly to a full-screen [ColorRect] with [code]advisor_psychic.gdshader[/code].
# class_name AdvisorPsychicEffect
extends ScreenEffectOverlay

## Emitted when a psychic pulse animation finishes and returns to idle state.
signal pulse_finished

## Preloaded Advisor psychic distortion screen-space shader.
const ADVISOR_SHADER: Shader = preload("res://vfx/advisor_psychic.gdshader")

## Shader uniform identifier for radial zoom blur focal UV coordinates.
const PARAM_CENTER_UV: StringName = &"center_uv"

## Shader uniform identifier for high-frequency psychic tremor UV jitter.
const PARAM_JITTER_AMOUNT: StringName = &"jitter_amount"

## Default screen-center UV coordinate for radial blur origin.
const DEFAULT_CENTER: Vector2 = Vector2(0.5, 0.5)

## Default UV jitter amount restored when both visual safety modes are off.
const DEFAULT_JITTER_AMOUNT: float = 0.008

var _default_jitter_amount: float = DEFAULT_JITTER_AMOUNT


## Validates shader material assignment, connects [Events], and disables idle processing.
func _ready() -> void:
	_init_overlay(ADVISOR_SHADER, true, "AdvisorPsychicEffect")
	var raw_jitter: Variant = _shader_mat.get_shader_parameter(PARAM_JITTER_AMOUNT)
	if raw_jitter is float or raw_jitter is int:
		_default_jitter_amount = float(raw_jitter)
	_shader_mat.set_shader_parameter(PARAM_CENTER_UV, DEFAULT_CENTER)
	_sync_jitter_parameter()
	_connect_signals()


## Triggers a psychic attack wave that spikes rapidly and decays over [param duration].
func trigger_psychic_pulse(duration: float = 1.2, peak: float = 1.0) -> void:
	var strobe_allowed: bool = _is_strobe_allowed()
	var safe_duration: float = maxf(duration, 0.1)
	var safe_peak: float = _scale_intensity(peak)
	print(
		"AdvisorPsychicEffect: pulse triggered (duration=", safe_duration, ", peak=", safe_peak, ")"
	)
	_ensure_shader_material(ADVISOR_SHADER)
	if not is_instance_valid(_shader_mat):
		return
	_sync_jitter_parameter()

	visible = true
	if not is_instance_valid(_reset_tween()):
		return
	var attack_ratio: float = 0.15 if strobe_allowed else 0.35
	var decay_ratio: float = 1.0 - attack_ratio
	var attack_trans: Tween.TransitionType = (
		Tween.TRANS_EXPO if strobe_allowed else Tween.TRANS_SINE
	)
	_tween.tween_method(_set_intensity, 0.0, safe_peak, safe_duration * attack_ratio).set_trans(
		attack_trans
	)
	_tween.tween_method(_set_intensity, safe_peak, 0.0, safe_duration * decay_ratio).set_trans(
		Tween.TRANS_SINE
	)
	_tween.tween_callback(_on_effect_finished)


## Anchors focal UV to [param source_node] and triggers a psychic pulse wave.
func trigger_psychic_pulse_from_node(
	source_node: Node3D, duration: float = 1.2, peak: float = 1.0
) -> void:
	if is_instance_valid(source_node):
		set_source_world_pos(source_node.global_position)
	else:
		_ensure_shader_material(ADVISOR_SHADER)
		if is_instance_valid(_shader_mat):
			_shader_mat.set_shader_parameter(PARAM_CENTER_UV, DEFAULT_CENTER)
	trigger_psychic_pulse(duration, peak)


## Sets sustained psychic distortion [param intensity] directly or hides when zero.
func set_sustained_intensity(intensity: float) -> void:
	_ensure_shader_material(ADVISOR_SHADER)
	if not is_instance_valid(_shader_mat):
		return
	_kill_tween()
	_sync_jitter_parameter()
	var clamped: float = _scale_intensity(intensity)
	print("AdvisorPsychicEffect: sustained intensity set -> ", clamped)
	if clamped <= 0.001:
		_set_intensity(0.0)
		_shader_mat.set_shader_parameter(PARAM_CENTER_UV, DEFAULT_CENTER)
		visible = false
	else:
		visible = true
		_set_intensity(clamped)


## Updates psychic distortion intensity using squared proximity between player and source.
func set_intensity_from_distance(
	player_pos: Vector3, source_pos: Vector3, max_radius: float
) -> void:
	var max_radius_sq: float = max_radius * max_radius
	var dist_sq: float = player_pos.distance_squared_to(source_pos)
	if dist_sq >= max_radius_sq or max_radius_sq <= 0.0:
		_set_intensity(0.0)
		visible = false
		return

	_kill_tween()
	_sync_jitter_parameter()

	var weight: float = 1.0 - (dist_sq / max_radius_sq)
	visible = true
	_set_intensity(_scale_intensity(weight))


## Projects a 3D world position to screen UV to anchor the radial blur focal point.
func set_source_world_pos(world_pos: Vector3) -> void:
	_ensure_shader_material(ADVISOR_SHADER)
	if not is_instance_valid(_shader_mat):
		return
	var vp: Viewport = get_viewport()
	if vp == null:
		return
	var cam: Camera3D = vp.get_camera_3d()
	if cam == null or cam.is_position_behind(world_pos):
		_shader_mat.set_shader_parameter(PARAM_CENTER_UV, DEFAULT_CENTER)
		return

	var screen_pos: Vector2 = cam.unproject_position(world_pos)
	var vp_size: Vector2 = vp.get_visible_rect().size
	if vp_size.x <= 0.0 or vp_size.y <= 0.0:
		return

	var uv: Vector2 = (screen_pos / vp_size).clamp(Vector2.ZERO, Vector2.ONE)
	_shader_mat.set_shader_parameter(PARAM_CENTER_UV, uv)


## Connects global [Events] signals for psychic pulse and sustained distortion requests.
func _connect_signals() -> void:
	_connect_event(&"advisor_psychic_pulse_requested", _on_pulse_requested)
	_connect_event(&"advisor_psychic_pulse_from_requested", _on_pulse_from_requested)
	_connect_event(&"advisor_psychic_intensity_requested", set_sustained_intensity)
	_connect_event(&"photosensitivity_mode_toggled", _on_visual_safety_toggled)
	_connect_event(&"reduce_motion_toggled", _on_visual_safety_toggled)


## Handles [signal Events.advisor_psychic_pulse_requested] with UV center, duration, and peak.
func _on_pulse_requested(
	duration: float = 1.2, peak: float = 1.0, center_uv: Vector2 = DEFAULT_CENTER
) -> void:
	_ensure_shader_material(ADVISOR_SHADER)
	if is_instance_valid(_shader_mat):
		_shader_mat.set_shader_parameter(
			PARAM_CENTER_UV, center_uv.clamp(Vector2.ZERO, Vector2.ONE)
		)
	trigger_psychic_pulse(duration, peak)


## Handles [signal Events.advisor_psychic_pulse_from_requested] projecting 3D node position.
func _on_pulse_from_requested(
	source_node: Node3D, duration: float = 1.2, peak: float = 1.0
) -> void:
	trigger_psychic_pulse_from_node(source_node, duration, peak)


## Disables node visibility when pulse finishes to stop screen-copy overhead.
func _on_effect_finished() -> void:
	visible = false
	if is_instance_valid(_shader_mat):
		_shader_mat.set_shader_parameter(PARAM_CENTER_UV, DEFAULT_CENTER)
	pulse_finished.emit()
	if is_instance_valid(Events):
		Events.advisor_psychic_pulse_finished.emit()


## Syncs [constant PARAM_JITTER_AMOUNT] to 0.0 when photosensitivity or reduce-motion is active.
func _sync_jitter_parameter() -> void:
	if not is_instance_valid(_shader_mat):
		return
	var safe_jitter: float = _default_jitter_amount if _is_jitter_allowed() else 0.0
	_shader_mat.set_shader_parameter(PARAM_JITTER_AMOUNT, safe_jitter)


## Updates shader jitter immediately when visual safety settings toggle live.
func _on_visual_safety_toggled(_enabled: bool) -> void:
	_sync_jitter_parameter()
