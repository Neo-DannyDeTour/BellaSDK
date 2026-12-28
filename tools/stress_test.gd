## Deterministic headless CPU simulation stress scene for CI performance gating.
## Exercises Jolt Physics rigid bodies and raycasts, scripted node churn, and
## core BellaSDK subsystems (SonarManager, VisionAssistManager) without GPU shaders
## or external binary assets.
class_name BenchmarkStressTest
extends Node3D

## Fixed RNG seed ensuring identical simulation behavior across runs.
const BENCHMARK_RNG_SEED: int = 20260401

## Number of dynamic Jolt Physics rigid bodies simulated in the arena.
const PHYSICS_BODY_COUNT: int = 32

## Number of physics raycasts executed every physics tick.
const RAYCASTS_PER_PHYSICS_TICK: int = 16

## Number of transient nodes spawned per churn cycle.
const CHURN_BATCH_SIZE: int = 6

## Maximum concurrent churned nodes retained before recycling oldest batch.
const MAX_CHURNED_NODES: int = 24

## Frame interval between scripted node churn batches.
const CHURN_FRAME_INTERVAL: int = 4

## Number of subsystem targets created for SonarManager and VisionAssistManager.
const SUBSYSTEM_TARGET_COUNT: int = 24

## Frame interval between SonarManager sweep triggers.
const SONAR_PING_INTERVAL_FRAMES: int = 30

## Frame interval between VisionAssistManager toggle updates.
const VISION_ASSIST_TOGGLE_INTERVAL_FRAMES: int = 20

## Half-extent of the physics arena on the X and Z axes in meters.
const ARENA_HALF_EXTENT: float = 10.0

## Deterministic random number generator for spawning and impulses.
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()

## Container holding dynamic Jolt Physics bodies.
var _physics_container: Node3D = null

## Container holding transient churned nodes.
var _churn_container: Node3D = null

## Container holding targets registered in accessibility/gameplay groups.
var _targets_container: Node3D = null

## Origin node passed to SonarManager during periodic sweeps.
var _sonar_origin: Node3D = null

## Active dynamic rigid bodies tracked for impulses and teardown.
var _physics_bodies: Array[RigidBody3D] = []

## Active churned nodes tracked in FIFO order for deterministic recycling.
var _churned_nodes: Array[Node3D] = []

## Shared procedural box mesh reused by visual target nodes.
var _shared_box_mesh: BoxMesh = BoxMesh.new()

## Shared procedural box collision shape reused by rigid bodies.
var _shared_box_shape: BoxShape3D = BoxShape3D.new()

## Shared procedural sphere collision shape reused by rigid bodies.
var _shared_sphere_shape: SphereShape3D = SphereShape3D.new()

## Total process frames elapsed in this stress scene.
var _process_frame: int = 0

## Total physics ticks elapsed in this stress scene.
var _physics_tick: int = 0

## Monotonic counter for deterministic churned node names.
var _churn_serial: int = 0

## Current toggle state driven on VisionAssistManager.
var _vision_assist_enabled: bool = false

## Accumulated raycast hits kept to prevent dead-code elimination of queries.
var _raycast_hit_count: int = 0


## Initializes deterministic arena geometry, physics bodies, and subsystem targets.
func _ready() -> void:
	_rng.seed = BENCHMARK_RNG_SEED
	_rng.state = 0

	_shared_box_mesh.size = Vector3(0.6, 0.6, 0.6)
	_shared_box_shape.size = Vector3(0.6, 0.6, 0.6)
	_shared_sphere_shape.radius = 0.35

	_physics_container = _get_or_create_container("PhysicsBodies")
	_churn_container = _get_or_create_container("ChurnContainer")
	_targets_container = _get_or_create_container("SubsystemTargets")
	_sonar_origin = _get_or_create_container("SonarOrigin")
	_sonar_origin.position = Vector3(0.0, 1.5, 0.0)

	_build_arena_walls()
	_spawn_physics_bodies()
	_spawn_subsystem_targets()


## Runs deterministic node churn and core subsystem exercises each frame.
func _process(_delta: float) -> void:
	_process_frame += 1

	if _process_frame % CHURN_FRAME_INTERVAL == 0:
		_run_node_churn_step()

	if _process_frame % SONAR_PING_INTERVAL_FRAMES == 0:
		_exercise_sonar_manager()

	if _process_frame % VISION_ASSIST_TOGGLE_INTERVAL_FRAMES == 0:
		_exercise_vision_assist_manager()


## Applies deterministic Jolt Physics impulses and performs spatial raycasts.
func _physics_process(_delta: float) -> void:
	_physics_tick += 1

	var apply_pulse: bool = _physics_tick % 15 == 0
	for i: int in range(_physics_bodies.size()):
		var body: RigidBody3D = _physics_bodies[i]
		if not is_instance_valid(body):
			continue
		if apply_pulse:
			var to_center: Vector3 = Vector3(-body.position.x, 0.0, -body.position.z)
			var tangent: Vector3 = Vector3(-to_center.z, 0.0, to_center.x).normalized()
			var impulse: Vector3 = (
				to_center * 0.25 + tangent * 1.5 + Vector3(0.0, 2.2 + float(i % 3) * 0.4, 0.0)
			)
			body.apply_central_impulse(impulse)

	var world_3d: World3D = get_world_3d()
	if world_3d == null:
		return
	var space_state: PhysicsDirectSpaceState3D = world_3d.direct_space_state
	if space_state == null:
		return

	var base_angle: float = float(_physics_tick) * 0.15
	for ray_idx: int in range(RAYCASTS_PER_PHYSICS_TICK):
		var angle: float = base_angle + (TAU * float(ray_idx) / float(RAYCASTS_PER_PHYSICS_TICK))
		var from_pos: Vector3 = Vector3(0.0, 1.5, 0.0)
		var to_pos: Vector3 = Vector3(
			cos(angle) * ARENA_HALF_EXTENT, 0.5, sin(angle) * ARENA_HALF_EXTENT
		)
		var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
			from_pos, to_pos
		)
		var hit: Dictionary = space_state.intersect_ray(query)
		if not hit.is_empty():
			_raycast_hit_count += 1


## Resets subsystem state and synchronously frees all dynamically spawned nodes.
func _exit_tree() -> void:
	_reset_vision_assist_state()
	_free_node_array(_churned_nodes)
	_free_node_array(_physics_bodies)
	_free_children(_targets_container)


## Returns an existing child container by name or creates a new [Node3D].
func _get_or_create_container(container_name: String) -> Node3D:
	var existing: Node = get_node_or_null(container_name)
	if existing is Node3D:
		return existing as Node3D
	var created: Node3D = Node3D.new()
	created.name = container_name
	add_child(created)
	return created


## Builds static boundary walls around the floor so rigid bodies stay in bounds.
func _build_arena_walls() -> void:
	var wall_configs: Array[Dictionary] = [
		{
			"name": "WallNorth",
			"pos": Vector3(0.0, 3.0, -ARENA_HALF_EXTENT),
			"size": Vector3(ARENA_HALF_EXTENT * 2.0, 6.0, 1.0)
		},
		{
			"name": "WallSouth",
			"pos": Vector3(0.0, 3.0, ARENA_HALF_EXTENT),
			"size": Vector3(ARENA_HALF_EXTENT * 2.0, 6.0, 1.0)
		},
		{
			"name": "WallEast",
			"pos": Vector3(ARENA_HALF_EXTENT, 3.0, 0.0),
			"size": Vector3(1.0, 6.0, ARENA_HALF_EXTENT * 2.0)
		},
		{
			"name": "WallWest",
			"pos": Vector3(-ARENA_HALF_EXTENT, 3.0, 0.0),
			"size": Vector3(1.0, 6.0, ARENA_HALF_EXTENT * 2.0)
		},
	]

	for cfg: Dictionary in wall_configs:
		var wall: StaticBody3D = StaticBody3D.new()
		wall.name = str(cfg.get("name", "Wall"))
		var raw_pos: Variant = cfg.get("pos", Vector3.ZERO)
		wall.position = raw_pos if raw_pos is Vector3 else Vector3.ZERO

		var col: CollisionShape3D = CollisionShape3D.new()
		var shape: BoxShape3D = BoxShape3D.new()
		var raw_size: Variant = cfg.get("size", Vector3.ONE)
		shape.size = raw_size if raw_size is Vector3 else Vector3.ONE
		col.shape = shape
		wall.add_child(col)
		_physics_container.add_child(wall)


## Spawns deterministic Jolt Physics rigid bodies inside the arena.
func _spawn_physics_bodies() -> void:
	for i: int in range(PHYSICS_BODY_COUNT):
		var body: RigidBody3D = RigidBody3D.new()
		body.name = "StressBody_%d" % i
		body.mass = 1.0 + float(i % 4) * 0.5
		body.position = Vector3(
			_rng.randf_range(-6.0, 6.0), 1.5 + float(i) * 0.35, _rng.randf_range(-6.0, 6.0)
		)
		body.linear_velocity = Vector3(
			_rng.randf_range(-2.0, 2.0), 0.0, _rng.randf_range(-2.0, 2.0)
		)

		var col: CollisionShape3D = CollisionShape3D.new()
		col.shape = (
			(_shared_box_shape as Shape3D) if (i % 2 == 0) else (_shared_sphere_shape as Shape3D)
		)
		body.add_child(col)

		_physics_container.add_child(body)
		_physics_bodies.append(body)


## Spawns grouped [MeshInstance3D] targets exercised by SonarManager and VisionAssistManager.
func _spawn_subsystem_targets() -> void:
	var sonar_groups: Array[StringName] = [&"hazard", &"waypoint", &"interactables", &"props"]
	var vision_groups: Array[StringName] = [
		&"friends", &"enemies", &"interactables", &"traversal", &"clues", &"cover"
	]

	for i: int in range(SUBSYSTEM_TARGET_COUNT):
		var target: MeshInstance3D = MeshInstance3D.new()
		target.name = "SubsystemTarget_%d" % i
		target.mesh = _shared_box_mesh
		var angle: float = TAU * float(i) / float(SUBSYSTEM_TARGET_COUNT)
		var radius: float = 3.0 + float(i % 4) * 1.8
		target.position = Vector3(
			cos(angle) * radius, 1.0 + float(i % 3) * 0.5, sin(angle) * radius
		)
		target.add_to_group(sonar_groups[i % sonar_groups.size()])
		target.add_to_group(vision_groups[i % vision_groups.size()])
		_targets_container.add_child(target)


## Spawns a deterministic batch of transient nodes and frees the oldest batch.
func _run_node_churn_step() -> void:
	for _i: int in range(CHURN_BATCH_SIZE):
		_churn_serial += 1
		var node: MeshInstance3D = MeshInstance3D.new()
		node.name = "ChurnNode_%d" % _churn_serial
		node.mesh = _shared_box_mesh
		node.position = Vector3(
			_rng.randf_range(-8.0, 8.0), _rng.randf_range(0.5, 4.0), _rng.randf_range(-8.0, 8.0)
		)
		node.add_to_group(&"props")
		_churn_container.add_child(node)
		_churned_nodes.append(node)

	while _churned_nodes.size() > MAX_CHURNED_NODES:
		var oldest: Node3D = _churned_nodes.pop_front()
		if is_instance_valid(oldest):
			if oldest.get_parent() != null:
				oldest.get_parent().remove_child(oldest)
			oldest.free()


## Triggers a spatial sonar sweep via the global SonarManager autoload when available.
func _exercise_sonar_manager() -> void:
	var sonar_manager: Node = get_node_or_null("/root/SonarManager")
	if is_instance_valid(sonar_manager) and sonar_manager.has_method(&"trigger_sonar"):
		sonar_manager.call(&"trigger_sonar", _sonar_origin)


## Toggles high-contrast overlays via the global VisionAssistManager autoload when available.
func _exercise_vision_assist_manager() -> void:
	var vision_manager: Node = get_node_or_null("/root/VisionAssistManager")
	if (
		is_instance_valid(vision_manager)
		and vision_manager.has_method(&"_on_vision_assist_toggled")
	):
		_vision_assist_enabled = not _vision_assist_enabled
		vision_manager.call(&"_on_vision_assist_toggled", _vision_assist_enabled)


## Restores VisionAssistManager to inactive state during teardown.
func _reset_vision_assist_state() -> void:
	if not _vision_assist_enabled:
		return
	var vision_manager: Node = get_node_or_null("/root/VisionAssistManager")
	if (
		is_instance_valid(vision_manager)
		and vision_manager.has_method(&"_on_vision_assist_toggled")
	):
		vision_manager.call(&"_on_vision_assist_toggled", false)
	_vision_assist_enabled = false


## Synchronously detaches and frees all nodes in an array to prevent orphan leaks.
func _free_node_array(nodes: Array) -> void:
	for item: Variant in nodes:
		if item is Node:
			var node: Node = item as Node
			if is_instance_valid(node):
				if node.get_parent() != null:
					node.get_parent().remove_child(node)
				node.free()
	nodes.clear()


## Synchronously detaches and frees all direct children of a container node.
func _free_children(container: Node) -> void:
	if not is_instance_valid(container):
		return
	for child: Node in container.get_children():
		if is_instance_valid(child):
			container.remove_child(child)
			child.free()
