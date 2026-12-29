## Heavy vertical subway hermetic blast gate sealing the tunnel when triggered.
class_name MetroHermeticGate
extends Node3D

## Emitted once the gate leaf finishes lowering into the closed position.
signal gate_closed

## Emitted once the gate leaf finishes raising into the open position.
signal gate_opened

## Optional heavy hydraulic door close sound effect path resolved at runtime.
const CLOSE_SFX_PATH: String = "res://assets/sounds/16_HydraulicDoor.wav"
## Optional mechanical impact clunk sound effect path resolved at runtime.
const IMPACT_SFX_PATH: String = "res://props/garage_gate/sfx/gate_stop_clunk.wav"

@export_group("Gate Geometry & Timing")
## Raised open Y offset (meters) for [member gate_leaf].
@export var open_y_offset: float = 3.55

## Default close animation duration in seconds.
@export var default_close_duration: float = 2.2

@export_group("Node References")
## Animated [AnimatableBody3D] carrying the gate leaf geometry and collision.
@export var gate_leaf: AnimatableBody3D = null

## Full-width [StaticBody3D] tunnel blocker enabled immediately on close.
@export var tunnel_blocker: StaticBody3D = null

## Optional 3D audio player for gate hydraulics and impact clunk.
@export var gate_audio: AudioStreamPlayer3D = null

## True once the gate has been closed or is closing.
var is_closed: bool = false

## Active tween lowering or raising [member gate_leaf].
var _gate_tween: Tween = null


## Initializes gate open height and ensures [member tunnel_blocker] starts disabled.
func _ready() -> void:
	set_process(false)
	set_physics_process(false)
	_resolve_nodes()

	if is_instance_valid(gate_leaf):
		gate_leaf.position.y = 0.0 if is_closed else open_y_offset

	_set_tunnel_blocker_enabled(is_closed)


## Kills active gate animation tweens when removed from the scene tree.
func _exit_tree() -> void:
	Utilities.safe_kill_tween(_gate_tween)


## Immediately enables [member tunnel_blocker] so players cannot slip under a closing gate.
func enable_tunnel_blocker() -> void:
	_set_tunnel_blocker_enabled(true)


## Disables [member tunnel_blocker] so the passage is clear when open.
func disable_tunnel_blocker() -> void:
	_set_tunnel_blocker_enabled(false)


## Enables [member tunnel_blocker], lowers [member gate_leaf] to 0, and emits [signal gate_closed].
func close_gate(duration: float = 2.2) -> void:
	if is_closed:
		return
	is_closed = true
	enable_tunnel_blocker()

	var dur: float = duration if duration >= 0.0 else default_close_duration
	print("MetroHermeticGate: Closing gate ", name, " over ", dur, "s.")

	if is_instance_valid(gate_audio):
		gate_audio.stream = AssetResolver.get_audio(CLOSE_SFX_PATH, &"interactables_audio")
		if is_instance_valid(AudioManager):
			AudioManager.play_player_with_caption(gate_audio, "CC_HYDRAULIC_DOOR")
		else:
			gate_audio.play()

	if dur <= 0.0 or not is_inside_tree() or not is_instance_valid(gate_leaf):
		if is_instance_valid(gate_leaf):
			gate_leaf.position.y = 0.0
		_on_close_finished()
		return

	_gate_tween = Utilities.reset_tween(self, _gate_tween)
	if not is_instance_valid(_gate_tween):
		gate_leaf.position.y = 0.0
		_on_close_finished()
		return
	_gate_tween.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	_gate_tween.tween_property(gate_leaf, "position:y", 0.0, dur)
	_gate_tween.tween_callback(_on_close_finished)


## Raises the gate back to [member open_y_offset] and disables [member tunnel_blocker].
func open_gate(duration: float = 2.2) -> void:
	if not is_closed:
		return
	is_closed = false

	var dur: float = duration if duration >= 0.0 else default_close_duration
	if dur <= 0.0 or not is_inside_tree() or not is_instance_valid(gate_leaf):
		if is_instance_valid(gate_leaf):
			gate_leaf.position.y = open_y_offset
		disable_tunnel_blocker()
		gate_opened.emit()
		return

	_gate_tween = Utilities.reset_tween(self, _gate_tween)
	if not is_instance_valid(_gate_tween):
		gate_leaf.position.y = open_y_offset
		disable_tunnel_blocker()
		gate_opened.emit()
		return
	_gate_tween.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_gate_tween.tween_property(gate_leaf, "position:y", open_y_offset, dur)
	_gate_tween.tween_callback(_on_open_finished)


## Closes the gate via [OutputTransmitter3D] / power interface.
func power_off() -> void:
	close_gate(default_close_duration)


## Opens the gate via [OutputTransmitter3D] / power interface.
func power_on() -> void:
	open_gate(default_close_duration)


## Resolves default child nodes when exported references are unassigned.
func _resolve_nodes() -> void:
	if not is_instance_valid(gate_leaf):
		gate_leaf = get_node_or_null("GateLeaf") as AnimatableBody3D
	if not is_instance_valid(tunnel_blocker):
		tunnel_blocker = get_node_or_null("TunnelBlocker") as StaticBody3D
	if not is_instance_valid(gate_audio):
		gate_audio = get_node_or_null("GateAudio") as AudioStreamPlayer3D


## Configures physics layer and collision shape enabled state on [member tunnel_blocker].
func _set_tunnel_blocker_enabled(enabled: bool) -> void:
	if not is_instance_valid(tunnel_blocker):
		return
	tunnel_blocker.collision_layer = (
		CollisionLayers.MASK_ENVIRONMENT if enabled else CollisionLayers.MASK_NONE
	)
	for child: Node in tunnel_blocker.get_children():
		if child is CollisionShape3D:
			(child as CollisionShape3D).set_deferred(&"disabled", not enabled)


## Plays final slam SFX and emits [signal gate_closed].
func _on_close_finished() -> void:
	if is_instance_valid(gate_audio):
		gate_audio.stream = AssetResolver.get_audio(IMPACT_SFX_PATH, &"interactables_audio")
		if is_instance_valid(AudioManager):
			AudioManager.play_player_with_caption(gate_audio, "CC_HEAVY_CLUNK")
		else:
			gate_audio.play()
	print("MetroHermeticGate: Gate closed -> ", name)
	gate_closed.emit()


## Disables tunnel blocker and emits [signal gate_opened].
func _on_open_finished() -> void:
	disable_tunnel_blocker()
	gate_opened.emit()
