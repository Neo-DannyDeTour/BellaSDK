@tool
## Volume managing pooled target instantiation, proximity sleep, and spawn cycling.
## Integrates [EditorTriggerVisualizer] for in-editor wireframe and bounds display.
class_name TargetVolume
extends EditorVolumeArea3D

## Defines target replenishment triggers based on time or elimination.
enum SpawnMode { TIME_BASED, WAIT_FOR_KILL }

## Alias for the editor trigger visualizer geometry type enum.
const SHAPE_TYPE: Variant = EditorTriggerVisualizer.ShapeType

## Compatibility alias for [member shape_type].
var visualizer_shape_type: int:
	get:
		return shape_type
	set(value):
		shape_type = value as EditorTriggerVisualizer.ShapeType

## Compatibility alias for [member trigger_size].
var volume_size: Vector3:
	get:
		return trigger_size
	set(value):
		trigger_size = value

## Compatibility alias for [member trigger_offset].
var volume_offset: Vector3:
	get:
		return trigger_offset
	set(value):
		trigger_offset = value

## Compatibility alias for [member show_in_game].
var show_visualizer_in_game: bool:
	get:
		return show_in_game
	set(value):
		show_in_game = value

## Compatibility alias for [member trigger_color].
var visualizer_color: Color:
	get:
		return trigger_color
	set(value):
		trigger_color = value

## Compatibility alias for [member trigger_text].
var visualizer_text: String:
	get:
		return trigger_text
	set(value):
		trigger_text = value

@export_category("Target Spawner")

## The scene to instantiate and pool for targets.
@export var target_scene: PackedScene

## Determines if targets spawn based on a timer or only when previous targets are killed.
@export var spawn_mode: SpawnMode = SpawnMode.TIME_BASED

## The maximum number of targets allowed to be active at once in this volume.
@export var max_active_targets: int = 3

## Total target instances created at startup to recycle without runtime instantiation.
@export var pool_size: int = 10

## How long to wait before cycling or spawning new targets in TIME_BASED mode.
@export var spawn_interval_seconds: float = 2.0

@export_category("Spawn Limits")

## If true, ignores total_targets_to_spawn and keeps spawning targets infinitely.
@export var spawn_infinitely: bool = true

## The absolute maximum number of targets this volume will ever spawn if not infinite.
@export var total_targets_to_spawn: int = 10

@export_category("Behavior")

## Distance in meters beyond which this volume halts target spawning.
@export var active_distance: float = 40.0

## If greater than zero, active targets will teleport to a new location on this interval.
@export var randomize_position_timer: float = 0.0

## Cached player instance for proximity checks.
var _player_ref: Node3D = null

## Proximity countdown timer.
var _dist_timer: float = 0.0

## Tracks if the spawner is dormant due to player distance.
var _is_dormant: bool = false

## A list of targets currently spawned and active in the world.
var active_targets: Array[Node3D] = []

## A list of pooled targets waiting to be spawned.
var inactive_targets: Array[Node3D] = []

## Tracks elapsed time for TIME_BASED spawning.
var spawn_timer: float = 0.0

## Tracks elapsed time for target repositioning.
var jump_timer: float = 0.0

## A running counter of how many targets have been spawned by this volume.
var targets_spawned_so_far: int = 0


## Configures default debug visualizer label for target spawner volumes.
func _init() -> void:
	trigger_text = "TARGET SPAWNER"


## Initializes pool, sets collision layers, and synchronizes visual state.
func _ready() -> void:
	print("TargetVolume: Initializing target spawner volume: ", name)
	super._ready()
	if Engine.is_editor_hint():
		set_process(false)
		return

	collision_layer = CollisionLayers.MASK_NONE
	collision_mask = CollisionLayers.MASK_NONE

	spawn_timer = spawn_interval_seconds
	_initialize_pool()
	var players: Array[Node] = get_tree().get_nodes_in_group(&"player")
	if not players.is_empty() and players[0] is Node3D:
		_player_ref = players[0] as Node3D


## Frees remaining pooled targets on tree exit to prevent stranded nodes.
func _exit_tree() -> void:
	print("TargetVolume: Cleaning up pooled targets on exit.")
	for target: Node3D in inactive_targets:
		if is_instance_valid(target) and not target.is_queued_for_deletion():
			target.queue_free()
	inactive_targets.clear()

	for target: Node3D in active_targets:
		if is_instance_valid(target) and not target.is_queued_for_deletion():
			target.queue_free()
	active_targets.clear()


## Frame lifecycle method monitoring player proximity and managing spawns.
func _process(delta: float) -> void:
	if Engine.is_editor_hint():
		return

	_dist_timer += delta
	if _dist_timer >= 0.5:
		_dist_timer = 0.0
		if not is_instance_valid(_player_ref):
			var player_node: Node = NodeQuery.get_single_node_in_group(get_tree(), &"player")
			if player_node is Node3D:
				_player_ref = player_node as Node3D

		if is_instance_valid(_player_ref):
			var p_pos: Vector3 = _player_ref.global_position
			var dist_sq: float = global_position.distance_squared_to(p_pos)
			_is_dormant = dist_sq > (active_distance * active_distance)

	if _is_dormant:
		return

	_handle_repositioning(delta)
	_handle_spawning(delta)


## Pre-instantiates targets into the inactive pool.
func _initialize_pool() -> void:
	print("TargetVolume: _initialize_pool() - Pool size: ", pool_size)
	if target_scene == null:
		return

	var parent_node: Node = get_parent()
	if not is_instance_valid(parent_node):
		return

	for i: int in range(pool_size):
		var raw_instance: Node = target_scene.instantiate()
		var new_target: Node3D = raw_instance as Node3D
		if not is_instance_valid(new_target):
			if is_instance_valid(raw_instance):
				raw_instance.queue_free()
			continue

		parent_node.call_deferred(&"add_child", new_target)
		new_target.set_deferred(&"visible", false)
		new_target.set_deferred(&"process_mode", Node.PROCESS_MODE_DISABLED)

		new_target.visibility_changed.connect(
			func() -> void:
				if not new_target.visible:
					_on_target_disabled(new_target)
		)

		inactive_targets.append(new_target)


## Periodically relocates active targets within the volume boundaries.
func _handle_repositioning(delta: float) -> void:
	if randomize_position_timer <= 0.0 or active_targets.is_empty():
		return

	jump_timer += delta
	if jump_timer >= randomize_position_timer:
		jump_timer = 0.0
		print("TargetVolume: _handle_repositioning() - Moving targets.")
		for t: Node3D in active_targets:
			if is_instance_valid(t):
				t.global_position = _get_random_position()


## Evaluates timers and target counts to deploy pooled targets.
func _handle_spawning(delta: float) -> void:
	var limit_hit: bool = not spawn_infinitely and targets_spawned_so_far >= total_targets_to_spawn
	if limit_hit:
		if active_targets.is_empty():
			print("TargetVolume: All targets depleted. Shutting down volume.")
			set_process(false)
		return

	if spawn_mode == SpawnMode.TIME_BASED:
		spawn_timer += delta

		if spawn_timer >= spawn_interval_seconds:
			spawn_timer = 0.0
			print("TargetVolume: Interval reached. Cycling TIME_BASED targets.")

			var targets_to_disable: Array[Node3D] = active_targets.duplicate()
			for t: Node3D in targets_to_disable:
				if is_instance_valid(t):
					t.visible = false

			var spawn_count: int = max_active_targets
			if not spawn_infinitely:
				var rem: int = total_targets_to_spawn - targets_spawned_so_far
				spawn_count = mini(spawn_count, rem)

			for i: int in range(spawn_count):
				_spawn_target()

	elif spawn_mode == SpawnMode.WAIT_FOR_KILL:
		while active_targets.size() < max_active_targets:
			var kill_limit: bool = (
				not spawn_infinitely and targets_spawned_so_far >= total_targets_to_spawn
			)
			if kill_limit:
				break
			_spawn_target()


## Calculates a randomized global point located inside the volume bounds.
func _get_random_position() -> Vector3:
	var local_spawn_pos: Vector3 = trigger_offset
	if shape_type == EditorTriggerVisualizer.ShapeType.BOX:
		var extents: Vector3 = trigger_size * 0.5
		var rand_x: float = randf_range(-extents.x, extents.x)
		var rand_y: float = randf_range(-extents.y, extents.y)
		var rand_z: float = randf_range(-extents.z, extents.z)
		local_spawn_pos += Vector3(rand_x, rand_y, rand_z)
	elif shape_type == EditorTriggerVisualizer.ShapeType.SPHERE:
		var radius: float = trigger_size.x * 0.5
		var u: float = randf()
		var v: float = randf()
		var theta: float = u * TAU
		var phi: float = acos(2.0 * v - 1.0)
		var r: float = pow(randf(), 1.0 / 3.0) * radius
		var sin_phi: float = sin(phi)
		local_spawn_pos += Vector3(r * sin_phi * cos(theta), r * sin_phi * sin(theta), r * cos(phi))
	elif shape_type == EditorTriggerVisualizer.ShapeType.CYLINDER:
		var cyl_radius: float = trigger_size.x * 0.5
		var angle: float = randf() * TAU
		var dist: float = sqrt(randf()) * cyl_radius
		var rand_y: float = randf_range(-trigger_size.y * 0.5, trigger_size.y * 0.5)
		local_spawn_pos += Vector3(cos(angle) * dist, rand_y, sin(angle) * dist)

	return global_transform * local_spawn_pos


## Retrieves an inactive target from the pool and deploys it to the world.
func _spawn_target() -> void:
	if inactive_targets.is_empty():
		print("TargetVolume: WARNING - Pool is empty! Increase pool_size.")
		return

	var global_spawn_pos: Vector3 = _get_random_position()
	var target: Node3D = inactive_targets.pop_back()

	target.global_position = global_spawn_pos
	target.visible = true
	target.process_mode = Node.PROCESS_MODE_INHERIT

	if target.has_method(&"reset"):
		target.call(&"reset")
	elif "health_component" in target:
		var health_comp: Node = (
			target.get("health_component") if target.get("health_component") is Node else null
		)
		if is_instance_valid(health_comp) and health_comp.has_method(&"reset"):
			health_comp.call(&"reset")

	active_targets.append(target)
	targets_spawned_so_far += 1
	print(
		"TargetVolume: Spawned target at ",
		global_spawn_pos,
		". Total spawned: ",
		targets_spawned_so_far
	)


## Recycles an inactive target back into the object pool.
func _on_target_disabled(target_node: Node3D) -> void:
	if active_targets.has(target_node):
		active_targets.erase(target_node)
		inactive_targets.append(target_node)
		print("TargetVolume: Target returned to pool.")
