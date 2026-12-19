## Buoyant floating raft platform with four barrel pontoons supporting heavy carry and riding.
class_name RaftPlatform
extends PickableObject

# --------------------------------------
# CONSTANTS
# --------------------------------------
## Default mass scalar in kilograms providing heavy carry resistance and buoyancy stability.
const DEFAULT_RAFT_MASS: float = 60.0

## Target vertical center of mass offset placing ballast below waterline.
const DEFAULT_COM_OFFSET_Y: float = -0.35

## Default standoff distance offset pulling large raft platform forward during carry.
const DEFAULT_HOLD_OFFSET: float = -1.6

## Maximum detach distance threshold before dropping large platform.
const DEFAULT_DETACH_DISTANCE: float = 3.6

## Pre-allocated group name matching water trigger volumes in scene tree.
const GROUP_WATER_AREA_NAME: StringName = &"water_area"

## Pre-allocated method name for registering body entry with water volumes.
const METHOD_ENTER_WATER_NAME: StringName = &"enter_water"

# --------------------------------------
# EXPORTS
# --------------------------------------
@export_group("Raft Stability")
## Vertical center of mass offset below deck origin to prevent capsizing.
@export var com_offset_y: float = DEFAULT_COM_OFFSET_Y


# --------------------------------------
# LIFECYCLE
# --------------------------------------
## Configures raft buoyancy parameters, heavy carry offsets, and center of mass ballast.
func _ready() -> void:
	# Ensure raft stays dynamic so player weight and water waves pitch/roll naturally
	lock_on_player_stand = false

	if mass <= 0.0 or mass == 1.0:
		mass = DEFAULT_RAFT_MASS

	hold_distance_offset = DEFAULT_HOLD_OFFSET
	custom_hold_distance = -1.0
	hold_vertical_offset = 0.0
	preserve_grab_yaw = true
	max_detach_distance = DEFAULT_DETACH_DISTANCE

	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = Vector3(0.0, com_offset_y, 0.0)

	super._ready()
	print("RaftPlatform: Initialized ", name, " with mass ", mass, "kg.")
	_check_initial_water_overlap_deferred.call_deferred()


# --------------------------------------
# PRIVATE METHODS
# --------------------------------------
## Checks if raft was placed submerged on initial startup and wakes up buoyancy immediately.
func _check_initial_water_overlap_deferred() -> void:
	if not is_inside_tree() or is_in_water:
		return

	var water_areas: Array[Node] = get_tree().get_nodes_in_group(GROUP_WATER_AREA_NAME)
	for node: Node in water_areas:
		var area: Area3D = node as Area3D
		if not is_instance_valid(area):
			continue

		var water_parent: Node3D = _resolve_water_body_root(area)
		if not is_instance_valid(water_parent):
			continue

		var is_inside: bool = false
		if water_parent.has_method(&"get_wave_height_at_pos"):
			var raw_surface_y: Variant = water_parent.call(
				&"get_wave_height_at_pos", global_position
			)
			var surface_y: float = 0.0
			if raw_surface_y is float:
				surface_y = raw_surface_y
			elif raw_surface_y is int:
				var surface_int: int = raw_surface_y
				surface_y = float(surface_int)
			var raw_water_size: Variant = water_parent.get(&"water_size")
			var half_size: Vector3 = Vector3(500.0, 500.0, 500.0)
			if raw_water_size is Vector3:
				var size_vec: Vector3 = raw_water_size
				half_size = size_vec * 0.5

			var local_pos: Vector3 = water_parent.to_local(global_position)
			if (
				absf(local_pos.x) <= half_size.x
				and absf(local_pos.z) <= half_size.z
				and global_position.y <= surface_y
				and local_pos.y >= -half_size.y
			):
				is_inside = true

		if is_inside:
			print("RaftPlatform: Detected initial placement inside water -> ", water_parent.name)
			current_water_node = water_parent
			is_in_water = true
			sleeping = false

			if water_parent.has_method(METHOD_ENTER_WATER_NAME):
				water_parent.call(METHOD_ENTER_WATER_NAME, self)
			elif water_parent.has_method(&"_on_body_entered"):
				water_parent.call(&"_on_body_entered", self)
			elif water_parent.has_method(&"_on_swimmable_area_body_entered"):
				water_parent.call(&"_on_swimmable_area_body_entered", self)

			_update_process_state()
			break


## Walks up from [param area] to locate the owning [WaterBody] root node.
func _resolve_water_body_root(area: Area3D) -> Node3D:
	var current: Node = area.get_parent()
	while is_instance_valid(current):
		if current is WaterBody or current.has_method(&"get_wave_height_at_pos"):
			return current as Node3D
		current = current.get_parent()
	return area.get_parent() as Node3D
