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

## Procedural audio stream for healthy heart beeps.
var _beep_stream: AudioStreamWAV

## Procedural audio stream for heart flatline tone.
var _flatline_stream: AudioStreamWAV

## Procedural audio stream for TV static noise.
var _static_stream: AudioStreamWAV

## Active looping audio player managed by [AudioPool].
var _active_loop_player: AudioStreamPlayer = null

## Whether the player is currently permitted to skip screen.
var _skip_allowed: bool = false

## Indicates if a death sequence is actively running.
var _is_dead: bool = false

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


## Initializes node references, audio buffers, and signal listeners.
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

	if is_instance_valid(ecg_monitor):
		ecg_monitor.hide()
	if is_instance_valid(lava_overlay):
		lava_overlay.hide()
	if is_instance_valid(cave_tunnel_overlay):
		cave_tunnel_overlay.hide()
		cave_tunnel_overlay.color = Color.WHITE
	if is_instance_valid(tv_static_overlay):
		tv_static_overlay.hide()
	if is_instance_valid(glass_overlay):
		glass_overlay.hide()
	if is_instance_valid(jitter_overlay):
		jitter_overlay.hide()
	if is_instance_valid(burn_overlay):
		burn_overlay.hide()
	if is_instance_valid(pain_overlay):
		pain_overlay.hide()
		pain_overlay.color = Color(1.0, 0.0, 0.0, 0.0)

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

	if Events.has_signal(&"player_died"):
		Utilities.safe_connect(Events.player_died, play_death_sequence)


## Disconnects global signals and stops looping audio when leaving the scene tree.
func _exit_tree() -> void:
	_stop_all_audio()
	if is_instance_valid(Events) and Events.has_signal(&"player_died"):
		if Events.player_died.is_connected(play_death_sequence):
			Events.player_died.disconnect(play_death_sequence)


## Handles skip inputs via mouse, keyboard, or gamepad when permitted.
func _input(event: InputEvent) -> void:
	if not _skip_allowed:
		return

	var should_skip: bool = false
	if event.is_action_pressed(&"ui_accept") or event.is_action_pressed(&"ui_cancel"):
		should_skip = true
	elif event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		should_skip = mb.pressed
	elif event is InputEventKey:
		var key_ev: InputEventKey = event as InputEventKey
		should_skip = key_ev.pressed and not key_ev.echo
	elif event is InputEventJoypadButton:
		var joy_ev: InputEventJoypadButton = event as InputEventJoypadButton
		should_skip = joy_ev.pressed

	if should_skip:
		print("DeathScreen: _input() skipping death screen.")
		_skip_allowed = false
		var vp: Viewport = get_viewport()
		if is_instance_valid(vp):
			vp.set_input_as_handled()
		_return_to_main_menu()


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


## Triggers full death takeover and starts selected effect.
func play_death_sequence(death_state: int = DeathState.WALKING) -> void:
	print("DeathScreen: play_death_sequence() state: ", death_state)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	show()

	_stop_all_audio()
	_skip_allowed = false
	_is_dead = true
	death_label.text = tr(DEATH_MESSAGES.pick_random())

	var viewport_size: Vector2 = get_viewport().get_visible_rect().size
	_aspect = viewport_size.x / viewport_size.y

	_active_effect = _get_next_effect()
	set_process(_active_effect == EffectType.ECG)
	print("DeathScreen: Active effect: ", _active_effect)

	background.modulate.a = 0.0

	if is_instance_valid(pain_overlay):
		pain_overlay.show()
		pain_overlay.color.a = 0.6
		var flash_tween: Tween = Utilities.reset_tween_ext(
			self, null, Tween.TRANS_CUBIC, Tween.EASE_OUT
		)
		if is_instance_valid(flash_tween):
			flash_tween.tween_interval(0.3)
			flash_tween.tween_property(pain_overlay, "color:a", 0.0, 0.4)
			flash_tween.tween_callback(pain_overlay.hide)

	ecg_monitor.hide()
	lava_overlay.hide()
	cave_tunnel_overlay.hide()
	if is_instance_valid(tv_static_overlay):
		tv_static_overlay.hide()
	if is_instance_valid(glass_overlay):
		glass_overlay.hide()
	if is_instance_valid(jitter_overlay):
		jitter_overlay.hide()
	if is_instance_valid(burn_overlay):
		burn_overlay.hide()

	match _active_effect:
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

	Utilities.delay_call(self, 3.0, _allow_skipping)
	Utilities.delay_call(self, 10.0, _return_to_main_menu)


## Runs digital burn shader transition ramping into pure black.
func _start_burn_effect() -> void:
	print("DeathScreen: _start_burn_effect() starting burn transition.")
	if not is_instance_valid(burn_overlay):
		push_error("DeathScreen: burn_overlay node is missing.")
		return

	burn_overlay.show()
	burn_overlay.modulate.a = 1.0

	var mat: ShaderMaterial = (
		burn_overlay.material if burn_overlay.material is ShaderMaterial else null
	)
	if not is_instance_valid(mat):
		push_error("DeathScreen: burn_overlay material is invalid.")
		return

	mat.set_shader_parameter(PARAM_THRESHOLD, 1.2)

	var burn_tween: Tween = Utilities.reset_tween_ext(self, null, Tween.TRANS_QUAD, Tween.EASE_IN)
	if is_instance_valid(burn_tween):
		burn_tween.tween_property(mat, "shader_parameter/threshold", -0.2, 2.5)

	if is_instance_valid(death_label):
		var label_tween: Tween = create_tween()
		label_tween.tween_interval(2.0)
		label_tween.tween_property(death_label, "modulate:a", 1.0, 1.2)


## Runs horizontal jitter glitch displacement ramping into pure black.
func _start_jitter_effect() -> void:
	print("DeathScreen: _start_jitter_effect() starting jitter transition.")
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

	var jitter_tween: Tween = create_tween().set_parallel(true)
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

	var fade_tween: Tween = create_tween()
	fade_tween.tween_interval(0.8)
	(
		fade_tween
		. tween_property(mat, "shader_parameter/black_fade", 1.0, 1.8)
		. set_trans(Tween.TRANS_QUAD)
		. set_ease(Tween.EASE_IN)
	)

	if is_instance_valid(death_label):
		var label_tween: Tween = create_tween()
		label_tween.tween_interval(2.0)
		label_tween.tween_property(death_label, "modulate:a", 1.0, 1.2)


## Runs full-screen glass distortion ramping into darkness.
func _start_glass_effect() -> void:
	print("DeathScreen: _start_glass_effect() starting glass distortion.")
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

	mat.set_shader_parameter(PARAM_DISTORTION_MIX, 0.0)
	mat.set_shader_parameter(PARAM_LENS_STRENGTH, 1.8)
	mat.set_shader_parameter(PARAM_LENS_CURVE, 0.15)
	mat.set_shader_parameter(PARAM_CHROMATIC_SPREAD, 0.0)
	mat.set_shader_parameter(PARAM_BLACK_FADE, 0.0)
	mat.set_shader_parameter(PARAM_BOX_SIZE, Vector2(1.05, 1.05))
	mat.set_shader_parameter(PARAM_BOX_RADIUS, 0.25)
	mat.set_shader_parameter(PARAM_BORDER_WEIGHT, 0.0)

	var warp_tween: Tween = create_tween().set_parallel(true)
	(
		warp_tween
		. tween_property(mat, "shader_parameter/distortion_mix", 1.0, 1.4)
		. set_trans(Tween.TRANS_CUBIC)
		. set_ease(Tween.EASE_OUT)
	)
	(
		warp_tween
		. tween_property(mat, "shader_parameter/lens_strength", 5.0, 2.4)
		. set_trans(Tween.TRANS_QUAD)
		. set_ease(Tween.EASE_IN_OUT)
	)
	(
		warp_tween
		. tween_property(mat, "shader_parameter/lens_curve", 0.65, 2.4)
		. set_trans(Tween.TRANS_QUAD)
		. set_ease(Tween.EASE_IN_OUT)
	)
	(
		warp_tween
		. tween_property(mat, "shader_parameter/chromatic_spread", 0.35, 2.0)
		. set_trans(Tween.TRANS_QUAD)
		. set_ease(Tween.EASE_IN_OUT)
	)

	var black_tween: Tween = create_tween()
	black_tween.tween_interval(1.2)
	(
		black_tween
		. tween_property(mat, "shader_parameter/black_fade", 1.0, 1.6)
		. set_trans(Tween.TRANS_QUAD)
		. set_ease(Tween.EASE_IN)
	)

	if is_instance_valid(death_label):
		var label_tween: Tween = create_tween()
		label_tween.tween_interval(2.0)
		label_tween.tween_property(death_label, "modulate:a", 1.0, 1.2)


## Starts the hospital ECG monitor shader visual sequence.
func _start_ecg_effect(death_state: int) -> void:
	print("DeathScreen: _start_ecg_effect() starting ECG monitor.")
	if not is_instance_valid(ecg_monitor):
		push_error("DeathScreen: ecg_monitor node is missing.")
		return

	ecg_monitor.show()
	ecg_monitor.modulate.a = 0.0

	_shader_time = -(_aspect * 0.5)
	_cycle_count = 0
	_flatline_started = false

	var mat: ShaderMaterial = (
		ecg_monitor.material if ecg_monitor.material is ShaderMaterial else null
	)
	if is_instance_valid(mat):
		mat.set_shader_parameter(PARAM_POINTS, HEALTHY_POINTS)
		mat.set_shader_parameter(PARAM_RESOLUTION, get_viewport().get_visible_rect().size)

	var ecg_tween: Tween = create_tween().set_parallel(true)
	if is_instance_valid(background):
		ecg_tween.tween_property(background, "modulate:a", 1.0, 3.0)
	ecg_tween.tween_property(ecg_monitor, "modulate:a", 1.0, 3.0)
	if is_instance_valid(death_label):
		ecg_tween.tween_property(death_label, "modulate:a", 1.0, 3.0)

	match death_state:
		DeathState.CROUCHING:
			_target_speed = 2.0
			_cycle_count = 3
			_trigger_flatline()
		DeathState.SPRINTING:
			_target_speed = 4.0
		DeathState.WALKING, _:
			_target_speed = 2.0


## Begins rising lava overlay shader sequence.
func _start_lava_effect() -> void:
	print("DeathScreen: _start_lava_effect() dynamically filling lava.")
	lava_overlay.show()
	lava_overlay.modulate.a = 0.0

	var lava_mat: ShaderMaterial = (
		lava_overlay.material if lava_overlay.material is ShaderMaterial else null
	)
	if is_instance_valid(lava_mat):
		lava_mat.set_shader_parameter(PARAM_EMISSION, 0.0)
		lava_mat.set_shader_parameter(PARAM_RESOLUTION, get_viewport().get_visible_rect().size)

	var lava_tween: Tween = create_tween().set_parallel(true)
	lava_tween.tween_property(lava_overlay, "modulate:a", 1.0, 2.5)
	lava_tween.tween_property(death_label, "modulate:a", 1.0, 3.0)

	if is_instance_valid(lava_mat):
		lava_tween.tween_property(lava_mat, "shader_parameter/emission", 1.8, 3.0)


## Begins 3D cave tunnel raymarching shader sequence.
func _start_cave_tunnel_effect() -> void:
	print("DeathScreen: _start_cave_tunnel_effect() descending into cave tunnel.")
	cave_tunnel_overlay.show()
	cave_tunnel_overlay.modulate.a = 0.0

	var cave_mat: ShaderMaterial = (
		cave_tunnel_overlay.material if cave_tunnel_overlay.material is ShaderMaterial else null
	)
	if is_instance_valid(cave_mat):
		cave_mat.set_shader_parameter(PARAM_RESOLUTION, get_viewport().get_visible_rect().size)

	var tunnel_tween: Tween = create_tween().set_parallel(true)
	tunnel_tween.tween_property(cave_tunnel_overlay, "modulate:a", 1.0, 2.5)
	tunnel_tween.tween_property(death_label, "modulate:a", 1.0, 3.0)


## Runs TV CRT static noise and picture reveal sequence.
func _start_tv_static_effect() -> void:
	print("DeathScreen: _start_tv_static_effect() starting TV static effect.")
	if not is_instance_valid(tv_static_overlay):
		push_error("DeathScreen: tv_static_overlay node is missing.")
		return

	tv_static_overlay.show()
	var strobe_allowed: bool = (
		VisualSafetyManager.is_strobe_allowed() if is_instance_valid(VisualSafetyManager) else true
	)

	var mat: ShaderMaterial = (
		tv_static_overlay.material if tv_static_overlay.material is ShaderMaterial else null
	)

	if not strobe_allowed:
		tv_static_overlay.modulate.a = 0.0
		if is_instance_valid(mat):
			mat.set_shader_parameter(PARAM_STATIC_INTENSITY, 0.25)
		_play_static_audio()

		var safe_tween: Tween = create_tween().set_parallel(true)
		(
			safe_tween
			. tween_property(tv_static_overlay, "modulate:a", 0.6, 1.2)
			. set_trans(Tween.TRANS_SINE)
			. set_ease(Tween.EASE_OUT)
		)
		if is_instance_valid(death_label):
			(
				safe_tween
				. tween_property(death_label, "modulate:a", 1.0, 1.0)
				. set_delay(0.6)
				. set_trans(Tween.TRANS_SINE)
				. set_ease(Tween.EASE_OUT)
			)
		return

	tv_static_overlay.modulate.a = 1.0
	if is_instance_valid(mat):
		mat.set_shader_parameter(PARAM_STATIC_INTENSITY, 1.0)

	_play_static_audio()

	var static_tween: Tween = create_tween()
	static_tween.tween_interval(0.8)
	static_tween.tween_property(mat, "shader_parameter/static_intensity", 0.4, 0.06)
	static_tween.tween_property(mat, "shader_parameter/static_intensity", 0.8, 0.05)
	static_tween.tween_property(mat, "shader_parameter/static_intensity", 0.2, 0.08)
	static_tween.tween_property(mat, "shader_parameter/static_intensity", 0.5, 0.06)
	static_tween.tween_property(mat, "shader_parameter/static_intensity", 0.05, 0.12)

	if is_instance_valid(death_label):
		var text_tween: Tween = create_tween()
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

	var flatline_tween: Tween = create_tween()
	var cycle_duration: float = (_aspect * 2.0) / _target_speed
	flatline_tween.tween_method(_lerp_heartbeat_to_flatline, 0.0, 1.0, cycle_duration * 0.8)

	if is_instance_valid(death_label) and death_label.modulate.a < 0.1:
		var text_tween: Tween = create_tween()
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


## Sets [member _skip_allowed] to true allowing player skip.
func _allow_skipping() -> void:
	print("DeathScreen: _allow_skipping() input skip unlocked.")
	_skip_allowed = true


## Cleans up state and transitions to main menu via [SceneTransition].
func _return_to_main_menu() -> void:
	if not is_inside_tree():
		return

	print("DeathScreen: _return_to_main_menu() transitioning to main menu.")
	_is_dead = false
	set_process(false)
	_stop_all_audio()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	SceneTransition.change_scene_to_file("res://ui/main_menu.tscn", 0.5)
