## Dynamic arcing tentacle mesh generated between two points via [MathUtils.quadratic_bezier].
class_name ProceduralTentacle3D
extends Node3D

## Squared camera distance threshold (45m) beyond which tentacle updates sleep.
const MAX_ACTIVE_DIST_SQ: float = 2025.0

## Coarse interval in seconds for camera distance checks while on screen.
const DIST_CHECK_INTERVAL: float = 0.25

## The starting point of the tentacle, usually the base of the enemy.
@export var base_node: Node3D

## The target point the tentacle dynamically reaches towards.
@export var target_node: Node3D

## The total number of visual cylinder meshes to generate for the body.
@export var segment_count: int = 15

## The visual color applied to the tentacle material.
@export var tentacle_color: Color = Color(0.3, 0.1, 0.4)

## The radius of the tentacle meshes.
@export var thickness: float = 0.15

## Internal array tracking all spawned mesh segments to update them per frame.
var _segments: Array[MeshInstance3D] = []

## The shared mesh resource used by all segments to save memory.
var _base_mesh: CylinderMesh

## Visibility notifier gating tentacle per-frame updates.
var _vis_notifier: VisibleOnScreenNotifier3D = null

## Coarse timer checking camera distance while tentacle is on screen.
var _dist_timer: Timer = null

## Tracks whether the tentacle bounds are inside the camera frustum.
var _is_on_screen: bool = false


## Initializes shared mesh and resolves target node using [NodeQuery].
func _ready() -> void:
	print("ProceduralTentacle3D: _ready() - Generating optimized procedural tentacle.")
	if not is_instance_valid(target_node):
		var found_target: Node = NodeQuery.get_single_node_in_group(get_tree(), &"player")
		if found_target is Node3D:
			target_node = found_target
			print("ProceduralTentacle3D: Resolved target to player via NodeQuery.")

	_create_base_mesh()
	_spawn_visual_segments()
	set_process(false)
	_setup_visibility_gating()


## Frame execution lifecycle recalculating segments via [method MathUtils.quadratic_bezier].
## [param _delta] The time elapsed since the previous physics tick in seconds.
func _process(_delta: float) -> void:
	if not is_instance_valid(base_node) or not is_instance_valid(target_node):
		return

	var p0: Vector3 = base_node.global_position
	var p2: Vector3 = target_node.global_position

	var distance_sq: float = p0.distance_squared_to(p2)
	var distance: float = sqrt(distance_sq)
	var p1: Vector3 = p0.lerp(p2, 0.5)
	p1.y += (distance * 0.6)

	var prev_pos: Vector3 = p0

	for i: int in range(segment_count):
		var t: float = (i + 1.0) / float(segment_count)
		var current_pos: Vector3 = MathUtils.quadratic_bezier(p0, p1, p2, t)

		_update_visual_segment(_segments[i], prev_pos, current_pos)
		prev_pos = current_pos


## Creates the highly optimized cylinder mesh instance shared across all segments.
func _create_base_mesh() -> void:
	print("ProceduralTentacle3D: _create_base_mesh() - Creating shared cylinder mesh.")
	_base_mesh = CylinderMesh.new()
	_base_mesh.top_radius = thickness
	_base_mesh.bottom_radius = thickness
	_base_mesh.height = 1.0
	_base_mesh.radial_segments = 8
	_base_mesh.rings = 1

	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = tentacle_color
	mat.roughness = 0.6
	_base_mesh.material = mat


## Instantiates the requested number of mesh segments and stores them in the internal array.
func _spawn_visual_segments() -> void:
	print("ProceduralTentacle3D: _spawn_visual_segments() - Instantiating segments.")
	for i: int in range(segment_count):
		var segment: MeshInstance3D = MeshInstance3D.new()
		segment.mesh = _base_mesh
		segment.top_level = true
		segment.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		add_child(segment)
		_segments.append(segment)


## Transforms, rotates, and stretches an individual segment to connect two points.
## [param segment] The visual [MeshInstance3D] to update.
## [param p1] The starting position for the segment.
## [param p2] The ending position for the segment.
func _update_visual_segment(segment: MeshInstance3D, p1: Vector3, p2: Vector3) -> void:
	var dist_sq: float = p1.distance_squared_to(p2)
	var dist: float = sqrt(dist_sq)
	segment.global_position = p1.lerp(p2, 0.5)

	var dir: Vector3 = p2 - p1
	if dir.length_squared() > 0.000001:
		var up: Vector3 = Vector3.UP if absf(dir.normalized().y) < 0.99 else Vector3.RIGHT
		segment.look_at(p2, up)
		segment.rotate_object_local(Vector3.RIGHT, PI / 2.0)

	segment.scale = Vector3(1.0, dist, 1.0)


## Configures [VisibleOnScreenNotifier3D] and coarse distance timer for gating.
func _setup_visibility_gating() -> void:
	var existing: Node = NodeQuery.find_first_child_of_type(self, VisibleOnScreenNotifier3D)
	if existing is VisibleOnScreenNotifier3D:
		_vis_notifier = existing as VisibleOnScreenNotifier3D
	else:
		_vis_notifier = VisibleOnScreenNotifier3D.new()
		_vis_notifier.name = "TentacleVisibilityNotifier"
		_vis_notifier.aabb = AABB(Vector3(-8.0, -4.0, -8.0), Vector3(16.0, 12.0, 16.0))
		add_child(_vis_notifier, false, Node.INTERNAL_MODE_BACK)

	Utilities.safe_connect(_vis_notifier.screen_entered, _on_screen_entered)
	Utilities.safe_connect(_vis_notifier.screen_exited, _on_screen_exited)

	_dist_timer = Timer.new()
	_dist_timer.wait_time = DIST_CHECK_INTERVAL
	_dist_timer.one_shot = false
	_dist_timer.autostart = false
	add_child(_dist_timer, false, Node.INTERNAL_MODE_BACK)
	Utilities.safe_connect(_dist_timer.timeout, _evaluate_active_state)

	_is_on_screen = _vis_notifier.is_on_screen()
	if _is_on_screen:
		_dist_timer.start()
		_evaluate_active_state()


## Starts distance polling when tentacle enters the camera frustum.
func _on_screen_entered() -> void:
	_is_on_screen = true
	if is_instance_valid(_dist_timer) and _dist_timer.is_stopped():
		_dist_timer.start()
	_evaluate_active_state()


## Sleeps tentacle updates when leaving the camera frustum.
func _on_screen_exited() -> void:
	_is_on_screen = false
	if is_instance_valid(_dist_timer):
		_dist_timer.stop()
	set_process(false)


## Evaluates camera distance to gate [method _process] within active range.
func _evaluate_active_state() -> void:
	if not _is_on_screen or not is_inside_tree():
		set_process(false)
		return
	var vp: Viewport = get_viewport()
	var cam: Camera3D = vp.get_camera_3d() if is_instance_valid(vp) else null
	if not is_instance_valid(cam):
		set_process(false)
		return
	var within_range: bool = (
		global_position.distance_squared_to(cam.global_position) <= MAX_ACTIVE_DIST_SQ
	)
	set_process(within_range)
