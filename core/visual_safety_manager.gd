## Global autoload enforcing centralized visual safety and motion-reduction policies.
## Owns live photosensitivity and reduce-motion state with zero per-frame overhead.
# class_name VisualSafetyManager
extends Node

## Multiplier applied to 3D flash and light energy when photosensitivity mode is active.
const SAFE_FLASH_ENERGY_SCALE: float = 0.25

## Default maximum safe flash energy cap when photosensitivity mode is active.
const SAFE_FLASH_ENERGY_CAP: float = 4.0

## Multiplier applied to screen-space distortion/contrast effects under photosensitivity mode.
const SAFE_SCREEN_EFFECT_SCALE: float = 0.35

## Multiplier applied to camera shake trauma when photosensitivity mode is active.
const SAFE_PHOTOSENSITIVITY_SHAKE_SCALE: float = 0.2

## Multiplier applied to camera shake trauma when reduce-motion mode is active.
const SAFE_REDUCE_MOTION_SHAKE_SCALE: float = 0.0

## Screen filter IDs blocked whenever photosensitivity mode is enabled.
const BLOCKED_SCREEN_FILTERS: Array[String] = ["glitch", "mandelbrot", "psychedelic", "vhs"]

## Global shader parameter mirroring [member photosensitivity_enabled].
const SHADER_PARAM_PHOTOSENSITIVITY: StringName = &"visual_safety_photosensitivity"

## Global shader parameter mirroring [member reduce_motion_enabled].
const SHADER_PARAM_REDUCE_MOTION: StringName = &"visual_safety_reduce_motion"

## Whether photosensitivity protection mode is currently active.
var photosensitivity_enabled: bool = false

## Whether reduce-motion protection mode is currently active.
var reduce_motion_enabled: bool = false


## Loads initial accessibility flags, connects event listeners, and disables per-frame ticks.
func _ready() -> void:
	set_process(false)
	set_physics_process(false)
	sync_from_settings()
	_sync_shader_globals()
	_connect_events()


## Disconnects global [Events] listeners when exiting the scene tree.
func _exit_tree() -> void:
	if not is_instance_valid(Events):
		return
	if Events.photosensitivity_mode_toggled.is_connected(set_photosensitivity_enabled):
		Events.photosensitivity_mode_toggled.disconnect(set_photosensitivity_enabled)
	if Events.reduce_motion_toggled.is_connected(set_reduce_motion_enabled):
		Events.reduce_motion_toggled.disconnect(set_reduce_motion_enabled)


## Reloads live safety flags directly from [GlobalSettings].
func sync_from_settings() -> void:
	if not is_instance_valid(GlobalSettings):
		return
	photosensitivity_enabled = GlobalSettings.get_setting_bool(
		"Accessibility", "photosensitivity", false
	)
	reduce_motion_enabled = GlobalSettings.get_setting_bool("Accessibility", "reduce_motion", false)
	_sync_shader_globals()


## Updates the live photosensitivity state.
func set_photosensitivity_enabled(enabled: bool) -> void:
	photosensitivity_enabled = enabled
	_sync_shader_globals()


## Updates the live reduce-motion state.
func set_reduce_motion_enabled(enabled: bool) -> void:
	reduce_motion_enabled = enabled
	_sync_shader_globals()


## Returns true when photosensitivity protections are active.
func is_photosensitivity_active() -> bool:
	return photosensitivity_enabled


## Returns true when reduce-motion protections are active.
func is_reduce_motion_active() -> bool:
	return reduce_motion_enabled


## Returns false when strobes, rapid flicker, and bounce/blink cycles must be suppressed.
func is_strobe_allowed() -> bool:
	return not photosensitivity_enabled


## Returns false when screen-space motion blur must be disabled under reduce-motion policy.
func is_motion_blur_allowed() -> bool:
	return not reduce_motion_enabled


## Returns false when dynamic sprint FOV shifts must be suppressed under reduce-motion policy.
func is_sprint_fov_allowed() -> bool:
	return not reduce_motion_enabled


## Returns false when procedural camera roll/FOV waves or weapon sway/bobbing must be suppressed.
func is_procedural_sway_allowed() -> bool:
	return not reduce_motion_enabled


## Returns the scalar applied to flash and light energy peaks.
func get_flash_energy_scale() -> float:
	return SAFE_FLASH_ENERGY_SCALE if photosensitivity_enabled else 1.0


## Clamps and scales [param raw_energy] under photosensitivity mode, or returns it unchanged.
func clamp_flash_energy(raw_energy: float, max_safe_energy: float = SAFE_FLASH_ENERGY_CAP) -> float:
	if not photosensitivity_enabled:
		return raw_energy
	return minf(maxf(raw_energy, 0.0) * SAFE_FLASH_ENERGY_SCALE, maxf(max_safe_energy, 0.0))


## Returns the intensity scalar applied to full-screen distortion and contrast shaders.
func get_screen_effect_scale() -> float:
	return SAFE_SCREEN_EFFECT_SCALE if photosensitivity_enabled else 1.0


## Scales [param raw_intensity] by [method get_screen_effect_scale].
func scale_screen_effect(raw_intensity: float) -> float:
	return raw_intensity * get_screen_effect_scale()


## Returns the camera shake scale (0.0 for reduce motion, reduced for photosensitivity, else 1.0).
func get_camera_shake_scale() -> float:
	if reduce_motion_enabled:
		return SAFE_REDUCE_MOTION_SHAKE_SCALE
	if photosensitivity_enabled:
		return SAFE_PHOTOSENSITIVITY_SHAKE_SCALE
	return 1.0


## Returns true if [param filter_name] is blocked under current visual safety policy.
func is_screen_filter_blocked(filter_name: String) -> bool:
	if not photosensitivity_enabled:
		return false
	var clean_name: String = filter_name.strip_edges().to_lower()
	return BLOCKED_SCREEN_FILTERS.has(clean_name)


## Pushes live visual safety flags to global shader uniforms.
func _sync_shader_globals() -> void:
	RenderingServer.global_shader_parameter_set(
		SHADER_PARAM_PHOTOSENSITIVITY, photosensitivity_enabled
	)
	RenderingServer.global_shader_parameter_set(SHADER_PARAM_REDUCE_MOTION, reduce_motion_enabled)


## Connects live accessibility toggle signals from [Events].
func _connect_events() -> void:
	if not is_instance_valid(Events):
		return
	Utilities.safe_connect(Events.photosensitivity_mode_toggled, set_photosensitivity_enabled)
	Utilities.safe_connect(Events.reduce_motion_toggled, set_reduce_motion_enabled)
