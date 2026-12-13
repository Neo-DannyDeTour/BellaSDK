@tool
## Stateless helper synchronizing [CollisionShape3D] and [EditorTriggerVisualizer] bounds.
class_name TriggerVolumeSync
extends RefCounted


## Locates a child [CollisionShape3D] on [param owner_node], preferring [param cached].
static func find_collision_shape(
	owner_node: Node, cached: CollisionShape3D = null
) -> CollisionShape3D:
	if is_instance_valid(cached):
		return cached
	if not is_instance_valid(owner_node):
		return null
	var col: CollisionShape3D = owner_node.get_node_or_null("CollisionShape3D") as CollisionShape3D
	if not is_instance_valid(col):
		for child: Node in owner_node.get_children():
			if child is CollisionShape3D:
				return child as CollisionShape3D
	return col


## Locates a child [EditorTriggerVisualizer] on [param owner_node], preferring [param cached].
static func find_visualizer(
	owner_node: Node, cached: EditorTriggerVisualizer = null
) -> EditorTriggerVisualizer:
	if is_instance_valid(cached):
		return cached
	if not is_instance_valid(owner_node):
		return null
	var visual: EditorTriggerVisualizer = (
		owner_node.get_node_or_null("EditorTriggerVisualizer") as EditorTriggerVisualizer
	)
	if not is_instance_valid(visual):
		for child: Node in owner_node.get_children():
			if child is EditorTriggerVisualizer:
				return child as EditorTriggerVisualizer
	return visual


## Ensures an [EditorTriggerVisualizer] child exists on [param owner_node], creating one if needed.
static func ensure_visualizer(
	owner_node: Node,
	cached: EditorTriggerVisualizer = null,
	assign_editor_owner: bool = false,
) -> EditorTriggerVisualizer:
	var visual: EditorTriggerVisualizer = find_visualizer(owner_node, cached)
	if not is_instance_valid(visual) and is_instance_valid(owner_node):
		visual = EditorTriggerVisualizer.new()
		visual.name = "EditorTriggerVisualizer"
		owner_node.add_child(visual)
		if assign_editor_owner and Engine.is_editor_hint():
			visual.owner = owner_node
	return visual


## Resizes [param col] for BOX, SPHERE, or CYLINDER with scene-local shape isolation.
static func sync_collision_shape(
	col: CollisionShape3D,
	shape_type: EditorTriggerVisualizer.ShapeType,
	size: Vector3,
	offset: Vector3,
) -> void:
	if not is_instance_valid(col):
		return

	match shape_type:
		EditorTriggerVisualizer.ShapeType.BOX:
			if not (col.shape is BoxShape3D):
				col.shape = BoxShape3D.new()
			else:
				col.shape = col.shape.duplicate() as Shape3D
			if is_instance_valid(col.shape):
				col.shape.resource_local_to_scene = true
				var box_shape: BoxShape3D = col.shape as BoxShape3D
				box_shape.size = size
		EditorTriggerVisualizer.ShapeType.SPHERE:
			if not (col.shape is SphereShape3D):
				col.shape = SphereShape3D.new()
			else:
				col.shape = col.shape.duplicate() as Shape3D
			if is_instance_valid(col.shape):
				col.shape.resource_local_to_scene = true
				var sphere_shape: SphereShape3D = col.shape as SphereShape3D
				sphere_shape.radius = size.x * 0.5
		EditorTriggerVisualizer.ShapeType.CYLINDER:
			if not (col.shape is CylinderShape3D):
				col.shape = CylinderShape3D.new()
			else:
				col.shape = col.shape.duplicate() as Shape3D
			if is_instance_valid(col.shape):
				col.shape.resource_local_to_scene = true
				var cyl_shape: CylinderShape3D = col.shape as CylinderShape3D
				cyl_shape.radius = size.x * 0.5
				cyl_shape.height = size.y

	col.position = offset


## Pushes volume geometry and debug appearance properties onto [param visual].
static func sync_visualizer(
	visual: EditorTriggerVisualizer,
	shape_type: EditorTriggerVisualizer.ShapeType,
	size: Vector3,
	offset: Vector3,
	fill_color: Color,
	edge_color: Color,
	x_ray: bool,
	show_orient: bool,
	show_metrics: bool,
	label_text: String,
	visible_in_game: bool,
) -> void:
	if not is_instance_valid(visual):
		return

	visual.shape_type = shape_type
	visual.trigger_size = size
	visual.trigger_color = fill_color
	visual.outline_color = edge_color
	visual.x_ray_mode = x_ray
	visual.show_orientation = show_orient
	visual.show_metric_dimensions = show_metrics
	visual.trigger_text = label_text
	visual.show_in_game = visible_in_game
	visual.position = offset
