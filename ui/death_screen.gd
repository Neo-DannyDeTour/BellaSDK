## Manages post-death sequences, visual shaders, and audio routing via [AudioPool].
class_name DeathScreen
extends CanvasLayer

## Player movement state at moment of death influencing pacing.
enum DeathState { CROUCHING, WALKING, SPRINTING }

## Visual effect types available for the death sequence presentation.
enum EffectType { ECG, LAVA, CAVE_TUNNEL, TV_STATIC, GLASS, JITTER, BURN }

## Randomized messages displayed to the player upon dying.
const DEATH_MESSAGES: Array[String] = [
	"You died",
	"You're dead",
	"Busted",
	"Fell from grace",
	"Bella is no more",
	"Go to Hell!",
	"Your soul is mine!",
	"Nevermore...",
	"Sic transit gloria mundi",
	"Pulvis et umbra sumus",
	"Mors vincit omnia",
	"Mors certa, hora incerta",
	"You're next!",
	"I'll get you next!"
]

## Points defining healthy heartbeat ECG waveform trajectory.
const HEALTHY_POINTS: Array[Vector2] = [
	Vector2(-0.8, 0.0),
	Vector2(-0.6, 0.0),
	Vector2(-0.4, 0.0),
	Vector2(-0.2, 0.0),
	Vector2(-0.1, 0.1),
	Vector2(-0.05, -0.2),
	Vector2(0.0, 0.5),
	Vector2(0.05, -0.4),
	Vector2(0.1, 0.1),
	Vector2(0.2, 0.0),
	Vector2(0.4, 0.0),
	Vector2(0.6, 0.0),
	Vector2(0.8, 0.0)
]

## Preloaded save manager script used for static save recency comparisons.
const SAVE_MANAGER_SCRIPT = preload("res://core/save_manager.gd")

## Pre-allocated [StringName] shader uniform for ECG waveform points.
const PARAM_POINTS: StringName = &"points"

## Pre-allocated [StringName] shader uniform for elapsed ECG shader time.
const PARAM_U_TIME: StringName = &"u_time"

## Pre-allocated [StringName] shader uniform for burn dissolve threshold.
const PARAM_THRESHOLD: StringName = &"threshold"

## Pre-allocated [StringName] shader uniform for jitter displacement power.
const PARAM_POWER: StringName = &"power"

## Pre-allocated [StringName] shader uniform for jitter intensity.
const PARAM_INTENSITY: StringName = &"intensity"

## Pre-allocated [StringName] shader uniform for black fade overlay factor.
const PARAM_BLACK_FADE: StringName = &"black_fade"

## Pre-allocated [StringName] shader uniform for glass distortion mix.
const PARAM_DISTORTION_MIX: StringName = &"distortion_mix"

## Pre-allocated [StringName] shader uniform for glass lens strength.
const PARAM_LENS_STRENGTH: StringName = &"lens_strength"

## Pre-allocated [StringName] shader uniform for glass lens curvature.
const PARAM_LENS_CURVE: StringName = &"lens_curve"

## Pre-allocated [StringName] shader uniform for chromatic aberration spread.
const PARAM_CHROMATIC_SPREAD: StringName = &"chromatic_spread"

## Pre-allocated [StringName] shader uniform for rounded box dimensions.
const PARAM_BOX_SIZE: StringName = &"box_size"

## Pre-allocated [StringName] shader uniform for rounded box corner radius.
const PARAM_BOX_RADIUS: StringName = &"box_radius"

## Pre-allocated [StringName] shader uniform for vignette border weight.
const PARAM_BORDER_WEIGHT: StringName = &"border_weight"

## Pre-allocated [StringName] shader uniform for viewport resolution.
const PARAM_RESOLUTION: StringName = &"resolution"

## Pre-allocated [StringName] shader uniform for lava emission intensity.
const PARAM_EMISSION: StringName = &"emission"

## Pre-allocated [StringName] shader uniform for CRT static intensity.
const PARAM_STATIC_INTENSITY: StringName = &"static_intensity"

## Pre-allocated [StringName] shader uniform for shader playback speed.
const PARAM_SPEED: StringName = &"speed"

## Fallback scene path when no valid playable level can be reloaded.
const MAIN_MENU_SCENE_PATH: String = "res://ui/main_menu.tscn"

## Delay in seconds before player input can skip the remaining death animation.
const SKIP_ALLOW_DELAY: float = 1.5

## Delay in seconds before the recovery menu automatically fades in after death.
const RECOVERY_MENU_REVEAL_DELAY: float = 3.5

## Default lava shader animation speed when visual safety scaling is inactive.
const DEFAULT_LAVA_SPEED: float = 0.6

## Default cave tunnel shader animation speed when visual safety scaling is inactive.
const DEFAULT_CAVE_SPEED: float = 6.0

## Localized source text for the retry recovery button.
const TEXT_RETRY: String = "Retry"

## Localized source text for the load last save recovery button.
const TEXT_LOAD_LAST_SAVE: String = "Load Last Save"

## Localized source text for the main menu recovery button.
const TEXT_MAIN_MENU: String = "Main Menu"

## Localized source text for the skip prompt label.
const TEXT_SKIP_PROMPT: String = "Press any button or click to continue"

## Localized source text shown when loading the most recent save fails.
const TEXT_LOAD_FAILED: String = "Failed to load last save."

## Minimum width in pixels for the centered recovery menu container.
const RECOVERY_MENU_MIN_WIDTH: float = 280.0

## Horizontal safety margin kept between the recovery menu and viewport edges.
const RECOVERY_MENU_VIEWPORT_MARGIN: float = 64.0

## Extra horizontal padding inside recovery buttons for font metric safety.
const RECOVERY_BUTTON_EXTRA_PADDING: float = 20.0

## Points defining stopped flatline ECG waveform trajectory.
const FLATLINE_POINTS: Array[Vector2] = [
	Vector2(-0.8, 0.0),
	Vector2(-0.6, 0.0),
	Vector2(-0.4, 0.0),
	Vector2(-0.2, 0.0),
	Vector2(-0.1, 0.0),
	Vector2(-0.05, 0.0),
	Vector2(0.0, 0.0),
	Vector2(0.05, 0.0),
	Vector2(0.1, 0.0),
	Vector2(0.2, 0.0),
	Vector2(0.4, 0.0),
	Vector2(0.6, 0.0),
	Vector2(0.8, 0.0)
]

## Pool of randomized [enum EffectType] values without repeats.
static var _effect_pool: Array[EffectType] = []

## Background color rectangle overlay node.
@onready var background: ColorRect = $Background

## ECG monitor line display node.
@onready var ecg_monitor: ColorRect = $ECGMonitor

## Lava shader overlay node.
@onready var lava_overlay: ColorRect = $LavaOverlay

## Cave tunnel shader overlay node.
@onready var cave_tunnel_overlay: ColorRect = $CaveTunnelOverlay

## TV static noise shader overlay node.
@onready var tv_static_overlay: ColorRect = $TVStaticOverlay

## Full screen square glass distortion overlay node.
@onready var glass_overlay: ColorRect = $GlassOverlay

## Full screen horizontal jitter distortion overlay node.
@onready var jitter_overlay: ColorRect = $JitterOverlay

## Full screen digital burn shader overlay node.
@onready var burn_overlay: ColorRect = $BurnOverlay

## Pain vignette flash overlay node.
@onready var pain_overlay: ColorRect = $PainOverlay

## Text label displaying death messages.
@onready var death_label: Label = $DeathLabel

## Container holding focusable post-death recovery action buttons.
@onready var recovery_menu: VBoxContainer = get_node_or_null("RecoveryMenu") as VBoxContainer

## Recovery button reloading the current playable level.
@onready var retry_button: Button = get_node_or_null("RecoveryMenu/RetryButton") as Button

## Recovery button restoring the most recent valid save file.
@onready
var load_last_save_button: Button = get_node_or_null("RecoveryMenu/LoadLastSaveButton") as Button

## Recovery button returning to the main menu.
@onready var main_menu_button: Button = get_node_or_null("RecoveryMenu/MainMenuButton") as Button

## Status label displaying a short localized error notice when loading the last save fails.
@onready var load_error_label: Label = get_node_or_null("RecoveryMenu/LoadErrorLabel") as Label

## Prompt label informing the player when skipping is available.
@onready var skip_prompt_label: Label = get_node_or_null("SkipPromptLabel") as Label

## Procedural audio stream for healthy heart beeps.
var _beep_stream: AudioStreamWAV

## Procedural audio stream for heart flatline tone.
var _flatline_stream: AudioStreamWAV

## Procedural audio stream for TV static noise.
var _static_stream: AudioStreamWAV

## Active looping audio player managed by [AudioPool].
var _active_loop_player: AudioStreamPlayer = null

## Whether the player is currently permitted to skip the intro animation.
var _skip_allowed: bool = false

## Indicates if a death sequence is actively running.
var _is_dead: bool = false

## Whether the interactive recovery menu has been revealed for this death sequence.
var _recovery_menu_shown: bool = false

## Guards against duplicate recovery scene transitions or load requests.
var _transition_started: bool = false

## Elapsed time passed to ECG shader for line animation.
var _shader_time: float = 0.0

## Viewport aspect ratio used for shader alignment.
var _aspect: float = 1.0

## Pacing speed multiplier for ECG animation and audio.
var _target_speed: float = 2.0

## Number of heartbeat spikes rendered across screen.
var _cycle_count: int = 0

## Whether flatline audio and visual state has started.
var _flatline_started: bool = false

## The currently active [enum EffectType] being played.
var _active_effect: EffectType = EffectType.GLASS

## Reusable array buffer for ECG point interpolation preventing heap allocations.
var _lerp_points: Array[Vector2] = []

## Active tweens tracked so they can be stopped before skipping or transitioning.
var _active_tweens: Array[Tween] = []

## Active delay timers and callbacks tracked so pending timers can be cancelled cleanly.
var _active_timers: Array[Dictionary] = []

## Monotonic generation counter invalidating stale delayed callbacks.
var _sequence_id: int = 0


## Initializes node references, audio buffers, recovery controls, and signal listeners.
func _ready() -> void:
	set_process(false)
	set_physics_process(false)
	print("DeathScreen: _ready() initializing UI, audio, and overlays.")
	if is_instance_valid(tv_static_overlay) and tv_static_overlay.material is ShaderMaterial:
		var tv_mat: ShaderMaterial = tv_static_overlay.material as ShaderMaterial
		if tv_mat.get_shader_parameter(&"image_texture") == null:
			(
				tv_mat
				. set_shader_parameter(
					&"image_texture",
					(
						AssetResolver
						. get_texture(
							"res://assets/images/Death_Screen_Mannequin.jpeg",
							&"ui_textures",
							Color(0.08, 0.08, 0.08, 1.0),
							Vector2i(16, 16),
						)
					),
				)
			)
	hide()
	death_label.modulate.a = 0.0
	background.modulate.a = 0.0

	_hide_all_effect_overlays()
	if is_instance_valid(cave_tunnel_overlay):
		cave_tunnel_overlay.color = Color.WHITE
	if is_instance_valid(pain_overlay):
		pain_overlay.hide()
		pain_overlay.color = Color(1.0, 0.0, 0.0, 0.0)

	if is_instance_valid(recovery_menu):
		recovery_menu.hide()
		recovery_menu.modulate.a = 0.0
	if is_instance_valid(skip_prompt_label):
		skip_prompt_label.hide()
		skip_prompt_label.modulate.a = 0.0
	if is_instance_valid(load_error_label):
		load_error_label.hide()
		load_error_label.text = ""

	if is_instance_valid(retry_button):
		Utilities.safe_connect(retry_button.pressed, _on_retry_pressed)
	if is_instance_valid(load_last_save_button):
		Utilities.safe_connect(load_last_save_button.pressed, _on_load_last_save_pressed)
	if is_instance_valid(main_menu_button):
		Utilities.safe_connect(main_menu_button.pressed, _on_main_menu_pressed)

	_refresh_localized_ui()

	_beep_stream = _generate_tone(800.0, 0.15, false, 0.25)
	_flatline_stream = _generate_tone(350.0, 0.5, true, 0.08)
	_static_stream = _generate_white_noise(0.5, true, 0.015)

	_lerp_points.resize(HEALTHY_POINTS.size())
	for i: int in range(HEALTHY_POINTS.size()):
		_lerp_points[i] = HEALTHY_POINTS[i]

	if is_instance_valid(ecg_monitor):
		var ecg_mat: ShaderMaterial = (
			ecg_monitor.material if ecg_monitor.material is ShaderMaterial else null
		)
		if is_instance_valid(ecg_mat):
			ecg_mat.set_shader_parameter(PARAM_POINTS, HEALTHY_POINTS)

	Utilities.safe_connect(Events.player_died, play_death_sequence)
	Utilities.safe_connect(Events.font_scale_changed, _on_font_scale_changed)
	if is_instance_valid(recovery_menu):
		Utilities.safe_connect(recovery_menu.theme_changed, refresh_recovery_menu_layout)
	if is_instance_valid(SaveManager) and SaveManager.has_signal(&"load_completed"):
		Utilities.safe_connect(SaveManager.load_completed, _on_save_load_completed)


## Refreshes localized recovery labels when the active translation locale changes.
func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED:
		_refresh_localized_ui()


## Disconnects global signals and stops timers, tweens, and audio when leaving the scene tree.
func _exit_tree() -> void:
	_cancel_pending_timers()
	_kill_active_tweens()
	_stop_all_audio()
	if is_instance_valid(Events):
		if Events.player_died.is_connected(play_death_sequence):
			Events.player_died.disconnect(play_death_sequence)
		if Events.font_scale_changed.is_connected(_on_font_scale_changed):
			Events.font_scale_changed.disconnect(_on_font_scale_changed)
	if is_instance_valid(SaveManager) and SaveManager.has_signal(&"load_completed"):
		if SaveManager.load_completed.is_connected(_on_save_load_completed):
			SaveManager.load_completed.disconnect(_on_save_load_completed)


## Handles skip inputs via mouse, keyboard confirm/cancel, or gamepad when permitted,
## and consumes ui_cancel and exit whenever the death screen is active.
func _input(event: InputEvent) -> void:
	var is_active: bool = (
		visible or _is_dead or _skip_allowed or _recovery_menu_shown or _transition_started
	)
	if not is_active:
		return

	var is_cancel_or_exit: bool = (
		event.is_action_pressed(&"ui_cancel", true) or event.is_action_pressed(&"exit", true)
	)
	if not _skip_allowed or _recovery_menu_shown or _transition_started:
		if is_cancel_or_exit:
			var vp: Viewport = get_viewport()
			if is_instance_valid(vp):
				vp.set_input_as_handled()
		return

	if is_cancel_or_exit and event.is_echo():
		var vp: Viewport = get_viewport()
		if is_instance_valid(vp):
			vp.set_input_as_handled()
		return

	var should_skip: bool = false
	if (
		event.is_action_pressed(&"ui_accept")
		or event.is_action_pressed(&"ui_cancel")
		or event.is_action_pressed(&"exit")
	):
		should_skip = true
	elif event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		should_skip = mb.pressed
	elif event is InputEventJoypadButton:
		var joy_ev: InputEventJoypadButton = event as InputEventJoypadButton
		should_skip = joy_ev.pressed

	if should_skip:
		print("DeathScreen: _input() skipping death animation to reveal recovery menu.")
		_skip_allowed = false
		var vp: Viewport = get_viewport()
		if is_instance_valid(vp):
			vp.set_input_as_handled()
		_skip_to_recovery_menu()


## Advances ECG shader playback and triggers beep sounds over time.
func _process(delta: float) -> void:
	if not _is_dead or _active_effect != EffectType.ECG:
		return

	var prev_time: float = _shader_time
	_shader_time += delta * _target_speed

	var mat: ShaderMaterial = (
		ecg_monitor.material if ecg_monitor.material is ShaderMaterial else null
	)
	if is_instance_valid(mat):
		mat.set_shader_parameter(PARAM_U_TIME, _shader_time)

	var next_spike_time: float = float(_cycle_count) * (_aspect * 2.0)
	if prev_time < next_spike_time and _shader_time >= next_spike_time:
		if _cycle_count < 2:
			_play_beep()
		elif _cycle_count == 2 and not _flatline_started:
			_trigger_flatline()
		_cycle_count += 1


## Draws next non-repeating [enum EffectType] from pool.
func _get_next_effect() -> EffectType:
	print("DeathScreen: _get_next_effect() fetching effect from pool.")
	if _effect_pool.is_empty():
		var all_effects: Array = EffectType.values()
		for e: int in all_effects:
			_effect_pool.append(e as EffectType)
		_effect_pool.shuffle()

	var selected: EffectType = _effect_pool.pop_back()
	return selected


## Triggers full death takeover, starts selected effect, and schedules recovery menu reveal.
func play_death_sequence(death_state: int = DeathState.WALKING) -> void:
	print("DeathScreen: play_death_sequence() state: ", death_state)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	show()

	_cancel_pending_timers()
	_kill_active_tweens()
	_stop_all_audio()
	_skip_allowed = false
	_recovery_menu_shown = false
	_transition_started = false
	_is_dead = true
	_set_recovery_buttons_disabled(false)
	_refresh_localized_ui()

	death_label.text = tr(DEATH_MESSAGES.pick_random())
	death_label.modulate.a = 0.0
	background.modulate.a = 0.0

	if is_instance_valid(recovery_menu):
		recovery_menu.hide()
		recovery_menu.modulate.a = 0.0
	if is_instance_valid(skip_prompt_label):
		skip_prompt_label.hide()
		skip_prompt_label.modulate.a = 0.0
	if is_instance_valid(load_error_label):
		load_error_label.hide()
		load_error_label.text = ""

	var viewport_size: Vector2 = get_viewport().get_visible_rect().size
	_aspect = viewport_size.x / maxf(viewport_size.y, 1.0)

	_active_effect = _get_next_effect()
	var run_ecg_process: bool = _active_effect == EffectType.ECG and not _is_reduce_motion_active()
	set_process(run_ecg_process)
	print("DeathScreen: Active effect: ", _active_effect)

	_trigger_pain_overlay()
	_hide_all_effect_overlays()
	_start_effect(_active_effect, death_state)

	var current_seq: int = _sequence_id
	_schedule_delay(SKIP_ALLOW_DELAY, _allow_skipping.bind(current_seq))
	_schedule_delay(RECOVERY_MENU_REVEAL_DELAY, _show_recovery_menu.bind(current_seq))


## Dispatches the selected [enum EffectType] with full [VisualSafetyManager] gating.
func _start_effect(effect: EffectType, death_state: int = DeathState.WALKING) -> void:
	match effect:
		EffectType.ECG:
			_start_ecg_effect(death_state)
		EffectType.LAVA:
			_start_lava_effect()
		EffectType.CAVE_TUNNEL:
			_start_cave_tunnel_effect()
		EffectType.TV_STATIC:
			_start_tv_static_effect()
		EffectType.GLASS:
			_start_glass_effect()
		EffectType.JITTER:
			_start_jitter_effect()
		EffectType.BURN:
			_start_burn_effect()


## Triggers the pain vignette flash unless photosensitivity or reduce-motion mode is active.
func _trigger_pain_overlay() -> void:
	if not is_instance_valid(pain_overlay):
		return
	if _is_visual_safety_restricted():
		pain_overlay.hide()
		pain_overlay.color.a = 0.0
		return

	pain_overlay.show()
	pain_overlay.color.a = 0.6
	var flash_tween: Tween = _create_tracked_tween()
	if is_instance_valid(flash_tween):
		flash_tween.set_trans(Tween.TRANS_CUBIC)
		flash_tween.set_ease(Tween.EASE_OUT)
		flash_tween.tween_interval(0.3)
		flash_tween.tween_property(pain_overlay, "color:a", 0.0, 0.4)
		flash_tween.tween_callback(pain_overlay.hide)


## Runs a calm dark background fade fallback for photosensitivity or reduce-motion modes.
func _start_calm_dark_fade_effect() -> void:
	set_process(false)
	_hide_all_effect_overlays()
	var calm_tween: Tween = _create_tracked_tween(true)
	if not is_instance_valid(calm_tween):
		if is_instance_valid(background):
			background.modulate.a = 1.0
		if is_instance_valid(death_label):
			death_label.modulate.a = 1.0
		return

	if is_instance_valid(background):
		(
			calm_tween
			. tween_property(background, "modulate:a", 1.0, 1.2)
			. set_trans(Tween.TRANS_SINE)
			. set_ease(Tween.EASE_OUT)
		)
	if is_instance_valid(death_label):
		(
			calm_tween
			. tween_property(death_label, "modulate:a", 1.0, 1.0)
			. set_delay(0.4)
			. set_trans(Tween.TRANS_SINE)
			. set_ease(Tween.EASE_OUT)
		)


## Runs digital burn shader transition ramping into pure black.
func _start_burn_effect() -> void:
	print("DeathScreen: _start_burn_effect() starting burn transition.")
	if _is_reduce_motion_active():
		_start_calm_dark_fade_effect()
		return
	if not is_instance_valid(burn_overlay):
		push_error("DeathScreen: burn_overlay node is missing.")
		return

	var mat: ShaderMaterial = (
		burn_overlay.material if burn_overlay.material is ShaderMaterial else null
	)
	if not is_instance_valid(mat):
		push_error("DeathScreen: burn_overlay material is invalid.")
		return

	var effect_scale: float = _get_screen_effect_scale()
	var photosensitivity: bool = _is_photosensitivity_active()

	burn_overlay.show()
	burn_overlay.modulate.a = effect_scale if photosensitivity else 1.0
	mat.set_shader_parameter(PARAM_THRESHOLD, 1.2)

	var burn_duration: float = 3.2 if photosensitivity else 2.5
	var burn_tween: Tween = _create_tracked_tween(true)
	if is_instance_valid(burn_tween):
		(
			burn_tween
			. tween_property(mat, "shader_parameter/threshold", -0.2, burn_duration)
			. set_trans(Tween.TRANS_QUAD)
			. set_ease(Tween.EASE_IN)
		)
		if photosensitivity and is_instance_valid(background):
			(
				burn_tween
				. tween_property(background, "modulate:a", 1.0, 1.6)
				. set_trans(Tween.TRANS_SINE)
				. set_ease(Tween.EASE_OUT)
			)

	if is_instance_valid(death_label):
		var label_tween: Tween = _create_tracked_tween()
		label_tween.tween_interval(2.0)
		label_tween.tween_property(death_label, "modulate:a", 1.0, 1.2)


## Runs horizontal jitter glitch displacement ramping into pure black.
func _start_jitter_effect() -> void:
	print("DeathScreen: _start_jitter_effect() starting jitter transition.")
	if _is_visual_safety_restricted():
		if is_instance_valid(jitter_overlay):
			jitter_overlay.hide()
			var safe_mat: ShaderMaterial = (
				jitter_overlay.material if jitter_overlay.material is ShaderMaterial else null
			)
			if is_instance_valid(safe_mat):
				safe_mat.set_shader_parameter(PARAM_POWER, 0.0)
				safe_mat.set_shader_parameter(PARAM_INTENSITY, 0.0)
				safe_mat.set_shader_parameter(PARAM_BLACK_FADE, 0.0)
		_start_calm_dark_fade_effect()
		return

	if not is_instance_valid(jitter_overlay):
		push_error("DeathScreen: jitter_overlay node is missing.")
		return

	jitter_overlay.show()
	jitter_overlay.modulate.a = 1.0

	var mat: ShaderMaterial = (
		jitter_overlay.material if jitter_overlay.material is ShaderMaterial else null
	)
	if not is_instance_valid(mat):
		push_error("DeathScreen: jitter_overlay material is invalid.")
		return

	mat.set_shader_parameter(PARAM_POWER, 0.0)
	mat.set_shader_parameter(PARAM_INTENSITY, 0.0)
	mat.set_shader_parameter(PARAM_BLACK_FADE, 0.0)

	_play_static_audio()

	var jitter_tween: Tween = _create_tracked_tween(true)
	(
		jitter_tween
		. tween_property(mat, "shader_parameter/power", 0.9, 2.5)
		. set_trans(Tween.TRANS_QUAD)
		. set_ease(Tween.EASE_IN)
	)
	(
		jitter_tween
		. tween_property(mat, "shader_parameter/intensity", 1.0, 2.0)
		. set_trans(Tween.TRANS_QUAD)
		. set_ease(Tween.EASE_IN)
	)

	var fade_tween: Tween = _create_tracked_tween()
	fade_tween.tween_interval(0.8)
	(
		fade_tween
		. tween_property(mat, "shader_parameter/black_fade", 1.0, 1.8)
		. set_trans(Tween.TRANS_QUAD)
		. set_ease(Tween.EASE_IN)
	)

	if is_instance_valid(death_label):
		var label_tween: Tween = _create_tracked_tween()
		label_tween.tween_interval(2.0)
		label_tween.tween_property(death_label, "modulate:a", 1.0, 1.2)


## Runs full-screen glass distortion ramping into darkness.
func _start_glass_effect() -> void:
	print("DeathScreen: _start_glass_effect() starting glass distortion.")
	if _is_reduce_motion_active():
		_start_calm_dark_fade_effect()
		return

	if not is_instance_valid(glass_overlay):
		push_error("DeathScreen: glass_overlay node is missing.")
		return

	glass_overlay.show()
	glass_overlay.modulate.a = 1.0

	var mat: ShaderMaterial = (
		glass_overlay.material if glass_overlay.material is ShaderMaterial else null
	)
	if not is_instance_valid(mat):
		push_error("DeathScreen: glass_overlay material is invalid.")
		return

	var effect_scale: float = _get_screen_effect_scale()
	var start_lens_strength: float = lerpf(1.0, 1.8, effect_scale)
	var start_lens_curve: float = 0.15 * effect_scale
	var target_distortion: float = 1.0 * effect_scale
	var target_lens_strength: float = lerpf(1.0, 5.0, effect_scale)
	var target_lens_curve: float = 0.65 * effect_scale
	var target_chromatic: float = 0.35 * effect_scale

	mat.set_shader_parameter(PARAM_DISTORTION_MIX, 0.0)
	mat.set_shader_parameter(PARAM_LENS_STRENGTH, start_lens_strength)
	mat.set_shader_parameter(PARAM_LENS_CURVE, start_lens_curve)
	mat.set_shader_parameter(PARAM_CHROMATIC_SPREAD, 0.0)
	mat.set_shader_parameter(PARAM_BLACK_FADE, 0.0)
	mat.set_shader_parameter(PARAM_BOX_SIZE, Vector2(1.05, 1.05))
	mat.set_shader_parameter(PARAM_BOX_RADIUS, 0.25)
	mat.set_shader_parameter(PARAM_BORDER_WEIGHT, 0.0)

	var warp_tween: Tween = _create_tracked_tween(true)
	(
		warp_tween
		. tween_property(mat, "shader_parameter/distortion_mix", target_distortion, 1.4)
		. set_trans(Tween.TRANS_CUBIC)
		. set_ease(Tween.EASE_OUT)
	)
	(
		warp_tween
		. tween_property(mat, "shader_parameter/lens_strength", target_lens_strength, 2.4)
		. set_trans(Tween.TRANS_QUAD)
		. set_ease(Tween.EASE_IN_OUT)
	)
	(
		warp_tween
		. tween_property(mat, "shader_parameter/lens_curve", target_lens_curve, 2.4)
		. set_trans(Tween.TRANS_QUAD)
		. set_ease(Tween.EASE_IN_OUT)
	)
	(
		warp_tween
		. tween_property(mat, "shader_parameter/chromatic_spread", target_chromatic, 2.0)
		. set_trans(Tween.TRANS_QUAD)
		. set_ease(Tween.EASE_IN_OUT)
	)

	var black_tween: Tween = _create_tracked_tween()
	black_tween.tween_interval(1.2)
	(
		black_tween
		. tween_property(mat, "shader_parameter/black_fade", 1.0, 1.6)
		. set_trans(Tween.TRANS_QUAD)
		. set_ease(Tween.EASE_IN)
	)

	if is_instance_valid(death_label):
		var label_tween: Tween = _create_tracked_tween()
		label_tween.tween_interval(2.0)
		label_tween.tween_property(death_label, "modulate:a", 1.0, 1.2)


## Starts the hospital ECG monitor shader visual sequence.
func _start_ecg_effect(death_state: int) -> void:
	print("DeathScreen: _start_ecg_effect() starting ECG monitor.")
	if _is_reduce_motion_active():
		_start_calm_dark_fade_effect()
		return

	if not is_instance_valid(ecg_monitor):
		push_error("DeathScreen: ecg_monitor node is missing.")
		return

	ecg_monitor.show()
	ecg_monitor.modulate.a = 0.0

	_shader_time = -(_aspect * 0.5)
	_cycle_count = 0
	_flatline_started = false

	var effect_scale: float = _get_screen_effect_scale()
	var mat: ShaderMaterial = (
		ecg_monitor.material if ecg_monitor.material is ShaderMaterial else null
	)
	if is_instance_valid(mat):
		mat.set_shader_parameter(PARAM_POINTS, HEALTHY_POINTS)
		mat.set_shader_parameter(PARAM_RESOLUTION, get_viewport().get_visible_rect().size)

	var ecg_target_alpha: float = effect_scale if _is_photosensitivity_active() else 1.0
	var ecg_tween: Tween = _create_tracked_tween(true)
	if is_instance_valid(background):
		ecg_tween.tween_property(background, "modulate:a", 1.0, 3.0)
	ecg_tween.tween_property(ecg_monitor, "modulate:a", ecg_target_alpha, 3.0)
	if is_instance_valid(death_label):
		ecg_tween.tween_property(death_label, "modulate:a", 1.0, 3.0)

	match death_state:
		DeathState.CROUCHING:
			_target_speed = 2.0 * effect_scale
			_cycle_count = 3
			_trigger_flatline()
		DeathState.SPRINTING:
			_target_speed = 4.0 * effect_scale
		DeathState.WALKING, _:
			_target_speed = 2.0 * effect_scale


## Begins rising lava overlay shader sequence.
func _start_lava_effect() -> void:
	print("DeathScreen: _start_lava_effect() dynamically filling lava.")
	if _is_reduce_motion_active():
		if is_instance_valid(lava_overlay):
			lava_overlay.hide()
			var safe_lava_mat: ShaderMaterial = (
				lava_overlay.material if lava_overlay.material is ShaderMaterial else null
			)
			if is_instance_valid(safe_lava_mat):
				safe_lava_mat.set_shader_parameter(PARAM_SPEED, 0.0)
				safe_lava_mat.set_shader_parameter(PARAM_EMISSION, 0.0)
		_start_calm_dark_fade_effect()
		return

	lava_overlay.show()
	lava_overlay.modulate.a = 0.0

	var effect_scale: float = _get_screen_effect_scale()
	var lava_mat: ShaderMaterial = (
		lava_overlay.material if lava_overlay.material is ShaderMaterial else null
	)
	if is_instance_valid(lava_mat):
		lava_mat.set_shader_parameter(PARAM_SPEED, DEFAULT_LAVA_SPEED * effect_scale)
		lava_mat.set_shader_parameter(PARAM_EMISSION, 0.0)
		lava_mat.set_shader_parameter(PARAM_RESOLUTION, get_viewport().get_visible_rect().size)

	var target_alpha: float = effect_scale if _is_photosensitivity_active() else 1.0
	var lava_tween: Tween = _create_tracked_tween(true)
	if _is_photosensitivity_active() and is_instance_valid(background):
		lava_tween.tween_property(background, "modulate:a", 1.0, 2.0)
	lava_tween.tween_property(lava_overlay, "modulate:a", target_alpha, 2.5)
	lava_tween.tween_property(death_label, "modulate:a", 1.0, 3.0)

	if is_instance_valid(lava_mat):
		lava_tween.tween_property(lava_mat, "shader_parameter/emission", 1.8 * effect_scale, 3.0)


## Begins 3D cave tunnel raymarching shader sequence.
func _start_cave_tunnel_effect() -> void:
	print("DeathScreen: _start_cave_tunnel_effect() descending into cave tunnel.")
	if _is_visual_safety_restricted():
		if is_instance_valid(cave_tunnel_overlay):
			cave_tunnel_overlay.hide()
			var safe_cave_mat: ShaderMaterial = (
				cave_tunnel_overlay.material
				if cave_tunnel_overlay.material is ShaderMaterial
				else null
			)
			if is_instance_valid(safe_cave_mat):
				safe_cave_mat.set_shader_parameter(PARAM_SPEED, 0.0)
		_start_calm_dark_fade_effect()
		return

	cave_tunnel_overlay.show()
	cave_tunnel_overlay.modulate.a = 0.0

	var cave_mat: ShaderMaterial = (
		cave_tunnel_overlay.material if cave_tunnel_overlay.material is ShaderMaterial else null
	)
	if is_instance_valid(cave_mat):
		cave_mat.set_shader_parameter(PARAM_SPEED, DEFAULT_CAVE_SPEED)
		cave_mat.set_shader_parameter(PARAM_RESOLUTION, get_viewport().get_visible_rect().size)

	var tunnel_tween: Tween = _create_tracked_tween(true)
	tunnel_tween.tween_property(cave_tunnel_overlay, "modulate:a", 1.0, 2.5)
	tunnel_tween.tween_property(death_label, "modulate:a", 1.0, 3.0)


## Runs TV CRT static noise and picture reveal sequence.
func _start_tv_static_effect() -> void:
	print("DeathScreen: _start_tv_static_effect() starting TV static effect.")
	var strobe_allowed: bool = (
		VisualSafetyManager.is_strobe_allowed() if is_instance_valid(VisualSafetyManager) else true
	)
	if not strobe_allowed or _is_visual_safety_restricted():
		if is_instance_valid(tv_static_overlay):
			tv_static_overlay.hide()
			var safe_tv_mat: ShaderMaterial = (
				tv_static_overlay.material if tv_static_overlay.material is ShaderMaterial else null
			)
			if is_instance_valid(safe_tv_mat):
				safe_tv_mat.set_shader_parameter(PARAM_STATIC_INTENSITY, 0.0)
		_start_calm_dark_fade_effect()
		return

	if not is_instance_valid(tv_static_overlay):
		push_error("DeathScreen: tv_static_overlay node is missing.")
		return

	tv_static_overlay.show()
	var mat: ShaderMaterial = (
		tv_static_overlay.material if tv_static_overlay.material is ShaderMaterial else null
	)

	tv_static_overlay.modulate.a = 1.0
	if is_instance_valid(mat):
		mat.set_shader_parameter(PARAM_STATIC_INTENSITY, 1.0)

	_play_static_audio()

	var static_tween: Tween = _create_tracked_tween()
	static_tween.tween_interval(0.8)
	static_tween.tween_property(mat, "shader_parameter/static_intensity", 0.4, 0.06)
	static_tween.tween_property(mat, "shader_parameter/static_intensity", 0.8, 0.05)
	static_tween.tween_property(mat, "shader_parameter/static_intensity", 0.2, 0.08)
	static_tween.tween_property(mat, "shader_parameter/static_intensity", 0.5, 0.06)
	static_tween.tween_property(mat, "shader_parameter/static_intensity", 0.05, 0.12)

	if is_instance_valid(death_label):
		var text_tween: Tween = _create_tracked_tween()
		text_tween.tween_interval(1.2)
		text_tween.tween_property(death_label, "modulate:a", 1.0, 1.0)

	static_tween.tween_interval(2.2)
	static_tween.tween_property(mat, "shader_parameter/static_intensity", 0.45, 0.07)
	static_tween.tween_property(mat, "shader_parameter/static_intensity", 0.15, 0.05)
	static_tween.tween_property(mat, "shader_parameter/static_intensity", 0.75, 0.08)
	static_tween.tween_property(mat, "shader_parameter/static_intensity", 0.35, 0.06)
	static_tween.tween_property(mat, "shader_parameter/static_intensity", 1.0, 0.1)


## Transitions healthy ECG heartbeat into a flatline waveform.
func _trigger_flatline() -> void:
	if _flatline_started:
		return

	print("DeathScreen: _trigger_flatline() triggering flatline transition.")
	_flatline_started = true
	_play_flatline()

	var flatline_tween: Tween = _create_tracked_tween()
	var cycle_duration: float = (_aspect * 2.0) / maxf(_target_speed, 0.1)
	flatline_tween.tween_method(_lerp_heartbeat_to_flatline, 0.0, 1.0, cycle_duration * 0.8)

	if is_instance_valid(death_label) and death_label.modulate.a < 0.1:
		var text_tween: Tween = _create_tracked_tween()
		text_tween.tween_property(death_label, "modulate:a", 1.0, 3.0)


## Procedurally synthesizes a sine wave [AudioStreamWAV] buffer.
func _generate_tone(
	freq: float, duration: float, loop: bool, volume: float = 1.0
) -> AudioStreamWAV:
	#print("DeathScreen: _generate_tone() generating procedural audio tone.")
	var stream: AudioStreamWAV = AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = 44100

	var frames: int = int(stream.mix_rate * duration)
	var data: PackedByteArray = PackedByteArray()
	data.resize(frames * 2)

	for i: int in range(frames):
		var time: float = float(i) / float(stream.mix_rate)
		var sample: float = sin(time * freq * TAU)
		var envelope: float = 1.0
		if not loop:
			if time < 0.01:
				envelope = time / 0.01
			elif time > duration - 0.05:
				envelope = (duration - time) / 0.05

		var val: int = int(sample * envelope * 32767.0 * volume)
		var byte_idx: int = i * 2
		data[byte_idx] = val & 0xFF
		data[byte_idx + 1] = (val >> 8) & 0xFF

	stream.data = data
	if loop:
		stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
		stream.loop_begin = 0
		stream.loop_end = frames

	return stream


## Procedurally synthesizes a white noise [AudioStreamWAV] buffer.
func _generate_white_noise(duration: float, loop: bool, volume: float = 1.0) -> AudioStreamWAV:
	#print("DeathScreen: _generate_white_noise() generating procedural white noise.")
	var stream: AudioStreamWAV = AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = 44100

	var frames: int = int(stream.mix_rate * duration)
	var data: PackedByteArray = PackedByteArray()
	data.resize(frames * 2)

	for i: int in range(frames):
		var sample: float = randf_range(-1.0, 1.0)
		var val: int = int(sample * 32767.0 * volume)
		var byte_idx: int = i * 2
		data[byte_idx] = val & 0xFF
		data[byte_idx + 1] = (val >> 8) & 0xFF

	stream.data = data
	if loop:
		stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
		stream.loop_begin = 0
		stream.loop_end = frames

	return stream


## Zero-allocation in-place point interpolation for ECG shader waveform.
func _lerp_heartbeat_to_flatline(weight: float) -> void:
	for i: int in range(HEALTHY_POINTS.size()):
		_lerp_points[i] = HEALTHY_POINTS[i].lerp(FLATLINE_POINTS[i], weight)

	var mat: ShaderMaterial = (
		ecg_monitor.material if ecg_monitor.material is ShaderMaterial else null
	)
	if is_instance_valid(mat):
		mat.set_shader_parameter(PARAM_POINTS, _lerp_points)


## Plays one-shot heartbeat beep audio via [AudioPool].
func _play_beep() -> void:
	if not _is_dead:
		return
	print("DeathScreen: _play_beep() routing heartbeat beep to AudioPool.")
	AudioPool.play_sfx_2d(_beep_stream)


## Plays continuous flatline tone via [AudioPool].
func _play_flatline() -> void:
	if not _is_dead:
		return
	print("DeathScreen: _play_flatline() routing flatline tone to AudioPool.")
	_stop_all_audio()
	_active_loop_player = AudioPool.play_sfx_2d(_flatline_stream)


## Plays looping static noise via [AudioPool].
func _play_static_audio() -> void:
	if not _is_dead:
		return
	print("DeathScreen: _play_static_audio() routing static noise to AudioPool.")
	_stop_all_audio()
	_active_loop_player = AudioPool.play_sfx_2d(_static_stream)


## Halts active looping sound player.
func _stop_all_audio() -> void:
	print("DeathScreen: _stop_all_audio() stopping loop player.")
	if is_instance_valid(_active_loop_player):
		_active_loop_player.stop()
		_active_loop_player = null


## Sets [member _skip_allowed] to true and reveals the localized skip prompt.
func _allow_skipping(expected_sequence_id: int = -1) -> void:
	if expected_sequence_id >= 0 and expected_sequence_id != _sequence_id:
		return
	if not _is_dead or _recovery_menu_shown or _transition_started:
		return

	print("DeathScreen: _allow_skipping() input skip unlocked.")
	_skip_allowed = true
	if is_instance_valid(skip_prompt_label):
		skip_prompt_label.text = tr(TEXT_SKIP_PROMPT)
		skip_prompt_label.show()
		var prompt_tween: Tween = _create_tracked_tween()
		if is_instance_valid(prompt_tween):
			(
				prompt_tween
				. tween_property(skip_prompt_label, "modulate:a", 0.85, 0.35)
				. set_trans(Tween.TRANS_SINE)
				. set_ease(Tween.EASE_OUT)
			)
		else:
			skip_prompt_label.modulate.a = 0.85


## Skips the remaining death animation and immediately reveals the focused recovery menu.
func _skip_to_recovery_menu() -> void:
	if _recovery_menu_shown or _transition_started:
		return

	_cancel_pending_timers()
	_kill_active_tweens()
	set_process(false)
	_hide_all_effect_overlays()

	if is_instance_valid(pain_overlay):
		pain_overlay.hide()
		pain_overlay.color.a = 0.0
	if is_instance_valid(background):
		background.modulate.a = 1.0

	_show_recovery_menu(_sequence_id, true)


## Fades in the death message and recovery buttons, focusing the primary recovery action.
func _show_recovery_menu(expected_sequence_id: int = -1, from_skip: bool = false) -> void:
	if expected_sequence_id >= 0 and expected_sequence_id != _sequence_id:
		return
	if (not from_skip and not _is_dead) or _recovery_menu_shown or _transition_started:
		return

	_recovery_menu_shown = true
	_skip_allowed = false

	if is_instance_valid(skip_prompt_label):
		skip_prompt_label.hide()
		skip_prompt_label.modulate.a = 0.0

	_refresh_localized_ui()
	_refresh_load_save_button()

	if is_instance_valid(recovery_menu):
		recovery_menu.show()

	var reveal_tween: Tween = _create_tracked_tween(true)
	if is_instance_valid(reveal_tween):
		if is_instance_valid(death_label):
			(
				reveal_tween
				. tween_property(death_label, "modulate:a", 1.0, 0.3)
				. set_trans(Tween.TRANS_SINE)
				. set_ease(Tween.EASE_OUT)
			)
		if is_instance_valid(recovery_menu):
			(
				reveal_tween
				. tween_property(recovery_menu, "modulate:a", 1.0, 0.3)
				. set_trans(Tween.TRANS_SINE)
				. set_ease(Tween.EASE_OUT)
			)
	else:
		if is_instance_valid(death_label):
			death_label.modulate.a = 1.0
		if is_instance_valid(recovery_menu):
			recovery_menu.modulate.a = 1.0

	_focus_primary_recovery_button()


## Focuses the primary recovery action button for keyboard and gamepad navigation.
func _focus_primary_recovery_button() -> void:
	if is_instance_valid(recovery_menu) and is_instance_valid(UIFocusManager):
		var focused: Control = UIFocusManager.focus_first_valid(recovery_menu)
		if is_instance_valid(focused):
			return
	if is_instance_valid(retry_button) and retry_button.visible and not retry_button.disabled:
		retry_button.grab_focus()


## Updates localized text for all recovery buttons and the skip prompt label.
func _refresh_localized_ui() -> void:
	if is_instance_valid(retry_button):
		retry_button.text = tr(TEXT_RETRY)
	if is_instance_valid(load_last_save_button):
		load_last_save_button.text = tr(TEXT_LOAD_LAST_SAVE)
	if is_instance_valid(main_menu_button):
		main_menu_button.text = tr(TEXT_MAIN_MENU)
	if is_instance_valid(skip_prompt_label):
		skip_prompt_label.text = tr(TEXT_SKIP_PROMPT)
	if is_instance_valid(load_error_label) and load_error_label.visible:
		load_error_label.text = tr(TEXT_LOAD_FAILED)
	refresh_recovery_menu_layout()


## Expands [member recovery_menu] symmetrically around its horizontal center anchor to fit
## localized recovery buttons across font scales and OpenDyslexic metrics.
func refresh_recovery_menu_layout() -> void:
	if not is_instance_valid(recovery_menu):
		return
	var viewport_width: float = 1280.0
	var vp: Viewport = get_viewport()
	if is_instance_valid(vp):
		var visible_w: float = vp.get_visible_rect().size.x
		if visible_w > 0.0:
			viewport_width = visible_w
	var max_menu_width: float = maxf(
		RECOVERY_MENU_MIN_WIDTH, viewport_width - RECOVERY_MENU_VIEWPORT_MARGIN
	)

	var buttons: Array[Button] = [retry_button, load_last_save_button, main_menu_button]
	var max_button_width: float = 0.0
	for btn: Button in buttons:
		if not is_instance_valid(btn):
			continue
		var font: Font = btn.get_theme_font(&"font")
		var font_size: int = btn.get_theme_font_size(&"font_size")
		var btn_style: StyleBox = btn.get_theme_stylebox(&"normal")
		var btn_pad_x: float = btn_style.get_minimum_size().x if btn_style != null else 16.0
		var text_width: float = 0.0
		if font != null:
			text_width = (
				font.get_string_size(btn.text, HORIZONTAL_ALIGNMENT_CENTER, -1, font_size).x
			)
		var needed_w: float = ceilf(text_width + btn_pad_x + RECOVERY_BUTTON_EXTRA_PADDING)
		max_button_width = maxf(max_button_width, needed_w)

	var target_width: float = clampf(max_button_width, RECOVERY_MENU_MIN_WIDTH, max_menu_width)
	var half_width: float = target_width * 0.5
	recovery_menu.custom_minimum_size.x = target_width
	recovery_menu.offset_left = -half_width
	recovery_menu.offset_right = half_width
	recovery_menu.reset_size()


## Refreshes recovery menu sizing after global font scaling updates.
func _on_font_scale_changed(_scale_factor: float) -> void:
	refresh_recovery_menu_layout()


## Shows the Load Last Save button only when a valid save file exists.
func _refresh_load_save_button() -> void:
	if not is_instance_valid(load_last_save_button):
		return
	var can_load: bool = (
		is_instance_valid(SaveManager)
		and SaveManager.has_saves()
		and not _get_most_recent_save_base_path().is_empty()
	)
	load_last_save_button.visible = can_load


## Returns the most recent save metadata dictionary by ISO timestamp with mtime/ID fallbacks.
func _select_most_recent_save(saves: Array[Dictionary]) -> Dictionary:
	return SAVE_MANAGER_SCRIPT.select_most_recent_save(saves)


## Queries [SaveManager] for the newest save base path across all saves.
func _get_most_recent_save_base_path() -> String:
	if not is_instance_valid(SaveManager) or not SaveManager.has_saves():
		return ""
	return SaveManager.get_most_recent_save_base_path()


## Resolves the active playable level scene path or falls back to the main menu.
func _resolve_retry_scene_path() -> String:
	var candidates: Array[String] = []
	var tree: SceneTree = get_tree()
	if is_instance_valid(tree) and is_instance_valid(tree.current_scene):
		var current_path: String = tree.current_scene.scene_file_path
		if not current_path.is_empty():
			candidates.append(current_path)
	if is_instance_valid(Global) and is_instance_valid(Global.main):
		var main_path: String = Global.main.scene_file_path
		if not main_path.is_empty() and not candidates.has(main_path):
			candidates.append(main_path)

	for path: String in candidates:
		if path == MAIN_MENU_SCENE_PATH:
			continue
		var valid_level: bool = (
			SaveManager.is_valid_level_path(path)
			if is_instance_valid(SaveManager)
			else path.begins_with("res://levels/")
		)
		if valid_level and ResourceLoader.exists(path):
			return path

	return MAIN_MENU_SCENE_PATH


## Reloads the current playable level through [SceneTransition] or falls back to main menu.
func _on_retry_pressed() -> void:
	if not is_inside_tree() or _transition_started:
		return

	var target_path: String = _resolve_retry_scene_path()
	print("DeathScreen: _on_retry_pressed() reloading scene: ", target_path)
	_prepare_for_recovery_transition()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	SceneTransition.change_scene_to_file(target_path, 0.5)


## Loads the newest valid save game via [SaveManager.load_save_game].
func _on_load_last_save_pressed() -> void:
	if not is_inside_tree() or _transition_started:
		return

	var latest_base_path: String = _get_most_recent_save_base_path()
	if latest_base_path.is_empty():
		_refresh_load_save_button()
		return

	print("DeathScreen: _on_load_last_save_pressed() loading save: ", latest_base_path)
	if is_instance_valid(load_error_label):
		load_error_label.hide()
		load_error_label.text = ""
	_prepare_for_recovery_transition()
	var load_ok: bool = await SaveManager.load_save_game(latest_base_path)

	if not is_inside_tree():
		return
	var in_error_state: bool = (
		is_instance_valid(SceneTransition)
		and SceneTransition.get_state() == SceneTransition.TransitionState.ERROR
	)
	if load_ok and not in_error_state:
		_hide_death_screen()
		return

	_transition_started = false
	_set_recovery_buttons_disabled(false)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	show()
	if is_instance_valid(recovery_menu):
		recovery_menu.show()
		recovery_menu.modulate.a = 1.0
	if is_instance_valid(load_error_label):
		load_error_label.text = tr(TEXT_LOAD_FAILED)
		load_error_label.show()
	_focus_primary_recovery_button()


## Transitions back to the main menu when the player selects Main Menu.
func _on_main_menu_pressed() -> void:
	_return_to_main_menu()


## Cleans up state and transitions to main menu via [SceneTransition].
func _return_to_main_menu() -> void:
	if not is_inside_tree() or _transition_started:
		return

	print("DeathScreen: _return_to_main_menu() transitioning to main menu.")
	_prepare_for_recovery_transition()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	SceneTransition.change_scene_to_file(MAIN_MENU_SCENE_PATH, 0.5)


## Stops all timers, tweens, and looping audio and locks out duplicate transitions.
func _prepare_for_recovery_transition() -> void:
	_transition_started = true
	_is_dead = false
	_skip_allowed = false
	set_process(false)
	_cancel_pending_timers()
	_kill_active_tweens()
	_stop_all_audio()
	_set_recovery_buttons_disabled(true)


## Dismisses the death screen when any save load completes (e.g. F9 quickload or console load).
func _on_save_load_completed(_base_path: String, _same_level: bool) -> void:
	if not is_inside_tree():
		return
	var is_active: bool = (
		visible or _is_dead or _skip_allowed or _recovery_menu_shown or _transition_started
	)
	if is_active:
		_hide_death_screen()


## Resets overlays and hides [DeathScreen] after an in-place same-scene save load.
func _hide_death_screen() -> void:
	_transition_started = false
	_recovery_menu_shown = false
	_is_dead = false
	_skip_allowed = false
	set_process(false)
	_cancel_pending_timers()
	_kill_active_tweens()
	_stop_all_audio()
	_hide_all_effect_overlays()
	if is_instance_valid(pain_overlay):
		pain_overlay.hide()
		pain_overlay.color.a = 0.0
	if is_instance_valid(recovery_menu):
		recovery_menu.hide()
		recovery_menu.modulate.a = 0.0
	if is_instance_valid(skip_prompt_label):
		skip_prompt_label.hide()
		skip_prompt_label.modulate.a = 0.0
	if is_instance_valid(load_error_label):
		load_error_label.hide()
		load_error_label.text = ""
	if is_instance_valid(death_label):
		death_label.modulate.a = 0.0
	if is_instance_valid(background):
		background.modulate.a = 0.0
	_set_recovery_buttons_disabled(false)
	hide()


## Enables or disables all recovery menu buttons.
func _set_recovery_buttons_disabled(disabled: bool) -> void:
	if is_instance_valid(retry_button):
		retry_button.disabled = disabled
	if is_instance_valid(load_last_save_button):
		load_last_save_button.disabled = disabled
	if is_instance_valid(main_menu_button):
		main_menu_button.disabled = disabled


## Hides all 7 shader effect overlays.
func _hide_all_effect_overlays() -> void:
	if is_instance_valid(ecg_monitor):
		ecg_monitor.hide()
	if is_instance_valid(lava_overlay):
		lava_overlay.hide()
	if is_instance_valid(cave_tunnel_overlay):
		cave_tunnel_overlay.hide()
	if is_instance_valid(tv_static_overlay):
		tv_static_overlay.hide()
	if is_instance_valid(glass_overlay):
		glass_overlay.hide()
	if is_instance_valid(jitter_overlay):
		jitter_overlay.hide()
	if is_instance_valid(burn_overlay):
		burn_overlay.hide()


## Creates and tracks a [Tween] so it can be cleanly stopped on skip or transition.
func _create_tracked_tween(parallel: bool = false) -> Tween:
	if not is_inside_tree():
		return null
	var tw: Tween = create_tween()
	if parallel:
		tw.set_parallel(true)
	_active_tweens.append(tw)
	return tw


## Kills all tracked tweens and clears the tracking array.
func _kill_active_tweens() -> void:
	for tw: Tween in _active_tweens:
		Utilities.safe_kill_tween(tw)
	_active_tweens.clear()


## Schedules and tracks a one-shot [SceneTreeTimer] callback.
func _schedule_delay(delay_seconds: float, callable: Callable) -> SceneTreeTimer:
	var timer: SceneTreeTimer = Utilities.delay_call(self, delay_seconds, callable)
	if is_instance_valid(timer):
		_active_timers.append({"timer": timer, "callable": callable})
	return timer


## Cancels all pending tracked delay timers and advances the sequence generation.
func _cancel_pending_timers() -> void:
	_sequence_id += 1
	for entry: Dictionary in _active_timers:
		var raw_timer: Variant = entry.get("timer", null)
		var raw_cb: Variant = entry.get("callable", Callable())
		if raw_timer is SceneTreeTimer and raw_cb is Callable:
			var timer: SceneTreeTimer = raw_timer as SceneTreeTimer
			var cb: Callable = raw_cb as Callable
			if is_instance_valid(timer) and cb.is_valid() and timer.timeout.is_connected(cb):
				timer.timeout.disconnect(cb)
	_active_timers.clear()


## Returns true when [VisualSafetyManager] photosensitivity mode is active.
func _is_photosensitivity_active() -> bool:
	if not is_instance_valid(VisualSafetyManager):
		return false
	return VisualSafetyManager.is_photosensitivity_active()


## Returns true when [VisualSafetyManager] reduce-motion mode is active.
func _is_reduce_motion_active() -> bool:
	if not is_instance_valid(VisualSafetyManager):
		return false
	return VisualSafetyManager.is_reduce_motion_active()


## Returns true when either photosensitivity or reduce-motion protections are active.
func _is_visual_safety_restricted() -> bool:
	return _is_photosensitivity_active() or _is_reduce_motion_active()


## Returns the screen effect intensity scalar from [VisualSafetyManager].
func _get_screen_effect_scale() -> float:
	if not is_instance_valid(VisualSafetyManager):
		return 1.0
	return VisualSafetyManager.get_screen_effect_scale()
