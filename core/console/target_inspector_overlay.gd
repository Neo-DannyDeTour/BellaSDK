## Crosshair debug HUD displaying the looked-at physics body name, owner scene, and distance.
class_name TargetInspectorOverlay
extends CanvasLayer

## Maximum raycast inspection range in meters.
const RAY_RANGE: float = 100.0

## Physics collision mask including all layers except Layer 2 (Player).
const COLLISION_MASK_EXCLUDE_PLAYER: int = 0xFFFFFFFD

## CanvasLayer z-index keeping the readout above gameplay HUD.
const OVERLAY_LAYER: int = 90

## Vertical pixel offset below screen center to avoid covering the crosshair.
const LABEL_OFFSET_Y: float = 28.0

## Pre-allocated raycast hit dictionary key for hit collider object.
const KEY_COLLIDER: StringName = &"collider"

## Pre-allocated raycast hit dictionary key for world hit position.
const KEY_POSITION: StringName = &"position"

## Cached readout [Label] displaying the current raycast target.
var _label: Label = null

## Pre-allocated raycast parameter object reused every physics tick.
var _ray_query: PhysicsRayQueryParameters3D = null

## Instance ID of the last hit collider to skip redundant string formatting.
var _last_collider_id: int = 0

## Last hit distance quantized to tenths of a meter.
var _last_dist_tenths: int = -1

## Active toggle flag controlling physics polling and overlay visibility.
var _active: bool = false


## Initializes the readout label, reusable ray query, and idle processing state.
func _ready() -> void:
	layer = OVERLAY_LAYER
	process_mode = Node.PROCESS_MODE_PAUSABLE

	_label = Label.new()
	_label.name = "TargetReadoutLabel"
	_label.anchor_left = 0.0
	_label.anchor_right = 1.0
	_label.anchor_top = 0.5
	_label.anchor_bottom = 0.5
	_label.offset_top = LABEL_OFFSET_Y
	_label.offset_bottom = LABEL_OFFSET_Y + 28.0
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label.add_theme_constant_override(&"outline_size", 3)
	_label.add_theme_color_override(&"font_outline_color", Color.BLACK)
	add_child(_label)

	_ray_query = PhysicsRayQueryParameters3D.new()
	_ray_query.collision_mask = COLLISION_MASK_EXCLUDE_PLAYER
	_ray_query.collide_with_bodies = true
	_ray_query.collide_with_areas = false

	set_process(false)
	set_physics_process(_active)
	visible = _active


## Casts a ray from the active 3D camera and updates the HUD readout on change.
func _physics_process(_delta: float) -> void:
	var vp: Viewport = get_viewport()
	if not is_instance_valid(vp):
		_clear_display()
		return

	var cam: Camera3D = vp.get_camera_3d()
	if not is_instance_valid(cam):
		_clear_display()
		return

	var world: World3D = vp.find_world_3d()
	if not is_instance_valid(world):
		_clear_display()
		return

	var space: PhysicsDirectSpaceState3D = world.direct_space_state
	if space == null:
		return

	var origin: Vector3 = cam.global_position
	var forward: Vector3 = -cam.global_transform.basis.z.normalized()
	_ray_query.from = origin
	_ray_query.to = origin + forward * RAY_RANGE

	var hit: Dictionary = space.intersect_ray(_ray_query)
	if hit.is_empty():
		if _last_collider_id != 0:
			_clear_display()
		return

	var raw_collider: Variant = hit.get(KEY_COLLIDER)
	if not (raw_collider is Node):
		if _last_collider_id != 0:
			_clear_display()
		return
	var collider: Node = raw_collider as Node

	var raw_pos: Variant = hit.get(KEY_POSITION)
	var hit_pos: Vector3 = raw_pos if raw_pos is Vector3 else origin
	var dist_tenths: int = roundi(origin.distance_to(hit_pos) * 10.0)
	var collider_id: int = collider.get_instance_id()

	if collider_id == _last_collider_id and dist_tenths == _last_dist_tenths:
		return

	_last_collider_id = collider_id
	_last_dist_tenths = dist_tenths
	if is_instance_valid(_label):
		_label.text = _format_target_label(collider, float(dist_tenths) * 0.1)


## Enables or disables live raycast inspection and HUD visibility.
func set_active(enabled: bool) -> void:
	_active = enabled
	if not is_inside_tree():
		return
	visible = _active
	set_physics_process(_active)
	if not _active:
		_clear_display()


## Clears the cached target state and HUD readout text.
func _clear_display() -> void:
	_last_collider_id = 0
	_last_dist_tenths = -1
	if is_instance_valid(_label):
		_label.text = ""


## Formats the target node name, optional source scene filename, and hit distance.
func _format_target_label(collider: Node, distance: float) -> String:
	var node_name: String = String(collider.name)
	var scene_path: String = collider.scene_file_path
	if scene_path.is_empty() and is_instance_valid(collider.owner):
		scene_path = collider.owner.scene_file_path
	if not scene_path.is_empty():
		return "%s (%s) | %.1fm" % [node_name, scene_path.get_file(), distance]
	return "%s | %.1fm" % [node_name, distance]
