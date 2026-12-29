## Interactive mirror stand rotated by player to redirect laser beams.
class_name ReflectorMirror
extends RotatableControlInteractable

## Spatial marker defining the point and normal direction of laser reflection.
@export var reflect_marker: Marker3D

## Pivot node of physical mirror mesh that rotates during interaction.
@onready var mirror_head: AnimatableBody3D = get_node_or_null("MirrorHead") as AnimatableBody3D

## Stance marker designating where player stands during interaction.
@onready var stance_marker: Marker3D = (
	(
		get_node_or_null("MirrorHead/StanceMarker") as Marker3D
		if has_node("MirrorHead/StanceMarker")
		else get_node_or_null("StanceMarker")
	)
	as Marker3D
)

## Interaction component managing player focus and interaction events.
@onready
var interact_comp: InteractComponent = get_node_or_null("InteractComponent") as InteractComponent


## Initializes mirror group memberships and binds interaction events.
func _ready() -> void:
	set_process(false)
	set_physics_process(false)
	#print("ReflectorMirror: Initializing mirror stand and groups.")
	add_to_group(&"mirror")
	_mark_children_as_mirrors(self)

	if is_instance_valid(interact_comp):
		if interact_comp.has_signal(&"interacted"):
			interact_comp.interacted.connect(_on_interacted)


## Returns outgoing reflection normal facing [member reflect_marker] forward.
func get_reflection_normal(hit_normal: Vector3) -> Vector3:
	var forward: Vector3 = Vector3.FORWARD
	if is_instance_valid(reflect_marker):
		forward = -reflect_marker.global_transform.basis.z.normalized()
	elif is_instance_valid(mirror_head):
		forward = -mirror_head.global_transform.basis.z.normalized()
	else:
		forward = hit_normal

	return forward


## Returns spatial marker designating primary reflection origin.
func get_reflect_marker() -> Marker3D:
	return reflect_marker


## Returns false when [param hit_point] strikes the ~64 deg rear handle shield arc on +Z.
func can_reflect_from(hit_point: Vector3) -> bool:
	if not is_instance_valid(mirror_head):
		return true
	var local_hit: Vector3 = mirror_head.to_local(hit_point)
	var horiz: Vector2 = Vector2(local_hit.x, local_hit.z)
	if horiz.length_squared() < 0.0001:
		return true
	return horiz.normalized().y <= cos(deg_to_rad(32.0))


## Returns all physics body [RID]s belonging to this reflector stand.
func get_all_rids() -> Array[RID]:
	var rids: Array[RID] = [get_rid()]
	if is_instance_valid(mirror_head):
		rids.append(mirror_head.get_rid())
	return rids


## Returns [member mirror_head] as the rotatable pivot node.
func _get_pivot_node() -> Node3D:
	return mirror_head


## Returns [member stance_marker] as the player alignment anchor.
func _get_stance_marker() -> Marker3D:
	return stance_marker


## Recursively assigns mirror group to all child [PhysicsBody3D] nodes.
func _mark_children_as_mirrors(node: Node) -> void:
	for child: Node in node.get_children():
		if child is PhysicsBody3D:
			print("ReflectorMirror: Marking child as mirror: ", child.name)
			child.add_to_group(&"mirror")
		_mark_children_as_mirrors(child)
