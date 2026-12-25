@tool
## Procedural lightning orb casting dynamic electric arcs and volumetric atmospheric effects.
#class_name InteractiveLightningOrb
extends Node3D

## Emitted by [method trigger_strike] with [param pos] and [param normal] upon impact.
signal lightning_struck(pos: Vector3, normal: Vector3)

## Physics layer mask combining environment, interactive objects, debris, and enemies.
const ENVIRONMENT_COLLISION_MASK: int = (
	CollisionLayers.MASK_ENVIRONMENT
	| CollisionLayers.MASK_INTERACTIVE
	| CollisionLayers.MASK_DEBRIS
	| CollisionLayers.MASK_ENEMIES
)

## Visual render layer 3 mask for interactive plasma meshes.
const RENDER_LAYER_INTERACTIVE: int = CollisionLayers.RENDER_MASK_INTERACTIVE

## Visual render layer 10 mask for volumetric smoke particles.
const RENDER_LAYER_VOLUMETRICS: int = CollisionLayers.RENDER_MASK_VOLUMETRICS

## Combined light cull mask targeting render layers 1, 3, and 10.
const LIGHT_CULL_MASK_COMBINED: int = (
	CollisionLayers.RENDER_MASK_ENVIRONMENT
	| CollisionLayers.RENDER_MASK_INTERACTIVE
	| CollisionLayers.RENDER_MASK_VOLUMETRICS
)

## Preloaded orb core shader avoiding runtime load stalls.
const ORB_SHADER: Shader = preload("res://environment/lightning_orb.gdshader")

## Preloaded electric arc ribbon shader avoiding runtime load stalls.
const ARC_SHADER: Shader = preload("res://environment/lightning_orb_arc.gdshader")

## Squared camera distance threshold (60m) beyond which the orb sleeps.
const MAX_ACTIVE_DIST_SQ: float = 3600.0

## Coarse interval in seconds for camera distance polling while on screen.
const DIST_CHECK_INTERVAL: float = 0.25

## Base light energy for the floating orb [OmniLight3D].
const ORB_LIGHT_ENERGY: float = 5.0

## Peak light energy for impact strike flashes on [member _impact_light].
const IMPACT_FLASH_ENERGY: float = 8.5

## Precomputed sin(PI / 3) and sin(2 * PI / 3) weight for 3-plane crossed ribbons.
const SQRT3_HALF: float = 0.8660254037844386

## Crossed ribbon planes rendered per arc segment.
const PLANES_PER_SEGMENT: int = 3

## Vertices allocated per crossed ribbon segment (3 planes * 4 quad corners).
const VERTS_PER_SEGMENT: int = 12

## Triangle indices allocated per crossed ribbon segment (3 planes * 6 indices).
const INDICES_PER_SEGMENT: int = 18

## Maximum secondary ground crawlers budgeted per ground strike.
const MAX_CRAWLERS_PER_STRIKE: int = 2

## Vertical hovering amplitude along the Y-axis.
@export var hover_amplitude: float = 0.25

## Oscillation frequency for the floating hover effect.
@export var hover_speed: float = 2.0

## Total count of primary ground strikes emitted per cycle.
@export var strike_count: int = 3:
	set(value):
		var clamped: int = maxi(0, value)
		if strike_count == clamped:
			return
		strike_count = clamped
		if is_inside_tree():
			_rebuild_arc_buffers()

## Count of air tendrils discharging around the orb sphere.
@export var air_tendril_count: int = 3:
	set(value):
		var clamped: int = maxi(0, value)
		if air_tendril_count == clamped:
			return
		air_tendril_count = clamped
		if is_inside_tree():
			_rebuild_arc_buffers()

## Maximum raycast distance for environment lightning strikes.
@export var strike_range: float = 7.5:
	set(value):
		strike_range = value
		if is_inside_tree():
			_update_arc_bounds()

## Base jitter displacement strength for fractal arc generation.
@export var arc_jitter_strength: float = 0.45

## Time interval in seconds between arc shape regenerations.
@export var strike_interval: float = 0.04

## Midpoint displacement subdivision generations per arc.
@export_range(2, 6) var arc_generations: int = 4:
	set(value):
		var clamped: int = clampi(value, 2, 6)
		if arc_generations == clamped:
			return
		arc_generations = clamped
		if is_inside_tree():
			_rebuild_arc_buffers()

## Half-width of arc ribbon mesh at the origin of the strike.
@export var root_half_width: float = 0.11

## Half-width of arc ribbon mesh at the tip of the strike.
@export var tip_half_width: float = 0.024

var _time_passed: float = 0.0
var _strike_timer: float = 0.0
var _base_y: float = 2.0

var _orb_container: Node3D
var _core_mesh: MeshInstance3D
var _orb_light: OmniLight3D
var _arc_instance: MeshInstance3D
var _arc_mesh: ArrayMesh
var _impact_light: OmniLight3D
var _impact_sparks: GPUParticles3D
var _smoke_particles: GPUParticles3D
var _vis_gate: VisibilityGateComponent = null

var _ray_query: PhysicsRayQueryParameters3D = null
var _strike_origins: PackedVector3Array = PackedVector3Array()
var _strike_ends: PackedVector3Array = PackedVector3Array()
var _strike_normals: PackedVector3Array = PackedVector3Array()
var _strike_hits: PackedByteArray = PackedByteArray()
var _arcs_dirty: bool = false

var _vertices: PackedVector3Array = PackedVector3Array()
var _uvs: PackedVector2Array = PackedVector2Array()
var _indices: PackedInt32Array = PackedInt32Array()
var _slot_active: PackedByteArray = PackedByteArray()
var _mesh_arrays: Array = []
var _point_buffer: PackedVector3Array = PackedVector3Array()
var _segments_per_arc: int = 0
var _branch_slots_per_arc: int = 0
var _slots_per_arc: int = 0
var _surface_rebuild_count: int = 0


## Initializes node components, binds materials, and caches base height.
func _ready() -> void:
	print("InteractiveLightningOrb: Initializing orb components.")
	_ray_query = PhysicsRayQueryParameters3D.new()
	_ray_query.collision_mask = ENVIRONMENT_COLLISION_MASK
	_mesh_arrays.resize(Mesh.ARRAY_MAX)
	_resolve_or_create_components()
	_rebuild_arc_buffers()
	if is_instance_valid(_orb_container):
		_base_y = _orb_container.position.y
	if not Engine.is_editor_hint():
		set_process(false)
		set_physics_process(false)
		var extent: float = strike_range + 1.0
		_vis_gate = (
			VisibilityGateComponent
			. attach(
				self,
				AABB(
					Vector3(-extent, -extent, -extent),
					Vector3(extent * 2.0, extent * 2.0, extent * 2.0),
				),
				&"LightningOrbVisibilityNotifier",
				MAX_ACTIVE_DIST_SQ,
				DIST_CHECK_INTERVAL,
			)
		)
		Utilities.safe_connect(_vis_gate.active_state_changed, _on_visibility_active_changed)
		_on_visibility_active_changed(_vis_gate.is_active)
		if is_instance_valid(Events):
			Utilities.safe_connect(
				Events.photosensitivity_mode_toggled, _on_photosensitivity_mode_toggled
			)
	else:
		set_physics_process(false)


## Disconnects global [Events] listeners when leaving the scene tree.
func _exit_tree() -> void:
	if Engine.is_editor_hint() or not is_instance_valid(Events):
		return
	if Events.photosensitivity_mode_toggled.is_connected(_on_photosensitivity_mode_toggled):
		Events.photosensitivity_mode_toggled.disconnect(_on_photosensitivity_mode_toggled)


## Runs strike raycasts and physics impulses on the physics tick.
func _physics_process(delta: float) -> void:
	if Engine.is_editor_hint():
		return

	_strike_timer += delta
	if _strike_timer >= strike_interval:
		_strike_timer = 0.0
		_sample_ground_strikes()


## Drives hover oscillation, decays impact light, and updates arc mesh vertices.
func _process(delta: float) -> void:
	if not is_instance_valid(_arc_instance) or not is_instance_valid(_arc_mesh):
		_resolve_or_create_components()
		_rebuild_arc_buffers()

	_time_passed += delta

	if is_instance_valid(_orb_container):
		var offset_y: float = sin(_time_passed * hover_speed) * hover_amplitude
		_orb_container.position.y = _base_y + offset_y

	if is_instance_valid(_impact_light) and _impact_light.light_energy > 0.0:
		_impact_light.light_energy = maxf(0.0, _impact_light.light_energy - (delta * 22.0))

	if Engine.is_editor_hint():
		_strike_timer += delta
		if _strike_timer >= strike_interval:
			_strike_timer = 0.0
			_sample_editor_preview_strikes()
			_update_lightning_arcs()
	elif _arcs_dirty:
		_arcs_dirty = false
		_update_lightning_arcs()


## Triggers impact flash and particle burst at [param target_pos].
func trigger_strike(target_pos: Vector3, normal: Vector3 = Vector3.UP) -> void:
	#print("InteractiveLightningOrb: Firing lightning strike at ", target_pos)
	lightning_struck.emit(target_pos, normal)
	if is_instance_valid(_impact_light):
		_impact_light.global_position = target_pos + (normal * 0.15)
		_impact_light.light_energy = _clamp_light_energy(IMPACT_FLASH_ENERGY)
	if is_instance_valid(_impact_sparks):
		_impact_sparks.global_position = target_pos + (normal * 0.05)
		if not normal.is_zero_approx() and absf(normal.dot(Vector3.UP)) < 0.99:
			_impact_sparks.look_at(target_pos + normal, Vector3.UP)
		_impact_sparks.restart()
		_impact_sparks.emitting = true


func _on_visibility_active_changed(active: bool) -> void:
	set_process(active)
	set_physics_process(active)


## Resolves existing scene nodes or dynamically instantiates missing components.
func _resolve_or_create_components() -> void:
	_orb_container = find_child("InteractiveLightningOrb", true, false) as Node3D
	if not is_instance_valid(_orb_container):
		_orb_container = Node3D.new()
		_orb_container.name = "InteractiveLightningOrb"
		_orb_container.position = Vector3(0.0, 2.0, 0.0)
		add_child(_orb_container)

	_core_mesh = _orb_container.find_child("CoreMesh", true, false) as MeshInstance3D
	if not is_instance_valid(_core_mesh):
		_core_mesh = MeshInstance3D.new()
		_core_mesh.name = "CoreMesh"
		_core_mesh.layers = RENDER_LAYER_INTERACTIVE
		var sphere: SphereMesh = SphereMesh.new()
		sphere.radius = 0.35
		sphere.height = 0.7
		_core_mesh.mesh = sphere
		_orb_container.add_child(_core_mesh)

	if not (_core_mesh.material_override is ShaderMaterial):
		var orb_mat: ShaderMaterial = ShaderMaterial.new()
		orb_mat.shader = ORB_SHADER
		_core_mesh.material_override = orb_mat

	_orb_light = _orb_container.find_child("OrbLight", true, false) as OmniLight3D
	if not is_instance_valid(_orb_light):
		_orb_light = OmniLight3D.new()
		_orb_light.name = "OrbLight"
		_orb_light.layers = RENDER_LAYER_INTERACTIVE
		_orb_light.light_color = Color(0.3, 0.75, 1.0)
		_orb_light.light_energy = _clamp_light_energy(ORB_LIGHT_ENERGY)
		_orb_light.light_cull_mask = LIGHT_CULL_MASK_COMBINED
		_orb_light.omni_range = 10.0
		_orb_light.omni_attenuation = 1.2
		_orb_container.add_child(_orb_light)
	elif not Engine.is_editor_hint():
		_orb_light.light_energy = _clamp_light_energy(ORB_LIGHT_ENERGY)

	_arc_instance = _orb_container.find_child("ArcMeshInstance", true, false) as MeshInstance3D
	if not is_instance_valid(_arc_instance):
		_arc_instance = MeshInstance3D.new()
		_arc_instance.name = "ArcMeshInstance"
		_arc_instance.layers = RENDER_LAYER_INTERACTIVE
		_orb_container.add_child(_arc_instance)

	_arc_instance.transform = Transform3D.IDENTITY
	_arc_instance.top_level = false

	if not (_arc_instance.mesh is ArrayMesh) or not _arc_instance.mesh.resource_local_to_scene:
		_arc_mesh = ArrayMesh.new()
		_arc_mesh.resource_local_to_scene = true
		_arc_instance.mesh = _arc_mesh
	else:
		_arc_mesh = _arc_instance.mesh as ArrayMesh

	if not (_arc_instance.material_override is ShaderMaterial):
		var arc_mat: ShaderMaterial = ShaderMaterial.new()
		arc_mat.shader = ARC_SHADER
		_arc_instance.material_override = arc_mat

	_impact_light = _orb_container.find_child("ImpactLight", true, false) as OmniLight3D
	if not is_instance_valid(_impact_light):
		_impact_light = OmniLight3D.new()
		_impact_light.name = "ImpactLight"
		_impact_light.top_level = true
		_impact_light.light_color = Color(0.5, 0.85, 1.0)
		_impact_light.light_energy = 0.0
		_impact_light.light_cull_mask = LIGHT_CULL_MASK_COMBINED
		_impact_light.omni_range = 7.0
		_orb_container.add_child(_impact_light)

	_impact_sparks = _orb_container.find_child("ImpactSparks", true, false) as GPUParticles3D
	if not is_instance_valid(_impact_sparks):
		_impact_sparks = GPUParticles3D.new()
		_impact_sparks.name = "ImpactSparks"
		_impact_sparks.top_level = true
		_impact_sparks.layers = RENDER_LAYER_INTERACTIVE
		_impact_sparks.emitting = false
		_impact_sparks.amount = 36
		_impact_sparks.lifetime = 0.4
		_impact_sparks.one_shot = true
		_impact_sparks.explosiveness = 0.95
		_orb_container.add_child(_impact_sparks)

	_smoke_particles = find_child("VolumetricSmoke", true, false) as GPUParticles3D
	if is_instance_valid(_smoke_particles):
		_smoke_particles.layers = RENDER_LAYER_VOLUMETRICS


## Clamps [param raw_energy] through [VisualSafetyManager] at runtime (skipping editor preview).
func _clamp_light_energy(raw_energy: float) -> float:
	if Engine.is_editor_hint() or not is_instance_valid(VisualSafetyManager):
		return raw_energy
	return VisualSafetyManager.clamp_flash_energy(raw_energy)


## Updates orb and active impact light energy when photosensitivity mode toggles live.
func _on_photosensitivity_mode_toggled(_enabled: bool) -> void:
	if is_instance_valid(_orb_light):
		_orb_light.light_energy = _clamp_light_energy(ORB_LIGHT_ENERGY)
	if is_instance_valid(_impact_light) and _impact_light.light_energy > 0.0:
		_impact_light.light_energy = minf(
			_impact_light.light_energy, _clamp_light_energy(IMPACT_FLASH_ENERGY)
		)


## Pre-allocates static UV/index buffers and creates the persistent dynamic ArrayMesh surface.
func _rebuild_arc_buffers() -> void:
	var gens: int = clampi(arc_generations, 2, 6)
	_segments_per_arc = 1 << gens
	_branch_slots_per_arc = maxi(0, _segments_per_arc - 4)
	_slots_per_arc = _segments_per_arc + _branch_slots_per_arc

	_point_buffer.resize(_segments_per_arc + 1)
	_ensure_strike_buffers()

	var total_arcs: int = (strike_count * (1 + MAX_CRAWLERS_PER_STRIKE)) + air_tendril_count
	var total_segments: int = total_arcs * _slots_per_arc

	if total_segments == 0:
		_vertices.clear()
		_uvs.clear()
		_indices.clear()
		_slot_active.clear()
		if is_instance_valid(_arc_mesh) and _arc_mesh.get_surface_count() > 0:
			_arc_mesh.clear_surfaces()
		return

	var total_verts: int = total_segments * VERTS_PER_SEGMENT
	var total_indices: int = total_segments * INDICES_PER_SEGMENT

	_vertices.resize(total_verts)
	_vertices.fill(Vector3.ZERO)
	_uvs.resize(total_verts)
	_indices.resize(total_indices)
	_slot_active.resize(total_segments)
	_slot_active.fill(0)

	var seg_cursor: int = 0
	for _arc_idx: int in range(total_arcs):
		for p: int in range(_segments_per_arc):
			var t1: float = float(p) / float(_segments_per_arc)
			var t2: float = float(p + 1) / float(_segments_per_arc)
			_write_static_segment_topology(seg_cursor, t1, t2)
			seg_cursor += 1
			if p > 1 and p < _segments_per_arc - 2:
				_write_static_segment_topology(seg_cursor, t1, t1 + 0.2)
				seg_cursor += 1

	if _mesh_arrays.size() != Mesh.ARRAY_MAX:
		_mesh_arrays.resize(Mesh.ARRAY_MAX)
	_mesh_arrays[Mesh.ARRAY_VERTEX] = _vertices
	_mesh_arrays[Mesh.ARRAY_TEX_UV] = _uvs
	_mesh_arrays[Mesh.ARRAY_INDEX] = _indices

	if is_instance_valid(_arc_mesh):
		_arc_mesh.clear_surfaces()
		(
			_arc_mesh
			. add_surface_from_arrays(
				Mesh.PRIMITIVE_TRIANGLES,
				_mesh_arrays,
				[],
				{},
				Mesh.ARRAY_FLAG_USE_DYNAMIC_UPDATE,
			)
		)
		_surface_rebuild_count += 1
		_update_arc_bounds()


func _ensure_strike_buffers() -> void:
	if _strike_origins.size() != strike_count:
		_strike_origins.resize(strike_count)
		_strike_origins.fill(Vector3.ZERO)
	if _strike_ends.size() != strike_count:
		_strike_ends.resize(strike_count)
		_strike_ends.fill(Vector3.ZERO)
	if _strike_normals.size() != strike_count:
		_strike_normals.resize(strike_count)
		_strike_normals.fill(Vector3.UP)
	if _strike_hits.size() != strike_count:
		_strike_hits.resize(strike_count)
		_strike_hits.fill(0)


func _update_arc_bounds() -> void:
	var bound: float = strike_range + 2.0
	var arc_aabb: AABB = AABB(
		Vector3(-bound, -bound, -bound),
		Vector3(bound * 2.0, bound * 2.0, bound * 2.0),
	)
	if is_instance_valid(_arc_mesh):
		_arc_mesh.custom_aabb = arc_aabb
	if is_instance_valid(_vis_gate):
		var notifier: VisibleOnScreenNotifier3D = _vis_gate.get_notifier()
		if is_instance_valid(notifier):
			var extent: float = strike_range + 1.0
			notifier.aabb = AABB(
				Vector3(-extent, -extent, -extent),
				Vector3(extent * 2.0, extent * 2.0, extent * 2.0),
			)


func _write_static_segment_topology(seg_idx: int, u1: float, u2: float) -> void:
	var base_v: int = seg_idx * VERTS_PER_SEGMENT
	var base_i: int = seg_idx * INDICES_PER_SEGMENT
	var uv_00: Vector2 = Vector2(u1, 0.0)
	var uv_01: Vector2 = Vector2(u1, 1.0)
	var uv_11: Vector2 = Vector2(u2, 1.0)
	var uv_10: Vector2 = Vector2(u2, 0.0)

	for plane: int in range(PLANES_PER_SEGMENT):
		var v: int = base_v + (plane * 4)
		var i: int = base_i + (plane * 6)

		_uvs[v + 0] = uv_00
		_uvs[v + 1] = uv_01
		_uvs[v + 2] = uv_11
		_uvs[v + 3] = uv_10

		_indices[i + 0] = v + 0
		_indices[i + 1] = v + 1
		_indices[i + 2] = v + 2
		_indices[i + 3] = v + 0
		_indices[i + 4] = v + 2
		_indices[i + 5] = v + 3


## Samples physics raycasts for ground strikes on the physics tick using a reused query.
func _sample_ground_strikes() -> void:
	if not is_inside_tree() or not is_instance_valid(_arc_instance):
		return

	_ensure_strike_buffers()
	if _ray_query == null:
		_ray_query = PhysicsRayQueryParameters3D.new()
		_ray_query.collision_mask = ENVIRONMENT_COLLISION_MASK

	var world_3d: World3D = get_world_3d()
	var space_state: PhysicsDirectSpaceState3D = (
		world_3d.direct_space_state if world_3d != null else null
	)
	var orb_global: Vector3 = (
		_core_mesh.global_position if is_instance_valid(_core_mesh) else global_position
	)
	var inv_basis: Basis = _arc_instance.global_transform.basis.inverse()

	for i: int in range(strike_count):
		var random_dir: Vector3 = (
			Vector3(randf_range(-0.85, 0.85), randf_range(-1.0, -0.3), randf_range(-0.85, 0.85))
			. normalized()
		)
		var surface_origin_local: Vector3 = random_dir * 0.35
		var ray_target_global: Vector3 = orb_global + (random_dir * strike_range)
		var end_local: Vector3 = _arc_instance.to_local(ray_target_global)
		var local_normal: Vector3 = Vector3.UP
		var did_hit: int = 0

		if space_state != null:
			_ray_query.from = orb_global
			_ray_query.to = ray_target_global
			var hit: Dictionary = space_state.intersect_ray(_ray_query)

			if not hit.is_empty():
				did_hit = 1
				var raw_pos: Variant = hit.get(&"position", ray_target_global)
				var hit_global: Vector3 = raw_pos if raw_pos is Vector3 else ray_target_global
				var raw_norm: Variant = hit.get(&"normal", Vector3.UP)
				var hit_normal: Vector3 = raw_norm if raw_norm is Vector3 else Vector3.UP
				end_local = _arc_instance.to_local(hit_global)
				local_normal = (inv_basis * hit_normal).normalized()

				var raw_col: Variant = hit.get(&"collider", null)
				var hit_collider: Object = raw_col if raw_col is Object else null
				if hit_collider is RigidBody3D:
					var push: Vector3 = (hit_global - orb_global).normalized() * 2.0
					(hit_collider as RigidBody3D).apply_impulse(push, hit_global)

				if i == 0 and randf() < 0.35:
					trigger_strike(hit_global, hit_normal)

		_strike_origins[i] = surface_origin_local
		_strike_ends[i] = end_local
		_strike_normals[i] = local_normal
		_strike_hits[i] = did_hit

	_arcs_dirty = true


## Samples preview ground strike endpoints while running inside the Godot editor.
func _sample_editor_preview_strikes() -> void:
	if not is_inside_tree() or not is_instance_valid(_arc_instance):
		return

	_ensure_strike_buffers()
	for i: int in range(strike_count):
		var random_dir: Vector3 = (
			Vector3(randf_range(-0.85, 0.85), randf_range(-1.0, -0.3), randf_range(-0.85, 0.85))
			. normalized()
		)
		var surface_origin_local: Vector3 = random_dir * 0.35
		var ground_dist: float = clampf(2.0 / maxf(0.1, -random_dir.y), 1.5, strike_range)
		var end_local: Vector3 = surface_origin_local + (random_dir * ground_dist)

		if i == 0 and randf() < 0.35:
			var editor_hit_global: Vector3 = _arc_instance.to_global(end_local)
			trigger_strike(editor_hit_global, Vector3.UP)

		_strike_origins[i] = surface_origin_local
		_strike_ends[i] = end_local
		_strike_normals[i] = Vector3.UP
		_strike_hits[i] = 0


## Updates dynamic ArrayMesh vertices in place from cached strike endpoints and tendrils.
func _update_lightning_arcs() -> void:
	if not is_instance_valid(_arc_mesh) or not is_inside_tree():
		return

	if _slots_per_arc == 0 or _vertices.is_empty() or _arc_mesh.get_surface_count() == 0:
		_rebuild_arc_buffers()
		if _vertices.is_empty() or _arc_mesh.get_surface_count() == 0:
			return

	_ensure_strike_buffers()

	var seg_cursor: int = 0
	for i: int in range(strike_count):
		var origin_local: Vector3 = _strike_origins[i]
		var end_local: Vector3 = _strike_ends[i]

		if origin_local.is_equal_approx(end_local):
			seg_cursor = _collapse_arc_slots(seg_cursor)
		else:
			_generate_fractal_points(origin_local, end_local, arc_jitter_strength)
			seg_cursor = _write_ribbon_mesh(seg_cursor, root_half_width, tip_half_width)

		if _strike_hits[i] != 0:
			seg_cursor = _write_ground_crawlers(seg_cursor, end_local, _strike_normals[i])
		else:
			for _c: int in range(MAX_CRAWLERS_PER_STRIKE):
				seg_cursor = _collapse_arc_slots(seg_cursor)

	for _j: int in range(air_tendril_count):
		seg_cursor = _write_air_tendril(seg_cursor)

	RenderingServer.mesh_surface_update_vertex_region(
		_arc_mesh.get_rid(), 0, 0, _vertices.to_byte_array()
	)


## Creates a curved electrical arc tendril discharging through the air.
func _write_air_tendril(seg_cursor: int) -> int:
	var tendril_dir: Vector3 = (
		Vector3(randf_range(-1.0, 1.0), randf_range(-0.5, 0.9), randf_range(-1.0, 1.0)).normalized()
	)

	var start_local: Vector3 = tendril_dir * 0.35
	var reach: float = randf_range(1.2, 2.5)
	var curl_vector: Vector3 = tendril_dir.cross(Vector3.UP).normalized() * randf_range(-0.6, 0.6)
	var end_local: Vector3 = start_local + (tendril_dir * reach) + curl_vector

	_generate_fractal_points(start_local, end_local, 0.28)
	return _write_ribbon_mesh(seg_cursor, root_half_width * 0.65, tip_half_width * 0.5)


## Generates secondary crawling arcs along the impacted surface plane.
func _write_ground_crawlers(seg_cursor: int, origin: Vector3, normal: Vector3) -> int:
	var tangent: Vector3 = normal.cross(Vector3.UP).normalized()
	if tangent.is_zero_approx():
		tangent = normal.cross(Vector3.RIGHT).normalized()
	var bitangent: Vector3 = normal.cross(tangent).normalized()

	var count: int = randi_range(1, MAX_CRAWLERS_PER_STRIKE)
	var cursor: int = seg_cursor
	for k: int in range(MAX_CRAWLERS_PER_STRIKE):
		if k < count:
			var crawl_dir: Vector3 = (
				(tangent * randf_range(-1.0, 1.0) + bitangent * randf_range(-1.0, 1.0)).normalized()
			)
			var crawl_start: Vector3 = origin + (normal * 0.02)
			var crawl_end: Vector3 = crawl_start + (crawl_dir * randf_range(0.8, 1.8))
			_generate_fractal_points(crawl_start, crawl_end, 0.18)
			cursor = _write_ribbon_mesh(cursor, root_half_width * 0.5, tip_half_width * 0.4)
		else:
			cursor = _collapse_arc_slots(cursor)
	return cursor


## Produces midpoint-displaced fractal points in place inside [_point_buffer].
func _generate_fractal_points(start_pos: Vector3, end_pos: Vector3, jitter: float) -> void:
	var total_segments: int = _segments_per_arc
	_point_buffer[0] = start_pos
	_point_buffer[total_segments] = end_pos

	var step: int = total_segments
	var current_displacement: float = jitter
	while step > 1:
		var half: int = step >> 1
		var i: int = 0
		while i < total_segments:
			var p1: Vector3 = _point_buffer[i]
			var p2: Vector3 = _point_buffer[i + step]
			var mid: Vector3 = (p1 + p2) * 0.5
			var dir: Vector3 = (p2 - p1).normalized()
			var up_ref: Vector3 = Vector3.UP if absf(dir.y) < 0.9 else Vector3.RIGHT
			var side: Vector3 = dir.cross(up_ref).normalized()
			var ortho_up: Vector3 = dir.cross(side).normalized()

			var offset: Vector3 = (
				side * randf_range(-current_displacement, current_displacement)
				+ ortho_up * randf_range(-current_displacement, current_displacement)
			)
			_point_buffer[i + half] = mid + offset
			i += step
		step = half
		current_displacement *= 0.52


## Writes 3-plane crossed ribbon quads with width tapering into [_vertices].
func _write_ribbon_mesh(seg_cursor: int, start_w: float, end_w: float) -> int:
	var total_segments: int = _segments_per_arc
	var inv_segments: float = 1.0 / float(total_segments)
	var cursor: int = seg_cursor

	for p: int in range(total_segments):
		var t1: float = float(p) * inv_segments
		var t2: float = float(p + 1) * inv_segments
		var w1: float = lerpf(start_w, end_w, t1)
		var w2: float = lerpf(start_w, end_w, t2)

		_write_ribbon_segment(cursor, _point_buffer[p], _point_buffer[p + 1], w1, w2)
		cursor += 1

		if p > 1 and p < total_segments - 2:
			if randf() < 0.16:
				var branch_dir: Vector3 = Vector3(
					randf_range(-0.4, 0.4), randf_range(-0.4, 0.1), randf_range(-0.4, 0.4)
				)
				_write_ribbon_segment(
					cursor,
					_point_buffer[p],
					_point_buffer[p] + branch_dir,
					w1 * 0.6,
					end_w * 0.4,
				)
			else:
				_collapse_segment(cursor)
			cursor += 1

	return cursor


## Writes crossed ribbon quads between two points using precomputed constant plane weights.
func _write_ribbon_segment(seg_idx: int, p1: Vector3, p2: Vector3, w1: float, w2: float) -> void:
	var dir: Vector3 = (p2 - p1).normalized()
	if dir.is_zero_approx():
		_collapse_segment(seg_idx)
		return

	var up_ref: Vector3 = Vector3.UP if absf(dir.y) < 0.9 else Vector3.RIGHT
	var perp1: Vector3 = dir.cross(up_ref).normalized()
	var perp2: Vector3 = dir.cross(perp1).normalized()

	var base_v: int = seg_idx * VERTS_PER_SEGMENT
	_slot_active[seg_idx] = 1

	# Plane 0 (0 deg): cos = 1.0, sin = 0.0
	var n0: Vector3 = perp1
	_vertices[base_v + 0] = p1 - (n0 * w1)
	_vertices[base_v + 1] = p1 + (n0 * w1)
	_vertices[base_v + 2] = p2 + (n0 * w2)
	_vertices[base_v + 3] = p2 - (n0 * w2)

	# Plane 1 (60 deg): cos = 0.5, sin = SQRT3_HALF
	var n1: Vector3 = (perp1 * 0.5) + (perp2 * SQRT3_HALF)
	_vertices[base_v + 4] = p1 - (n1 * w1)
	_vertices[base_v + 5] = p1 + (n1 * w1)
	_vertices[base_v + 6] = p2 + (n1 * w2)
	_vertices[base_v + 7] = p2 - (n1 * w2)

	# Plane 2 (120 deg): cos = -0.5, sin = SQRT3_HALF
	var n2: Vector3 = (perp1 * -0.5) + (perp2 * SQRT3_HALF)
	_vertices[base_v + 8] = p1 - (n2 * w1)
	_vertices[base_v + 9] = p1 + (n2 * w1)
	_vertices[base_v + 10] = p2 + (n2 * w2)
	_vertices[base_v + 11] = p2 - (n2 * w2)


func _collapse_segment(seg_idx: int) -> void:
	if _slot_active[seg_idx] == 0:
		return
	_slot_active[seg_idx] = 0
	var base_v: int = seg_idx * VERTS_PER_SEGMENT
	for k: int in range(VERTS_PER_SEGMENT):
		_vertices[base_v + k] = Vector3.ZERO


func _collapse_arc_slots(seg_cursor: int) -> int:
	for s: int in range(_slots_per_arc):
		_collapse_segment(seg_cursor + s)
	return seg_cursor + _slots_per_arc
