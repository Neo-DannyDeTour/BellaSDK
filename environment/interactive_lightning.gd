## Interactive electric lightning orb with pseudo-volumetric smoke illumination.
class_name InteractiveLightningOrb
extends Node3D

## Emitted by [method trigger_strike] when lightning strikes [param strike_position].
signal lightning_struck(strike_position: Vector3)

## Physics collision layer mask used for raycasting environment hits (Layer 1).
const ENVIRONMENT_COLLISION_MASK: int = CollisionLayers.MASK_ENVIRONMENT

## Maximum number of jitter segments generated per arc in [method _build_jagged_arc].
const MAX_ARC_SEGMENTS: int = 10

## Squared camera distance (40m) beyond which arc raycasts and mesh rebuilds pause.
const MAX_ACTIVE_DISTANCE_SQ: float = 1600.0

## Raycast dictionary key for world hit position.
const KEY_POSITION: StringName = &"position"

## Input action name for manual debug strike testing.
const ACTION_UI_ACCEPT: StringName = &"ui_accept"

## Floating amplitude of the orb along the Y-axis.
@export var hover_amplitude: float = 0.25

## Speed of the hover bobbing animation.
@export var hover_speed: float = 2.0

## Number of simultaneous electrical arcs jumping from the orb.
@export var arc_count: int = 3

## Maximum distance lightning rays probe into the environment.
@export var strike_range: float = 6.0

## Strength of jagged displacement on electric arcs.
@export var arc_jitter_strength: float = 0.35

## Time interval in seconds between lightning arc regenerations.
@export var strike_interval: float = 0.06

var _time_passed: float = 0.0
var _strike_timer: float = 0.0
var _base_y: float = 0.0
var _arcs_cleared: bool = false
var _immediate_mesh: ImmediateMesh = ImmediateMesh.new()
var _arc_material: StandardMaterial3D = StandardMaterial3D.new()
var _ray_query: PhysicsRayQueryParameters3D = null
var _arc_points: PackedVector3Array = PackedVector3Array()
var _screen_notifier: VisibleOnScreenNotifier3D = null

@onready var core_mesh: MeshInstance3D = $CoreMesh
@onready var orb_light: OmniLight3D = $OrbLight
@onready var arc_mesh_instance: MeshInstance3D = $ArcMeshInstance
@onready var impact_light: OmniLight3D = $ImpactLight
@onready var impact_sparks: GPUParticles3D = $ImpactSparks
@onready var smoke_particles: GPUParticles3D = get_node_or_null("../VolumetricSmoke")


## Initializes procedural meshes, reusable ray query, and visibility culling.
func _ready() -> void:
	print("InteractiveLightningOrb: Initializing lightning effect system.")
	set_physics_process(false)
	_base_y = position.y

	_ray_query = PhysicsRayQueryParameters3D.new()
	_ray_query.collision_mask = ENVIRONMENT_COLLISION_MASK
	_arc_points.resize(MAX_ARC_SEGMENTS + 1)

	_setup_arc_rendering()
	_setup_visibility_notifier()


## Disconnects visibility notifier signals when exiting the scene tree.
func _exit_tree() -> void:
	if is_instance_valid(_screen_notifier):
		if _screen_notifier.screen_entered.is_connected(_on_screen_entered):
			_screen_notifier.screen_entered.disconnect(_on_screen_entered)
		if _screen_notifier.screen_exited.is_connected(_on_screen_exited):
			_screen_notifier.screen_exited.disconnect(_on_screen_exited)


## Updates hover motion, arc generation timer, and fades the impact light when visible.
func _process(delta: float) -> void:
	_time_passed += delta
	position.y = _base_y + (sin(_time_passed * hover_speed) * hover_amplitude)

	if impact_light.light_energy > 0.0:
		impact_light.light_energy = maxf(0.0, impact_light.light_energy - (delta * 18.0))

	var vp: Viewport = get_viewport()
	var cam: Camera3D = vp.get_camera_3d() if is_instance_valid(vp) else null
	if (
		is_instance_valid(cam)
		and global_position.distance_squared_to(cam.global_position) > MAX_ACTIVE_DISTANCE_SQ
	):
		if not _arcs_cleared:
			_immediate_mesh.clear_surfaces()
			_arcs_cleared = true
		return

	_strike_timer += delta
	if _strike_timer >= strike_interval:
		_strike_timer = 0.0
		_update_lightning_arcs()


## Handles keyboard and mouse inputs for manual strike testing.
func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(ACTION_UI_ACCEPT):
		print("InteractiveLightningOrb: Player triggered manual lightning strike.")
		var random_offset: Vector3 = Vector3(randf_range(-2.5, 2.5), -2.0, randf_range(-2.5, 2.5))
		trigger_strike(global_position + random_offset)


## Manually triggers a lightning discharge toward [param target_position].
func trigger_strike(target_position: Vector3) -> void:
	lightning_struck.emit(target_position)
	impact_light.global_position = target_position + Vector3(0.0, 0.2, 0.0)
	impact_light.light_energy = 5.0
	impact_sparks.global_position = target_position
	impact_sparks.restart()
	impact_sparks.emitting = true


## Adjusts the pseudo-volumetric smoke emission energy multiplier.
func set_smoke_intensity(energy: float) -> void:
	print("InteractiveLightningOrb: Setting smoke illumination energy to ", energy)
	if not is_instance_valid(smoke_particles):
		return

	var mesh_res: PrimitiveMesh = smoke_particles.draw_pass_1 as PrimitiveMesh
	if not is_instance_valid(mesh_res):
		return

	var mat: StandardMaterial3D = mesh_res.material as StandardMaterial3D
	if is_instance_valid(mat):
		mat.albedo_color.a = clampf(energy, 0.05, 0.8)


## Creates and binds a [VisibleOnScreenNotifier3D] matching [member strike_range].
func _setup_visibility_notifier() -> void:
	_screen_notifier = get_node_or_null("VisibilityNotifier") as VisibleOnScreenNotifier3D
	if not is_instance_valid(_screen_notifier):
		_screen_notifier = VisibleOnScreenNotifier3D.new()
		_screen_notifier.name = "VisibilityNotifier"
		add_child(_screen_notifier)
	var extent: float = maxf(strike_range, 1.0)
	_screen_notifier.aabb = AABB(
		Vector3(-extent, -extent, -extent), Vector3(extent * 2.0, extent * 2.0, extent * 2.0)
	)
	Utilities.safe_connect(_screen_notifier.screen_entered, _on_screen_entered)
	Utilities.safe_connect(_screen_notifier.screen_exited, _on_screen_exited)
	set_process(_screen_notifier.is_on_screen())


## Resumes frame updates when the lightning volume enters the camera frustum.
func _on_screen_entered() -> void:
	set_process(true)


## Pauses frame updates and clears arcs when the lightning volume leaves the frustum.
func _on_screen_exited() -> void:
	set_process(false)
	if not _arcs_cleared:
		_immediate_mesh.clear_surfaces()
		_arcs_cleared = true


## Configures the [ImmediateMesh] and unshaded emissive material for electric arcs.
func _setup_arc_rendering() -> void:
	_arc_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_arc_material.albedo_color = Color(0.5, 0.9, 1.0, 1.0)
	_arc_material.render_priority = 1
	arc_mesh_instance.mesh = _immediate_mesh
	arc_mesh_instance.material_override = _arc_material


## Raycasts toward environment colliders using [member _ray_query] and rebuilds arcs.
func _update_lightning_arcs() -> void:
	_immediate_mesh.clear_surfaces()
	_arcs_cleared = false
	if arc_count <= 0:
		return

	_immediate_mesh.surface_begin(Mesh.PRIMITIVE_LINES, _arc_material)
	var origin: Vector3 = global_position
	_ray_query.from = origin

	var space_state: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	for i: int in range(arc_count):
		var random_dir: Vector3 = (
			Vector3(randf_range(-0.8, 0.8), randf_range(-1.0, -0.2), randf_range(-0.8, 0.8))
			. normalized()
		)
		var ray_target: Vector3 = origin + (random_dir * strike_range)
		_ray_query.to = ray_target
		var hit: Dictionary = space_state.intersect_ray(_ray_query)
		var end_point: Vector3 = ray_target
		if not hit.is_empty():
			var raw_pos: Variant = hit.get(KEY_POSITION)
			if raw_pos is Vector3:
				end_point = raw_pos
			if i == 0 and randf() < 0.35:
				trigger_strike(end_point)

		_build_jagged_arc(origin, end_point)

	_immediate_mesh.surface_end()


## Populates [member _arc_points] in-place and emits line vertices for one arc.
func _build_jagged_arc(start_pos: Vector3, end_pos: Vector3) -> void:
	_arc_points[0] = Vector3.ZERO
	var local_end: Vector3 = end_pos - start_pos
	var step_vec: Vector3 = local_end / float(MAX_ARC_SEGMENTS)
	for s: int in range(1, MAX_ARC_SEGMENTS):
		var base_point: Vector3 = step_vec * float(s)
		var jitter: Vector3 = Vector3(
			randf_range(-arc_jitter_strength, arc_jitter_strength),
			randf_range(-arc_jitter_strength, arc_jitter_strength),
			randf_range(-arc_jitter_strength, arc_jitter_strength)
		)
		_arc_points[s] = base_point + jitter
	_arc_points[MAX_ARC_SEGMENTS] = local_end

	for p: int in range(MAX_ARC_SEGMENTS):
		_immediate_mesh.surface_add_vertex(_arc_points[p])
		_immediate_mesh.surface_add_vertex(_arc_points[p + 1])
