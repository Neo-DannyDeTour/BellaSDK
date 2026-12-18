@tool
## Reshapeable level block with primitive mesh, static collider, tag metadata, and debug label.
# class_name TaggedProp
extends Node3D

## Geometric primitive type supported by the level block.
enum PropShape {
	BOX,
	CYLINDER,
	SPHERE,
}

## Group name registered by all tagged props for spatial proximity queries.
const GROUP_TAGGED_PROP: StringName = &"tagged_prop"
## Metadata key read by turret raycasts.
const META_PROP_TAG: StringName = &"prop_tag"
## Shader parameter key controlling per-instance albedo color.
const PARAM_PROP_COLOR: StringName = &"prop_color"
## Preloaded lightweight spatial shader supporting instance color uniforms.
const PROP_SHADER: Shader = preload("res://shaders/tagged_prop.gdshader")

## Tactical cover category used by sensor turrets to classify blocking obstacles.
@export var prop_tag: String = "pillar":
	set(value):
		prop_tag = value
		_update_tag()

## Per-instance albedo tint applied via instance shader parameter.
@export var prop_color: Color = Color(0.2, 0.22, 0.25):
	set(value):
		prop_color = value
		_update_color()

## Primitive geometry shape for level blockout.
@export var prop_shape: PropShape = PropShape.BOX:
	set(value):
		prop_shape = value
		_update_shape()

## Dimensional extents of the prop bounding volume (XYZ).
@export var size: Vector3 = Vector3(1.0, 1.0, 1.0):
	set(value):
		size = Vector3(maxf(value.x, 0.05), maxf(value.y, 0.05), maxf(value.z, 0.05))
		_update_bounds()

## Whether the debug billboard label is displayed above the block.
@export var show_label: bool = true:
	set(value):
		show_label = value
		_update_label_visibility()

## Whether the debug billboard label is hidden when running outside the editor.
@export var editor_only_label: bool = true:
	set(value):
		editor_only_label = value
		_update_label_visibility()

## Cached shared material instance referencing [constant PROP_SHADER].
var _material: ShaderMaterial
## Reference to the active [MeshInstance3D] child node.
var _active_shape: MeshInstance3D
## Reference to the backing [StaticBody3D] collider node.
var _body: StaticBody3D
## Reference to the primitive [CollisionShape3D] node inside [member _body].
var _collision_shape: CollisionShape3D

## Billboard label displaying current tactical tag above the prop.
@onready var _label: Label3D = $Label3D as Label3D


## Initializes shared shader material, static collider, metadata, and label state.
func _ready() -> void:
	set_process(false)
	set_physics_process(false)
	add_to_group(GROUP_TAGGED_PROP)
	_ensure_material()
	_sync_active_shape()
	_update_shape()
	_update_tag()
	_update_color()
	_update_label_visibility()


## Ensures shared [ShaderMaterial] is instantiated and bound to [constant PROP_SHADER].
func _ensure_material() -> void:
	if not is_instance_valid(_material):
		var mat: ShaderMaterial = ShaderMaterial.new()
		mat.shader = PROP_SHADER
		_material = mat


## Purges legacy CSG children and ensures [MeshInstance3D] and [StaticBody3D] nodes exist.
func _sync_active_shape() -> void:
	for child: Node in get_children():
		if child is CSGShape3D:
			remove_child(child)
			child.queue_free()

	if not is_instance_valid(_active_shape):
		_active_shape = get_node_or_null("Shape") as MeshInstance3D
	if not is_instance_valid(_active_shape):
		_active_shape = MeshInstance3D.new()
		_active_shape.name = "Shape"
		add_child(_active_shape)

	if not is_instance_valid(_body):
		_body = get_node_or_null("Body") as StaticBody3D
	if not is_instance_valid(_body):
		_body = StaticBody3D.new()
		_body.name = "Body"
		add_child(_body)

	_body.collision_layer = CollisionLayers.MASK_ENVIRONMENT
	_body.collision_mask = CollisionLayers.MASK_NONE

	if not is_instance_valid(_collision_shape):
		_collision_shape = _body.get_node_or_null("CollisionShape3D") as CollisionShape3D
	if not is_instance_valid(_collision_shape):
		_collision_shape = CollisionShape3D.new()
		_collision_shape.name = "CollisionShape3D"
		_body.add_child(_collision_shape)

	_ensure_material()
	_active_shape.material_override = _material
	_active_shape.set_instance_shader_parameter(PARAM_PROP_COLOR, prop_color)


## Updates tag metadata on root, mesh, and collider nodes, and refreshes label text.
func _update_tag() -> void:
	if not is_inside_tree():
		return
	var clean_tag: String = prop_tag.strip_edges()
	var tag_name: StringName = StringName(clean_tag)
	set_meta(META_PROP_TAG, tag_name)
	_sync_active_shape()
	if is_instance_valid(_active_shape):
		_active_shape.set_meta(META_PROP_TAG, tag_name)
	if is_instance_valid(_body):
		_body.set_meta(META_PROP_TAG, tag_name)
	if not is_instance_valid(_label):
		_label = get_node_or_null("Label3D") as Label3D
	if is_instance_valid(_label):
		_label.text = tr(clean_tag)


## Sets the per-instance color shader uniform on [member _active_shape].
func _update_color() -> void:
	if not is_inside_tree():
		return
	_sync_active_shape()
	if is_instance_valid(_active_shape):
		_active_shape.set_instance_shader_parameter(PARAM_PROP_COLOR, prop_color)


## Swaps primitive [Mesh] and [Shape3D] resources to match [member prop_shape].
func _update_shape() -> void:
	if not is_inside_tree():
		return
	_sync_active_shape()

	match prop_shape:
		PropShape.BOX:
			if not (_active_shape.mesh is BoxMesh):
				_active_shape.mesh = BoxMesh.new()
			if not (_collision_shape.shape is BoxShape3D):
				_collision_shape.shape = BoxShape3D.new()
		PropShape.CYLINDER:
			if not (_active_shape.mesh is CylinderMesh):
				_active_shape.mesh = CylinderMesh.new()
			if not (_collision_shape.shape is CylinderShape3D):
				_collision_shape.shape = CylinderShape3D.new()
		PropShape.SPHERE:
			if not (_active_shape.mesh is SphereMesh):
				_active_shape.mesh = SphereMesh.new()
			if not (_collision_shape.shape is SphereShape3D):
				_collision_shape.shape = SphereShape3D.new()

	_update_bounds()


## Configures dimensions on active primitive mesh and collision shape, then repositions label.
func _update_bounds() -> void:
	if not is_inside_tree():
		return
	_sync_active_shape()
	if not is_instance_valid(_active_shape) or not is_instance_valid(_collision_shape):
		return

	if _active_shape.mesh is BoxMesh:
		(_active_shape.mesh as BoxMesh).size = size
	elif _active_shape.mesh is CylinderMesh:
		var cyl_mesh: CylinderMesh = _active_shape.mesh as CylinderMesh
		var cyl_r: float = maxf(size.x, size.z) * 0.5
		cyl_mesh.top_radius = cyl_r
		cyl_mesh.bottom_radius = cyl_r
		cyl_mesh.height = size.y
	elif _active_shape.mesh is SphereMesh:
		var sph_mesh: SphereMesh = _active_shape.mesh as SphereMesh
		var sph_r: float = maxf(size.x, maxf(size.y, size.z)) * 0.5
		sph_mesh.radius = sph_r
		sph_mesh.height = sph_r * 2.0

	if _collision_shape.shape is BoxShape3D:
		(_collision_shape.shape as BoxShape3D).size = size
	elif _collision_shape.shape is CylinderShape3D:
		var cyl_shape: CylinderShape3D = _collision_shape.shape as CylinderShape3D
		cyl_shape.radius = maxf(size.x, size.z) * 0.5
		cyl_shape.height = size.y
	elif _collision_shape.shape is SphereShape3D:
		var sph_shape: SphereShape3D = _collision_shape.shape as SphereShape3D
		sph_shape.radius = maxf(size.x, maxf(size.y, size.z)) * 0.5

	_update_label_position()


## Synchronizes visibility of [Label3D] according to flags and runtime context.
func _update_label_visibility() -> void:
	if not is_inside_tree():
		return
	if not is_instance_valid(_label):
		_label = get_node_or_null("Label3D") as Label3D
	if not is_instance_valid(_label):
		return
	if editor_only_label and not Engine.is_editor_hint():
		_label.visible = false
		return
	_label.visible = show_label


## Adjusts vertical position and counter-scales [Label3D] to prevent distortion.
func _update_label_position() -> void:
	if not is_inside_tree():
		return
	if not is_instance_valid(_label):
		_label = get_node_or_null("Label3D") as Label3D
	if not is_instance_valid(_label):
		return

	var current_scale: Vector3 = scale
	if (
		absf(current_scale.x) > 0.001
		and absf(current_scale.y) > 0.001
		and absf(current_scale.z) > 0.001
	):
		_label.scale = Vector3(1.0 / current_scale.x, 1.0 / current_scale.y, 1.0 / current_scale.z)

	var half_height: float = size.y * 0.5
	_label.position = Vector3(0.0, half_height + 0.35, 0.0)
