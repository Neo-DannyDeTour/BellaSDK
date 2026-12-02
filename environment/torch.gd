## Handheld or placeable torch providing dynamic light and flame particles.
class_name Torch
extends Node3D

# --------------------------------------
# EXPORTS
# --------------------------------------
@export_category("Equip Settings")
## Offset positioning torch relative to player weapon holder.
@export var equip_position_offset: Vector3 = Vector3(0.3, -0.3, -0.6)

## Rotational orientation offset applied when equipped.
@export var equip_rotation_degrees: Vector3 = Vector3(0.0, 0.0, 0.0)

@export_category("Flicker Settings")
## Noise generator driving light flicker variations.
@export var noise: FastNoiseLite

## Base light energy level before noise modulation.
@export var base_energy: float = 1.0

## Playback speed multiplier for flicker noise evaluation.
@export var flicker_speed: float = 150.0

## Maximum light energy variance caused by flame flicker.
@export var flicker_intensity: float = 0.5

# --------------------------------------
# RUNTIME STATE
# --------------------------------------
## Indicates whether torch is actively equipped on player.
var is_equipped: bool = false

## Accumulated elapsed time in seconds for noise sampling.
var _time_passed: float = 0.0

## Visibility notifier gating off-screen flicker updates.
var _vis_notifier: VisibleOnScreenNotifier3D = null

## Tracks whether the torch is currently inside the active camera frustum.
var _is_on_screen: bool = false

## Tracks whether the torch flame is currently lit.
var _is_lit: bool = true

# --------------------------------------
# NODE REFERENCES
# --------------------------------------
## Dynamic light source emitting flicker illumination.
@onready var _light: OmniLight3D = $FlickerLight

## Flame particle emitter attached to torch tip.
@onready var _particles: GPUParticles3D = $FlameParticles

## Audio emitter playing spatial flame crackle loop.
@onready var _flame_audio: AudioStreamPlayer3D = $FlameAudio


## Initializes noise generator and validates child node bindings.
func _ready() -> void:
	print("Torch: _ready() initialized.")
	assert(is_instance_valid(_light), "Torch: Missing FlickerLight OmniLight3D.")
	assert(is_instance_valid(_particles), "Torch: Missing FlameParticles GPUParticles3D.")
	assert(is_instance_valid(_flame_audio), "Torch: Missing FlameAudio AudioStreamPlayer3D.")
	if noise == null:
		noise = FastNoiseLite.new()
		noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
		noise.frequency = 0.05
	set_process(false)
	_setup_visibility_gating()


## Updates flicker light intensity via noise sampling each frame.
func _process(delta: float) -> void:
	_time_passed += delta * flicker_speed
	var noise_val: float = noise.get_noise_1d(_time_passed)
	if is_instance_valid(_light):
		_light.light_energy = base_energy + (noise_val * flicker_intensity)


## Attaches torch to player weapon holder with custom offset.
func equip_to_player(p_node: CharacterBody3D) -> void:
	print(
		"Torch: equip_to_player() called. Offset: ",
		equip_position_offset,
		", Rotation: ",
		equip_rotation_degrees
	)
	is_equipped = true
	_sync_process_state()

	var physics_body: PhysicsBody3D = (
		get_node_or_null("StaticBody3D")
		if get_node_or_null("StaticBody3D") is PhysicsBody3D
		else null
	)
	if is_instance_valid(physics_body):
		physics_body.process_mode = Node.PROCESS_MODE_DISABLED

	var weapon_holder: Node3D = (
		p_node.get_node_or_null("%WeaponHolder")
		if p_node.get_node_or_null("%WeaponHolder") is Node3D
		else null
	)
	if is_instance_valid(weapon_holder):
		reparent(weapon_holder, false)
		position = equip_position_offset
		rotation_degrees = equip_rotation_degrees


## Handles interaction signal by equipping torch to interacting player.
func _on_interact_component_interacted(_character: CharacterBody3D = null) -> void:
	print("Torch: _on_interact_component_interacted() called.")
	if is_equipped:
		return

	var player: CharacterBody3D = (
		get_tree().get_first_node_in_group(&"player")
		if get_tree().get_first_node_in_group(&"player") is CharacterBody3D
		else null
	)
	if is_instance_valid(player):
		equip_to_player(player)


## Activates flame particles, enables dynamic light source, and resumes audio.
func ignite_torch() -> void:
	print("Torch: ignite_torch() called.")
	_is_lit = true
	if is_instance_valid(_particles):
		_particles.emitting = true
	if is_instance_valid(_light):
		_light.visible = true
	if is_instance_valid(_flame_audio) and not _flame_audio.playing:
		_flame_audio.play()
	_sync_process_state()


## Deactivates flame particles, hides dynamic light source, and halts audio.
func douse_torch() -> void:
	print("Torch: douse_torch() called.")
	_is_lit = false
	if is_instance_valid(_particles):
		_particles.emitting = false
	if is_instance_valid(_light):
		_light.visible = false
	if is_instance_valid(_flame_audio) and _flame_audio.playing:
		_flame_audio.stop()
	_sync_process_state()


## Configures [VisibleOnScreenNotifier3D] to pause off-screen flame flicker.
func _setup_visibility_gating() -> void:
	var existing: Node = NodeQuery.find_first_child_of_type(self, VisibleOnScreenNotifier3D)
	if existing is VisibleOnScreenNotifier3D:
		_vis_notifier = existing as VisibleOnScreenNotifier3D
	else:
		_vis_notifier = VisibleOnScreenNotifier3D.new()
		_vis_notifier.name = "TorchVisibilityNotifier"
		_vis_notifier.aabb = AABB(Vector3(-2.0, -2.0, -2.0), Vector3(4.0, 4.0, 4.0))
		add_child(_vis_notifier)

	Utilities.safe_connect(_vis_notifier.screen_entered, _on_screen_entered)
	Utilities.safe_connect(_vis_notifier.screen_exited, _on_screen_exited)
	_is_on_screen = _vis_notifier.is_on_screen()
	_sync_process_state()


## Wakes torch flicker when entering the camera frustum.
func _on_screen_entered() -> void:
	_is_on_screen = true
	_sync_process_state()


## Sleeps torch flicker when off-screen and unequipped.
func _on_screen_exited() -> void:
	_is_on_screen = false
	_sync_process_state()


## Toggles [method _process] based on lit state, equip state, and visibility.
func _sync_process_state() -> void:
	set_process(_is_lit and (is_equipped or _is_on_screen))
