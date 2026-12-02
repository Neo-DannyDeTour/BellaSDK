## Handles 3D portal perspective projection and seamless body teleportation.
class_name Portal
extends Area3D

## Shader uniform [StringName] for linked portal viewport texture.
const PARAM_VIEWPORT_TEXTURE: StringName = &"viewport_texture"

@export_group("Portal Settings")
## The destination portal this [Portal] connects to.
@export var linked_portal: Portal

## Maximum distance from player camera to update portal viewport.
@export var max_render_distance: float = 30.0

## Maximum resolution clamp for the portal viewport buffer.
@export var max_viewport_size: Vector2i = Vector2i(512, 512)

## Far-plane culling distance in meters for the portal proxy camera.
@export var cull_far: float = 35.0

## The active player [Camera3D] tracked for calculating perspective offsets.
var player_camera: Camera3D

## The [SubViewport] rendering scene from portal perspective.
@onready var sub_viewport: SubViewport = $PortalSubViewport

## The [Camera3D] capturing view for portal.
@onready var portal_camera: Camera3D = $PortalSubViewport/PortalCamera

## The [MeshInstance3D] displaying portal shader.
@onready var portal_mesh: MeshInstance3D = $PortalMesh

## Dictionary storing tracked bodies and their last known side.
var _tracked_bodies: Dictionary[Node3D, float] = {}

## On-screen visibility notifier used to cull off-screen portal render passes.
var _screen_notifier: VisibleOnScreenNotifier3D = null

## Tracks if portal mesh is currently inside player camera frustum.
var _is_on_screen: bool = false

## Cached empty [Compositor] applied to isolate from compute effects.
var _empty_compositor: Compositor = null

## Cached original environment applied to portal camera prior to overrides.
var _original_camera_environment: Environment = null

## Cached squared maximum render distance avoiding runtime sqrt calls.
var _max_render_distance_sq: float = 900.0

## Cached camera transform detecting static frames.
var _last_cam_transform: Transform3D = Transform3D()

## Frame-skipping flag to throttle update frequency to 30 FPS.
var _skip_frame: bool = false

## Pre-allocated scratch array for pruning tracked bodies without per-tick heap allocs.
var _erase_scratch: Array[Node3D] = []


## Restores original camera environment and disconnects global signals on exit tree.
func _exit_tree() -> void:
	print("Portal: Restoring camera environment on exit: ", name)
	if (
		is_instance_valid(Events)
		and Events.player_camera_registered.is_connected(_on_player_camera_registered)
	):
		Events.player_camera_registered.disconnect(_on_player_camera_registered)
	var vp: Viewport = get_viewport()
	if is_instance_valid(vp) and vp.size_changed.is_connected(_on_viewport_size_changed):
		vp.size_changed.disconnect(_on_viewport_size_changed)
	if is_instance_valid(portal_camera) and is_instance_valid(_original_camera_environment):
		portal_camera.environment = _original_camera_environment


## Initializes portal listeners, caches materials, and sets up culling.
func _ready() -> void:
	print("Portal: Initializing: ", name)
	_max_render_distance_sq = max_render_distance * max_render_distance

	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)

	portal_camera.add_to_group(&"ignore_global_video_settings")
	portal_camera.current = true
	_configure_sub_viewport()
	_isolate_portal_camera_compositor()
	_configure_portal_environment()
	_configure_portal_camera_cull_mask()

	Events.player_camera_registered.connect(_on_player_camera_registered)
	_setup_screen_notifier()

	var mat: Material = portal_mesh.get_active_material(0)
	if mat is ShaderMaterial:
		var variant_key: String = "portal_%d" % get_instance_id()
		var cached_mat: Material = MaterialCache.get_variant(mat, variant_key)
		portal_mesh.set_surface_override_material(0, cached_mat)
		_update_mesh_texture.call_deferred()

	_on_viewport_size_changed()
	get_viewport().size_changed.connect(_on_viewport_size_changed)
	sub_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	set_process(false)
	set_physics_process(false)

	if not is_instance_valid(player_camera):
		_find_and_assign_player_camera()


## Strips shadow passes, AA, and LOD overhead from [member sub_viewport].
func _configure_sub_viewport() -> void:
	print("Portal: Configuring SubViewport graphics limits for: ", name)
	if not is_instance_valid(sub_viewport):
		return
	sub_viewport.add_to_group(&"ignore_global_video_settings")
	sub_viewport.positional_shadow_atlas_size = 0
	sub_viewport.msaa_3d = Viewport.MSAA_DISABLED
	sub_viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	sub_viewport.use_taa = false
	sub_viewport.use_debanding = false
	sub_viewport.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	sub_viewport.mesh_lod_threshold = 2.0


## Overrides [member portal_camera] compositor to disable compute shaders.
func _isolate_portal_camera_compositor() -> void:
	print("Portal: Isolating compositor for: ", portal_camera.name)
	_empty_compositor = Compositor.new()
	_empty_compositor.compositor_effects = []
	portal_camera.compositor = _empty_compositor


## Configures isolated environment disabling heavy fog and GI passes.
func _configure_portal_environment() -> void:
	print("Portal: Configuring isolated environment for: ", portal_camera.name)
	if is_instance_valid(portal_camera) and _original_camera_environment == null:
		_original_camera_environment = portal_camera.environment

	var env: Environment = Environment.new()
	env.sdfgi_enabled = false
	env.ssao_enabled = false
	env.ssil_enabled = false
	env.ssr_enabled = false
	env.glow_enabled = false
	env.volumetric_fog_enabled = false
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.2, 0.22, 0.28, 1.0)
	env.ambient_light_energy = 1.0
	portal_camera.environment = env


## Culls portal, volumetric, and diorama preview layers from [member portal_camera] mask.
func _configure_portal_camera_cull_mask() -> void:
	print("Portal: Configuring camera cull mask for: ", portal_camera.name)
	if not is_instance_valid(portal_camera):
		return
	# Layer 4 (Portals = 8), Layer 10 (Volumetrics = 512), Layer 11 (Diorama = 1024): ~1544
	portal_camera.cull_mask = portal_camera.cull_mask & ~1544


## Sets up a [VisibleOnScreenNotifier3D] to cull updates when out of view.
func _setup_screen_notifier() -> void:
	print("Portal: Setting up screen visibility notifier for: ", name)
	_screen_notifier = VisibleOnScreenNotifier3D.new()
	_screen_notifier.name = "PortalVisibilityNotifier"
	add_child(_screen_notifier)

	if portal_mesh and portal_mesh.mesh:
		var base_aabb: AABB = portal_mesh.mesh.get_aabb()
		_screen_notifier.aabb = (
			AABB(
				Vector3(base_aabb.position.x, base_aabb.position.y, -0.25),
				Vector3(base_aabb.size.x, base_aabb.size.y, 0.5)
			)
			. grow(0.2)
		)
	else:
		_screen_notifier.aabb = AABB(Vector3(-1.0, -1.5, -0.25), Vector3(2.0, 3.0, 0.5)).grow(0.2)

	_screen_notifier.screen_entered.connect(_on_screen_entered)
	_screen_notifier.screen_exited.connect(_on_screen_exited)


## Assigns linked portal's viewport texture to mesh shader.
func _update_mesh_texture() -> void:
	if not is_instance_valid(linked_portal) or not is_instance_valid(portal_mesh):
		return

	var target_vp: SubViewport = linked_portal.sub_viewport
	if not is_instance_valid(target_vp):
		return

	var mat: Material = portal_mesh.get_surface_override_material(0)
	if mat is ShaderMaterial:
		var shader_mat: ShaderMaterial = mat as ShaderMaterial
		if shader_mat.get_shader_parameter(PARAM_VIEWPORT_TEXTURE) == null:
			print("Portal: Updating mesh texture binding for: ", name)
			var target_texture: ViewportTexture = target_vp.get_texture()
			shader_mat.set_shader_parameter(PARAM_VIEWPORT_TEXTURE, target_texture)


## Automatically connects to primary player camera if unassigned.
func _find_and_assign_player_camera() -> void:
	print("Portal: Searching for active player camera.")
	var viewport_cam: Camera3D = get_viewport().get_camera_3d()
	if is_instance_valid(viewport_cam) and viewport_cam != portal_camera:
		player_camera = viewport_cam
		return

	var player_node: Node = NodeQuery.get_single_node_in_group(get_tree(), &"player")
	if is_instance_valid(player_node):
		var found_cam: Camera3D = (
			NodeQuery.find_first_child_of_type(player_node, Camera3D) as Camera3D
		)
		if is_instance_valid(found_cam):
			player_camera = found_cam


## Callback receiving registered player camera from global event bus.
func _on_player_camera_registered(cam: Camera3D) -> void:
	print("Portal: Received player camera registration: ", cam.name)
	player_camera = cam


## Resizes [SubViewport] texture when window resolution changes, clamped to limits.
func _on_viewport_size_changed() -> void:
	print("Portal: Scaling SubViewport size.")
	var vp_size: Vector2 = get_viewport().get_visible_rect().size
	var half_size: Vector2i = Vector2i(vp_size * 0.5)
	var clamped_size: Vector2i = half_size.clamp(Vector2i(128, 128), max_viewport_size)
	sub_viewport.size = clamped_size


## Synchronizes linked portal camera with player perspective using throttled updates.
func _process(_delta: float) -> void:
	if not is_instance_valid(player_camera):
		var active_cam: Camera3D = get_viewport().get_camera_3d()
		if is_instance_valid(active_cam) and active_cam != portal_camera:
			player_camera = active_cam
		else:
			return

	if not _is_on_screen or not is_instance_valid(linked_portal):
		if is_instance_valid(linked_portal):
			linked_portal._set_viewport_mode(SubViewport.UPDATE_DISABLED)
		return

	var to_player: Vector3 = player_camera.global_position - global_position
	var is_in_front: bool = global_transform.basis.z.dot(to_player) > 0.0
	var dist_sq: float = global_position.distance_squared_to(player_camera.global_position)
	var in_range: bool = dist_sq <= _max_render_distance_sq

	if not is_in_front or not in_range:
		linked_portal._set_viewport_mode(SubViewport.UPDATE_DISABLED)
		return

	var rel_trans: Transform3D = global_transform.affine_inverse() * player_camera.global_transform
	var half_turn: Transform3D = Transform3D(Basis.from_euler(Vector3(0.0, PI, 0.0)), Vector3.ZERO)
	var target_trans: Transform3D = linked_portal.global_transform * half_turn * rel_trans

	if _last_cam_transform.is_equal_approx(target_trans):
		linked_portal._set_viewport_mode(SubViewport.UPDATE_DISABLED)
		return

	_skip_frame = not _skip_frame
	if _skip_frame:
		linked_portal._set_viewport_mode(SubViewport.UPDATE_ONCE)
		_last_cam_transform = target_trans

		var target_cam: Camera3D = linked_portal.portal_camera
		target_cam.global_transform = target_trans
		target_cam.fov = player_camera.fov
		target_cam.near = player_camera.near
		target_cam.far = cull_far
		target_cam.keep_aspect = player_camera.keep_aspect
		target_cam.projection = player_camera.projection
		target_cam.h_offset = 0.0005
	else:
		linked_portal._set_viewport_mode(SubViewport.UPDATE_DISABLED)


## Checks crossed bodies and performs portal teleportation.
func _physics_process(_delta: float) -> void:
	if _tracked_bodies.is_empty():
		set_physics_process(false)
		return

	_erase_scratch.clear()
	for tracked_body: Node3D in _tracked_bodies:
		if not is_instance_valid(tracked_body):
			_erase_scratch.append(tracked_body)
			continue

		var current_side: float = _get_side(tracked_body.global_position)
		var previous_side: float = _tracked_bodies[tracked_body]

		if signf(current_side) != signf(previous_side):
			_teleport_body(tracked_body)
			_erase_scratch.append(tracked_body)
		else:
			_tracked_bodies[tracked_body] = current_side

	for dead_body: Node3D in _erase_scratch:
		_tracked_bodies.erase(dead_body)

	if _tracked_bodies.is_empty():
		set_physics_process(false)


## Calculates which side of portal plane a position resides on.
func _get_side(pos: Vector3) -> float:
	var dir_to_body: Vector3 = pos - global_position
	return global_transform.basis.z.dot(dir_to_body)


## Schedules deferred teleportation of [param body] to [member linked_portal].
func _teleport_body(body: Node3D) -> void:
	print("Teleporting body through linked portal: ", body.name)
	if not is_instance_valid(linked_portal):
		return

	var relative_trans: Transform3D = global_transform.affine_inverse() * body.global_transform
	var half_turn: Transform3D = Transform3D(Basis.from_euler(Vector3(0.0, PI, 0.0)), Vector3.ZERO)
	var target_trans: Transform3D = linked_portal.global_transform * half_turn * relative_trans
	var rot_basis: Basis = (
		linked_portal.global_transform.basis * half_turn.basis * global_transform.basis.inverse()
	)
	_apply_portal_teleport.call_deferred(body, target_trans, rot_basis)


## Applies teleported transform and rotated velocities safely outside the physics step.
func _apply_portal_teleport(body: Node3D, target_trans: Transform3D, rot_basis: Basis) -> void:
	if not is_instance_valid(body) or not body.is_inside_tree():
		return

	body.global_transform = target_trans
	body.reset_physics_interpolation()

	if body is CharacterBody3D:
		var cb: CharacterBody3D = body as CharacterBody3D
		cb.velocity = rot_basis * cb.velocity
	elif body is RigidBody3D:
		var rb: RigidBody3D = body as RigidBody3D
		rb.linear_velocity = rot_basis * rb.linear_velocity
		rb.angular_velocity = rot_basis * rb.angular_velocity

	if is_instance_valid(linked_portal) and linked_portal._tracked_bodies.has(body):
		linked_portal._tracked_bodies[body] = linked_portal._get_side(target_trans.origin)


## Registers entering physics bodies for plane crossing detection.
func _on_body_entered(body: Node3D) -> void:
	if body is CharacterBody3D or body is RigidBody3D:
		print("Portal: Tracking body entered zone: ", body.name)
		_tracked_bodies[body] = _get_side(body.global_position)
		set_physics_process(true)


## Deregisters exiting physics bodies from tracking.
func _on_body_exited(body: Node3D) -> void:
	if _tracked_bodies.has(body):
		print("Portal: Body exited zone: ", body.name)
		_tracked_bodies.erase(body)
		if _tracked_bodies.is_empty():
			set_physics_process(false)


## Enables processing when portal bounds enter camera frustum.
func _on_screen_entered() -> void:
	print("Portal: Entered camera frustum: ", name)
	_is_on_screen = true
	_update_mesh_texture()
	set_process(true)


## Disables viewport updates when portal bounds leave camera frustum.
func _on_screen_exited() -> void:
	print("Portal: Exited camera frustum: ", name)
	_is_on_screen = false
	if is_instance_valid(linked_portal):
		linked_portal._set_viewport_mode(SubViewport.UPDATE_DISABLED)
	set_process(false)


## Helper method to safely toggle [member SubViewport.render_target_update_mode].
func _set_viewport_mode(mode: SubViewport.UpdateMode) -> void:
	if sub_viewport.render_target_update_mode != mode or mode == SubViewport.UPDATE_ONCE:
		print("Portal: Setting update mode: ", mode)
		sub_viewport.render_target_update_mode = mode
