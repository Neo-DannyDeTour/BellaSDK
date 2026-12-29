@tool
## A static 3D target that detects continuous laser beams and relays power signals.
##
## Acts as a sensor node in puzzle and interaction mechanics. When hit by a laser,
## it triggers its own signals and delegates state changes to a bound [OutputTransmitter3D].
class_name LaserTarget
extends StaticBody3D

const _PARAM_PULSE_PHASE: StringName = &"pulse_phase"
const _DORMANT_PULSE_PHASE: float = 0.8
const _ACTIVE_PULSE_PHASE: float = 0.15
const _PHASE_TWEEN_DURATION: float = 0.35

## Emitted when the target is struck by an active laser.
signal activated
## Emitted when the laser stops hitting the target.
signal deactivated

## Array of nodes that this target will pass to its associated transmitter.
@export var targets: Array[Node3D]:
	set(value):
		targets = value
		if is_inside_tree() and Engine.is_editor_hint():
			_update_transmitter_targets()

## The transmitter node responsible for forwarding the power signal.
@export var transmitter: OutputTransmitter3D:
	set(value):
		transmitter = value
		if is_inside_tree() and Engine.is_editor_hint():
			_update_transmitter_targets()

## Optional core mesh driven via the [code]pulse_phase[/code] instance shader parameter.
@export var core_mesh: MeshInstance3D

## Current tween animating [member core_mesh] [code]pulse_phase[/code].
var _phase_tween: Tween
## Cached phase value to avoid redundant tweens.
var _current_pulse_phase: float = _DORMANT_PULSE_PHASE


## Initializes the transmitter target list and dormant core state on node entry.
func _ready() -> void:
	_update_transmitter_targets()
	if not is_instance_valid(core_mesh):
		core_mesh = get_node_or_null("CitadelCoreMesh") as MeshInstance3D
	_apply_pulse_phase(_DORMANT_PULSE_PHASE, true)


## Receives the laser hit and forwards the activation state to the transmitter.
func power_on() -> void:
	print("LaserTarget: Hit by laser! Forwarding power_on to transmitter.")
	activated.emit()
	_apply_pulse_phase(_ACTIVE_PULSE_PHASE, false)
	if is_instance_valid(transmitter):
		transmitter.power_on()


## Handles the laser removal and forwards the deactivation state to the transmitter.
func power_off() -> void:
	print("LaserTarget: Laser removed! Forwarding power_off to transmitter.")
	deactivated.emit()
	_apply_pulse_phase(_DORMANT_PULSE_PHASE, false)
	if is_instance_valid(transmitter):
		transmitter.power_off()


## Synchronizes the assigned targets array with the linked transmitter instance.
func _update_transmitter_targets() -> void:
	if is_instance_valid(transmitter):
		transmitter.targets = targets


## Animates or snaps the Citadel core [code]pulse_phase[/code] instance parameter.
func _apply_pulse_phase(target_phase: float, immediate: bool) -> void:
	if not is_instance_valid(core_mesh):
		return
	var reduce_motion: bool = (
		is_instance_valid(VisualSafetyManager) and VisualSafetyManager.is_reduce_motion_active()
	)
	if immediate or reduce_motion or not is_inside_tree():
		if is_instance_valid(_phase_tween):
			_phase_tween.kill()
			_phase_tween = null
		_current_pulse_phase = target_phase
		core_mesh.set_instance_shader_parameter(_PARAM_PULSE_PHASE, target_phase)
		return

	_phase_tween = Utilities.reset_tween(self, _phase_tween)
	if _phase_tween == null:
		_current_pulse_phase = target_phase
		core_mesh.set_instance_shader_parameter(_PARAM_PULSE_PHASE, target_phase)
		return

	var start_phase: float = _current_pulse_phase
	_phase_tween.tween_method(
		func(val: float) -> void:
			_current_pulse_phase = val
			if is_instance_valid(core_mesh):
				core_mesh.set_instance_shader_parameter(_PARAM_PULSE_PHASE, val),
		start_phase,
		target_phase,
		_PHASE_TWEEN_DURATION
	)
