@tool
## Base 3D volume area encapsulating editor visualization, collision sizing, and child lookup.
class_name EditorVolumeArea3D
extends Area3D

@export_group("Trigger Volume")
## Geometric shape options for the 3D trigger visualizer and collision hull.
@export var shape_type: EditorTriggerVisualizer.ShapeType = EditorTriggerVisualizer.ShapeType.BOX:
	set(value):
		shape_type = value
		if is_inside_tree():
			_update_bounds()

## Extents of the trigger box or diameter bounds of the sphere.
@export var trigger_size: Vector3 = Vector3(2.0, 2.0, 2.0):
	set(value):
		trigger_size = value
		if is_inside_tree():
			_update_bounds()

## Local offset applied to both the collision shape and visualizer node.
@export var trigger_offset: Vector3 = Vector3.ZERO:
	set(value):
		trigger_offset = value
		if is_inside_tree():
			_update_bounds()

@export_group("Trigger Debug Visualizer")
## Determines if the trigger visualizer remains visible during active gameplay.
@export var show_in_game: bool = false:
	set(value):
		show_in_game = value
		if is_inside_tree():
			_update_bounds()

## Base tint and opacity applied to the volumetric inner fill.
@export var trigger_color: Color = Color(0.9, 0.5, 0.1, 0.25):
	set(value):
		trigger_color = value
		if is_inside_tree():
			_update_bounds()

## Edge color for the outline wireframe cage and orientation arrow.
@export var outline_color: Color = Color(1.0, 0.8, 0.3, 0.9):
	set(value):
		outline_color = value
		if is_inside_tree():
			_update_bounds()

## Allows the visualizer to remain visible through walls and level geometry.
@export var x_ray_mode: bool = false:
	set(value):
		x_ray_mode = value
		if is_inside_tree():
			_update_bounds()

## Displays an arrow pointing along -Z indicating player entry heading.
@export var show_orientation: bool = true:
	set(value):
		show_orientation = value
		if is_inside_tree():
			_update_bounds()

## Appends metric dimensions to the 3D billboard text label.
@export var show_metric_dimensions: bool = true:
	set(value):
		show_metric_dimensions = value
		if is_inside_tree():
			_update_bounds()

## The text displayed on the trigger's label inside the editor.
@export var trigger_text: String = "TRIGGER":
	set(value):
		trigger_text = value
		if is_inside_tree():
			_update_bounds()

## Cached collision shape child defining the trigger bounds.
var _collision_shape: CollisionShape3D = null


## Initializes cached collision shape, visualizer child, and synchronized bounds.
func _ready() -> void:
	_collision_shape = _get_collision_shape()
	if _should_sync_from_collision_shape():
		_sync_from_collision_shape()
	_ensure_visualizer()
	_update_bounds()


## Synchronizes collision dimensions and visualizer node properties with inspector values.
func _update_bounds() -> void:
	if not is_inside_tree():
		return

	var effective_size: Vector3 = _get_effective_volume_size()
	var col: CollisionShape3D = _get_collision_shape()
	TriggerVolumeSync.sync_collision_shape(col, shape_type, effective_size, trigger_offset)

	var visual: EditorTriggerVisualizer = _get_visualizer()
	(
		TriggerVolumeSync
		. sync_visualizer(
			visual,
			shape_type,
			effective_size,
			trigger_offset,
			_get_effective_trigger_color(),
			_get_effective_outline_color(),
			x_ray_mode,
			show_orientation,
			show_metric_dimensions,
			_get_effective_trigger_text(),
			show_in_game,
		)
	)

	_on_bounds_updated()


## Adopts geometry settings from existing child collision shape if trigger is uncustomized.
func _sync_from_collision_shape() -> void:
	var col: CollisionShape3D = _get_collision_shape()
	if not is_instance_valid(col) or col.shape == null:
		return

	if (
		trigger_size == Vector3(2.0, 2.0, 2.0)
		and trigger_offset == Vector3.ZERO
		and shape_type == EditorTriggerVisualizer.ShapeType.BOX
	):
		if col.shape is BoxShape3D:
			var box_shape: BoxShape3D = col.shape as BoxShape3D
			if box_shape.size != Vector3(2.0, 2.0, 2.0):
				trigger_size = box_shape.size
			if col.position != Vector3.ZERO:
				trigger_offset = col.position
		elif col.shape is SphereShape3D:
			shape_type = EditorTriggerVisualizer.ShapeType.SPHERE
			var sphere_shape: SphereShape3D = col.shape as SphereShape3D
			var rad: float = sphere_shape.radius
			trigger_size = Vector3(rad * 2.0, rad * 2.0, rad * 2.0)
			if col.position != Vector3.ZERO:
				trigger_offset = col.position
		elif col.shape is CylinderShape3D:
			shape_type = EditorTriggerVisualizer.ShapeType.CYLINDER
			var cyl_shape: CylinderShape3D = col.shape as CylinderShape3D
			trigger_size = Vector3(cyl_shape.radius * 2.0, cyl_shape.height, cyl_shape.radius * 2.0)
			if col.position != Vector3.ZERO:
				trigger_offset = col.position


## Ensures an [EditorTriggerVisualizer] child node exists, instantiating one if missing.
func _ensure_visualizer() -> EditorTriggerVisualizer:
	return TriggerVolumeSync.ensure_visualizer(self, null, _should_assign_editor_owner())


## Locates child [CollisionShape3D] safely across scene tree variants.
func _get_collision_shape() -> CollisionShape3D:
	return TriggerVolumeSync.find_collision_shape(self, _collision_shape)


## Locates child [EditorTriggerVisualizer] node for editor previews.
func _get_visualizer() -> EditorTriggerVisualizer:
	return TriggerVolumeSync.find_visualizer(self)


## Virtual hook returning the effective dimensions pushed to collision and visualizer nodes.
func _get_effective_volume_size() -> Vector3:
	return trigger_size


## Virtual hook returning the effective fill color for the visualizer.
func _get_effective_trigger_color() -> Color:
	return trigger_color


## Virtual hook returning the effective wireframe color for the visualizer.
func _get_effective_outline_color() -> Color:
	return outline_color


## Virtual hook returning the effective label text for the visualizer.
func _get_effective_trigger_text() -> String:
	return trigger_text


## Virtual hook controlling whether dynamically created editor visualizers assign owner = self.
func _should_assign_editor_owner() -> bool:
	return false


## Virtual hook controlling whether _ready() adopts dimensions from an existing CollisionShape3D.
func _should_sync_from_collision_shape() -> bool:
	return false


## Virtual hook invoked at the end of _update_bounds() for subclass-specific synchronization.
func _on_bounds_updated() -> void:
	pass
