## Unit tests for [VisualSafetyManager], boot restoration, and hazard controller guards.
class_name TestVisualSafetyManager
extends GutTest

const CAMERA_CONTROLLER_SCRIPT: GDScript = preload("res://player/camera_controller.gd")
const EXTENDED_CAMERA_SCRIPT: GDScript = preload("res://player/camera_3d.gd")
const HARSH_CONTRAST_SCRIPT: GDScript = preload("res://ui/harsh_contrast_effect.gd")
const ADVISOR_PSYCHIC_SCRIPT: GDScript = preload("res://ui/advisor_psychic_effect.gd")
const ROAR_SCREEN_EFFECT_SCRIPT: GDScript = preload("res://ui/roar_screen_effect.gd")
const CONTROL_EXPLOSION_SCRIPT: GDScript = preload("res://vfx/effects/control_explosion.gd")

var _saved_photosensitivity: bool = false
var _saved_reduce_motion: bool = false


## Saves original accessibility flags and resets [VisualSafetyManager] before each test.
func before_each() -> void:
	_saved_photosensitivity = GlobalSettings.get_setting_bool(
		"Accessibility", "photosensitivity", false
	)
	_saved_reduce_motion = GlobalSettings.get_setting_bool("Accessibility", "reduce_motion", false)
	VisualSafetyManager.set_photosensitivity_enabled(false)
	VisualSafetyManager.set_reduce_motion_enabled(false)
	PostProcessLayer.set_screen_filter("off")


## Restores original accessibility settings and clears test state after each test.
func after_each() -> void:
	GlobalSettings.save_setting("Accessibility", "photosensitivity", _saved_photosensitivity)
	GlobalSettings.save_setting("Accessibility", "reduce_motion", _saved_reduce_motion)
	VisualSafetyManager.set_photosensitivity_enabled(false)
	VisualSafetyManager.set_reduce_motion_enabled(false)
	PostProcessLayer.set_screen_filter("off")


## Verifies default policy values and zero per-frame processing overhead on [VisualSafetyManager].
func test_visual_safety_manager_defaults() -> void:
	assert_true(is_instance_valid(VisualSafetyManager))
	assert_false(VisualSafetyManager.is_processing())
	assert_false(VisualSafetyManager.is_physics_processing())
	assert_false(VisualSafetyManager.is_photosensitivity_active())
	assert_false(VisualSafetyManager.is_reduce_motion_active())
	assert_true(VisualSafetyManager.is_strobe_allowed())
	assert_almost_eq(VisualSafetyManager.get_flash_energy_scale(), 1.0, 0.001)
	assert_almost_eq(VisualSafetyManager.clamp_flash_energy(30.0), 30.0, 0.001)
	assert_almost_eq(VisualSafetyManager.get_screen_effect_scale(), 1.0, 0.001)
	assert_almost_eq(VisualSafetyManager.scale_screen_effect(0.8), 0.8, 0.001)
	assert_almost_eq(VisualSafetyManager.get_camera_shake_scale(), 1.0, 0.001)
	assert_false(VisualSafetyManager.is_screen_filter_blocked("glitch"))
	assert_false(VisualSafetyManager.is_screen_filter_blocked("psychedelic"))
	assert_false(VisualSafetyManager.is_screen_filter_blocked("vhs"))


## Verifies policy helpers clamp flashes, disable strobes, and block filters when toggled live.
func test_live_toggle_updates_policy_helpers() -> void:
	Events.photosensitivity_mode_toggled.emit(true)

	assert_true(VisualSafetyManager.is_photosensitivity_active())
	assert_false(VisualSafetyManager.is_strobe_allowed())
	assert_almost_eq(
		VisualSafetyManager.get_flash_energy_scale(),
		VisualSafetyManager.SAFE_FLASH_ENERGY_SCALE,
		0.001
	)
	assert_almost_eq(
		VisualSafetyManager.clamp_flash_energy(30.0),
		VisualSafetyManager.SAFE_FLASH_ENERGY_CAP,
		0.001
	)
	assert_almost_eq(VisualSafetyManager.clamp_flash_energy(8.0), 2.0, 0.001)
	assert_almost_eq(
		VisualSafetyManager.get_screen_effect_scale(),
		VisualSafetyManager.SAFE_SCREEN_EFFECT_SCALE,
		0.001
	)
	assert_almost_eq(
		VisualSafetyManager.get_camera_shake_scale(),
		VisualSafetyManager.SAFE_PHOTOSENSITIVITY_SHAKE_SCALE,
		0.001
	)
	assert_true(VisualSafetyManager.is_screen_filter_blocked("glitch"))
	assert_true(VisualSafetyManager.is_screen_filter_blocked("PSYCHEDELIC"))
	assert_true(VisualSafetyManager.is_screen_filter_blocked("vhs"))
	assert_false(VisualSafetyManager.is_screen_filter_blocked("toon"))

	Events.reduce_motion_toggled.emit(true)
	assert_true(VisualSafetyManager.is_reduce_motion_active())
	assert_almost_eq(VisualSafetyManager.get_camera_shake_scale(), 0.0, 0.001)


## Verifies [GlobalSettings._apply_boot_settings] restores and broadcasts safety flags on boot.
func test_global_settings_boot_restores_accessibility_flags() -> void:
	GlobalSettings.save_setting("Accessibility", "photosensitivity", true)
	GlobalSettings.save_setting("Accessibility", "reduce_motion", true)
	VisualSafetyManager.set_photosensitivity_enabled(false)
	VisualSafetyManager.set_reduce_motion_enabled(false)

	watch_signals(Events)
	GlobalSettings.call(&"_apply_boot_settings")

	assert_signal_emitted_with_parameters(Events, "photosensitivity_mode_toggled", [true])
	assert_signal_emitted_with_parameters(Events, "reduce_motion_toggled", [true])
	assert_true(VisualSafetyManager.is_photosensitivity_active())
	assert_true(VisualSafetyManager.is_reduce_motion_active())


## Verifies [PostProcessLayer] blocks unsafe filters and immediately clears active ones on toggle.
func test_post_process_layer_blocks_and_clears_unsafe_filters() -> void:
	PostProcessLayer.set_screen_filter("glitch")
	assert_true(PostProcessLayer.screen_filter_rect.visible)
	assert_eq(PostProcessLayer.active_screen_filter, "glitch")

	Events.photosensitivity_mode_toggled.emit(true)
	assert_false(PostProcessLayer.screen_filter_rect.visible)
	assert_eq(PostProcessLayer.active_screen_filter, "off")

	PostProcessLayer.set_screen_filter("psychedelic")
	assert_false(PostProcessLayer.screen_filter_rect.visible)
	assert_eq(PostProcessLayer.active_screen_filter, "off")

	PostProcessLayer.set_screen_filter("vhs")
	assert_false(PostProcessLayer.screen_filter_rect.visible)
	assert_eq(PostProcessLayer.active_screen_filter, "off")

	PostProcessLayer.set_screen_filter("toon")
	assert_true(PostProcessLayer.screen_filter_rect.visible)
	assert_eq(PostProcessLayer.active_screen_filter, "toon")


## Verifies [ExtendedCamera3D] scales/stops shake and halts active trauma when safety toggles on.
func test_extended_camera_shake_respects_visual_safety() -> void:
	var cam: ExtendedCamera3D = EXTENDED_CAMERA_SCRIPT.new() as ExtendedCamera3D
	cam.is_player_camera = true
	add_child_autofree(cam)

	Events.screenshake_requested.emit(4.0, 1.0)
	assert_almost_eq(float(cam.get(&"_amplitude")), 4.0, 0.001)
	assert_almost_eq(float(cam.get(&"_trauma")), 1.0, 0.001)

	Events.photosensitivity_mode_toggled.emit(true)
	assert_almost_eq(float(cam.get(&"_trauma")), 0.0, 0.001)
	assert_almost_eq(float(cam.get(&"_amplitude")), 0.0, 0.001)

	Events.screenshake_requested.emit(4.0, 1.0)
	assert_almost_eq(
		float(cam.get(&"_amplitude")),
		4.0 * VisualSafetyManager.SAFE_PHOTOSENSITIVITY_SHAKE_SCALE,
		0.001
	)

	Events.reduce_motion_toggled.emit(true)
	assert_almost_eq(float(cam.get(&"_trauma")), 0.0, 0.001)

	Events.screenshake_requested.emit(4.0, 1.0)
	assert_almost_eq(float(cam.get(&"_trauma")), 0.0, 0.001)
	assert_almost_eq(float(cam.get(&"_amplitude")), 0.0, 0.001)


## Verifies [CameraController] updates [member CameraController.reduce_motion] live on signal.
func test_camera_controller_updates_reduce_motion_live() -> void:
	var ctrl: CameraController = CAMERA_CONTROLLER_SCRIPT.new() as CameraController
	add_child_autofree(ctrl)

	Events.reduce_motion_toggled.emit(true)
	assert_true(ctrl.reduce_motion)

	Events.reduce_motion_toggled.emit(false)
	assert_false(ctrl.reduce_motion)


## Verifies console photosensitivity command persists to [GlobalSettings] and updates manager.
func test_console_photosensitivity_command_persists_setting() -> void:
	var host: CanvasLayer = CanvasLayer.new()
	add_child_autofree(host)
	var context: ConsoleContext = ConsoleContext.new(host, {})
	var settings_commands: ConsoleSettingsCommands = ConsoleSettingsCommands.new(context)

	settings_commands._cmd_photosensitivity(PackedStringArray(["on"]))
	assert_true(GlobalSettings.get_setting_bool("Accessibility", "photosensitivity", false))
	assert_true(VisualSafetyManager.is_photosensitivity_active())

	settings_commands._cmd_photosensitivity(PackedStringArray(["off"]))
	assert_false(GlobalSettings.get_setting_bool("Accessibility", "photosensitivity", false))
	assert_false(VisualSafetyManager.is_photosensitivity_active())


## Verifies [ControlExplosion] decays light smoothly without sin flicker under photosensitivity.
func test_control_explosion_smooth_light_decay_under_photosensitivity() -> void:
	var explosion: Node3D = CONTROL_EXPLOSION_SCRIPT.new() as Node3D
	var light: OmniLight3D = OmniLight3D.new()
	explosion.add_child(light)
	add_child_autofree(explosion)
	explosion.set(&"_blast_light", light)

	Events.photosensitivity_mode_toggled.emit(true)
	explosion.call(&"_update_shockwave_and_light", 0.0)
	var expected_peak: float = VisualSafetyManager.clamp_flash_energy(14.0)
	assert_almost_eq(light.light_energy, expected_peak, 0.001)

	explosion.call(&"_update_shockwave_and_light", 0.5)
	var expected_mid: float = lerpf(expected_peak, 0.0, 0.25)
	assert_almost_eq(light.light_energy, expected_mid, 0.001)


## Verifies [HarshContrastEffect] and [AdvisorPsychicEffect] scale intensity under photosensitivity.
func test_screen_effect_intensity_clamping_under_photosensitivity() -> void:
	var harsh: ColorRect = HARSH_CONTRAST_SCRIPT.new() as ColorRect
	var psychic: ColorRect = ADVISOR_PSYCHIC_SCRIPT.new() as ColorRect
	add_child_autofree(harsh)
	add_child_autofree(psychic)

	Events.photosensitivity_mode_toggled.emit(true)

	harsh.call(&"set_sustained_intensity", 1.0, 0.45)
	var harsh_mat: ShaderMaterial = harsh.material as ShaderMaterial
	assert_almost_eq(
		float(harsh_mat.get_shader_parameter(&"intensity")),
		VisualSafetyManager.SAFE_SCREEN_EFFECT_SCALE,
		0.001
	)
	assert_almost_eq(float(harsh_mat.get_shader_parameter(&"flash_boost")), 0.0, 0.001)

	psychic.call(&"set_sustained_intensity", 1.0)
	var psychic_mat: ShaderMaterial = psychic.material as ShaderMaterial
	assert_almost_eq(
		float(psychic_mat.get_shader_parameter(&"intensity")),
		VisualSafetyManager.SAFE_SCREEN_EFFECT_SCALE,
		0.001
	)

	psychic.call(&"set_intensity_from_distance", Vector3.ZERO, Vector3(10.0, 0.0, 0.0), 20.0)
	assert_true(psychic.visible)
	assert_almost_eq(
		float(psychic_mat.get_shader_parameter(&"intensity")),
		0.75 * VisualSafetyManager.SAFE_SCREEN_EFFECT_SCALE,
		0.001
	)

	var roar: ColorRect = ROAR_SCREEN_EFFECT_SCRIPT.new() as ColorRect
	var roar_mat: ShaderMaterial = ShaderMaterial.new()
	roar.material = roar_mat
	add_child_autofree(roar)

	roar.call(&"_on_monster_roared", 0.5)
	assert_true(roar.visible)
	var roar_tween: Tween = roar.get(&"_tween") as Tween
	assert_not_null(roar_tween)
	roar_tween.custom_step(0.26)
	assert_almost_eq(
		float(roar_mat.get_shader_parameter(&"intensity")),
		VisualSafetyManager.SAFE_SCREEN_EFFECT_SCALE,
		0.001
	)
