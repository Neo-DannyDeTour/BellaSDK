@tool
## Real Jolt physics chain cable rendered as one seamless continuous tube mesh.
##
## Uses [RigidBody3D] capsule links joined by [PinJoint3D] nodes so the cable
## collides cleanly with walls and floors at runtime, while rendering a live
## hanging catenary tube mesh directly inside the Godot Editor.
class_name PhysicsCable3D
extends Node3D

## Emitted when the cable switches between slack and taut states.
signal cable_taut_changed(is_taut: bool)

## Minimum physics link bodies created for a cable chain.
const MIN_LINKS: int = 3

## Maximum physics link bodies created per cable to protect 60 FPS Jolt budgets.
const MAX_LINKS: int = 24

## Consecutive settled physics ticks before idling mesh rebuilds.
const SETTLE_FRAME_THRESHOLD: int = 15

## Squared per-link movement threshold below which the chain is considered settled.
const SETTLE_EPSILON_SQ: float = 0.000004

## Optional PBR material path loaded safely when [member cable_material] is unset.
const CABLE_MAT_PATH: String = "res://assets/materials/industrial_cable/industrial_cable.tres"

@export_category("Cable Connections")
## Starting anchor [Node3D] where the cable originates (defaults to self if unset).
@export var start_anchor: Node3D:
	set(value):
		start_anchor = value
		if Engine.is_editor_hint() and is_inside_tree():
			_rebuild_editor_preview()

## Ending plug [RigidBody3D] where the cable terminates.
@export var end_plug: RigidBody3D:
	set(value):
		end_plug = value
		if Engine.is_editor_hint() and is_inside_tree():
			_rebuild_editor_preview()

@export_category("Physics Properties")
## Total physical length of the cable in meters when fully extended.
@export_range(0.5, 30.0, 0.1) var cable_length_meters: float = 3.0:
	set(value):
		cable_length_meters = maxf(0.5, value)
		_configure_plug_tether()
		if Engine.is_editor_hint() and is_inside_tree():
			_rebuild_editor_preview()

## Target spacing in meters between consecutive Jolt capsule link bodies.
@export_range(0.15, 1.0, 0.05) var link_spacing: float = 0.3

## Mass in kilograms of each individual cable link body.
@export_range(0.02, 1.0, 0.01) var link_mass: float = 0.08

## Linear velocity damping applied to each cable link body.
@export_range(0.0, 10.0, 0.1) var linear_damping: float = 2.5

## Angular velocity damping applied to each cable link body.
@export_range(0.0, 10.0, 0.1) var angular_damping: float = 4.0

## Compatibility tension parameter used by [BreakableRope3D] and legacy callers.
@export var tension_force: float = 60.0

@export_category("Appearance")
## Base albedo color when the cable is unpowered.
@export var cable_color: Color = Color(0.1, 0.1, 0.1):
	set(value):
		cable_color = value
		_update_material_appearance()

## Emission tint applied when connected [TetheredPlug] endpoints are energized.
@export var energized_color: Color = Color(0.15, 0.9, 0.45):
	set(value):
		energized_color = value
		_update_material_appearance()

## Optional custom material overriding the default procedural cable material.
@export var cable_material: Material:
	set(value):
		cable_material = value
		if is_instance_valid(_mesh_instance):
			_mesh_instance.material_override = _resolve_active_material()

## Radial thickness of the continuous tube mesh in meters.
@export_range(0.01, 0.2, 0.005) var thickness: float = 0.020:
	set(value):
		var clamped: float = clampf(value, 0.01, 0.2)
		if is_equal_approx(thickness, clamped):
			return
		thickness = clamped
		_mesh_dirty = true
		if not is_inside_tree():
			return
		if Engine.is_editor_hint():
			_rebuild_editor_preview()
		else:
			wake()

## Number of circumferential vertices per tube cross-section ring.
@export_range(4, 16, 1) var radial_segments: int = 8:
	set(value):
		var clamped: int = maxi(4, value)
		if radial_segments == clamped:
			return
		radial_segments = clamped
		_mesh_dirty = true
		if not is_inside_tree():
			return
		if Engine.is_editor_hint():
			_rebuild_editor_preview()
		else:
			wake()

## Number of Catmull-Rom smoothing subdivisions between consecutive physics links.
@export_range(1, 4, 1) var curve_subdivisions: int = 2:
	set(value):
		var clamped: int = maxi(1, value)
		if curve_subdivisions == clamped:
			return
		curve_subdivisions = clamped
		_mesh_dirty = true
		if not is_inside_tree():
			return
		if Engine.is_editor_hint():
			_rebuild_editor_preview()
		else:
			wake()

@export_category("Debug")
## Toggles the translucent editor reach sphere visualizing [member cable_length_meters].
@export var show_debug_sphere: bool = false:
	set(value):
		show_debug_sphere = value
		if is_instance_valid(_debug_sphere):
			_debug_sphere.visible = show_debug_sphere
		if Engine.is_editor_hint() and is_inside_tree():
			_update_debug_sphere()

## Optional editor-only sprite hidden automatically at runtime.
@onready var _editor_icon: Node3D = get_node_or_null("%EditorIcon") as Node3D

## Dynamic tube mesh instance rendered in a single draw call.
var _mesh_instance: MeshInstance3D = null

## Rebuilt contiguous tube [ArrayMesh].
var _tube_mesh: ArrayMesh = null

## Default procedural cable material used when [member cable_material] is unset.
var _default_material: StandardMaterial3D = null

## True when [member _default_material] uses a baked PBR albedo texture.
var _has_pbr_albedo: bool = false

## Translucent sphere visualizing maximum cable reach in the editor.
var _debug_sphere: MeshInstance3D = null

## Runtime container holding all Jolt link bodies and joints.
var _links_root: Node3D = null

## Runtime static anchor created when [member start_anchor] is not a [PhysicsBody3D].
var _static_start_body: StaticBody3D = null

## Active Jolt capsule link bodies ordered from start to end.
var _links: Array[RigidBody3D] = []

## Cached spine points reused across tube updates.
var _spine_points: PackedVector3Array = PackedVector3Array()

## Smoothed Catmull-Rom curve points reused across tube updates.
var _smooth_points: PackedVector3Array = PackedVector3Array()

## Previous spine points used for runtime settle detection.
var _prev_spine_points: PackedVector3Array = PackedVector3Array()

## Persistent vertex buffer reused across tube updates.
var _verts: PackedVector3Array = PackedVector3Array()

## Persistent normal buffer reused across topology builds.
var _norms: PackedVector3Array = PackedVector3Array()

## Persistent UV buffer populated once per topology build.
var _uvs: PackedVector2Array = PackedVector2Array()

## Persistent triangle index buffer populated once per topology build.
var _indices: PackedInt32Array = PackedInt32Array()

## Persistent surface array container passed to [method ArrayMesh.add_surface_from_arrays].
var _mesh_arrays: Array = []

## Cached per-vertex cosine table for cross-section rings.
var _ring_cos: PackedFloat32Array = PackedFloat32Array()

## Cached per-vertex sine table for cross-section rings.
var _ring_sin: PackedFloat32Array = PackedFloat32Array()

## Cached per-vertex U texture coordinate table for cross-section rings.
var _ring_u: PackedFloat32Array = PackedFloat32Array()

## Cached ring count for the active dynamic tube surface.
var _cached_rings: int = 0

## Cached radial segment count for the active dynamic tube surface.
var _cached_sides: int = 0

## Cached [RID] of [member _tube_mesh] for in-place [RenderingServer] uploads.
var _tube_mesh_rid: RID = RID()

## Byte offset of vertex positions in the dynamic tube surface buffer.
var _vertex_offset: int = 0

## Byte stride of vertex positions in the dynamic tube surface buffer.
var _vertex_stride: int = 0

## Byte offset of vertex normals in the dynamic tube surface buffer.
var _normal_offset: int = 0

## Byte stride of vertex normals/tangents in the dynamic tube surface buffer.
var _normal_stride: int = 0

## Scratch normal byte buffer for in-place [RenderingServer] vertex region uploads.
var _normal_bytes: PackedByteArray = PackedByteArray()

## True when a visual parameter or mesh reset requires a tube update even if spine is settled.
var _mesh_dirty: bool = true

## Number of full surface rebuilds performed on [member _tube_mesh].
var _surface_rebuild_count: int = 0

## Number of in-place [RenderingServer] vertex/normal uploads performed on [member _tube_mesh].
var _mesh_upload_count: int = 0

## Cached editor start position for dirty-checking preview rebuilds.
var _last_editor_start: Vector3 = Vector3.ZERO

## Cached editor end position for dirty-checking preview rebuilds.
var _last_editor_end: Vector3 = Vector3.ZERO

## Cached energized circuit state driving emission color.
var _is_energized: bool = false

## Cached taut state for edge-triggered [signal cable_taut_changed].
var _is_taut: bool = false

## Consecutive physics ticks with minimal movement before pausing updates.
var _settle_frames: int = 0


## Initializes continuous tube visuals, editor preview, or Jolt physics chain.
func _ready() -> void:
	_setup_visual_mesh()
	_setup_debug_sphere()

	if Engine.is_editor_hint():
		_rebuild_editor_preview()
		set_physics_process(false)
		set_process(true)
		return

	if is_instance_valid(_editor_icon):
		_editor_icon.queue_free()

	_setup_physics_chain()
	_connect_endpoint_signals()
	_rebuild_runtime_tube()
	set_process(false)
	set_physics_process(true)


## Disconnects endpoint listeners on tree exit.
func _exit_tree() -> void:
	if Engine.is_editor_hint():
		return
	if is_instance_valid(end_plug):
		if end_plug.sleeping_state_changed.is_connected(_on_endpoint_sleeping_changed):
			end_plug.sleeping_state_changed.disconnect(_on_endpoint_sleeping_changed)
		if (
			end_plug is TetheredPlug
			and (end_plug as TetheredPlug).power_state_changed.is_connected(_on_power_changed)
		):
			(end_plug as TetheredPlug).power_state_changed.disconnect(_on_power_changed)
	if is_instance_valid(start_anchor) and start_anchor is RigidBody3D:
		var start_rb: RigidBody3D = start_anchor as RigidBody3D
		if start_rb.sleeping_state_changed.is_connected(_on_endpoint_sleeping_changed):
			start_rb.sleeping_state_changed.disconnect(_on_endpoint_sleeping_changed)
	for link: RigidBody3D in _links:
		if (
			is_instance_valid(link)
			and link.sleeping_state_changed.is_connected(_on_endpoint_sleeping_changed)
		):
			link.sleeping_state_changed.disconnect(_on_endpoint_sleeping_changed)
	if is_instance_valid(Events):
		if Events.item_picked_up.is_connected(_on_endpoint_grab_state_changed):
			Events.item_picked_up.disconnect(_on_endpoint_grab_state_changed)
		if Events.item_dropped.is_connected(_on_endpoint_grab_state_changed):
			Events.item_dropped.disconnect(_on_endpoint_grab_state_changed)


## Refreshes editor catenary preview when endpoints move in the 3D viewport.
func _process(_delta: float) -> void:
	if not Engine.is_editor_hint():
		return
	var s_pos: Vector3 = _get_start_pos()
	var e_pos: Vector3 = _get_end_pos()
	if s_pos != _last_editor_start or e_pos != _last_editor_end:
		_last_editor_start = s_pos
		_last_editor_end = e_pos
		_rebuild_editor_preview()


## Advances static anchor tracking, taut signal checks, tube rebuild, and sleep gating.
func _physics_process(_delta: float) -> void:
	if Engine.is_editor_hint():
		return

	var s_pos: Vector3 = _get_start_pos()
	var e_pos: Vector3 = _get_end_pos()

	if is_instance_valid(_static_start_body):
		_static_start_body.global_position = s_pos

	var dist: float = s_pos.distance_to(e_pos)
	var now_taut: bool = dist >= (cable_length_meters * 0.98)
	if now_taut != _is_taut:
		_is_taut = now_taut
		cable_taut_changed.emit(_is_taut)

	var moved_sq: float = _rebuild_runtime_tube()
	if moved_sq <= SETTLE_EPSILON_SQ and _are_endpoints_sleeping():
		_settle_frames += 1
		if _settle_frames >= SETTLE_FRAME_THRESHOLD:
			set_physics_process(false)
	else:
		_settle_frames = 0


## Returns all runtime Jolt [RigidBody3D] capsule links created for this cable.
func get_physics_links() -> Array[RigidBody3D]:
	return _links


## Returns the continuous tube [MeshInstance3D] rendering this cable.
func get_tube_mesh_instance() -> MeshInstance3D:
	return _mesh_instance


## Builds the single [MeshInstance3D] and default [StandardMaterial3D] for the tube.
func _setup_visual_mesh() -> void:
	var existing: Node = get_node_or_null("CableTubeMesh")
	if existing is MeshInstance3D:
		_mesh_instance = existing as MeshInstance3D
	else:
		_mesh_instance = MeshInstance3D.new()
		_mesh_instance.name = "CableTubeMesh"
		add_child(_mesh_instance)

	_default_material = StandardMaterial3D.new()
	_default_material.albedo_color = cable_color
	_default_material.roughness = 0.72
	_default_material.metallic = 0.08
	_has_pbr_albedo = false
	if ResourceLoader.exists(CABLE_MAT_PATH):
		var loaded_mat: Resource = ResourceLoader.load(CABLE_MAT_PATH)
		if loaded_mat is ORMMaterial3D:
			var orm_mat: ORMMaterial3D = loaded_mat as ORMMaterial3D
			if is_instance_valid(orm_mat.albedo_texture):
				_default_material.albedo_texture = orm_mat.albedo_texture
				_has_pbr_albedo = true
			if is_instance_valid(orm_mat.normal_texture):
				_default_material.normal_enabled = true
				_default_material.normal_texture = orm_mat.normal_texture
				_default_material.normal_scale = orm_mat.normal_scale
			if is_instance_valid(orm_mat.orm_texture):
				_default_material.roughness = 1.0
				_default_material.metallic = 1.0
				_default_material.ao_enabled = true
				_default_material.ao_texture = orm_mat.orm_texture
				_default_material.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
				_default_material.roughness_texture = orm_mat.orm_texture
				_default_material.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
				_default_material.metallic_texture = orm_mat.orm_texture
				_default_material.metallic_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_BLUE
		elif loaded_mat is StandardMaterial3D:
			var std_mat: StandardMaterial3D = loaded_mat as StandardMaterial3D
			if is_instance_valid(std_mat.albedo_texture):
				_default_material.albedo_texture = std_mat.albedo_texture
				_has_pbr_albedo = true
			if is_instance_valid(std_mat.normal_texture):
				_default_material.normal_enabled = true
				_default_material.normal_texture = std_mat.normal_texture
				_default_material.normal_scale = std_mat.normal_scale
			if is_instance_valid(std_mat.roughness_texture):
				_default_material.roughness = 1.0
				_default_material.roughness_texture = std_mat.roughness_texture
	_update_material_appearance()

	_tube_mesh = ArrayMesh.new()
	_cached_rings = 0
	_cached_sides = 0
	_tube_mesh_rid = RID()
	_vertex_offset = 0
	_vertex_stride = 0
	_normal_offset = 0
	_normal_stride = 0
	_normal_bytes.clear()
	_mesh_dirty = true
	_mesh_instance.mesh = _tube_mesh
	_mesh_instance.top_level = true
	_mesh_instance.global_transform = Transform3D.IDENTITY
	_mesh_instance.layers = CollisionLayers.RENDER_MASK_INTERACTIVE
	_mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	_mesh_instance.material_override = _resolve_active_material()


## Builds the translucent editor reach sphere visualizing [member cable_length_meters].
func _setup_debug_sphere() -> void:
	var existing: Node = get_node_or_null("DebugReachSphere")
	if is_instance_valid(existing):
		existing.queue_free()

	_debug_sphere = MeshInstance3D.new()
	_debug_sphere.name = "DebugReachSphere"
	var sphere: SphereMesh = SphereMesh.new()
	sphere.radius = 1.0
	sphere.height = 2.0
	sphere.radial_segments = 24
	sphere.rings = 12
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(1.0, 0.72, 0.1, 0.12)
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	sphere.material = mat
	_debug_sphere.mesh = sphere
	_debug_sphere.top_level = true
	_debug_sphere.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_debug_sphere.visible = Engine.is_editor_hint() and show_debug_sphere
	add_child(_debug_sphere)
	_update_debug_sphere()


## Updates editor reach sphere world position, scale, and visibility.
func _update_debug_sphere() -> void:
	if not is_instance_valid(_debug_sphere):
		return
	_debug_sphere.visible = Engine.is_editor_hint() and show_debug_sphere
	if not _debug_sphere.visible:
		return
	_debug_sphere.global_position = _get_start_pos()
	var r: float = maxf(cable_length_meters, 0.5)
	_debug_sphere.scale = Vector3(r, r, r)


## Creates the real Jolt capsule [RigidBody3D] chain linked with [PinJoint3D] nodes.
func _setup_physics_chain() -> void:
	_links.clear()
	_links_root = Node3D.new()
	_links_root.name = "PhysicsLinks"
	_links_root.top_level = true
	add_child(_links_root)
	_links_root.global_transform = Transform3D.IDENTITY

	var s_pos: Vector3 = _get_start_pos()
	var e_pos: Vector3 = _get_end_pos()
	var link_count: int = clampi(
		int(round(cable_length_meters / link_spacing)), MIN_LINKS, MAX_LINKS
	)
	var seg_len: float = cable_length_meters / float(link_count)
	var col_radius: float = maxf(thickness, 0.035)

	var body_a: PhysicsBody3D = _get_or_create_start_body(s_pos)
	var shared_shape: CapsuleShape3D = CapsuleShape3D.new()
	shared_shape.radius = col_radius
	shared_shape.height = maxf(seg_len, col_radius * 2.02)

	var phys_mat: PhysicsMaterial = PhysicsMaterial.new()
	phys_mat.friction = 0.65
	phys_mat.bounce = 0.05

	var dir: Vector3 = e_pos - s_pos
	var dir_norm: Vector3 = dir.normalized() if dir.length() > 0.001 else Vector3.RIGHT
	var align_basis: Basis = _basis_y_aligned(dir_norm)

	for i: int in range(link_count):
		var t_mid: float = (float(i) + 0.5) / float(link_count)
		var link_pos: Vector3 = s_pos.lerp(e_pos, t_mid)
		var link: RigidBody3D = RigidBody3D.new()
		link.name = "Link_%d" % i
		link.mass = link_mass
		link.linear_damp = linear_damping
		link.angular_damp = angular_damping
		link.collision_layer = CollisionLayers.MASK_DEBRIS
		link.collision_mask = CollisionLayers.MASK_ENVIRONMENT
		link.physics_material_override = phys_mat
		link.can_sleep = true

		var col: CollisionShape3D = CollisionShape3D.new()
		col.shape = shared_shape
		link.add_child(col)

		_links_root.add_child(link)
		link.global_transform = Transform3D(align_basis, link_pos)
		_links.append(link)

		# Avoid jitter between adjacent links or endpoint bodies.
		body_a.add_collision_exception_with(link)
		link.add_collision_exception_with(body_a)
		if is_instance_valid(end_plug):
			end_plug.add_collision_exception_with(link)
			link.add_collision_exception_with(end_plug)

		var joint_pos: Vector3 = s_pos.lerp(e_pos, float(i) / float(link_count))
		_create_pin_joint(body_a, link, joint_pos, "Joint_%d" % i)
		body_a = link

	if is_instance_valid(end_plug):
		_create_pin_joint(body_a, end_plug, e_pos, "Joint_End")

	_configure_plug_tether()


## Returns [member start_anchor] as a [PhysicsBody3D] or creates a static world anchor.
func _get_or_create_start_body(pos: Vector3) -> PhysicsBody3D:
	if start_anchor is PhysicsBody3D:
		return start_anchor as PhysicsBody3D

	_static_start_body = StaticBody3D.new()
	_static_start_body.name = "StaticStartAnchor"
	_static_start_body.collision_layer = CollisionLayers.MASK_NONE
	_static_start_body.collision_mask = CollisionLayers.MASK_NONE
	_links_root.add_child(_static_start_body)
	_static_start_body.global_position = pos
	return _static_start_body


## Instantiates a Jolt-friendly [PinJoint3D] linking two bodies already inside the tree.
func _create_pin_joint(
	body_a: PhysicsBody3D,
	body_b: PhysicsBody3D,
	world_pos: Vector3,
	joint_name: String,
) -> PinJoint3D:
	var joint: PinJoint3D = PinJoint3D.new()
	joint.name = joint_name
	_links_root.add_child(joint)
	joint.global_position = world_pos
	joint.node_a = body_a.get_path()
	joint.node_b = body_b.get_path()
	return joint


## Connects wake/sleep, grab, and power signals from attached endpoints and links.
func _connect_endpoint_signals() -> void:
	if is_instance_valid(end_plug):
		Utilities.safe_connect(end_plug.sleeping_state_changed, _on_endpoint_sleeping_changed)
		if end_plug is TetheredPlug:
			Utilities.safe_connect(
				(end_plug as TetheredPlug).power_state_changed, _on_power_changed
			)
	if is_instance_valid(start_anchor) and start_anchor is RigidBody3D:
		var start_rb: RigidBody3D = start_anchor as RigidBody3D
		Utilities.safe_connect(start_rb.sleeping_state_changed, _on_endpoint_sleeping_changed)
	for link: RigidBody3D in _links:
		if is_instance_valid(link):
			Utilities.safe_connect(link.sleeping_state_changed, _on_endpoint_sleeping_changed)
	if is_instance_valid(Events):
		Utilities.safe_connect(Events.item_picked_up, _on_endpoint_grab_state_changed)
		Utilities.safe_connect(Events.item_dropped, _on_endpoint_grab_state_changed)


## Wakes physics chain and tube mesh rebuilds after sleep or endpoint movement.
func wake() -> void:
	_settle_frames = 0
	for link: RigidBody3D in _links:
		if is_instance_valid(link):
			link.sleeping = false
	set_physics_process(true)


## Wakes cable when an attached endpoint is picked up or dropped directly.
func _on_endpoint_grab_state_changed(item: Node3D, _holder: Node3D) -> void:
	if item == end_plug or item == start_anchor:
		wake()


## Synchronizes tether parameters on compatible [TetheredPlug] endpoints.
func _configure_plug_tether() -> void:
	var s_node: Node3D = start_anchor if is_instance_valid(start_anchor) else self
	if is_instance_valid(end_plug):
		if "max_cable_length" in end_plug:
			end_plug.set("max_cable_length", cable_length_meters)
		if "anchor_point" in end_plug:
			end_plug.set("anchor_point", s_node)
		if "partner_plug" in end_plug and s_node is TetheredPlug:
			end_plug.set("partner_plug", s_node)

	if is_instance_valid(start_anchor):
		if "max_cable_length" in start_anchor:
			start_anchor.set("max_cable_length", cable_length_meters)
		if "anchor_point" in start_anchor and is_instance_valid(end_plug):
			start_anchor.set("anchor_point", end_plug)
		if "partner_plug" in start_anchor and end_plug is TetheredPlug:
			start_anchor.set("partner_plug", end_plug)


## Wakes cable mesh updates when either endpoint wakes from Jolt sleep.
func _on_endpoint_sleeping_changed() -> void:
	if not _are_endpoints_sleeping():
		wake()


## Updates tube emission glow when an attached [TetheredPlug] changes power state.
func _on_power_changed(is_energized: bool) -> void:
	_is_energized = is_energized
	_update_material_appearance()
	wake()


## Rebuilds the live editor hanging catenary curve between start and end positions.
func _rebuild_editor_preview() -> void:
	var s_pos: Vector3 = _get_start_pos()
	var e_pos: Vector3 = _get_end_pos()
	_last_editor_start = s_pos
	_last_editor_end = e_pos

	var steps: int = 16
	var chord: float = s_pos.distance_to(e_pos)
	var slack: float = maxf(0.0, cable_length_meters - chord)
	var sag: float = sqrt(slack * cable_length_meters) * 0.45 if slack > 0.01 else 0.0

	_spine_points.resize(steps + 1)
	for i: int in range(steps + 1):
		var t: float = float(i) / float(steps)
		var pt: Vector3 = s_pos.lerp(e_pos, t)
		pt.y -= 4.0 * sag * t * (1.0 - t)
		_spine_points[i] = pt

	_rebuild_tube_mesh(_spine_points)
	_update_debug_sphere()


## Reads runtime Jolt link positions, smooths via Catmull-Rom, and updates tube mesh in place.
func _rebuild_runtime_tube() -> float:
	var count: int = _links.size() + 2
	_spine_points.resize(count)
	_spine_points[0] = _get_start_pos()
	for i: int in range(_links.size()):
		var link: RigidBody3D = _links[i]
		_spine_points[i + 1] = link.global_position if is_instance_valid(link) else _spine_points[i]
	_spine_points[count - 1] = _get_end_pos()

	var max_move_sq: float = 0.0
	if _prev_spine_points.size() == count:
		for i: int in range(count):
			var cur_pt: Vector3 = _spine_points[i]
			max_move_sq = maxf(max_move_sq, cur_pt.distance_squared_to(_prev_spine_points[i]))
			_prev_spine_points[i] = cur_pt
	else:
		max_move_sq = 1.0
		_prev_spine_points.resize(count)
		for i: int in range(count):
			_prev_spine_points[i] = _spine_points[i]

	var has_surface: bool = is_instance_valid(_tube_mesh) and _tube_mesh.get_surface_count() > 0
	if has_surface and max_move_sq <= SETTLE_EPSILON_SQ and not _mesh_dirty:
		return max_move_sq

	if curve_subdivisions > 1 and count >= 3:
		_smooth_catmull_rom(_spine_points, curve_subdivisions, _smooth_points)
		_rebuild_tube_mesh(_smooth_points)
	else:
		_rebuild_tube_mesh(_spine_points)
	return max_move_sq


## Resizes persistent buffers and populates static ring trig and triangle indices for topology.
func _prepare_tube_topology(rings: int, sides: int) -> void:
	var ring_stride: int = sides + 1
	var total_verts: int = rings * ring_stride

	_verts.resize(total_verts)
	_norms.resize(total_verts)
	_uvs.resize(total_verts)
	_indices.resize((rings - 1) * sides * 6)

	_ring_cos.resize(ring_stride)
	_ring_sin.resize(ring_stride)
	_ring_u.resize(ring_stride)
	for s: int in range(ring_stride):
		var u: float = float(s) / float(sides)
		var theta: float = u * TAU
		_ring_u[s] = u
		_ring_cos[s] = cos(theta)
		_ring_sin[s] = sin(theta)

	var idx_write: int = 0
	for r: int in range(rings - 1):
		var row_a: int = r * ring_stride
		var row_b: int = (r + 1) * ring_stride
		for s: int in range(sides):
			var a0: int = row_a + s
			var a1: int = row_a + s + 1
			var b0: int = row_b + s
			var b1: int = row_b + s + 1
			_indices[idx_write] = a0
			_indices[idx_write + 1] = b0
			_indices[idx_write + 2] = a1
			_indices[idx_write + 3] = a1
			_indices[idx_write + 4] = b0
			_indices[idx_write + 5] = b1
			idx_write += 6

	if _mesh_arrays.size() != Mesh.ARRAY_MAX:
		_mesh_arrays.resize(Mesh.ARRAY_MAX)
	_cached_rings = rings
	_cached_sides = sides


## Queries backend vertex offsets and strides so dynamic vertex uploads match Godot's layout.
func _cache_tube_surface_layout() -> void:
	if not _tube_mesh_rid.is_valid():
		return
	var surface: Dictionary = RenderingServer.mesh_get_surface(_tube_mesh_rid, 0)
	var fmt: int = int(surface.get("format", 0))
	var vcount: int = int(surface.get("vertex_count", 0))
	var raw_data: Variant = surface.get("vertex_data", PackedByteArray())
	var all_bytes: PackedByteArray = (
		raw_data as PackedByteArray if raw_data is PackedByteArray else PackedByteArray()
	)
	_vertex_offset = RenderingServer.mesh_surface_get_format_offset(fmt, vcount, Mesh.ARRAY_VERTEX)
	_vertex_stride = RenderingServer.mesh_surface_get_format_vertex_stride(fmt, vcount)
	_normal_offset = RenderingServer.mesh_surface_get_format_offset(fmt, vcount, Mesh.ARRAY_NORMAL)
	_normal_stride = RenderingServer.mesh_surface_get_format_normal_tangent_stride(fmt, vcount)
	var n_end: int = _normal_offset + (vcount * _normal_stride)
	if n_end <= all_bytes.size():
		_normal_bytes = all_bytes.slice(_normal_offset, n_end)
	else:
		_normal_bytes.resize(vcount * _normal_stride)


## Generates or updates one contiguous watertight tube [ArrayMesh] using Parallel Transport frames.
func _rebuild_tube_mesh(points: PackedVector3Array) -> void:
	if not is_instance_valid(_tube_mesh) or points.size() < 2:
		return

	var rings: int = points.size()
	var sides: int = maxi(4, radial_segments)
	var ring_stride: int = sides + 1
	var needs_rebuild: bool = (
		_tube_mesh.get_surface_count() == 0
		or rings != _cached_rings
		or sides != _cached_sides
		or not _tube_mesh_rid.is_valid()
	)
	if needs_rebuild:
		_prepare_tube_topology(rings, sides)

	var prev_tangent: Vector3 = Vector3.UP
	var normal: Vector3 = Vector3.RIGHT
	var v_coord: float = 0.0
	var min_pt: Vector3 = points[0]
	var max_pt: Vector3 = points[0]

	var n_stride: int = _normal_stride
	var encode_oct_normal: bool = (not needs_rebuild) and (n_stride == 4 or n_stride == 8)
	var encode_float_normal: bool = (not needs_rebuild) and n_stride == 12
	var n_byte: int = 0

	for r: int in range(rings):
		var tangent: Vector3 = _compute_tangent(points, r)
		if r == 0:
			var up_hint: Vector3 = Vector3.UP if absf(tangent.y) < 0.9 else Vector3.RIGHT
			normal = up_hint.cross(tangent).normalized()
		else:
			if needs_rebuild:
				v_coord += points[r].distance_to(points[r - 1])
			var dot_t: float = clampf(prev_tangent.dot(tangent), -1.0, 1.0)
			if dot_t < 0.9999:
				var axis: Vector3 = prev_tangent.cross(tangent)
				if axis.length_squared() > 0.000001:
					var angle: float = acos(dot_t)
					normal = (Basis(axis.normalized(), angle) * normal).normalized()
			normal = (normal - tangent * normal.dot(tangent)).normalized()
		prev_tangent = tangent

		var binormal: Vector3 = tangent.cross(normal).normalized()
		var center: Vector3 = points[r]
		min_pt = min_pt.min(center)
		max_pt = max_pt.max(center)
		var base_v: int = r * ring_stride

		if needs_rebuild:
			for s: int in range(ring_stride):
				var radial: Vector3 = (normal * _ring_cos[s]) + (binormal * _ring_sin[s])
				_verts[base_v + s] = center + (radial * thickness)
				_norms[base_v + s] = radial
				_uvs[base_v + s] = Vector2(_ring_u[s], v_coord)
		else:
			for s: int in range(ring_stride):
				var radial: Vector3 = (normal * _ring_cos[s]) + (binormal * _ring_sin[s])
				_verts[base_v + s] = center + (radial * thickness)
				if encode_oct_normal:
					var oct: Vector2 = radial.octahedron_encode()
					(
						_normal_bytes
						. encode_u32(
							n_byte,
							(
								int(clampf(oct.x, 0.0, 1.0) * 65535.0)
								| (int(clampf(oct.y, 0.0, 1.0) * 65535.0) << 16)
							),
						)
					)
				elif encode_float_normal:
					_normal_bytes.encode_float(n_byte, radial.x)
					_normal_bytes.encode_float(n_byte + 4, radial.y)
					_normal_bytes.encode_float(n_byte + 8, radial.z)
				n_byte += n_stride

	if needs_rebuild:
		_mesh_arrays[Mesh.ARRAY_VERTEX] = _verts
		_mesh_arrays[Mesh.ARRAY_NORMAL] = _norms
		_mesh_arrays[Mesh.ARRAY_TEX_UV] = _uvs
		_mesh_arrays[Mesh.ARRAY_INDEX] = _indices
		# Omit Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES so positions stay uncompressed float3.
		var dynamic_flags: int = Mesh.ARRAY_FLAG_USE_DYNAMIC_UPDATE
		_tube_mesh.clear_surfaces()
		_tube_mesh.add_surface_from_arrays(
			Mesh.PRIMITIVE_TRIANGLES, _mesh_arrays, [], {}, dynamic_flags
		)
		_tube_mesh_rid = _tube_mesh.get_rid()
		_cache_tube_surface_layout()
		_surface_rebuild_count += 1
	else:
		RenderingServer.mesh_surface_update_vertex_region(
			_tube_mesh_rid, 0, _vertex_offset, _verts.to_byte_array()
		)
		if (encode_oct_normal or encode_float_normal) and _normal_bytes.size() > 0:
			RenderingServer.mesh_surface_update_vertex_region(
				_tube_mesh_rid, 0, _normal_offset, _normal_bytes
			)
		_mesh_upload_count += 1

	if is_instance_valid(_mesh_instance):
		var pad: Vector3 = Vector3(thickness, thickness, thickness)
		_mesh_instance.custom_aabb = AABB(min_pt - pad, (max_pt - min_pt) + (pad * 2.0))

	_mesh_dirty = false


## Computes smooth tangent vector along [param points] at index [param idx].
func _compute_tangent(points: PackedVector3Array, idx: int) -> Vector3:
	var last: int = points.size() - 1
	var dir: Vector3 = Vector3.ZERO
	if idx == 0:
		dir = points[1] - points[0]
	elif idx == last:
		dir = points[last] - points[last - 1]
	else:
		dir = points[idx + 1] - points[idx - 1]
	return dir.normalized() if dir.length_squared() > 0.000001 else Vector3.DOWN


## Evaluates Catmull-Rom interpolation across [param src] into [param dst].
func _smooth_catmull_rom(
	src: PackedVector3Array,
	subdivs: int,
	dst: PackedVector3Array,
) -> void:
	var n: int = src.size()
	var out_count: int = ((n - 1) * subdivs) + 1
	dst.resize(out_count)
	var w: int = 0
	for i: int in range(n - 1):
		var p0: Vector3 = src[maxi(0, i - 1)]
		var p1: Vector3 = src[i]
		var p2: Vector3 = src[i + 1]
		var p3: Vector3 = src[mini(n - 1, i + 2)]
		for s: int in range(subdivs):
			var t: float = float(s) / float(subdivs)
			var t2: float = t * t
			var t3: float = t2 * t
			dst[w] = (
				0.5
				* (
					(2.0 * p1)
					+ (-p0 + p2) * t
					+ (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2
					+ (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3
				)
			)
			w += 1
	dst[out_count - 1] = src[n - 1]


## Returns world start position (prefers cable_attach_marker when available).
func _get_start_pos() -> Vector3:
	if is_instance_valid(start_anchor):
		var raw_marker: Variant = start_anchor.get("cable_attach_marker")
		if raw_marker is Marker3D and is_instance_valid(raw_marker):
			return (raw_marker as Marker3D).global_position
		return start_anchor.global_position
	return global_position


## Returns world end position (prefers cable_attach_marker when available).
func _get_end_pos() -> Vector3:
	if is_instance_valid(end_plug):
		var raw_marker: Variant = end_plug.get("cable_attach_marker")
		if raw_marker is Marker3D and is_instance_valid(raw_marker):
			return (raw_marker as Marker3D).global_position
		return end_plug.global_position
	return _get_start_pos() + Vector3(0.0, -cable_length_meters, 0.0)


## Returns true if all attached [RigidBody3D] endpoints and links are sleeping.
func _are_endpoints_sleeping() -> bool:
	if is_instance_valid(end_plug) and end_plug.get("is_held") == true:
		return false
	if is_instance_valid(start_anchor) and start_anchor.get("is_held") == true:
		return false
	for link: RigidBody3D in _links:
		if is_instance_valid(link) and not link.sleeping:
			return false
	var end_sleep: bool = not is_instance_valid(end_plug) or end_plug.sleeping
	var start_sleep: bool = true
	if is_instance_valid(start_anchor) and start_anchor is RigidBody3D:
		start_sleep = (start_anchor as RigidBody3D).sleeping
	return end_sleep and start_sleep


## Returns a basis whose +Y axis aligns with [param y_dir].
func _basis_y_aligned(y_dir: Vector3) -> Basis:
	var up_hint: Vector3 = Vector3.UP if absf(y_dir.y) < 0.9 else Vector3.RIGHT
	var x_axis: Vector3 = up_hint.cross(y_dir).normalized()
	var z_axis: Vector3 = x_axis.cross(y_dir).normalized()
	return Basis(x_axis, y_dir, z_axis)


## Returns active override material or default procedural material.
func _resolve_active_material() -> Material:
	if is_instance_valid(cable_material):
		return cable_material
	return _default_material


## Updates default cable albedo and energized emission properties.
func _update_material_appearance() -> void:
	if not is_instance_valid(_default_material):
		return
	if _has_pbr_albedo and cable_color.is_equal_approx(Color(0.1, 0.1, 0.1)):
		_default_material.albedo_color = Color.WHITE
	else:
		_default_material.albedo_color = cable_color
	_default_material.emission_enabled = _is_energized
	if _is_energized:
		_default_material.emission = energized_color
		_default_material.emission_energy_multiplier = 1.6
