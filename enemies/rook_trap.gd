@tool
## Dynamic trap entity rushing along floor tracks toward destination markers.
class_name RookTrap
extends Node3D

## Defines sequential operational phases of moving trap body.
enum State { IDLE, ATTACKING, RETURNING }

## Shared archetype material used to request track variants from [MaterialCache].
static var _track_archetype_material: StandardMaterial3D = null

## Speed in meters per second during forward attack rush.
@export var attack_speed: float = 25.0

## Speed in meters per second while returning to starting position.
@export var return_speed: float = 5.0

## Amount of health points deducted from player on impact.
@export var damage_amount: int = 20

## Impulse force magnitude applied to player on collision.
@export var knockback_force: float = 15.0

## Vertical offset used to draw black track lines flush with floor.
@export var track_y_offset: float = -0.48

## Destination markers trap generates paths and triggers towards.
@export var markers: Array[Marker3D] = []:
	set(value):
		markers = value
		if is_inside_tree() and Engine.is_editor_hint():
			_draw_path_lines()

## Tracks current operational phase of trap.
var _state: RookTrap.State = RookTrap.State.IDLE

## Cached starting position of moving body.
var _origin_position: Vector3 = Vector3.ZERO

## Current destination marker global position.
var _target_position: Vector3 = Vector3.ZERO

## Kinematic body representing physical moving part of trap.
@onready var moving_body: AnimatableBody3D = $MovingBody

## Trigger volume attached to moving body dealing damage.
@onready var player_hitbox: Area3D = $MovingBody/PlayerHitbox

## Container node where dynamically generated black track meshes are placed.
@onready var path_lines_container: Node3D = $PathLines


## Initializes trap, caching origin position and building triggers.
func _ready() -> void:
	print("RookTrap: Initializing trap instance -> ", name)
	if is_instance_valid(moving_body):
		_origin_position = moving_body.global_position

	_draw_path_lines()

	if not Engine.is_editor_hint():
		set_physics_process(false)
		_setup_trigger_areas()
		if is_instance_valid(player_hitbox):
			player_hitbox.collision_layer = CollisionLayers.MASK_NONE
			player_hitbox.collision_mask = CollisionLayers.MASK_PLAYER
			Utilities.safe_connect(player_hitbox.body_entered, _on_player_hitbox_body_entered)


## Processes movement interpolation based on current active state.
func _physics_process(delta: float) -> void:
	if Engine.is_editor_hint() or _state == State.IDLE or not is_instance_valid(moving_body):
		return

	var current_pos: Vector3 = moving_body.global_position
	var direction: Vector3
	var dist_sq: float
	var move_step: float
	var move_step_sq: float

	if _state == State.ATTACKING:
		direction = current_pos.direction_to(_target_position)
		dist_sq = current_pos.distance_squared_to(_target_position)
		move_step = attack_speed * delta
		move_step_sq = move_step * move_step

		if dist_sq <= move_step_sq:
			moving_body.global_position = _target_position
			_state = State.RETURNING
			# print("RookTrap: Target reached. Returning to origin.")
		else:
			moving_body.global_position += direction * move_step

	elif _state == State.RETURNING:
		direction = current_pos.direction_to(_origin_position)
		dist_sq = current_pos.distance_squared_to(_origin_position)
		move_step = return_speed * delta
		move_step_sq = move_step * move_step

		if dist_sq <= move_step_sq:
			moving_body.global_position = _origin_position
			_state = State.IDLE
			set_physics_process(false)
			# print("RookTrap: Returned to origin position.")
		else:
			moving_body.global_position += direction * move_step


## Manually triggers trap to rush toward a specific marker in array.
func trigger_trap(marker_index: int) -> void:
	print("RookTrap: trigger_trap() index: ", marker_index)
	if _state != State.IDLE:
		print("RookTrap: Trigger ignored - trap is moving.")
		return

	if marker_index < 0 or marker_index >= markers.size():
		push_warning("RookTrap: Invalid marker index provided.")
		return

	if is_instance_valid(markers[marker_index]):
		_target_position = markers[marker_index].global_position
		_state = State.ATTACKING
		set_physics_process(true)
		print("RookTrap: Activated rushing toward marker: ", marker_index)
		_check_immediate_overlap()


## Checks if player is already touching trap body when first activated.
func _check_immediate_overlap() -> void:
	print("RookTrap: _check_immediate_overlap() checking overlapping bodies.")
	if not is_instance_valid(player_hitbox):
		return

	var overlapping_bodies: Array[Node3D] = player_hitbox.get_overlapping_bodies()
	for body: Node3D in overlapping_bodies:
		_on_player_hitbox_body_entered(body)


## Returns the shared archetype [StandardMaterial3D] used for caching track materials.
static func _get_track_archetype_material() -> StandardMaterial3D:
	if not is_instance_valid(_track_archetype_material):
		_track_archetype_material = StandardMaterial3D.new()
		_track_archetype_material.resource_name = "RookTrapTrackArchetype"
		_track_archetype_material.albedo_color = Color.BLACK
		_track_archetype_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return _track_archetype_material


## Generates flat track meshes using [method MathUtils.get_midpoint].
func _draw_path_lines() -> void:
	print("RookTrap: _draw_path_lines() building track meshes.")
	if not is_instance_valid(path_lines_container):
		return

	var base_mat: StandardMaterial3D = _get_track_archetype_material()
	var raw_mat: Material = MaterialCache.get_variant(base_mat, "black_track")
	var cached_mat: StandardMaterial3D = raw_mat if raw_mat is StandardMaterial3D else null

	Utilities.clear_children(path_lines_container)

	for marker: Marker3D in markers:
		if not is_instance_valid(marker):
			continue

		var mesh_instance: MeshInstance3D = MeshInstance3D.new()
		var box_mesh: BoxMesh = BoxMesh.new()
		box_mesh.material = cached_mat

		var start_pos: Vector3 = (
			_origin_position if _origin_position != Vector3.ZERO else global_position
		)
		var flat_start: Vector3 = Vector3(start_pos.x, start_pos.y + track_y_offset, start_pos.z)
		var flat_marker: Vector3 = Vector3(
			marker.global_position.x, flat_start.y, marker.global_position.z
		)

		var dist: float = sqrt(flat_start.distance_squared_to(flat_marker))
		box_mesh.size = Vector3(0.2, 0.05, dist)
		mesh_instance.mesh = box_mesh
		path_lines_container.add_child(mesh_instance)

		mesh_instance.global_position = MathUtils.get_midpoint(flat_start, flat_marker)
		if not flat_start.is_equal_approx(flat_marker):
			mesh_instance.look_at(flat_marker, Vector3.UP)


## Creates flat player detection zones using [CollisionLayers].
func _setup_trigger_areas() -> void:
	print("RookTrap: _setup_trigger_areas() creating detection areas.")
	for i: int in range(markers.size()):
		var marker: Marker3D = markers[i]
		if not is_instance_valid(marker):
			continue

		var trigger_area: Area3D = Area3D.new()
		trigger_area.collision_layer = CollisionLayers.MASK_NONE
		trigger_area.collision_mask = CollisionLayers.MASK_PLAYER

		var coll_shape: CollisionShape3D = CollisionShape3D.new()
		var box: BoxShape3D = BoxShape3D.new()

		var start_pos: Vector3 = (
			_origin_position if _origin_position != Vector3.ZERO else global_position
		)
		var flat_start: Vector3 = Vector3(start_pos.x, start_pos.y + track_y_offset, start_pos.z)
		var flat_marker: Vector3 = Vector3(
			marker.global_position.x, flat_start.y, marker.global_position.z
		)

		var dist: float = sqrt(flat_start.distance_squared_to(flat_marker))
		box.size = Vector3(0.8, 2.0, dist)
		coll_shape.shape = box

		trigger_area.add_child(coll_shape)
		add_child(trigger_area)

		trigger_area.global_position = MathUtils.get_midpoint(flat_start, flat_marker)
		if not flat_start.is_equal_approx(flat_marker):
			trigger_area.look_at(flat_marker, Vector3.UP)

		trigger_area.body_entered.connect(
			func(body: Node3D) -> void:
				if body.is_in_group(&"player"):
					print("RookTrap: Player entered detection zone: ", i)
					trigger_trap(i)
		)


## Deals damage and applies knockback when moving body impacts player.
func _on_player_hitbox_body_entered(body: Node3D) -> void:
	print("RookTrap: _on_player_hitbox_body_entered() body: ", body.name)
	if _state != State.ATTACKING:
		return

	if body.is_in_group(&"player"):
		print("RookTrap: Struck player. Applying damage and knockback.")
		var raw_comp: Node = NodeQuery.find_first_child_of_type(body, HealthComponent)
		var health_comp: HealthComponent = raw_comp if raw_comp is HealthComponent else null
		if is_instance_valid(health_comp):
			health_comp.take_damage(damage_amount)
		elif body.has_method(&"take_damage"):
			body.call(&"take_damage", damage_amount)

		if body.has_method(&"apply_knockback"):
			var push_dir: Vector3 = global_position.direction_to(body.global_position)
			push_dir.y = 0.5
			push_dir = push_dir.normalized()
			var force: Vector3 = push_dir * knockback_force
			body.call(&"apply_knockback", force)
