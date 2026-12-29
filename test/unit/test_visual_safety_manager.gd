## Unit tests for [VisualSafetyManager], boot restoration, and hazard controller guards.
class_name TestVisualSafetyManager
extends GutTest

const CAMERA_CONTROLLER_SCRIPT: GDScript = preload("res://player/camera_controller.gd")
const EXTENDED_CAMERA_SCRIPT: GDScript = preload("res://player/camera_3d.gd")
const HARSH_CONTRAST_SCRIPT: GDScript = preload("res://ui/harsh_contrast_effect.gd")
const ADVISOR_PSYCHIC_SCRIPT: GDScript = preload("res://ui/advisor_psychic_effect.gd")
const ROAR_SCREEN_EFFECT_SCRIPT: GDScript = preload("res://ui/roar_screen_effect.gd")
const CONTROL_EXPLOSION_SCRIPT: GDScript = preload("res://vfx/effects/control_explosion.gd")
const POWERED_LIGHT_SCRIPT: GDScript = preload("res://environment/powered_light_3d.gd")
const ENEMY_IMP_SCRIPT: GDScript = preload("res://enemies/imp/imp.gd")
const EXPLOSION_CRYSIS_SCRIPT: GDScript = preload("res://scenes/vfx/explosion_crysis.gd")
const SMOKE_EXPLOSION_SCRIPT: GDScript = preload("res://vfx/smoke_explosion.gd")
const TRIPMINE_SCRIPT: GDScript = preload("res://enemies/tripmine.gd")
const LIGHTNING_ORB_SCRIPT: GDScript = preload("res://environment/lightning_orb.gd")
const VOLUMETRIC_FIRE_SCRIPT: GDScript = preload("res://enemies/fire.gd")
const TORCH_SCRIPT: GDScript = preload("res://environment/torch.gd")
const FIRE_FLIPBOOK_SCRIPT: GDScript = preload("res://vfx/fire_flipbook_emitter.gd")
const GAS_LEAK_SCRIPT: GDScript = preload("res://vfx/gas_leak_emitter.gd")
const DRUNK_EFFECT_SCRIPT: GDScript = preload("res://player/drunk_effect.gd")
const WEAPON_ANIMATOR_SCRIPT: GDScript = preload("res://player/weapon_procedural_animator.gd")
const SIGNAL_ROCKET_WEAPON_SCRIPT: GDScript = preload(
	"res://weapons/signal_rocket/signal_rocket_weapon.gd"
)
const SIGNAL_ROCKET_PROJECTILE_SCRIPT: GDScript = preload(
	"res://weapons/signal_rocket/signal_rocket_projectile.gd"
)
const FLASHLIGHT_CONTROLLER_SCRIPT: GDScript = preload("res://player/flashlight_controller.gd")
const BURNING_METRO_TRAIN_SCRIPT: GDScript = preload(
	"res://props/burning_train/burning_metro_train.gd"
)
const ROTATING_LAMP_SCRIPT: GDScript = preload("res://environment/rotating_lamp.gd")
const HIGHLIGHT_COMPONENT_SCRIPT: GDScript = preload("res://environment/highlight_component.gd")
const SCREEN_EFFECTS_MANAGER_SCRIPT: GDScript = preload("res://ui/screen_effects_manager.gd")
const PLAYER_STATUS_HUD_SCRIPT: GDScript = preload("res://ui/player_status_hud.gd")
const ARGON_CITADEL_CORE_SCRIPT: GDScript = preload(
	"res://environment/argon_citadel_core/argon_citadel_core.gd"
)
const PRESSURIZED_FIRE_JET_SCRIPT: GDScript = preload(
	"res://vfx/pressurized_fire_jet/pressurized_fire_jet.gd"
)
const RIBBON_WALL_SCRIPT: GDScript = preload("res://environment/ribbon_wall.gd")
const LIGHTNING_MANAGER_SCRIPT: GDScript = preload("res://environment/lightning_manager.gd")

## Required high-frequency shaders verified to load cleanly and declare the global safety uniform.
const GUARDED_SAFETY_SHADER_PATHS: Array[String] = [
	"res://vfx/unlit_outline_material.gdshader",
	"res://environment/lightning_orb.gdshader",
	"res://environment/lightning_orb_arc.gdshader",
	"res://environment/electrified_floor.gdshader",
	"res://vfx/imp/imp_lightning_line.gdshader",
	"res://vfx/imp/imp_lightning_circle.gdshader",
	"res://vfx/chapter_text_neon.gdshader",
	"res://vfx/chapter_text_glitch.gdshader",
	"res://vfx/chapter_text_hologram.gdshader",
	"res://vfx/chapter_text_vhs.gdshader",
	"res://vfx/pressurized_fire_jet/pressurized_fire_jet.gdshader",
	"res://environment/argon_citadel_core/argon_citadel_energy.gdshader",
	"res://environment/lightning_manager.gdshader",
	"res://interactables/indicator_led.gdshader",
	"res://ui/electricityvignette.gdshader",
	"res://ui/anime_speed_lines.gdshader",
	"res://vfx/pulsing_border.gdshader",
	"res://vfx/harsh_contrast_transition.gdshader",
	"res://vfx/advisor_psychic.gdshader",
	"res://vfx/mandelbrot.gdshader",
]

## Shaders required to guard against both photosensitivity and reduce-motion global uniforms.
const DUAL_FLAG_SAFETY_SHADER_PATHS: Array[String] = [
	"res://vfx/pulsing_border.gdshader",
	"res://vfx/harsh_contrast_transition.gdshader",
	"res://vfx/advisor_psychic.gdshader",
	"res://vfx/mandelbrot.gdshader",
]

## Explicitly reviewed shaders matching TIME/oscillation patterns that are either benign
## low-frequency ambient motion or already blocked/scaled by their runtime controller.
const EXEMPT_SAFE_MOTION_SHADERS: Dictionary[String, String] = {
	"res://environment/argon_citadel_core/argon_citadel_corona.gdshader":
	"4s cycle driven by ArgonCitadelCore instance uniform",
	"res://environment/argon_citadel_core/argon_citadel_corona_waves.gdshader":
	"slow radial wave driven by ArgonCitadelCore",
	"res://environment/argon_citadel_core/argon_citadel_heat_wave.gdshader":
	"slow thermal shimmer driven by ArgonCitadelCore",
	"res://environment/argon_citadel_core/argon_citadel_inner_core.gdshader":
	"4s cycle driven by ArgonCitadelCore instance uniform",
	"res://environment/argon_citadel_core/argon_citadel_outer_shell.gdshader":
	"slow harmonic vertex wobble on reactor shell",
	"res://environment/flag_waving.gdshader": "low-frequency ambient cloth wave",
	"res://environment/grain.gdshader": "subtle film grain post-process overlay",
	"res://interactables/energy_bar.gdshader": "small diegetic meter empty pulse",
	"res://interactables/wind_cable.gdshader": "ambient wind cable sway",
	"res://shaders/health_dispenser_screen.gdshader":
	"small diegetic wall dispenser monitor scanline",
	"res://shaders/roar_distortion.gdshader":
	"intensity scaled by RoarScreenEffect via VisualSafetyManager",
	"res://shaders/wanted_screen.gdshader": "diegetic monitor status indicator",
	"res://ui/claw_fire_outline.gdshader": "subtle UI flame border contour",
	"res://ui/menu_chapter_screen.gdshader": "low-frequency menu backdrop pan",
	"res://ui/setting_row_hover.gdshader": "subtle UI row hover ripple",
	"res://vfx/80sfantasy.gdshader": "optional stylized film grain screen filter",
	"res://vfx/90anime.gdshader": "optional stylized film grain screen filter",
	"res://vfx/OuterLiquidShell.gdshader": "slow liquid vertex deformation",
	"res://vfx/argon_lightning_strike.gdshader":
	"controlled by ArgonLightningController with VisualSafetyManager",
	"res://vfx/aurora_borealis.gdshader": "slow ambient sky aurora ribbons",
	"res://vfx/censor_mosaic.gdshader": "localized mosaic privacy shader",
	"res://vfx/chapter_text_liquid.gdshader": "slow liquid wave chapter title",
	"res://vfx/circle_equalizer.gdshader": "slow decorative audio equalizer ring",
	"res://vfx/fire.gdshader": "spatial raymarch sample jitter without strobe",
	"res://vfx/fire_punchy.gdshader": "low-frequency stylized flame shader",
	"res://vfx/glitch.gdshader":
	"blocked by PostProcessLayer and ScreenEffectsManager in photosensitivity mode",
	"res://vfx/handdrawn.gdshader": "optional stylized boil screen filter",
	"res://vfx/hex_shield.gdshader": "low-frequency shield hex ripple",
	"res://vfx/moebius.gdshader": "optional stylized ink screen filter",
	"res://vfx/nightvision.gdshader": "subtle nightvision sensor grain",
	"res://vfx/phys_magnet.gdshader": "low-frequency magnet field ripple",
	"res://vfx/psychedelic.gdshader": "blocked by PostProcessLayer in photosensitivity mode",
	"res://vfx/splat.gdshader": "slow organic splat motion",
	"res://vfx/vhs.gdshader": "blocked by PostProcessLayer in photosensitivity mode",
	"res://vfx/water_effects_overlay.gdshader": "ambient raindrop and underwater refraction wave",
}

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
	assert_true(VisualSafetyManager.is_motion_blur_allowed())
	assert_true(VisualSafetyManager.is_sprint_fov_allowed())
	assert_true(VisualSafetyManager.is_procedural_sway_allowed())
	assert_almost_eq(VisualSafetyManager.get_flash_energy_scale(), 1.0, 0.001)
	assert_almost_eq(VisualSafetyManager.clamp_flash_energy(30.0), 30.0, 0.001)
	assert_almost_eq(VisualSafetyManager.get_screen_effect_scale(), 1.0, 0.001)
	assert_almost_eq(VisualSafetyManager.scale_screen_effect(0.8), 0.8, 0.001)
	assert_almost_eq(VisualSafetyManager.get_camera_shake_scale(), 1.0, 0.001)
	assert_false(VisualSafetyManager.is_screen_filter_blocked("glitch"))
	assert_false(VisualSafetyManager.is_screen_filter_blocked("mandelbrot"))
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
	assert_true(VisualSafetyManager.is_screen_filter_blocked("mandelbrot"))
	assert_true(VisualSafetyManager.is_screen_filter_blocked("PSYCHEDELIC"))
	assert_true(VisualSafetyManager.is_screen_filter_blocked("vhs"))
	assert_false(VisualSafetyManager.is_screen_filter_blocked("toon"))

	Events.reduce_motion_toggled.emit(true)
	assert_true(VisualSafetyManager.is_reduce_motion_active())
	assert_false(VisualSafetyManager.is_motion_blur_allowed())
	assert_false(VisualSafetyManager.is_sprint_fov_allowed())
	assert_false(VisualSafetyManager.is_procedural_sway_allowed())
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

	PostProcessLayer.set_screen_filter("mandelbrot")
	assert_false(PostProcessLayer.screen_filter_rect.visible)
	assert_eq(PostProcessLayer.active_screen_filter, "off")

	PostProcessLayer.set_screen_filter("psychedelic")
	assert_false(PostProcessLayer.screen_filter_rect.visible)
	assert_eq(PostProcessLayer.active_screen_filter, "off")

	PostProcessLayer.set_screen_filter("vhs")
	assert_false(PostProcessLayer.screen_filter_rect.visible)
	assert_eq(PostProcessLayer.active_screen_filter, "off")

	Events.photosensitivity_mode_toggled.emit(false)
	PostProcessLayer.set_screen_filter("mandelbrot")
	assert_true(PostProcessLayer.screen_filter_rect.visible)
	assert_eq(PostProcessLayer.active_screen_filter, "mandelbrot")

	Events.photosensitivity_mode_toggled.emit(true)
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
	assert_almost_eq(float(harsh_mat.get_shader_parameter(&"jitter_strength")), 0.0, 0.001)

	psychic.call(&"set_sustained_intensity", 1.0)
	var psychic_mat: ShaderMaterial = psychic.material as ShaderMaterial
	assert_almost_eq(
		float(psychic_mat.get_shader_parameter(&"intensity")),
		VisualSafetyManager.SAFE_SCREEN_EFFECT_SCALE,
		0.001
	)
	assert_almost_eq(float(psychic_mat.get_shader_parameter(&"jitter_amount")), 0.0, 0.001)

	psychic.call(&"set_intensity_from_distance", Vector3.ZERO, Vector3(10.0, 0.0, 0.0), 20.0)
	assert_true(psychic.visible)
	assert_almost_eq(
		float(psychic_mat.get_shader_parameter(&"intensity")),
		0.75 * VisualSafetyManager.SAFE_SCREEN_EFFECT_SCALE,
		0.001
	)
	assert_almost_eq(float(psychic_mat.get_shader_parameter(&"jitter_amount")), 0.0, 0.001)

	# Turning photosensitivity off restores jitter; enabling reduce-motion zeroes it again.
	Events.photosensitivity_mode_toggled.emit(false)
	assert_gt(float(harsh_mat.get_shader_parameter(&"jitter_strength")), 0.0)
	assert_gt(float(psychic_mat.get_shader_parameter(&"jitter_amount")), 0.0)

	Events.reduce_motion_toggled.emit(true)
	assert_almost_eq(float(harsh_mat.get_shader_parameter(&"jitter_strength")), 0.0, 0.001)
	assert_almost_eq(float(psychic_mat.get_shader_parameter(&"jitter_amount")), 0.0, 0.001)

	harsh.call(&"trigger_contrast_pulse", 0.5, 1.0, 0.45, 0.3)
	assert_almost_eq(float(harsh_mat.get_shader_parameter(&"jitter_strength")), 0.0, 0.001)
	psychic.call(&"trigger_psychic_pulse", 0.5, 1.0)
	assert_almost_eq(float(psychic_mat.get_shader_parameter(&"jitter_amount")), 0.0, 0.001)

	Events.reduce_motion_toggled.emit(false)
	Events.photosensitivity_mode_toggled.emit(true)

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


## Verifies [PoweredLight3D] pauses flicker and restores steady energy on live toggle.
func test_powered_light_pauses_strobe_and_holds_steady_energy() -> void:
	var fixture: PoweredLight3D = _build_powered_light(
		PoweredLight3D.FlickerPreset.FAST_STROBE, 3.0, 4.5
	)
	fixture.set(&"_is_on_screen", true)
	fixture.call(&"_update_process_state")
	assert_true(fixture.is_processing())

	fixture.light.light_energy = 0.0
	var bulb_mat: BaseMaterial3D = fixture.get(&"_bulb_material") as BaseMaterial3D
	if is_instance_valid(bulb_mat):
		bulb_mat.emission_energy_multiplier = 0.0

	Events.photosensitivity_mode_toggled.emit(true)
	assert_false(fixture.is_processing())
	assert_almost_eq(fixture.light.light_energy, 3.0, 0.001)
	if is_instance_valid(bulb_mat):
		assert_almost_eq(bulb_mat.emission_energy_multiplier, 4.5, 0.001)

	Events.photosensitivity_mode_toggled.emit(false)
	assert_true(fixture.is_processing())


## Verifies [EnemyImp] restores flickered lights, skips strobes, and clamps aim-beam emission.
func test_enemy_imp_guards_nearby_lights_and_aim_beam_emission() -> void:
	var fixture: PoweredLight3D = _build_powered_light(
		PoweredLight3D.FlickerPreset.NORMAL, 2.0, 2.0
	)
	var imp: EnemyImp = ENEMY_IMP_SCRIPT.new() as EnemyImp
	add_child_autofree(imp)
	imp.global_position = Vector3.ZERO
	fixture.global_position = Vector3(1.0, 0.0, 0.0)

	imp.call(&"_update_nearby_lights")
	assert_ne(fixture.flicker_preset, PoweredLight3D.FlickerPreset.NORMAL)

	imp.set(&"_aim_locked", true)
	imp.call(&"_update_aim_beam_visual", Vector3.ZERO, Vector3(0.0, 0.0, -5.0), true)
	var beam_mat: StandardMaterial3D = imp.get(&"_aim_beam_mat") as StandardMaterial3D
	assert_almost_eq(beam_mat.emission_energy_multiplier, 10.0, 0.001)

	Events.photosensitivity_mode_toggled.emit(true)
	assert_eq(fixture.flicker_preset, PoweredLight3D.FlickerPreset.NORMAL)
	assert_almost_eq(
		beam_mat.emission_energy_multiplier, VisualSafetyManager.clamp_flash_energy(10.0), 0.001
	)

	imp.call(&"_update_nearby_lights")
	assert_eq(fixture.flicker_preset, PoweredLight3D.FlickerPreset.NORMAL)


## Verifies [ControlExplosion.detonate] clamps blast light energy on initial frame 0.
func test_control_explosion_detonate_clamps_initial_frame_energy() -> void:
	var explosion: ControlExplosion = CONTROL_EXPLOSION_SCRIPT.new() as ControlExplosion
	explosion.auto_detonate_on_ready = false
	add_child_autofree(explosion)

	Events.photosensitivity_mode_toggled.emit(true)
	explosion.detonate()
	var blast_light: OmniLight3D = explosion.get(&"_blast_light") as OmniLight3D
	assert_almost_eq(blast_light.light_energy, VisualSafetyManager.clamp_flash_energy(14.0), 0.001)


## Verifies [ExplosionCrysis], [SmokeExplosionVfx], [TripMine], and lightning orb clamp flashes.
func test_3d_vfx_scripts_clamp_initial_flash_energy() -> void:
	Events.photosensitivity_mode_toggled.emit(true)

	var crysis: ExplosionCrysis = _build_explosion_crysis()
	crysis.explode()
	assert_almost_eq(
		crysis.detonation_flash.light_energy,
		VisualSafetyManager.clamp_flash_energy(ExplosionCrysis.FLASH_PEAK_ENERGY),
		0.001
	)

	var smoke: SmokeExplosionVfx = _build_smoke_explosion()
	smoke.call(&"_trigger_flash", false)
	var smoke_light: OmniLight3D = smoke.get(&"_flash_light") as OmniLight3D
	assert_almost_eq(
		smoke_light.light_energy,
		VisualSafetyManager.clamp_flash_energy(SmokeExplosionVfx.FLASH_PEAK_ENERGY),
		0.001
	)

	var mine: TripMine = _build_tripmine()
	mine.call(&"_trigger_explosion_effects")
	assert_almost_eq(
		mine.explosion_light.light_energy, VisualSafetyManager.clamp_flash_energy(8.0), 0.001
	)

	var orb: Node3D = LIGHTNING_ORB_SCRIPT.new() as Node3D
	add_child_autofree(orb)
	var orb_light: OmniLight3D = orb.get(&"_orb_light") as OmniLight3D
	assert_almost_eq(orb_light.light_energy, VisualSafetyManager.clamp_flash_energy(5.0), 0.001)
	orb.call(&"trigger_strike", Vector3(1.0, 0.0, 0.0), Vector3.UP)
	var impact_light: OmniLight3D = orb.get(&"_impact_light") as OmniLight3D
	assert_almost_eq(impact_light.light_energy, VisualSafetyManager.clamp_flash_energy(8.5), 0.001)


## Verifies [VolumetricFire], [Torch], and [FireFlipbookEmitter] pause flicker and resume live.
func test_flame_flicker_loops_pause_and_resume_on_photosensitivity_toggle() -> void:
	var fire: VolumetricFire = VOLUMETRIC_FIRE_SCRIPT.new() as VolumetricFire
	var fire_light: OmniLight3D = OmniLight3D.new()
	fire.add_child(fire_light)
	fire.fire_light = fire_light
	fire.base_light_energy = 2.7
	fire.enable_flicker = true
	add_child_autofree(fire)
	assert_true(fire.is_processing())

	var torch: Torch = _build_torch(1.6)
	torch.is_equipped = true
	torch.call(&"_sync_process_state")
	assert_true(torch.is_processing())

	var flipbook: FireFlipbookEmitter = _build_fire_flipbook(2.4)
	flipbook.set(&"_is_visible_on_screen", true)
	flipbook.call(&"_schedule_next_flicker")
	var active_tween: Tween = flipbook.get(&"_flicker_tween") as Tween
	assert_true(is_instance_valid(active_tween) and active_tween.is_valid())

	fire_light.light_energy = 0.5
	var torch_light: OmniLight3D = torch.get(&"_light") as OmniLight3D
	torch_light.light_energy = 0.3
	var flipbook_light: OmniLight3D = flipbook.get(&"_light") as OmniLight3D
	flipbook_light.light_energy = 0.4

	Events.photosensitivity_mode_toggled.emit(true)
	assert_false(fire.is_processing())
	assert_almost_eq(fire_light.light_energy, 2.7, 0.001)
	assert_false(torch.is_processing())
	assert_almost_eq(torch_light.light_energy, 1.6, 0.001)
	var paused_tween: Tween = flipbook.get(&"_flicker_tween") as Tween
	assert_false(is_instance_valid(paused_tween) and paused_tween.is_valid())
	assert_almost_eq(flipbook_light.light_energy, 2.4, 0.001)

	Events.photosensitivity_mode_toggled.emit(false)
	assert_true(fire.is_processing())
	assert_true(torch.is_processing())
	var resumed_tween: Tween = flipbook.get(&"_flicker_tween") as Tween
	assert_true(is_instance_valid(resumed_tween) and resumed_tween.is_valid())


## Verifies [DrunkEffect] restores camera baseline on Reduce Motion and scales distortion.
func test_drunk_effect_respects_reduce_motion_and_photosensitivity() -> void:
	var cam: Camera3D = Camera3D.new()
	cam.fov = 75.0
	cam.rotation.z = 0.0
	add_child_autofree(cam)

	var drunk: CanvasLayer = DRUNK_EFFECT_SCRIPT.new() as CanvasLayer
	var rect: ColorRect = ColorRect.new()
	var mat: ShaderMaterial = ShaderMaterial.new()
	var shader: Shader = Shader.new()
	shader.code = (
		"shader_type canvas_item;\n"
		+ "uniform float intensity = 0.0;\n"
		+ "void fragment() { COLOR = vec4(intensity); }\n"
	)
	mat.shader = shader
	rect.material = mat
	drunk.add_child(rect)
	drunk.set(&"post_rect", rect)
	drunk.set(&"target_camera", cam)
	add_child_autofree(drunk)

	drunk.call(&"transition_intensity", 1.0, 0.0)
	assert_true(drunk.is_processing())
	drunk.call(&"_process", 0.35)
	assert_ne(cam.rotation.z, 0.0)

	Events.reduce_motion_toggled.emit(true)
	assert_false(drunk.is_processing())
	assert_almost_eq(cam.rotation.z, 0.0, 0.001)
	assert_almost_eq(cam.fov, 75.0, 0.001)

	Events.photosensitivity_mode_toggled.emit(true)
	assert_almost_eq(
		float(mat.get_shader_parameter(&"intensity")),
		VisualSafetyManager.SAFE_SCREEN_EFFECT_SCALE,
		0.001
	)


## Verifies [WeaponProceduralAnimator] zeroes sway/bob under Reduce Motion while keeping actions.
func test_weapon_procedural_animator_respects_reduce_motion() -> void:
	var player: CharacterBody3D = CharacterBody3D.new()
	player.add_to_group(&"player")
	add_child_autofree(player)

	var anim: WeaponProceduralAnimator = WEAPON_ANIMATOR_SCRIPT.new() as WeaponProceduralAnimator
	player.add_child(anim)
	anim.set(&"_mouse_delta", Vector2(40.0, -30.0))
	anim._process(0.1)
	assert_true((anim.get(&"_current_sway_rot") as Vector3).length() > 0.0001)

	Events.reduce_motion_toggled.emit(true)
	assert_almost_eq((anim.get(&"_current_sway_rot") as Vector3).length(), 0.0, 0.0001)
	assert_almost_eq((anim.get(&"_current_sway_pos") as Vector3).length(), 0.0, 0.0001)
	assert_almost_eq((anim.get(&"_current_bob_pos") as Vector3).length(), 0.0, 0.0001)
	assert_almost_eq((anim.get(&"_current_bob_rot") as Vector3).length(), 0.0, 0.0001)

	anim.set(&"_mouse_delta", Vector2(50.0, 50.0))
	anim._process(0.1)
	assert_almost_eq(anim.position.distance_to(anim.rest_position), 0.0, 0.0001)
	assert_almost_eq(anim.rotation.distance_to(anim.rest_rotation), 0.0, 0.0001)

	assert_true(anim.inspect())
	assert_eq(anim.state, WeaponProceduralAnimator.AnimationState.INSPECTING)
	assert_true(anim.play_reload(0.4))
	assert_eq(anim.state, WeaponProceduralAnimator.AnimationState.RELOADING)


## Verifies [ExtendedCamera3D] hides and blocks motion blur when Reduce Motion is active.
func test_extended_camera_motion_blur_respects_reduce_motion() -> void:
	var cam: ExtendedCamera3D = EXTENDED_CAMERA_SCRIPT.new() as ExtendedCamera3D
	cam.is_player_camera = true
	add_child_autofree(cam)

	cam.set_motion_blur_strength(0.75)
	assert_true(cam.motion_blur_layer.visible)
	var blur_mat: ShaderMaterial = cam.get(&"_motion_blur_material") as ShaderMaterial
	assert_almost_eq(float(blur_mat.get_shader_parameter(&"motion_blur_strength")), 0.75, 0.001)

	Events.reduce_motion_toggled.emit(true)
	assert_false(cam.motion_blur_layer.visible)
	assert_almost_eq(float(blur_mat.get_shader_parameter(&"motion_blur_strength")), 0.0, 0.001)

	cam.set_motion_blur_strength(0.9)
	assert_false(cam.motion_blur_layer.visible)
	assert_almost_eq(float(blur_mat.get_shader_parameter(&"motion_blur_strength")), 0.0, 0.001)


## Verifies [CameraController] holds [member CameraController.base_fov] under Reduce Motion.
func test_camera_controller_suppresses_sprint_fov_under_reduce_motion() -> void:
	var ctrl: CameraController = CAMERA_CONTROLLER_SCRIPT.new() as CameraController
	var cam: Camera3D = Camera3D.new()
	cam.fov = 75.0
	ctrl.add_child(cam)
	ctrl.camera = cam
	add_child_autofree(ctrl)

	ctrl.base_fov = 75.0
	ctrl.sprint_fov = 88.0
	ctrl.disable_sprint_fov = false

	ctrl.call(&"_update_fov", 0.1, true, true, Vector2(0.0, 1.0))
	assert_almost_eq(ctrl.target_fov, 88.0, 0.001)

	Events.reduce_motion_toggled.emit(true)
	ctrl.call(&"_update_fov", 0.1, true, true, Vector2(0.0, 1.0))
	assert_almost_eq(ctrl.target_fov, 75.0, 0.001)


## Verifies [VisualSafetyManager] syncs global shader parameters on boot and live toggles.
func test_global_shader_parameters_sync_on_boot_and_live_toggles() -> void:
	var globals_list: PackedStringArray = RenderingServer.global_shader_parameter_get_list()
	assert_true(globals_list.has(String(VisualSafetyManager.SHADER_PARAM_PHOTOSENSITIVITY)))
	assert_true(globals_list.has(String(VisualSafetyManager.SHADER_PARAM_REDUCE_MOTION)))
	assert_eq(
		RenderingServer.global_shader_parameter_get_type(
			VisualSafetyManager.SHADER_PARAM_PHOTOSENSITIVITY
		),
		RenderingServer.GLOBAL_VAR_TYPE_BOOL
	)
	assert_eq(
		RenderingServer.global_shader_parameter_get_type(
			VisualSafetyManager.SHADER_PARAM_REDUCE_MOTION
		),
		RenderingServer.GLOBAL_VAR_TYPE_BOOL
	)

	_assert_global_shader_bool(VisualSafetyManager.SHADER_PARAM_PHOTOSENSITIVITY, false)
	_assert_global_shader_bool(VisualSafetyManager.SHADER_PARAM_REDUCE_MOTION, false)

	Events.photosensitivity_mode_toggled.emit(true)
	assert_true(VisualSafetyManager.is_photosensitivity_active())
	_assert_global_shader_bool(VisualSafetyManager.SHADER_PARAM_PHOTOSENSITIVITY, true)

	Events.reduce_motion_toggled.emit(true)
	assert_true(VisualSafetyManager.is_reduce_motion_active())
	_assert_global_shader_bool(VisualSafetyManager.SHADER_PARAM_REDUCE_MOTION, true)

	GlobalSettings.save_setting("Accessibility", "photosensitivity", false)
	GlobalSettings.save_setting("Accessibility", "reduce_motion", false)
	VisualSafetyManager.sync_from_settings()
	assert_false(VisualSafetyManager.is_photosensitivity_active())
	assert_false(VisualSafetyManager.is_reduce_motion_active())
	_assert_global_shader_bool(VisualSafetyManager.SHADER_PARAM_PHOTOSENSITIVITY, false)
	_assert_global_shader_bool(VisualSafetyManager.SHADER_PARAM_REDUCE_MOTION, false)


## Verifies [SignalRocketWeapon] stops flare strobing and clamps energy under photosensitivity.
func test_signal_rocket_weapon_guards_flare_strobe_and_toggles_live() -> void:
	var weapon: SignalRocketWeapon = SIGNAL_ROCKET_WEAPON_SCRIPT.new() as SignalRocketWeapon
	var light: OmniLight3D = OmniLight3D.new()
	weapon.add_child(light)
	weapon.flare_light = light
	add_child_autofree(weapon)

	weapon.call(&"_set_flare_active", true)
	var active_tween: Tween = weapon.get(&"_flicker_tween") as Tween
	assert_true(is_instance_valid(active_tween) and active_tween.is_valid())

	Events.photosensitivity_mode_toggled.emit(true)
	var stopped_tween: Tween = weapon.get(&"_flicker_tween") as Tween
	assert_false(is_instance_valid(stopped_tween) and stopped_tween.is_valid())
	assert_almost_eq(
		light.light_energy,
		VisualSafetyManager.clamp_flash_energy(SignalRocketWeapon.FLARE_ENERGY_MIN),
		0.001
	)

	Events.photosensitivity_mode_toggled.emit(false)
	var resumed_tween: Tween = weapon.get(&"_flicker_tween") as Tween
	assert_true(is_instance_valid(resumed_tween) and resumed_tween.is_valid())


## Verifies [SignalRocketProjectile] stops flare strobing and clamps energy under photosensitivity.
func test_signal_rocket_projectile_guards_flare_strobe_and_toggles_live() -> void:
	var projectile: SignalRocketProjectile = (
		SIGNAL_ROCKET_PROJECTILE_SCRIPT.new() as SignalRocketProjectile
	)
	var light: OmniLight3D = OmniLight3D.new()
	projectile.add_child(light)
	projectile.flare_light = light
	add_child_autofree(projectile)

	var active_tween: Tween = projectile.get(&"_light_tween") as Tween
	assert_true(is_instance_valid(active_tween) and active_tween.is_valid())

	Events.photosensitivity_mode_toggled.emit(true)
	var stopped_tween: Tween = projectile.get(&"_light_tween") as Tween
	assert_false(is_instance_valid(stopped_tween) and stopped_tween.is_valid())
	assert_almost_eq(
		light.light_energy,
		VisualSafetyManager.clamp_flash_energy(SignalRocketProjectile.FLARE_ENERGY_MIN),
		0.001
	)

	Events.photosensitivity_mode_toggled.emit(false)
	var resumed_tween: Tween = projectile.get(&"_light_tween") as Tween
	assert_true(is_instance_valid(resumed_tween) and resumed_tween.is_valid())


## Verifies [FlashlightController] suppresses flicker bursts, sway, and jitter when guarded.
func test_flashlight_controller_respects_photosensitivity_and_reduce_motion() -> void:
	var ctrl: FlashlightController = FLASHLIGHT_CONTROLLER_SCRIPT.new() as FlashlightController
	var spot: SpotLight3D = SpotLight3D.new()
	ctrl.add_child(spot)
	ctrl.flashlight = spot
	ctrl.base_energy = 10.0
	add_child_autofree(ctrl)

	spot.visible = true
	ctrl.is_flickering = true
	ctrl.flicker_timer = 0.5
	spot.light_energy = 2.5

	Events.photosensitivity_mode_toggled.emit(true)
	ctrl.call(&"_apply_instability", 0.016)
	assert_false(ctrl.is_flickering)
	assert_almost_eq(spot.light_energy, 10.0, 0.001)

	ctrl.sway_target = Vector2(80.0, -60.0)
	ctrl.rotation = Vector3(0.2, -0.15, 0.0)
	Events.reduce_motion_toggled.emit(true)
	ctrl.call(&"_apply_sway", 0.016)
	ctrl.call(&"_apply_instability", 0.016)
	assert_almost_eq(ctrl.sway_target.length(), 0.0, 0.0001)
	assert_almost_eq(ctrl.rotation.length(), 0.0, 0.0001)


## Verifies [BurningMetroTrain] holds steady clamped fire light energy under photosensitivity.
func test_burning_metro_train_stabilizes_fire_lights_under_photosensitivity() -> void:
	var train: BurningMetroTrain = BURNING_METRO_TRAIN_SCRIPT.new() as BurningMetroTrain
	var body: Node3D = Node3D.new()
	body.name = "TrainBody"
	var light: OmniLight3D = OmniLight3D.new()
	body.add_child(light)
	train.add_child(body)
	train.train_body = body
	train.fire_lights = [light]
	add_child_autofree(train)

	train.launch_train(5.0)
	assert_true(train.is_processing())

	Events.photosensitivity_mode_toggled.emit(true)
	assert_false(train.is_processing())
	assert_almost_eq(
		light.light_energy,
		VisualSafetyManager.clamp_flash_energy(BurningMetroTrain.BASE_LIGHT_ENERGY),
		0.001
	)

	Events.photosensitivity_mode_toggled.emit(false)
	assert_true(train.is_processing())


## Verifies [RotatingLamp] stops rotor spin and clamps energy under visual safety modes.
func test_rotating_lamp_stops_spin_and_clamps_energy_under_visual_safety() -> void:
	var lamp: RotatingLamp = _build_rotating_lamp(5.0)
	var vis_gate: VisibilityGateComponent = lamp.get(&"_vis_gate") as VisibilityGateComponent
	vis_gate.set_on_screen(true)
	assert_true(lamp.is_processing())

	var initial_y: float = lamp.rotor.rotation.y
	lamp._process(0.1)
	assert_ne(lamp.rotor.rotation.y, initial_y)

	Events.photosensitivity_mode_toggled.emit(true)
	assert_false(lamp.is_processing())
	var clamped_energy: float = VisualSafetyManager.clamp_flash_energy(5.0)
	assert_almost_eq(lamp.spot_light.light_energy, clamped_energy, 0.001)
	var bulb_mat: StandardMaterial3D = lamp.get(&"_lamp_material") as StandardMaterial3D
	assert_almost_eq(bulb_mat.emission_energy_multiplier, clamped_energy, 0.001)

	var frozen_y: float = lamp.rotor.rotation.y
	lamp._process(0.1)
	assert_almost_eq(lamp.rotor.rotation.y, frozen_y, 0.0001)

	Events.photosensitivity_mode_toggled.emit(false)
	assert_true(lamp.is_processing())
	assert_almost_eq(lamp.spot_light.light_energy, 5.0, 0.001)

	Events.reduce_motion_toggled.emit(true)
	assert_false(lamp.is_processing())
	var rm_frozen_y: float = lamp.rotor.rotation.y
	lamp._process(0.1)
	assert_almost_eq(lamp.rotor.rotation.y, rm_frozen_y, 0.0001)


## Verifies [HighlightComponent] clamps outline blink speed to 0.0 live under photosensitivity.
func test_highlight_component_clamps_blink_speed_under_photosensitivity() -> void:
	var host: Node3D = Node3D.new()
	var notifier: VisibleOnScreenNotifier3D = VisibleOnScreenNotifier3D.new()
	host.add_child(notifier)
	add_child_autofree(host)
	var comp: HighlightComponent = HIGHLIGHT_COMPONENT_SCRIPT.new() as HighlightComponent
	var mat: ShaderMaterial = ShaderMaterial.new()
	mat.shader = load("res://vfx/unlit_outline_material.gdshader") as Shader
	comp.outline_material = mat
	comp.visibility_notifier = notifier
	host.add_child(comp)

	Events.outline_blink_speed_changed.emit(12.0)
	assert_almost_eq(float(mat.get_shader_parameter(&"blink_speed")), 12.0, 0.001)

	Events.photosensitivity_mode_toggled.emit(true)
	assert_almost_eq(float(mat.get_shader_parameter(&"blink_speed")), 0.0, 0.001)

	Events.photosensitivity_mode_toggled.emit(false)
	assert_almost_eq(float(mat.get_shader_parameter(&"blink_speed")), 12.0, 0.001)


## Verifies [ScreenEffectsManager] scales pain/heal, simplifies wake-up, and skips fisheye zoom.
func test_screen_effects_manager_guards_pain_heal_wakeup_and_fisheye() -> void:
	var mgr: ScreenEffectsManager = _build_screen_effects_manager()

	Events.photosensitivity_mode_toggled.emit(true)
	mgr.trigger_pain_effect()
	assert_almost_eq(mgr.pain_overlay.color.a, VisualSafetyManager.scale_screen_effect(0.45), 0.001)

	mgr.trigger_heal_effect()
	var heal_mat: ShaderMaterial = mgr.heal_vignette.material as ShaderMaterial
	assert_almost_eq(
		float(heal_mat.get_shader_parameter(&"intensity")),
		VisualSafetyManager.scale_screen_effect(0.8),
		0.001
	)

	Events.photosensitivity_mode_toggled.emit(false)
	Events.reduce_motion_toggled.emit(true)

	mgr.start_wake_up(Color.BLACK, 2.0, 2.5, 3, 1.5)
	var fade_mat: ShaderMaterial = mgr.get(&"_fade_material") as ShaderMaterial
	assert_almost_eq(float(fade_mat.get_shader_parameter(&"blur_amount")), 0.0, 0.001)
	assert_almost_eq(float(fade_mat.get_shader_parameter(&"blink_openness")), 1.0, 0.001)
	assert_almost_eq(float(fade_mat.get_shader_parameter(&"fade_amount")), 1.0, 0.001)
	mgr.fade_tween.custom_step(1.0)
	assert_almost_eq(float(fade_mat.get_shader_parameter(&"blink_openness")), 1.0, 0.001)
	assert_almost_eq(float(fade_mat.get_shader_parameter(&"blur_amount")), 0.0, 0.001)

	Events.player_zoomed.emit(true)
	var fisheye_mat: ShaderMaterial = mgr.fisheye_zoom.material as ShaderMaterial
	assert_false(mgr.fisheye_zoom.visible)
	assert_almost_eq(float(fisheye_mat.get_shader_parameter(&"effect_strength")), 0.0, 0.001)

	Events.reduce_motion_toggled.emit(false)
	Events.player_zoomed.emit(true)
	assert_true(mgr.fisheye_zoom.visible)
	Events.reduce_motion_toggled.emit(true)
	assert_false(mgr.fisheye_zoom.visible)
	assert_almost_eq(float(fisheye_mat.get_shader_parameter(&"effect_strength")), 0.0, 0.001)


## Verifies [ScreenEffectsManager] gates electricity, speed lines, smoke fog, and live toggles.
func test_screen_effects_manager_guards_electricity_speed_lines_smoke_and_live_toggles() -> void:
	var mgr: ScreenEffectsManager = _build_screen_effects_manager()
	var electro_mat: ShaderMaterial = mgr.electricity_vignette.material as ShaderMaterial
	var glitch_mat: ShaderMaterial = mgr.glitch_overlay.material as ShaderMaterial
	var speed_mat: ShaderMaterial = mgr.speed_lines_overlay.material as ShaderMaterial
	var cond_mat: ShaderMaterial = mgr.condensation_overlay.material as ShaderMaterial

	Events.photosensitivity_mode_toggled.emit(true)

	Events.player_electrocuted.emit()
	assert_false(mgr.glitch_overlay.visible)
	assert_true(mgr.electricity_vignette.visible)
	assert_almost_eq(
		float(electro_mat.get_shader_parameter(&"intensity")),
		VisualSafetyManager.scale_screen_effect(1.0),
		0.001
	)

	Utilities.safe_kill_tween(mgr.electro_tween)
	mgr.electro_tween = null
	Events.electricity_vignette_changed.emit(1.0)
	mgr._process_proximity_electricity(0.1)
	var expected_prox: float = VisualSafetyManager.scale_screen_effect(
		float(mgr.get(&"_current_electricity_intensity"))
	)
	assert_almost_eq(float(electro_mat.get_shader_parameter(&"intensity")), expected_prox, 0.001)

	Events.wolf_wall_run_vfx_toggled.emit(true)
	assert_false(mgr.speed_lines_overlay.visible)
	assert_almost_eq(
		float(speed_mat.get_shader_parameter(ScreenEffectsManager.PARAM_SPEED_LINES_ALPHA)),
		0.0,
		0.001
	)

	Events.smoke_hazard_changed.emit(true, 0.8)
	assert_almost_eq(
		float(cond_mat.get_shader_parameter(ScreenEffectsManager.PARAM_FULL_LENS_FOG)),
		VisualSafetyManager.scale_screen_effect(1.0),
		0.001
	)
	Events.smoke_hazard_changed.emit(false, 0.0)

	# Reset to default mode, activate all overlays, then verify live toggle clears/clamps on frame 0
	Events.photosensitivity_mode_toggled.emit(false)
	mgr.set(&"_active_smoke_count", 0)
	mgr.set(&"_current_electricity_intensity", 0.0)
	mgr.set(&"_target_electricity_intensity", 0.0)

	Events.player_electrocuted.emit()
	Events.wolf_wall_run_vfx_toggled.emit(true)
	Events.smoke_hazard_changed.emit(true, 0.8)
	Events.player_zoomed.emit(true)
	assert_true(mgr.glitch_overlay.visible)
	assert_true(mgr.electricity_vignette.visible)
	assert_true(mgr.speed_lines_overlay.visible)
	assert_true(mgr.condensation_overlay.visible)
	assert_true(mgr.fisheye_zoom.visible)
	assert_almost_eq(
		float(cond_mat.get_shader_parameter(ScreenEffectsManager.PARAM_FULL_LENS_FOG)), 1.0, 0.001
	)

	Events.photosensitivity_mode_toggled.emit(true)
	assert_false(mgr.glitch_overlay.visible)
	assert_almost_eq(float(glitch_mat.get_shader_parameter(&"intensity")), 0.0, 0.001)
	assert_false(mgr.electricity_vignette.visible)
	assert_almost_eq(float(electro_mat.get_shader_parameter(&"intensity")), 0.0, 0.001)
	assert_false(mgr.speed_lines_overlay.visible)
	assert_almost_eq(
		float(speed_mat.get_shader_parameter(ScreenEffectsManager.PARAM_SPEED_LINES_ALPHA)),
		0.0,
		0.001
	)
	assert_false(mgr.fisheye_zoom.visible)
	assert_almost_eq(
		float(cond_mat.get_shader_parameter(ScreenEffectsManager.PARAM_FULL_LENS_FOG)), 0.0, 0.001
	)


## Verifies [PlayerStatusHUD] uses a steady low-health tint under photosensitivity and live toggles.
func test_player_status_hud_low_health_respects_photosensitivity_and_live_toggle() -> void:
	Events.photosensitivity_mode_toggled.emit(true)
	var hud: PlayerStatusHUD = _build_player_status_hud()

	hud.update_health(50)
	assert_true(hud.is_low_health)
	assert_null(hud.low_health_tween)
	assert_eq(hud.hearts_container.modulate, PlayerStatusHUD.LOW_HEALTH_PULSE_COLOR)

	Events.photosensitivity_mode_toggled.emit(false)
	assert_not_null(hud.low_health_tween)
	assert_true(hud.low_health_tween.is_valid())

	Events.photosensitivity_mode_toggled.emit(true)
	assert_null(hud.low_health_tween)
	assert_eq(hud.hearts_container.modulate, PlayerStatusHUD.LOW_HEALTH_PULSE_COLOR)


## Verifies [ArgonCitadelCore], [PressurizedFireJet], and [RibbonWall] clamp 3D light energy.
func test_3d_hazard_and_room_lights_clamp_energy_under_photosensitivity() -> void:
	var core: ArgonCitadelCore = _build_argon_citadel_core()
	var core_light: OmniLight3D = core.get(&"_core_light") as OmniLight3D
	core.call(&"_apply_pulse_phase", 0.35)
	assert_almost_eq(core_light.light_energy, 8.2, 0.001)

	Events.photosensitivity_mode_toggled.emit(true)
	core.call(&"_apply_pulse_phase", 0.35)
	assert_almost_eq(core_light.light_energy, VisualSafetyManager.clamp_flash_energy(8.2), 0.001)

	Events.photosensitivity_mode_toggled.emit(false)
	var jet: PressurizedFireJet = _build_pressurized_fire_jet()
	jet.set_pressure(1.0, 0.0)
	assert_almost_eq(jet.jet_light.light_energy, PressurizedFireJet.MAX_LIGHT_ENERGY, 0.001)

	Events.photosensitivity_mode_toggled.emit(true)
	assert_almost_eq(
		jet.jet_light.light_energy,
		VisualSafetyManager.clamp_flash_energy(PressurizedFireJet.MAX_LIGHT_ENERGY),
		0.001
	)

	var wall: RibbonWall = _build_ribbon_wall()
	var room_light: OmniLight3D = wall.get(&"_room_light") as OmniLight3D
	var expected_raw: float = wall.emission_energy * wall.brightness * wall.wave_crop * 0.75 * 0.5
	var expected_clamped: float = VisualSafetyManager.clamp_flash_energy(expected_raw)
	wall.call(&"_update_dynamic_light", 0.4)
	assert_almost_eq(room_light.light_energy, expected_clamped, 0.001)
	wall.call(&"_update_dynamic_light", 0.9)
	assert_almost_eq(room_light.light_energy, expected_clamped, 0.001)


## Verifies all guarded shaders load cleanly and every high-frequency shader across res:// is safe.
func test_repo_wide_shaders_enforce_photosensitivity_safety() -> void:
	for shader_path: String in GUARDED_SAFETY_SHADER_PATHS:
		var shader: Shader = load(shader_path) as Shader
		assert_not_null(shader, "Failed to load shader: %s" % shader_path)
		assert_true(
			shader.code.contains("global uniform bool visual_safety_photosensitivity;"),
			"Missing global safety uniform in shader: %s" % shader_path
		)
		if DUAL_FLAG_SAFETY_SHADER_PATHS.has(shader_path):
			assert_true(
				shader.code.contains("global uniform bool visual_safety_reduce_motion;"),
				"Missing reduce-motion safety uniform in shader: %s" % shader_path
			)

	var all_shaders: Array[String] = _collect_repo_shader_paths("res://")
	assert_gt(all_shaders.size(), 50, "Expected repo-wide scan to discover .gdshader files")

	var violations: Array[String] = []
	for shader_path: String in all_shaders:
		var code: String = FileAccess.get_file_as_string(shader_path)
		if code.contains("global uniform bool visual_safety_photosensitivity;"):
			continue
		if EXEMPT_SAFE_MOTION_SHADERS.has(shader_path):
			continue
		if _shader_code_has_temporal_flicker_pattern(code):
			violations.append(shader_path)

	assert_eq(
		violations.size(),
		0,
		(
			"Unguarded TIME-driven flicker shaders missing visual_safety_photosensitivity: %s"
			% ", ".join(violations)
		)
	)

	for exempt_path: String in EXEMPT_SAFE_MOTION_SHADERS.keys():
		assert_true(
			FileAccess.file_exists(exempt_path),
			"Stale exemption path does not exist: %s" % exempt_path
		)


## Verifies [LightningManager] freezes 12.5 Hz redraws while keeping active strikes visible.
func test_lightning_manager_freezes_redraws_under_photosensitivity() -> void:
	var mgr: LightningManager = LIGHTNING_MANAGER_SCRIPT.new() as LightningManager
	var src: Marker3D = Marker3D.new()
	src.position = Vector3(0.0, 2.0, 0.0)
	mgr.add_child(src)
	mgr.source_marker = src

	var rec: Marker3D = Marker3D.new()
	rec.position = Vector3(0.0, 2.0, -8.0)
	mgr.add_child(rec)
	mgr.receiver_markers = [rec]
	add_child_autofree(mgr)

	var vis_gate: VisibilityGateComponent = mgr.get(&"_vis_gate") as VisibilityGateComponent
	vis_gate.set_on_screen(true)

	# Starting a strike while photosensitivity is active draws one steady arc and freezes redraws.
	Events.photosensitivity_mode_toggled.emit(true)
	mgr.strike()
	var mesh_instance: MeshInstance3D = mgr.get(&"_mesh_instance") as MeshInstance3D
	assert_true(mgr.is_striking)
	assert_true(mesh_instance.visible)
	assert_false(mgr.is_processing())

	var steady_verts: PackedVector3Array = (mgr.get(&"_vertices") as PackedVector3Array).duplicate()
	assert_gt(steady_verts.size(), 0)
	var has_non_zero: bool = false
	for v: Vector3 in steady_verts:
		if not v.is_zero_approx():
			has_non_zero = true
			break
	assert_true(has_non_zero, "Steady lightning arc must remain visible under photosensitivity.")

	# Advancing _process while photosensitivity is active must not redraw vertices.
	mgr._process(0.5)
	assert_eq(mgr.get(&"_vertices") as PackedVector3Array, steady_verts)

	# Disabling photosensitivity resumes redraw processing; re-enabling freezes it again.
	Events.photosensitivity_mode_toggled.emit(false)
	assert_true(mgr.is_processing())
	Events.photosensitivity_mode_toggled.emit(true)
	assert_false(mgr.is_processing())
	assert_true(mesh_instance.visible)


## Verifies the repo-wide shader scanner catches synthetic unguarded high-frequency shaders.
func test_shader_safety_scanner_flags_unguarded_high_frequency_shader() -> void:
	var unsafe_strobe: String = (
		"shader_type canvas_item;\n"
		+ "void fragment() { float n = floor(TIME * 24.0); COLOR = vec4(n); }\n"
	)
	var unsafe_rainbow: String = (
		"shader_type canvas_item;\n"
		+ "vec3 calculate_palette(float t) { return vec3(0.5) + vec3(0.5) * cos(6.28318 * t); }\n"
		+ "void fragment() { COLOR = vec4(calculate_palette(UV.x + TIME * 0.5), 1.0); }\n"
	)
	var unsafe_cos_cycle: String = (
		"shader_type canvas_item;\n"
		+ "void fragment() { COLOR = vec4(cos(TIME * 4.0 + vec3(0.0, 2.0, 4.0)), 1.0); }\n"
	)
	var calm_scroll: String = (
		"shader_type canvas_item;\n"
		+ "void fragment() { vec2 uv = UV + vec2(TIME * 0.05, 0.0); COLOR = vec4(uv, 0.0, 1.0); }\n"
	)
	assert_true(_shader_code_has_temporal_flicker_pattern(unsafe_strobe))
	assert_true(_shader_code_has_temporal_flicker_pattern(unsafe_rainbow))
	assert_true(_shader_code_has_temporal_flicker_pattern(unsafe_cos_cycle))
	assert_false(_shader_code_has_temporal_flicker_pattern(calm_scroll))


## Builds a minimal [PoweredLight3D] hierarchy for unit testing.
func _build_powered_light(
	preset: PoweredLight3D.FlickerPreset, energy: float, emission_energy: float
) -> PoweredLight3D:
	var fixture: PoweredLight3D = POWERED_LIGHT_SCRIPT.new() as PoweredLight3D
	fixture.start_on = true
	fixture.base_energy = energy
	fixture.base_emission_energy = emission_energy
	fixture.flicker_preset = preset

	var spot: SpotLight3D = SpotLight3D.new()
	spot.name = "SpotLight3D"
	fixture.add_child(spot)

	var power: PowerComponent = PowerComponent.new()
	power.name = "PowerComponent"
	fixture.add_child(power)

	var bulb: MeshInstance3D = MeshInstance3D.new()
	var mesh: BoxMesh = BoxMesh.new()
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mesh.material = mat
	bulb.mesh = mesh
	fixture.add_child(bulb)
	fixture.emissive_mesh = bulb

	add_child_autofree(fixture)
	return fixture


## Builds a minimal [ExplosionCrysis] hierarchy for unit testing.
func _build_explosion_crysis() -> ExplosionCrysis:
	var crysis: ExplosionCrysis = EXPLOSION_CRYSIS_SCRIPT.new() as ExplosionCrysis
	crysis.auto_play = false
	crysis.free_on_finish = false
	for emitter_name: String in ["CoreFireball", "LingeringSmoke", "SparksAndDebris"]:
		var emitter: GPUParticles3D = GPUParticles3D.new()
		emitter.name = emitter_name
		crysis.add_child(emitter)
	var flash: OmniLight3D = OmniLight3D.new()
	flash.name = "DetonationFlash"
	crysis.add_child(flash)
	var heat: MeshInstance3D = MeshInstance3D.new()
	heat.name = "HeatDistortion"
	crysis.add_child(heat)
	add_child_autofree(crysis)
	return crysis


## Builds a minimal [SmokeExplosionVfx] hierarchy for unit testing.
func _build_smoke_explosion() -> SmokeExplosionVfx:
	var smoke: SmokeExplosionVfx = SMOKE_EXPLOSION_SCRIPT.new() as SmokeExplosionVfx
	smoke.auto_play = false
	smoke.free_on_finish = false
	for emitter_name: String in [
		"FireballBurst", "SmokeBillowPlume", "RadialGroundRing", "FlyingDebrisSparks"
	]:
		var emitter: GPUParticles3D = GPUParticles3D.new()
		emitter.name = emitter_name
		smoke.add_child(emitter)
	var sphere: MeshInstance3D = MeshInstance3D.new()
	sphere.name = "ShockwaveSphere"
	smoke.add_child(sphere)
	var decal: Decal = Decal.new()
	decal.name = "ScorchDecal"
	smoke.add_child(decal)
	var flash: OmniLight3D = OmniLight3D.new()
	flash.name = "FlashLight"
	smoke.add_child(flash)
	var notifier: VisibleOnScreenNotifier3D = VisibleOnScreenNotifier3D.new()
	notifier.name = "VisibleOnScreenNotifier3D"
	smoke.add_child(notifier)
	var ray: RayCast3D = RayCast3D.new()
	ray.name = "ContainmentRay"
	smoke.add_child(ray)
	var blast: ShapeCast3D = ShapeCast3D.new()
	blast.name = "BlastCast"
	blast.shape = SphereShape3D.new()
	smoke.add_child(blast)
	add_child_autofree(smoke)
	return smoke


## Builds a minimal [TripMine] hierarchy for unit testing.
func _build_tripmine() -> TripMine:
	var mine: TripMine = TRIPMINE_SCRIPT.new() as TripMine
	var pivot: Node3D = Node3D.new()
	pivot.name = "SwivelPivot"
	var ray: RayCast3D = RayCast3D.new()
	ray.name = "LaserRayCast"
	pivot.add_child(ray)
	var beam: MeshInstance3D = MeshInstance3D.new()
	beam.name = "LaserBeamMesh"
	pivot.add_child(beam)
	var dot: MeshInstance3D = MeshInstance3D.new()
	dot.name = "LaserDotMesh"
	pivot.add_child(dot)
	mine.add_child(pivot)

	var base: MeshInstance3D = MeshInstance3D.new()
	base.name = "BaseMesh"
	mine.add_child(base)

	var area: Area3D = Area3D.new()
	area.name = "BlastArea"
	mine.add_child(area)

	var fx: Node3D = Node3D.new()
	fx.name = "ExplosionFX"
	for p_name: String in ["FireParticles", "SmokeParticles", "SparksParticles", "DebrisParticles"]:
		var particles: GPUParticles3D = GPUParticles3D.new()
		particles.name = p_name
		fx.add_child(particles)
	var light: OmniLight3D = OmniLight3D.new()
	light.name = "ExplosionLight"
	fx.add_child(light)
	var audio: AudioStreamPlayer3D = AudioStreamPlayer3D.new()
	audio.name = "ExplosionAudio"
	fx.add_child(audio)
	mine.add_child(fx)

	add_child_autofree(mine)
	return mine


## Builds a minimal [Torch] hierarchy for unit testing.
func _build_torch(energy: float) -> Torch:
	var torch: Torch = TORCH_SCRIPT.new() as Torch
	torch.base_energy = energy
	var light: OmniLight3D = OmniLight3D.new()
	light.name = "FlickerLight"
	torch.add_child(light)
	var particles: GPUParticles3D = GPUParticles3D.new()
	particles.name = "FlameParticles"
	torch.add_child(particles)
	var audio: AudioStreamPlayer3D = AudioStreamPlayer3D.new()
	audio.name = "FlameAudio"
	torch.add_child(audio)
	add_child_autofree(torch)
	return torch


## Builds a minimal [FireFlipbookEmitter] hierarchy for unit testing.
func _build_fire_flipbook(energy: float) -> FireFlipbookEmitter:
	var emitter: FireFlipbookEmitter = FIRE_FLIPBOOK_SCRIPT.new() as FireFlipbookEmitter
	emitter.base_energy = energy
	var light: OmniLight3D = OmniLight3D.new()
	light.name = "FireLight"
	emitter.add_child(light)
	for p_name: String in [
		"FlameParticles", "FlameOuterParticles", "EmberParticles", "SmokeParticles"
	]:
		var particles: GPUParticles3D = GPUParticles3D.new()
		particles.name = p_name
		emitter.add_child(particles)
	var heat: GasLeakEmitter = GAS_LEAK_SCRIPT.new() as GasLeakEmitter
	heat.name = "HeatDistortion"
	emitter.add_child(heat)
	var notifier: VisibleOnScreenNotifier3D = VisibleOnScreenNotifier3D.new()
	notifier.name = "VisibilityNotifier"
	emitter.add_child(notifier)
	add_child_autofree(emitter)
	return emitter


## Builds a minimal [RotatingLamp] hierarchy for unit testing.
func _build_rotating_lamp(energy: float) -> RotatingLamp:
	var lamp: RotatingLamp = ROTATING_LAMP_SCRIPT.new() as RotatingLamp
	lamp.lamp_energy = energy
	var rotor: Node3D = Node3D.new()
	rotor.name = "Rotor"
	var spot: SpotLight3D = SpotLight3D.new()
	spot.name = "SpotLight3D"
	rotor.add_child(spot)
	var mesh_inst: MeshInstance3D = MeshInstance3D.new()
	mesh_inst.name = "LightMesh"
	mesh_inst.mesh = BoxMesh.new()
	rotor.add_child(mesh_inst)
	lamp.add_child(rotor)
	add_child_autofree(lamp)
	return lamp


## Builds a minimal [ScreenEffectsManager] hierarchy for unit testing.
func _build_screen_effects_manager() -> ScreenEffectsManager:
	var mgr: ScreenEffectsManager = SCREEN_EFFECTS_MANAGER_SCRIPT.new() as ScreenEffectsManager
	var overlay_names: Array[String] = [
		"Vignette",
		"PainOverlay",
		"HealVignette",
		"ElectricityVignette",
		"GlitchOverlay",
		"FisheyeZoom",
		"WaterVFXOverlay",
		"WolfVisionOverlay",
		"SpeedLinesOverlay",
		"CondensationOverlay",
		"FadeOverlay",
	]
	var shader_overlay_names: Array[String] = [
		"HealVignette",
		"ElectricityVignette",
		"GlitchOverlay",
		"FisheyeZoom",
		"SpeedLinesOverlay",
		"CondensationOverlay",
	]
	for overlay_name: String in overlay_names:
		var rect: ColorRect = ColorRect.new()
		rect.name = overlay_name
		if shader_overlay_names.has(overlay_name):
			rect.material = ShaderMaterial.new()
		mgr.add_child(rect)
	add_child_autofree(mgr)
	return mgr


## Builds a minimal [PlayerStatusHUD] hierarchy for unit testing.
func _build_player_status_hud() -> PlayerStatusHUD:
	var hud: PlayerStatusHUD = PLAYER_STATUS_HUD_SCRIPT.new() as PlayerStatusHUD
	var img: Image = Image.create_empty(20, 4, false, Image.FORMAT_RGBA8)
	var dummy_tex: ImageTexture = ImageTexture.create_from_image(img)
	hud.hearts_atlas = dummy_tex
	hud.card_textures = {
		&"G": dummy_tex,
		&"L": dummy_tex,
		&"R": dummy_tex,
	}

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.name = "VBoxContainer"
	hud.add_child(vbox)

	var hearts: HBoxContainer = HBoxContainer.new()
	hearts.name = "HeartsContainer"
	vbox.add_child(hearts)

	var keycards: HBoxContainer = HBoxContainer.new()
	keycards.name = "KeycardsContainer"
	vbox.add_child(keycards)

	var debuff_names: Array[String] = [
		"SprintDebuff",
		"ImmobilizeDebuff",
		"IceDebuff",
		"SwimDebuff",
		"SteamDebuff",
		"FireDebuff",
	]
	for debuff_name: String in debuff_names:
		var slot: Control = Control.new()
		slot.name = debuff_name
		var bar: TextureProgressBar = TextureProgressBar.new()
		bar.name = "DebuffBar"
		bar.texture_progress = dummy_tex
		slot.add_child(bar)
		var border: NinePatchRect = NinePatchRect.new()
		border.name = "BorderOverlay"
		border.texture = dummy_tex
		slot.add_child(border)
		var label: Label = Label.new()
		label.name = "TimerLabel"
		slot.add_child(label)
		vbox.add_child(slot)

	add_child_autofree(hud)
	return hud


## Builds a minimal [ArgonCitadelCore] hierarchy for unit testing.
func _build_argon_citadel_core() -> ArgonCitadelCore:
	var core: ArgonCitadelCore = ARGON_CITADEL_CORE_SCRIPT.new() as ArgonCitadelCore
	var mesh_names: Array[String] = [
		"InnerCore",
		"OuterShell",
		"CoronaHalo",
		"CoronaWaves",
		"AxialBeam",
		"ArcRibbonA",
		"ArcRibbonB",
	]
	for mesh_name: String in mesh_names:
		var mesh_inst: MeshInstance3D = MeshInstance3D.new()
		mesh_inst.name = mesh_name
		core.add_child(mesh_inst)
	var light: OmniLight3D = OmniLight3D.new()
	light.name = "CoreLight"
	core.add_child(light)
	var notifier: VisibleOnScreenNotifier3D = VisibleOnScreenNotifier3D.new()
	notifier.name = "VisibilityNotifier"
	core.add_child(notifier)
	var layer: CanvasLayer = CanvasLayer.new()
	layer.name = "HeatWaveLayer"
	var rect: ColorRect = ColorRect.new()
	rect.name = "HeatWaveRect"
	rect.material = ShaderMaterial.new()
	layer.add_child(rect)
	core.add_child(layer)
	add_child_autofree(core)
	return core


## Builds a minimal [PressurizedFireJet] hierarchy for unit testing.
func _build_pressurized_fire_jet() -> PressurizedFireJet:
	var jet: PressurizedFireJet = PRESSURIZED_FIRE_JET_SCRIPT.new() as PressurizedFireJet
	var mesh_inst: MeshInstance3D = MeshInstance3D.new()
	mesh_inst.name = "JetMesh"
	jet.add_child(mesh_inst)
	var light: OmniLight3D = OmniLight3D.new()
	light.name = "JetLight"
	jet.add_child(light)
	var notifier: VisibleOnScreenNotifier3D = VisibleOnScreenNotifier3D.new()
	notifier.name = "ScreenNotifier"
	jet.add_child(notifier)
	var area: Area3D = Area3D.new()
	area.name = "HazardArea"
	var shape: CollisionShape3D = CollisionShape3D.new()
	shape.name = "HazardShape"
	area.add_child(shape)
	jet.add_child(area)
	jet.jet_mesh = mesh_inst
	jet.jet_light = light
	jet.screen_notifier = notifier
	jet.hazard_area = area
	jet.hazard_shape = shape
	add_child_autofree(jet)
	return jet


## Builds a minimal [RibbonWall] hierarchy for unit testing.
func _build_ribbon_wall() -> RibbonWall:
	var wall: RibbonWall = RIBBON_WALL_SCRIPT.new() as RibbonWall
	var wall_mesh: MeshInstance3D = MeshInstance3D.new()
	wall_mesh.name = "WallMesh"
	wall_mesh.mesh = QuadMesh.new()
	wall.add_child(wall_mesh)
	var body: StaticBody3D = StaticBody3D.new()
	body.name = "StaticBody3D"
	var col: CollisionShape3D = CollisionShape3D.new()
	col.name = "CollisionShape3D"
	col.shape = BoxShape3D.new()
	body.add_child(col)
	wall.add_child(body)
	var light: OmniLight3D = OmniLight3D.new()
	light.name = "RoomLight"
	wall.add_child(light)
	wall.emission_energy = 4.0
	wall.brightness = 2.0
	wall.wave_crop = 1.0
	add_child_autofree(wall)
	return wall


## Recursively collects all `.gdshader` file paths under [param dir_path], skipping addons/.godot.
func _collect_repo_shader_paths(dir_path: String) -> Array[String]:
	var results: Array[String] = []
	var dir: DirAccess = DirAccess.open(dir_path)
	if dir == null:
		return results
	dir.list_dir_begin()
	var entry: String = dir.get_next()
	while entry != "":
		if entry != "." and entry != "..":
			var child_path: String = (
				dir_path + entry if dir_path.ends_with("/") else dir_path + "/" + entry
			)
			if dir.current_is_dir():
				if entry != "addons" and entry != ".godot" and entry != ".git":
					results.append_array(_collect_repo_shader_paths(child_path))
			elif entry.ends_with(".gdshader"):
				results.append(child_path)
		entry = dir.get_next()
	dir.list_dir_end()
	results.sort()
	return results


## Returns true if [param code] uses TIME-driven flicker, pulse, jitter, or color cycling patterns.
func _shader_code_has_temporal_flicker_pattern(code: String) -> bool:
	var time_rx: RegEx = RegEx.new()
	time_rx.compile("\\bTIME\\b")
	if time_rx.search(code) == null:
		return false

	var patterns: Array[String] = [
		"floor\\s*\\([^;\\n]*\\bTIME\\b",
		"sin\\s*\\([^;\\n]*\\bTIME\\b",
		"cos\\s*\\([^;\\n]*\\bTIME\\b",
		"\\brand\\s*\\(",
		"(?i)\\b(calculate_palette|hsv2rgb|rgb2hsv|hue_shift|rainbow)\\s*\\(",
		"(?i)\\buniform\\b[^;\\n]*(flicker|jitter|pulse|hue_shift|color_cycle|rainbow)",
	]
	for pattern: String in patterns:
		var rx: RegEx = RegEx.new()
		rx.compile(pattern)
		if rx.search(code) != null:
			return true
	return false


## Asserts a global shader bool value when a rendering backend stores parameter state.
func _assert_global_shader_bool(param: StringName, expected: bool) -> void:
	var raw: Variant = RenderingServer.global_shader_parameter_get(param)
	if raw != null:
		assert_eq(raw, expected)
