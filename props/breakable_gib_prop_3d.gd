## Shared base class for breakable [RigidBody3D] props with pre-allocated gib debris.
##
## Operates as an intact [RigidBody3D] until broken by [method take_damage] or
## high-velocity impact, then disables intact collision/visuals, reparents and wakes
## pre-allocated child [RigidBody3D] gibs on the Debris layer, fades them out via
## per-instance shader alpha, and frees the gibs and root node.
class_name BreakableGibProp3D
extends RigidBody3D

## Emitted when the prop breaks into debris gibs. [param origin] is the world position.
signal broken(origin: Vector3)

## Per-instance shader uniform driving debris fade-out.
const SHADER_ALPHA_PARAM: StringName = &"albedo_alpha"
## Collision layer used by active debris gibs.
const LAYER_DEBRIS: int = CollisionLayers.MASK_DEBRIS
## Mask for debris gibs: environment and other debris.
const MASK_DEBRIS: int = CollisionLayers.MASK_ENVIRONMENT | CollisionLayers.MASK_DEBRIS

## Damage the intact prop absorbs before breaking.
@export var max_health: float = 20.0
## Squared linear speed (m/s) on contact that triggers impact fracture.
@export var impact_velocity_sq_threshold: float = 16.0
## Outward impulse strength applied to gibs on break.
@export var burst_impulse: float = 2.2

## Remaining health of the intact prop.
var _health: float = 20.0
## True once the prop has begun breaking.
var _is_broken: bool = false
## Active fade tween for debris gibs.
var _fade_tween: Tween = null
## Cached debris gib bodies.
var _gib_bodies: Array[RigidBody3D] = []
## Cached debris gib meshes.
var _gib_meshes: Array[MeshInstance3D] = []
## Cached debris gib collision shapes.
var _gib_shapes: Array[CollisionShape3D] = []

## Container for the intact prop visuals.
@onready var _intact_visuals: Node3D = $IntactVisuals
## Container for the pre-allocated debris gibs.
@onready var _gibs_root: Node3D = $Gibs


## Validates node structure, caches gib references, and configures physics state.
func _ready() -> void:
	set_process(false)
	set_physics_process(false)
	var log_prefix: String = _get_log_prefix()
	assert(_intact_visuals != null, "%s: Missing IntactVisuals node." % log_prefix)
	assert(_gibs_root != null, "%s: Missing Gibs root node." % log_prefix)
	_health = max_health
	var fade_material: Material = _get_gib_fade_material()
	for child: Node in _gibs_root.get_children():
		var gib: RigidBody3D = child as RigidBody3D
		if gib != null:
			_gib_bodies.append(gib)
			var mesh: MeshInstance3D = _find_gib_mesh(gib)
			var shape: CollisionShape3D = gib.get_node_or_null("Shape") as CollisionShape3D
			assert(mesh != null and shape != null, "%s: Malformed gib child." % log_prefix)
			_gib_meshes.append(mesh)
			_gib_shapes.append(shape)
			if fade_material != null:
				mesh.material_override = fade_material
	var expected_count: int = _get_expected_gib_count()
	if expected_count >= 0:
		assert(
			_gib_bodies.size() == expected_count,
			"%s: Expected %d plank gibs." % [log_prefix, expected_count],
		)
	body_entered.connect(_on_body_entered)


## Cleans up active tweens on tree exit.
func _exit_tree() -> void:
	if _fade_tween != null and _fade_tween.is_valid():
		_fade_tween.kill()


## Applies damage and breaks the prop when health reaches zero.
func take_damage(amount: float, hit_pos: Vector3, impulse: Vector3 = Vector3.ZERO) -> void:
	if _is_broken or amount <= 0.0:
		return
	_health -= amount
	print("%s: damaged, remaining=" % _get_log_prefix(), _health)
	if _health <= 0.0:
		_trigger_break(hit_pos, impulse)
	elif impulse != Vector3.ZERO:
		apply_impulse(impulse, hit_pos - global_position)


## Evaluates physics collision velocity to trigger impact fracture.
func _on_body_entered(_body: Node) -> void:
	if _is_broken:
		return
	if linear_velocity.length_squared() >= impact_velocity_sq_threshold:
		_trigger_break(global_position, linear_velocity * 0.35)


## Schedules deferred transition from intact body to debris gibs.
func _trigger_break(hit_pos: Vector3, impulse: Vector3) -> void:
	if _is_broken:
		return
	_is_broken = true
	print("%s: broken at " % _get_log_prefix(), global_position)
	_execute_break_deferred.call_deferred(hit_pos, impulse)


## Swaps intact collision/visuals for independent debris gibs and starts fade timer.
func _execute_break_deferred(hit_pos: Vector3, impulse: Vector3) -> void:
	if not is_inside_tree():
		return
	broken.emit(global_position)
	freeze = true
	collision_layer = CollisionLayers.MASK_NONE
	collision_mask = CollisionLayers.MASK_NONE
	_intact_visuals.visible = false
	for child: Node in get_children():
		var col: CollisionShape3D = child as CollisionShape3D
		if col != null:
			col.disabled = true
	_gibs_root.visible = true
	var parent_node: Node = get_parent()
	for i: int in range(_gib_bodies.size()):
		var gib: RigidBody3D = _gib_bodies[i]
		var shape: CollisionShape3D = _gib_shapes[i]
		if not is_instance_valid(gib) or not is_instance_valid(shape):
			continue
		var g_xform: Transform3D = gib.global_transform
		if parent_node != null:
			gib.reparent(parent_node, true)
		gib.global_transform = g_xform
		shape.disabled = false
		gib.collision_layer = LAYER_DEBRIS
		gib.collision_mask = MASK_DEBRIS
		gib.freeze = false
		_apply_gib_break_physics(gib, hit_pos, impulse)
	_fade_tween = Utilities.reset_tween(self, _fade_tween)
	if _fade_tween != null:
		_fade_tween.tween_interval(_get_fade_delay_sec())
		_fade_tween.tween_method(_set_gibs_alpha, 1.0, 0.0, _get_fade_duration_sec())
		_fade_tween.tween_callback(_cleanup_gibs)


## Updates per-instance shader alpha on all still-valid debris meshes.
func _set_gibs_alpha(alpha: float) -> void:
	for mesh: MeshInstance3D in _gib_meshes:
		if is_instance_valid(mesh):
			mesh.set_instance_shader_parameter(SHADER_ALPHA_PARAM, alpha)


## Frees all spawned debris gibs and the root prop node.
func _cleanup_gibs() -> void:
	for gib: RigidBody3D in _gib_bodies:
		if is_instance_valid(gib):
			gib.queue_free()
	if is_instance_valid(self):
		queue_free()


## Locates the [MeshInstance3D] for a pre-allocated [param gib]; subclasses may override.
func _find_gib_mesh(gib: RigidBody3D) -> MeshInstance3D:
	return gib.get_node_or_null("Mesh") as MeshInstance3D


## Returns an optional [Material] override for debris gib meshes; subclasses may override.
func _get_gib_fade_material() -> Material:
	return null


## Returns the expected gib count to assert in [method _ready], or -1 to skip count validation.
func _get_expected_gib_count() -> int:
	return -1


## Returns seconds debris stays opaque before fading; subclasses may override.
func _get_fade_delay_sec() -> float:
	return 4.0


## Returns seconds the debris fade-out lasts; subclasses may override.
func _get_fade_duration_sec() -> float:
	return 1.0


## Applies per-gib velocity and impulse on fracture; subclasses may override.
func _apply_gib_break_physics(gib: RigidBody3D, hit_pos: Vector3, impulse: Vector3) -> void:
	gib.linear_velocity = linear_velocity
	gib.angular_velocity = angular_velocity
	var offset: Vector3 = gib.global_position - hit_pos
	var dist_sq: float = maxf(offset.length_squared(), 0.04)
	var dir: Vector3 = offset.normalized() if dist_sq > 0.0001 else Vector3.UP
	gib.apply_central_impulse(dir * (burst_impulse / dist_sq) + impulse * 0.25)


## Returns the log prefix used in diagnostic messages; subclasses may override.
func _get_log_prefix() -> String:
	return "BreakableGibProp3D"
