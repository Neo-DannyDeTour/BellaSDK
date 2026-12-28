@tool
## Destructible obstacle destroyed by torch fire, animating radial burn shader.
class_name BurnableObstacle
extends StaticBody3D

## Shader uniform [StringName] for burn expansion radius.
const PARAM_RADIUS: StringName = &"radius"
## Shader uniform [StringName] for UV hit origin.
const PARAM_HIT_UV: StringName = &"hit_uv"

## Total duration in seconds for the obstacle to completely burn away.
@export var burn_duration: float = 2.0

## Physical dimensions of the obstacle mesh and collision bounds.
@export var mesh_size: Vector2 = Vector2(2.0, 2.0):
	set = set_mesh_size

## Injected or resolved [MeshInstance3D] rendering the burnable surface.
@export var mesh_instance: MeshInstance3D

## Injected or resolved [CollisionShape3D] blocking movement.
@export var collision_shape: CollisionShape3D

## Injected or resolved [Area3D] detecting intersecting torch flames.
@export var trigger_area: Area3D

## Prevents multiple burn events once the obstacle catches fire.
var _is_burning: bool = false
## Active tween animating the radial burn shader.
var _burn_tween: Tween = null
## One-shot timer disabling solid collision halfway through the burn sequence.
var _half_timer: Timer = null
## One-shot timer queueing deferred destruction of the igniting torch.
var _destroy_timer: Timer = null
## Igniting torch reference scheduled for deferred destruction.
var _pending_torch: Node3D = null


## Initializes collision areas, material states, and dimensions.
func _ready() -> void:
	set_process(false)
	set_physics_process(false)
	print("BurnableObstacle: Initializing burnable obstacle.")
	_resolve_node_references()
	_update_obstacle_size()

	if not Engine.is_editor_hint():
		if is_instance_valid(trigger_area):
			trigger_area.area_entered.connect(_on_trigger_area_entered)
			print("BurnableObstacle: Connected trigger area signals.")
		_initialize_material_state()


## Stops active burn timers and tweens when leaving the scene tree.
func _exit_tree() -> void:
	if is_instance_valid(_half_timer):
		_half_timer.stop()
	if is_instance_valid(_destroy_timer):
		_destroy_timer.stop()
	_pending_torch = null
	Utilities.safe_kill_tween(_burn_tween)
	_burn_tween = null


## Resolves child node references if unassigned in the inspector.
func _resolve_node_references() -> void:
	print("BurnableObstacle: Resolving node references.")
	if mesh_instance == null:
		var found_mesh: Node = NodeQuery.find_first_child_of_type(self, MeshInstance3D)
		if found_mesh is MeshInstance3D:
			mesh_instance = found_mesh as MeshInstance3D

	if collision_shape == null:
		var found_coll: Node = NodeQuery.find_first_child_of_type(self, CollisionShape3D)
		if found_coll is CollisionShape3D:
			collision_shape = found_coll as CollisionShape3D

	if trigger_area == null:
		var found_area: Node = NodeQuery.find_first_child_of_type(self, Area3D)
		if found_area is Area3D:
			trigger_area = found_area as Area3D


## Duplicates a clean per-instance [ShaderMaterial] so burn progress stays isolated.
func _initialize_material_state() -> void:
	if not is_instance_valid(mesh_instance):
		return

	var mat: Material = mesh_instance.get_active_material(0)
	if mat is ShaderMaterial:
		var unique_mat: ShaderMaterial = mat.duplicate() as ShaderMaterial
		if is_instance_valid(unique_mat):
			unique_mat.set_shader_parameter(PARAM_RADIUS, 0.0)
			mesh_instance.set_surface_override_material(0, unique_mat)


## Sets physical dimensions of obstacle and updates collision shapes.
func set_mesh_size(value: Vector2) -> void:
	# print("BurnableObstacle: Setting mesh size to: ", value)
	mesh_size = value
	if is_inside_tree():
		_resolve_node_references()
		_update_obstacle_size()


## Synchronizes mesh and collision box sizes with [member mesh_size].
func _update_obstacle_size() -> void:
	# print("BurnableObstacle: Updating obstacle bounds to: ", mesh_size)
	if is_instance_valid(mesh_instance) and mesh_instance.mesh is QuadMesh:
		var quad: QuadMesh = mesh_instance.mesh if mesh_instance.mesh is QuadMesh else null
		quad.size = mesh_size

	if is_instance_valid(collision_shape) and collision_shape.shape is BoxShape3D:
		var box: BoxShape3D = collision_shape.shape if collision_shape.shape is BoxShape3D else null
		box.size = Vector3(mesh_size.x, mesh_size.y, box.size.z)

	if is_instance_valid(trigger_area):
		var trig_coll: CollisionShape3D = (
			NodeQuery.find_first_child_of_type(trigger_area, CollisionShape3D) as CollisionShape3D
		)
		if is_instance_valid(trig_coll) and trig_coll.shape is BoxShape3D:
			var t_box: BoxShape3D = trig_coll.shape if trig_coll.shape is BoxShape3D else null
			t_box.size = Vector3(mesh_size.x, mesh_size.y, t_box.size.z + 0.1)


## Detects incoming torch flames and triggers ignition sequence.
func _on_trigger_area_entered(area: Area3D) -> void:
	print("BurnableObstacle: Area entered -> ", area.name)
	if _is_burning:
		return

	if area.is_in_group(&"torch_flame"):
		print("BurnableObstacle: Valid torch detected entering trigger area.")
		var torch_node: Node3D = area.get_parent() if area.get_parent() is Node3D else null
		if is_instance_valid(torch_node):
			_start_burn(torch_node, area.global_position)


## Initiates radial burn sequence and schedules collision removal.
func _start_burn(torch: Node3D, hit_global_pos: Vector3) -> void:
	print("BurnableObstacle: _start_burn() called. Igniting at ", hit_global_pos)
	_is_burning = true

	if is_inside_tree() and not is_queued_for_deletion():
		var half_timer: Timer = _ensure_half_timer()
		half_timer.start(maxf(burn_duration * 0.5, 0.001))

		if is_instance_valid(torch):
			_pending_torch = torch
			var destroy_timer: Timer = _ensure_destroy_timer()
			destroy_timer.start(1.0)

	if not is_instance_valid(mesh_instance):
		return

	var local_pos: Vector3 = mesh_instance.to_local(hit_global_pos)
	var hit_uv: Vector2 = Vector2(
		(local_pos.x / mesh_size.x) + 0.5, (-local_pos.y / mesh_size.y) + 0.5
	)
	print("BurnableObstacle: Calculated Hit UV: ", hit_uv)

	var mat: Material = mesh_instance.get_surface_override_material(0)
	if mat is ShaderMaterial:
		var shader_mat: ShaderMaterial = mat if mat is ShaderMaterial else null
		shader_mat.set_shader_parameter(PARAM_HIT_UV, hit_uv)

		_burn_tween = Utilities.reset_tween(self, _burn_tween)
		_burn_tween.tween_method(_update_radius.bind(shader_mat), 0.0, 2.5, burn_duration)
		_burn_tween.finished.connect(_on_burn_finished)


## Tween callback continuously updating shader burn expansion radius.
func _update_radius(value: float, mat: ShaderMaterial) -> void:
	mat.set_shader_parameter(PARAM_RADIUS, value)


## Lazily creates and attaches the pausable one-shot [Timer] for midpoint collision disable.
func _ensure_half_timer() -> Timer:
	if not is_instance_valid(_half_timer):
		_half_timer = Timer.new()
		_half_timer.name = "HalfBurnTimer"
		_half_timer.one_shot = true
		_half_timer.process_mode = Node.PROCESS_MODE_PAUSABLE
		add_child(_half_timer)
		Utilities.safe_connect(_half_timer.timeout, _disable_solid_collision)
	return _half_timer


## Lazily creates and attaches the pausable one-shot [Timer] for deferred torch destruction.
func _ensure_destroy_timer() -> Timer:
	if not is_instance_valid(_destroy_timer):
		_destroy_timer = Timer.new()
		_destroy_timer.name = "DestroyTorchTimer"
		_destroy_timer.one_shot = true
		_destroy_timer.process_mode = Node.PROCESS_MODE_PAUSABLE
		add_child(_destroy_timer)
		Utilities.safe_connect(_destroy_timer.timeout, _on_destroy_torch_timeout)
	return _destroy_timer


## Destroys the igniting torch source if the obstacle and torch remain valid in the tree.
func _on_destroy_torch_timeout() -> void:
	var torch: Node3D = _pending_torch
	_pending_torch = null
	if not is_inside_tree() or is_queued_for_deletion():
		return
	if is_instance_valid(torch):
		print("BurnableObstacle: Destroying torch source.")
		torch.queue_free.call_deferred()


## Disables solid collision midway through the burn sequence.
func _disable_solid_collision() -> void:
	if not is_inside_tree() or is_queued_for_deletion():
		return
	print("BurnableObstacle: _disable_solid_collision() called.")
	if is_instance_valid(collision_shape):
		collision_shape.set_deferred(&"disabled", true)
	collision_layer = CollisionLayers.MASK_NONE
	collision_mask = CollisionLayers.MASK_NONE


## Removes the burned obstacle from the scene tree upon completion.
func _on_burn_finished() -> void:
	print("BurnableObstacle: _on_burn_finished() called. Freeing obstacle.")
	queue_free()
