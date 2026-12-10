## Root controller for the Asset Zoo showcase level.
class_name AssetZoo
extends Node3D

## Initial width in meters of the flat showcase ground floor along X.
const INITIAL_FLOOR_WIDTH: float = 800.0

## Initial depth in meters of the flat showcase ground floor along Z.
const INITIAL_FLOOR_DEPTH: float = 500.0

## Extra margin in meters added around furthest zone coordinates when expanding floor.
const FLOOR_MARGIN: float = 120.0

## Thickness in meters of the static ground floor box collider and mesh.
const FLOOR_THICKNESS: float = 1.0

## Vertical lift in meters applied on teleport so player capsule clears the floor.
const TELEPORT_HEIGHT_OFFSET: float = 0.2

## Default noclip speed multiplier for quick showcase aisle inspection.
const DEFAULT_FLY_SPEED_MULTIPLIER: float = 4.0

## Cached zone teleport coordinates keyed by zone name.
var _zone_teleports: Dictionary[String, Vector3] = {}

## Tracks whether fly / speed-boost mode is currently enabled.
var _is_fly_enabled: bool = false

## Current half-extent in meters along X of the ground floor.
var _floor_half_x: float = INITIAL_FLOOR_WIDTH * 0.5

## Current half-extent in meters along Z of the ground floor.
var _floor_half_z: float = INITIAL_FLOOR_DEPTH * 0.5

## Reference to the instanced [Player] controller.
@onready var _player: Player = get_node_or_null("Player") as Player

## Reference to the staggered [AssetZooBuilder] node.
@onready var _builder: AssetZooBuilder = get_node_or_null("AssetZooBuilder") as AssetZooBuilder

## Reference to the overlay [AssetZooHud] node.
@onready var _hud: AssetZooHud = get_node_or_null("AssetZooHud") as AssetZooHud

## Reference to the flat ground [StaticBody3D].
@onready var _ground_body: StaticBody3D = get_node_or_null("Ground") as StaticBody3D

## Reference to the ground floor [CollisionShape3D].
@onready var _ground_collision: CollisionShape3D = (
	get_node_or_null("Ground/CollisionShape3D") as CollisionShape3D
)

## Reference to the ground floor [MeshInstance3D].
@onready
var _ground_mesh: MeshInstance3D = get_node_or_null("Ground/MeshInstance3D") as MeshInstance3D


## Wires builder, HUD, player fly state, and starts staggered asset instantiation.
func _ready() -> void:
	set_process(false)
	set_physics_process(false)
	assert(is_instance_valid(_player), "AssetZoo: Missing Player node.")
	assert(is_instance_valid(_builder), "AssetZoo: Missing AssetZooBuilder node.")
	assert(is_instance_valid(_hud), "AssetZoo: Missing AssetZooHud node.")

	_configure_ground_layers()
	_configure_player_showcase_defaults()

	_builder.zone_ready.connect(_on_zone_ready)
	_builder.build_completed.connect(_on_build_completed)
	_hud.teleport_requested.connect(_on_teleport_requested)
	_hud.fly_toggled.connect(_on_fly_toggled)
	if is_instance_valid(Events):
		Utilities.safe_connect(Events.noclip_toggled, _on_external_noclip_toggled)

	print("AssetZoo: Starting staggered showcase build.")
	_builder.start_build(_player)


## Disconnects global event bus signals when leaving the scene tree.
func _exit_tree() -> void:
	if is_instance_valid(Events):
		if Events.noclip_toggled.is_connected(_on_external_noclip_toggled):
			Events.noclip_toggled.disconnect(_on_external_noclip_toggled)


## Safely teleports the player to [param zone_name] and zeroes velocity.
func teleport_player_to_zone(zone_name: String) -> void:
	if not is_instance_valid(_player):
		return

	if not _zone_teleports.has(zone_name) and is_instance_valid(_builder):
		var builder_teleports: Dictionary[String, Vector3] = _builder.get_zone_teleports()
		if builder_teleports.has(zone_name):
			_zone_teleports[zone_name] = builder_teleports[zone_name]

	if not _zone_teleports.has(zone_name):
		push_warning("AssetZoo: Unknown teleport zone '%s'." % zone_name)
		return

	var target: Vector3 = _zone_teleports[zone_name]
	_ensure_ground_covers(target)
	var destination: Vector3 = Vector3(target.x, target.y + TELEPORT_HEIGHT_OFFSET, target.z)
	print("AssetZoo: Teleporting player to zone '%s' at %s." % [zone_name, str(destination)])
	_player.teleport_to(destination, 0.0)
	_player.velocity = Vector3.ZERO
	if is_instance_valid(_player.locomotion_component):
		_player.locomotion_component.last_velocity = Vector3.ZERO


## Toggles player fly / speed-boost mode cleanly via [SystemMenuController].
func set_fly_mode(enabled: bool) -> void:
	_is_fly_enabled = enabled
	if is_instance_valid(_player) and is_instance_valid(_player.system_menu):
		var menu: SystemMenuController = _player.system_menu
		menu.is_debug_allowed = true
		if menu.flying != enabled:
			menu.toggle_noclip()
	if is_instance_valid(_hud):
		_hud.set_fly_enabled(_is_fly_enabled)


## Returns true if fly / speed-boost mode is currently active.
func is_fly_enabled() -> bool:
	return _is_fly_enabled


## Enforces Physics Layer 1 and Render Layer 1 on the ground floor nodes.
func _configure_ground_layers() -> void:
	if is_instance_valid(_ground_body):
		_ground_body.collision_layer = CollisionLayers.MASK_ENVIRONMENT
		_ground_body.collision_mask = CollisionLayers.MASK_NONE
	if is_instance_valid(_ground_mesh):
		_ground_mesh.layers = CollisionLayers.RENDER_MASK_ENVIRONMENT


## Configures [Player] system menu defaults for smooth showcase flight.
func _configure_player_showcase_defaults() -> void:
	if is_instance_valid(_player) and is_instance_valid(_player.system_menu):
		_player.system_menu.is_debug_allowed = true
		_player.system_menu.noclip_speed_multiplier = DEFAULT_FLY_SPEED_MULTIPLIER


## Expands the ground collider and mesh if [param point] nears the edge.
func _ensure_ground_covers(point: Vector3) -> void:
	var center: Vector3 = (
		_ground_body.global_position if is_instance_valid(_ground_body) else Vector3.ZERO
	)
	var required_half_x: float = absf(point.x - center.x) + FLOOR_MARGIN
	var required_half_z: float = absf(point.z - center.z) + FLOOR_MARGIN
	if required_half_x <= _floor_half_x and required_half_z <= _floor_half_z:
		return

	if required_half_x > _floor_half_x:
		_floor_half_x = ceilf(required_half_x / 50.0) * 50.0
	if required_half_z > _floor_half_z:
		_floor_half_z = ceilf(required_half_z / 50.0) * 50.0

	var full_width: float = _floor_half_x * 2.0
	var full_depth: float = _floor_half_z * 2.0
	var new_size: Vector3 = Vector3(full_width, FLOOR_THICKNESS, full_depth)
	print("AssetZoo: Expanding ground floor to %.0fm x %.0fm." % [full_width, full_depth])

	if is_instance_valid(_ground_collision):
		var box_shape: BoxShape3D = _ground_collision.shape as BoxShape3D
		if is_instance_valid(box_shape):
			box_shape.size = new_size
	if is_instance_valid(_ground_mesh):
		var box_mesh: BoxMesh = _ground_mesh.mesh as BoxMesh
		if is_instance_valid(box_mesh):
			box_mesh.size = new_size


## Receives ready zone metadata from [AssetZooBuilder] and updates the HUD.
func _on_zone_ready(zone_name: String, teleport_pos: Vector3, item_count: int) -> void:
	_zone_teleports[zone_name] = teleport_pos
	_ensure_ground_covers(teleport_pos)
	if is_instance_valid(_hud):
		_hud.set_zone_ready(zone_name, item_count)


## Receives build completion from [AssetZooBuilder] and syncs zone teleports.
func _on_build_completed(total_items: int) -> void:
	if is_instance_valid(_builder):
		var all_teleports: Dictionary[String, Vector3] = _builder.get_zone_teleports()
		for zone_name: String in all_teleports:
			var pos: Vector3 = all_teleports[zone_name]
			_zone_teleports[zone_name] = pos
			_ensure_ground_covers(pos)
	print("AssetZoo: Showcase build completed (%d total items)." % total_items)
	if is_instance_valid(_hud):
		_hud.set_build_completed(total_items)


## Handles zone teleport requests emitted by [AssetZooHud].
func _on_teleport_requested(zone_name: String) -> void:
	teleport_player_to_zone(zone_name)


## Handles fly toggle requests emitted by [AssetZooHud].
func _on_fly_toggled(enabled: bool) -> void:
	set_fly_mode(enabled)


## Keeps HUD fly indicator synchronized when toggled via player noclip hotkey.
func _on_external_noclip_toggled(is_flying: bool) -> void:
	_is_fly_enabled = is_flying
	if is_instance_valid(_hud):
		_hud.set_fly_enabled(is_flying)
