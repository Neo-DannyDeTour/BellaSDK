## Full-screen HL2-style harsh black-and-white dream sequence contrast controller.
## Attach directly to a full-screen [ColorRect] with [code]harsh_contrast_transition.gdshader[/code]
# class_name HarshContrastEffect
extends ScreenEffectOverlay

## Emitted when a contrast transition pulse finishes and returns to idle state.
signal pulse_finished

## Preloaded harsh contrast transition screen-space shader.
const CONTRAST_SHADER: Shader = preload("res://vfx/harsh_contrast_transition.gdshader")

## Shader uniform identifier for luminance cutoff threshold [0.0, 1.0].
const PARAM_THRESHOLD: StringName = &"threshold"

## Shader uniform identifier for transition edge softness band.
const PARAM_SOFTNESS: StringName = &"softness"

## Shader uniform identifier for high-frequency jitter shake strength.
const PARAM_JITTER: StringName = &"jitter_strength"

## Shader uniform identifier for white boost flash during peak pulse.
const PARAM_FLASH_BOOST: StringName = &"flash_boost"

## Default UV jitter strength restored when both visual safety modes are off.
const DEFAULT_JITTER_STRENGTH: float = 0.005

var _default_jitter_strength: float = DEFAULT_JITTER_STRENGTH


## Validates shader material assignment, connects [Events], and disables idle processing.
func _ready() -> void:
	_init_overlay(CONTRAST_SHADER, true, "HarshContrastEffect")
	var raw_jitter: Variant = _shader_mat.get_shader_parameter(PARAM_JITTER)
	if raw_jitter is float or raw_jitter is int:
		_default_jitter_strength = float(raw_jitter)
	_shader_mat.set_shader_parameter(PARAM_THRESHOLD, 0.45)
	_shader_mat.set_shader_parameter(PARAM_SOFTNESS, 0.04)
	_shader_mat.set_shader_parameter(PARAM_FLASH_BOOST, 0.0)
	_sync_jitter_parameter()
	_connect_signals()


## Triggers a dynamic harsh contrast pulse that flashes in and decays smoothly.
func trigger_contrast_pulse(
	duration: float = 1.4,
	peak: float = 1.0,
	target_threshold: float = 0.45,
	peak_flash: float = 0.3
) -> void:
	var strobe_allowed: bool = _is_strobe_allowed()
	var safe_duration: float = maxf(duration, 0.1)
	var safe_peak: float = _scale_intensity(peak)
	var safe_threshold: float = clampf(target_threshold, 0.0, 1.0)
	var safe_flash: float = clampf(peak_flash, 0.0, 1.0) if strobe_allowed else 0.0
	print(
		"HarshContrastEffect: pulse triggered (duration=",
		safe_duration,
		", peak=",
		safe_peak,
		", threshold=",
		safe_threshold,
		")"
	)
	_ensure_shader_material(CONTRAST_SHADER)
	if not is_instance_valid(_shader_mat):
		return

	_shader_mat.set_shader_parameter(PARAM_THRESHOLD, safe_threshold)
	_sync_jitter_parameter()
	if safe_flash <= 0.001:
		_set_flash_boost(0.0)
	visible = true
	if not is_instance_valid(_reset_tween()):
		return

	var in_time: float = safe_duration * (0.2 if strobe_allowed else 0.35)
	var out_time: float = safe_duration * (0.8 if strobe_allowed else 0.65)
	var attack_trans: Tween.TransitionType = (
		Tween.TRANS_EXPO if strobe_allowed else Tween.TRANS_SINE
	)

	_tween.set_parallel(true)
	_tween.tween_method(_set_intensity, 0.0, safe_peak, in_time).set_trans(attack_trans)
	if safe_flash > 0.001:
		_tween.tween_method(_set_flash_boost, 0.0, safe_flash, in_time).set_trans(Tween.TRANS_QUAD)

	var seq_tween: Tween = _tween.chain()
	seq_tween.set_parallel(true)
	seq_tween.tween_method(_set_intensity, safe_peak, 0.0, out_time).set_trans(Tween.TRANS_SINE)
	if safe_flash > 0.001:
		seq_tween.tween_method(_set_flash_boost, safe_flash, 0.0, out_time * 0.5).set_trans(
			Tween.TRANS_QUAD
		)

	_tween.chain().tween_callback(_on_effect_finished)


## Sets sustained harsh contrast intensity directly without tweening.
func set_sustained_intensity(
	intensity: float, custom_threshold: float = 0.45, custom_softness: float = 0.04
) -> void:
	var clamped: float = _scale_intensity(intensity)
	print("HarshContrastEffect: sustained intensity set -> ", clamped)
	_ensure_shader_material(CONTRAST_SHADER)
	if not is_instance_valid(_shader_mat):
		return

	_kill_tween()

	_shader_mat.set_shader_parameter(PARAM_THRESHOLD, clampf(custom_threshold, 0.0, 1.0))
	_shader_mat.set_shader_parameter(PARAM_SOFTNESS, clampf(custom_softness, 0.001, 0.5))
	_shader_mat.set_shader_parameter(PARAM_FLASH_BOOST, 0.0)
	_sync_jitter_parameter()
	_set_intensity(clamped)
	visible = clamped > 0.001


## Connects global [Events] signals for harsh contrast pulse and sustained requests.
func _connect_signals() -> void:
	_connect_event(&"harsh_contrast_pulse_requested", _on_pulse_requested)
	_connect_event(&"harsh_contrast_intensity_requested", _on_intensity_requested)
	_connect_event(&"photosensitivity_mode_toggled", _on_visual_safety_toggled)
	_connect_event(&"reduce_motion_toggled", _on_visual_safety_toggled)


## Handles [signal Events.harsh_contrast_pulse_requested].
func _on_pulse_requested(
	duration: float = 1.4,
	peak: float = 1.0,
	target_threshold: float = 0.45,
	peak_flash: float = 0.3
) -> void:
	trigger_contrast_pulse(duration, peak, target_threshold, peak_flash)


## Handles [signal Events.harsh_contrast_intensity_requested].
func _on_intensity_requested(
	intensity: float, custom_threshold: float = 0.45, custom_softness: float = 0.04
) -> void:
	set_sustained_intensity(intensity, custom_threshold, custom_softness)


## Sets the shader flash boost uniform directly.
func _set_flash_boost(value: float) -> void:
	if is_instance_valid(_shader_mat):
		_shader_mat.set_shader_parameter(PARAM_FLASH_BOOST, value)


## Syncs [constant PARAM_JITTER] to 0.0 when photosensitivity or reduce-motion is active.
func _sync_jitter_parameter() -> void:
	if not is_instance_valid(_shader_mat):
		return
	var safe_jitter: float = _default_jitter_strength if _is_jitter_allowed() else 0.0
	_shader_mat.set_shader_parameter(PARAM_JITTER, safe_jitter)


## Updates shader jitter immediately when visual safety settings toggle live.
func _on_visual_safety_toggled(_enabled: bool) -> void:
	_sync_jitter_parameter()


## Disables node visibility when pulse finishes to eliminate screen-copy overhead.
func _on_effect_finished() -> void:
	visible = false
	pulse_finished.emit()
	if is_instance_valid(Events):
		Events.harsh_contrast_pulse_finished.emit()
