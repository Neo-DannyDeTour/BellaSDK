## Scripted 3-car burning subway train streaking through the tunnel on trigger.
class_name BurningMetroTrain
extends Node3D

## Emitted when the burning train finishes streaking past and hides again.
signal train_passed

## Default passby speed duration in seconds when [method launch_train] uses default.
const DEFAULT_TRAVEL_DURATION: float = 3.2
## Base light energy for flickering train fire lights.
const BASE_LIGHT_ENERGY: float = 4.5
## Flicker amplitude around [constant BASE_LIGHT_ENERGY].
const FLICKER_AMPLITUDE: float = 1.8

@export_group("Train Trajectory & Timing")
## Local displacement applied to the train body during passby.
@export var travel_offset: Vector3 = Vector3(0.0, 0.0, 110.0)

## Default duration in seconds for the passby tween.
@export var default_duration: float = DEFAULT_TRAVEL_DURATION

@export_group("Node References")
## Moving [Node3D] carrying the 3 train cars, fire volumes, particles, lights, and audio.
@export var train_body: Node3D = null

## Fire ember [GPUParticles3D] emitter attached to the train.
@export var ember_particles: GPUParticles3D = null

## Dark smoke [GPUParticles3D] emitter attached to the train.
@export var smoke_particles: GPUParticles3D = null

## Passby fire and rumble [AudioStreamPlayer3D] mounted on the moving train.
@export var passby_audio: AudioStreamPlayer3D = null

## Flickering orange [OmniLight3D]s illuminating tunnel walls during passby.
@export var fire_lights: Array[OmniLight3D] = []

## Active tween driving train translation along [member travel_offset].
var _travel_tween: Tween = null

## True while the train is actively streaking through the tunnel.
var _is_running: bool = false

## Accumulated time driving smooth organic fire light flicker.
var _flicker_time: float = 0.0

## Resting local position of the moving node before launch.
var _rest_pos: Vector3 = Vector3.ZERO


## Starts hidden and idle with processing disabled until [method launch_train] is called.
func _ready() -> void:
	set_process(false)
	set_physics_process(false)
	_resolve_nodes()
	_rest_pos = train_body.position if is_instance_valid(train_body) else position
	_set_active_visuals(false)
	if is_instance_valid(Events):
		Utilities.safe_connect(
			Events.photosensitivity_mode_toggled, _on_photosensitivity_mode_toggled
		)


## Cleans up active passby tweens when removed from the scene tree.
func _exit_tree() -> void:
	if (
		is_instance_valid(Events)
		and Events.photosensitivity_mode_toggled.is_connected(_on_photosensitivity_mode_toggled)
	):
		Events.photosensitivity_mode_toggled.disconnect(_on_photosensitivity_mode_toggled)
	Utilities.safe_kill_tween(_travel_tween)


## Updates organic fire light flicker while the train is actively passing.
func _process(delta: float) -> void:
	if not _is_running:
		set_process(false)
		return
	if not _is_strobe_allowed():
		_apply_steady_fire_lights()
		set_process(false)
		return
	_flicker_time += delta
	for i: int in range(fire_lights.size()):
		var light: OmniLight3D = fire_lights[i]
		if not is_instance_valid(light):
			continue
		var phase: float = _flicker_time * (14.0 + float(i) * 3.7) + float(i) * 1.9
		var wave: float = sin(phase) * 0.6 + sin(phase * 2.3) * 0.4
		light.light_energy = maxf(0.5, BASE_LIGHT_ENERGY + wave * FLICKER_AMPLITUDE)


## Unhides the burning train, enables fire VFX/SFX, streaks along [member travel_offset],
## emits [signal train_passed], then hides and sleeps.
func launch_train(duration: float = -1.0) -> void:
	if _is_running:
		return

	var travel_dur: float = duration if duration > 0.0 else default_duration
	var mover: Node3D = train_body if is_instance_valid(train_body) else self
	mover.position = _rest_pos
	_is_running = true
	_flicker_time = 0.0

	_set_active_visuals(true)
	if _is_strobe_allowed():
		set_process(not fire_lights.is_empty())
	else:
		_apply_steady_fire_lights()
		set_process(false)

	if is_instance_valid(passby_audio) and passby_audio.stream != null:
		passby_audio.play()

	print("BurningMetroTrain: Launching train across ", travel_offset, " in ", travel_dur, "s.")

	if travel_dur <= 0.0 or not is_inside_tree():
		mover.position = _rest_pos + travel_offset
		_finish_passby(mover)
		return

	_travel_tween = Utilities.reset_tween(self, _travel_tween)
	if not is_instance_valid(_travel_tween):
		_finish_passby(mover)
		return
	_travel_tween.set_trans(Tween.TRANS_LINEAR)
	_travel_tween.tween_property(mover, "position", _rest_pos + travel_offset, travel_dur)
	_travel_tween.tween_callback(_finish_passby.bind(mover))


## Returns true while the train passby animation is in progress.
func is_train_running() -> bool:
	return _is_running


## Resolves default child VFX, light, and audio nodes when omitted.
func _resolve_nodes() -> void:
	if not is_instance_valid(train_body):
		train_body = get_node_or_null("TrainBody") as Node3D
	if not is_instance_valid(ember_particles):
		ember_particles = find_child("EmberParticles", true, false) as GPUParticles3D
	if not is_instance_valid(smoke_particles):
		smoke_particles = find_child("SmokeParticles", true, false) as GPUParticles3D
	if not is_instance_valid(passby_audio):
		passby_audio = find_child("PassbyAudio", true, false) as AudioStreamPlayer3D
	if fire_lights.is_empty():
		for child: Node in find_children("*", "OmniLight3D", true, false):
			if child is OmniLight3D:
				fire_lights.append(child as OmniLight3D)


## Toggles train visibility, particle emission, and fire lights together.
func _set_active_visuals(active: bool) -> void:
	visible = active
	if is_instance_valid(ember_particles):
		ember_particles.emitting = active
	if is_instance_valid(smoke_particles):
		smoke_particles.emitting = active
	for light: OmniLight3D in fire_lights:
		if is_instance_valid(light):
			light.visible = active


## Finalizes passby, hides visuals, disables processing, and emits [signal train_passed].
func _finish_passby(mover: Node3D) -> void:
	_is_running = false
	set_process(false)
	if is_instance_valid(passby_audio) and passby_audio.playing:
		passby_audio.stop()
	_set_active_visuals(false)
	if is_instance_valid(mover):
		mover.position = _rest_pos
	print("BurningMetroTrain: Passby completed -> ", name)
	train_passed.emit()


## Updates active fire light flicker state when photosensitivity mode toggles live.
func _on_photosensitivity_mode_toggled(_enabled: bool) -> void:
	if not _is_running:
		return
	if _is_strobe_allowed():
		set_process(not fire_lights.is_empty())
	else:
		_apply_steady_fire_lights()
		set_process(false)


## Applies steady clamped fire light energy across all train fire lights.
func _apply_steady_fire_lights() -> void:
	var safe_energy: float = (
		VisualSafetyManager.clamp_flash_energy(BASE_LIGHT_ENERGY)
		if is_instance_valid(VisualSafetyManager)
		else BASE_LIGHT_ENERGY
	)
	for light: OmniLight3D in fire_lights:
		if is_instance_valid(light):
			light.light_energy = safe_energy


## Returns true when [VisualSafetyManager] permits fire light flicker.
func _is_strobe_allowed() -> bool:
	return (
		VisualSafetyManager.is_strobe_allowed() if is_instance_valid(VisualSafetyManager) else true
	)
