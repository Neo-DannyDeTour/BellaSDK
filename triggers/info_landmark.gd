@tool
## Spatial landmark marker linking matching transition spaces across two sequential campaign maps.
##
## Follows Half-Life 2 [code]info_landmark[/code] conventions: place an [InfoLandmark] with the
## same [member landmark_name] in both Map A and Map B to preserve the player's relative position
## and yaw offset across a [TriggerChangelevel] transition.
class_name InfoLandmark
extends Marker3D

## Scene group identifier for discovering [InfoLandmark] nodes.
const GROUP_INFO_LANDMARK: StringName = &"info_landmark"

@export_category("Landmark Settings")
## Shared identifier matching a partner [InfoLandmark] in the destination map.
@export var landmark_name: StringName = &""


## Registers this landmark in [constant GROUP_INFO_LANDMARK] at runtime.
func _ready() -> void:
	if Engine.is_editor_hint():
		return
	add_to_group(GROUP_INFO_LANDMARK)


## Finds the first [InfoLandmark] under [param scene_root] matching [param target_name].
static func find_in_scene(scene_root: Node, target_name: StringName) -> InfoLandmark:
	if not is_instance_valid(scene_root) or target_name == &"":
		return null
	if scene_root is InfoLandmark:
		var root_landmark: InfoLandmark = scene_root as InfoLandmark
		if root_landmark.landmark_name == target_name:
			return root_landmark
	var stack: Array[Node] = [scene_root]
	while not stack.is_empty():
		var current: Node = stack.pop_back()
		if not is_instance_valid(current):
			continue
		for child: Node in current.get_children():
			if child is InfoLandmark:
				var landmark: InfoLandmark = child as InfoLandmark
				if landmark.landmark_name == target_name:
					return landmark
			stack.append(child)
	return null
